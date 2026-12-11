#!/usr/bin/env python3
"""Envia as capturas do iPhone 6,9" (APP_IPHONE_67) para uma versão do app no App Store Connect, no idioma pedido,
no lugar das que já houver. Usa o cliente mínimo de asc.py (JWT assinado pelo OpenSSL, sem dependências externas).
Uso: ASC_KEY_ID=... ASC_ISSUER_ID=... ASC_KEY_PATH=AuthKey.p8 \
     python3 -I ios/scripts/asc-screenshots.py <id do app> <versão> <pasta com os PNG> [pt-BR]
Os PNG entram na ordem do nome (01-..., 02-...)."""
import hashlib, os, sys, time, urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc import call  # noqa: E402

DISPLAY = "APP_IPHONE_67"


def ok(status, body, what):
    if status >= 300:
        raise SystemExit(f"{what}: HTTP {status} {body}")
    return body


def main(app_id, version, folder, locale="pt-BR"):
    files = sorted(f for f in os.listdir(folder) if f.lower().endswith(".png"))
    if not files:
        raise SystemExit(f"Nenhum PNG em {folder}")
    if len(files) > 10:
        raise SystemExit("A App Store aceita no máximo 10 capturas por tamanho.")

    versions = ok(*call("GET", f"/v1/apps/{app_id}/appStoreVersions?filter[platform]=IOS&filter[versionString]={version}"), "versão")["data"]
    if not versions:
        raise SystemExit(f"Versão {version} não encontrada no App Store Connect.")
    locs = ok(*call("GET", f"/v1/appStoreVersions/{versions[0]['id']}/appStoreVersionLocalizations"), "idiomas")["data"]
    loc = next((l for l in locs if l["attributes"]["locale"] == locale), None)
    if not loc:
        raise SystemExit(f"Idioma {locale} não encontrado na versão {version}.")

    sets = ok(*call("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets"), "conjuntos")["data"]
    shot_set = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == DISPLAY), None)
    if shot_set:
        old = ok(*call("GET", f"/v1/appScreenshotSets/{shot_set['id']}/appScreenshots"), "capturas atuais")["data"]
        for s in old:
            ok(*call("DELETE", f"/v1/appScreenshots/{s['id']}"), "remover captura")
        print(f"{len(old)} captura(s) antiga(s) removida(s)")
    else:
        shot_set = ok(*call("POST", "/v1/appScreenshotSets", {"data": {
            "type": "appScreenshotSets", "attributes": {"screenshotDisplayType": DISPLAY},
            "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}}), "criar conjunto")["data"]

    for name in files:
        data = open(os.path.join(folder, name), "rb").read()
        shot = ok(*call("POST", "/v1/appScreenshots", {"data": {
            "type": "appScreenshots", "attributes": {"fileName": name, "fileSize": len(data)},
            "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": shot_set["id"]}}}}}), f"reservar {name}")["data"]
        for op in shot["attributes"]["uploadOperations"]:
            chunk = data[op["offset"]:op["offset"] + op["length"]]
            req = urllib.request.Request(op["url"], data=chunk, method=op["method"],
                                         headers={h["name"]: h["value"] for h in op.get("requestHeaders") or []})
            with urllib.request.urlopen(req, timeout=120) as r:
                if r.status >= 300:
                    raise SystemExit(f"envio de {name}: HTTP {r.status}")
        ok(*call("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {
            "type": "appScreenshots", "id": shot["id"],
            "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}}), f"confirmar {name}")
        print(f"enviada: {name}")

    # A revisão só aceita a versão com as capturas processadas pela Apple.
    for _ in range(60):
        shots = ok(*call("GET", f"/v1/appScreenshotSets/{shot_set['id']}/appScreenshots"), "capturas")["data"]
        states = [((s["attributes"].get("assetDeliveryState") or {}).get("state")) for s in shots]
        if any(st == "FAILED" for st in states):
            raise SystemExit(f"A Apple recusou uma captura: {states}")
        if len(shots) == len(files) and all(st == "COMPLETE" for st in states):
            print(f"{len(shots)} captura(s) processada(s), na ordem: {', '.join(files)}")
            return
        time.sleep(10)
    raise SystemExit("As capturas não terminaram de processar a tempo.")


if __name__ == "__main__":
    if len(sys.argv) < 4:
        raise SystemExit(__doc__)
    main(*sys.argv[1:5])
