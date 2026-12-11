#!/usr/bin/env python3
"""Envia um build já carregado no App Store Connect para a revisão da App Store.
Espera o processamento do build, prepara a versão (cria, ou renomeia a que estiver em edição), anexa o build, preenche
as novidades vazias e envia à revisão. Um envio anterior ainda pendente é cancelado e substituído, como no Codemagic.
Com ASC_SCREENSHOTS_DIR, as capturas do iPhone 6,9" dessa pasta (em pt-BR, na ordem do nome) substituem as da versão
antes do envio.
Uso: ASC_KEY_ID=... ASC_ISSUER_ID=... ASC_KEY_PATH=AuthKey.p8 [ASC_WHATS_NEW=...] [ASC_SCREENSHOTS_DIR=...] \
     python3 ios/scripts/asc-submit.py <app id> <versão> <build>"""
import json, os, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc import call  # noqa: E402

APP, VERSION, BUILD = sys.argv[1], sys.argv[2], sys.argv[3]
WHATS_NEW = os.environ.get("ASC_WHATS_NEW", "").strip()
SCREENSHOTS = os.environ.get("ASC_SCREENSHOTS_DIR", "").strip()
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
PENDING_SUBMISSION = {"READY_FOR_REVIEW", "WAITING_FOR_REVIEW", "IN_REVIEW", "UNRESOLVED_ISSUES"}


def need(st, js, what):
    if st >= 300:
        print(f"::error::{what}: HTTP {st} {json.dumps(js, ensure_ascii=False)[:3000]}")
        sys.exit(1)
    return js


def wait_build():
    deadline = time.time() + 100 * 60
    while time.time() < deadline:
        st, js = call("GET", f"/v1/builds?filter[app]={APP}&filter[version]={BUILD}"
                             f"&filter[preReleaseVersion.version]={VERSION}&limit=5")
        need(st, js, "builds")
        if js["data"]:
            b = js["data"][0]
            state = b["attributes"].get("processingState")
            print(f"Build {VERSION} ({BUILD}): {state}", flush=True)
            if state == "VALID":
                return b["id"]
            if state in ("FAILED", "INVALID"):
                print("::error::A Apple recusou o build no processamento."); sys.exit(1)
        else:
            print(f"Build {VERSION} ({BUILD}) ainda não apareceu no App Store Connect.", flush=True)
        time.sleep(60)
    print("::error::O build não terminou de processar a tempo."); sys.exit(1)


def cancel_pending_submissions():
    st, js = call("GET", f"/v1/reviewSubmissions?filter[app]={APP}&filter[platform]=IOS&limit=20")
    need(st, js, "reviewSubmissions")
    for s in js["data"]:
        state = s["attributes"].get("state")
        if state in PENDING_SUBMISSION and state != "READY_FOR_REVIEW":
            print(f"Cancelando o envio anterior {s['id']} ({state}).", flush=True)
            st, body = call("PATCH", f"/v1/reviewSubmissions/{s['id']}",
                            {"data": {"type": "reviewSubmissions", "id": s["id"], "attributes": {"canceled": True}}})
            need(st, body, "cancelar o envio anterior")
    # O cancelamento leva alguns instantes até a versão voltar a ser editável.
    for _ in range(30):
        st, js = call("GET", f"/v1/reviewSubmissions?filter[app]={APP}&filter[platform]=IOS&limit=20")
        need(st, js, "reviewSubmissions")
        if not any(s["attributes"].get("state") in ("CANCELING",) for s in js["data"]):
            return
        time.sleep(10)


def prepare_version():
    st, js = call("GET", f"/v1/apps/{APP}/appStoreVersions?filter[platform]=IOS&limit=20")
    need(st, js, "appStoreVersions")
    versions = js["data"]
    same = next((v for v in versions if v["attributes"]["versionString"] == VERSION), None)
    if same:
        print(f"Versão {VERSION} já existe ({same['attributes'].get('appStoreState')}).")
        return same["id"]
    editing = next((v for v in versions if v["attributes"].get("appStoreState") in EDITABLE), None)
    if editing:
        print(f"Versão em edição {editing['attributes']['versionString']} passa a {VERSION}.")
        st, body = call("PATCH", f"/v1/appStoreVersions/{editing['id']}",
                        {"data": {"type": "appStoreVersions", "id": editing["id"], "attributes": {"versionString": VERSION}}})
        need(st, body, "renomear a versão")
        return editing["id"]
    print(f"Criando a versão {VERSION}.")
    st, body = call("POST", "/v1/appStoreVersions", {"data": {
        "type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": VERSION, "releaseType": "AFTER_APPROVAL"},
        "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})
    return need(st, body, "criar a versão")["data"]["id"]


def main():
    build_id = wait_build()
    cancel_pending_submissions()
    version_id = prepare_version()

    # Aprovada, a versão vai para a loja sozinha (decisão do dono do produto em 01/12/2026).
    st, body = call("PATCH", f"/v1/appStoreVersions/{version_id}",
                    {"data": {"type": "appStoreVersions", "id": version_id, "attributes": {"releaseType": "AFTER_APPROVAL"}}})
    if st >= 300:
        print(f"Aviso: releaseType não alterado (HTTP {st}).")

    st, body = call("PATCH", f"/v1/appStoreVersions/{version_id}/relationships/build", {"data": {"type": "builds", "id": build_id}})
    need(st, body, "anexar o build à versão")
    print(f"Build {build_id} anexado à versão {VERSION}.")

    if WHATS_NEW:
        st, js = call("GET", f"/v1/appStoreVersions/{version_id}/appStoreVersionLocalizations")
        need(st, js, "localizações da versão")
        for loc in js["data"]:
            if (loc["attributes"].get("whatsNew") or "").strip():
                continue
            st, body = call("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}",
                            {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {"whatsNew": WHATS_NEW[:4000]}}})
            # Na primeira versão do app a Apple não aceita "Novidades": segue sem elas.
            print(f"Novidades ({loc['attributes'].get('locale')}): HTTP {st}")

    if SCREENSHOTS:
        import importlib.util
        spec = importlib.util.spec_from_file_location("asc_screenshots", os.path.join(os.path.dirname(os.path.abspath(__file__)), "asc-screenshots.py"))
        shots = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(shots)
        shots.main(APP, VERSION, SCREENSHOTS, "pt-BR")

    st, js = call("GET", f"/v1/reviewSubmissions?filter[app]={APP}&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW&limit=5")
    need(st, js, "reviewSubmissions")
    if js["data"]:
        sub_id = js["data"][0]["id"]
    else:
        st, body = call("POST", "/v1/reviewSubmissions", {"data": {
            "type": "reviewSubmissions", "attributes": {"platform": "IOS"},
            "relationships": {"app": {"data": {"type": "apps", "id": APP}}}}})
        sub_id = need(st, body, "criar o envio à revisão")["data"]["id"]

    st, body = call("POST", "/v1/reviewSubmissionItems", {"data": {
        "type": "reviewSubmissionItems",
        "relationships": {"reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub_id}},
                          "appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}}}}})
    if st >= 300 and st != 409:
        need(st, body, "incluir a versão no envio")

    st, body = call("PATCH", f"/v1/reviewSubmissions/{sub_id}",
                    {"data": {"type": "reviewSubmissions", "id": sub_id, "attributes": {"submitted": True}}})
    need(st, body, "enviar à revisão")
    print(f"Orvya para iPhone {VERSION} ({BUILD}) enviado à revisão da App Store (envio {sub_id}).")


if __name__ == "__main__":
    main()
