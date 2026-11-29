#!/usr/bin/env python3
"""Cliente mínimo da API do App Store Connect (JWT ES256 assinado pelo OpenSSL, sem dependências externas).
Uso: ASC_KEY_ID=... ASC_ISSUER_ID=... ASC_KEY_PATH=AuthKey.p8 python3 -I ios/scripts/asc.py GET /v1/bundleIds [json]"""
import base64, json, os, subprocess, sys, tempfile, time, urllib.request, urllib.error

def b64u(b): return base64.urlsafe_b64encode(b).rstrip(b"=").decode()

def der_to_raw(der):
    # SEQUENCE { INTEGER r, INTEGER s } -> r||s com 32 bytes cada
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    out = b""
    for _ in range(2):
        assert der[i] == 0x02
        ln = der[i + 1]; v = der[i + 2:i + 2 + ln]; i += 2 + ln
        out += v.lstrip(b"\x00").rjust(32, b"\x00")
    return out

def sign_der(path, data):
    # Com a biblioteca cryptography (presente no Mac do Codemagic, junto do codemagic-cli-tools); sem ela, pelo OpenSSL.
    try:
        from cryptography.hazmat.primitives import hashes, serialization
        from cryptography.hazmat.primitives.asymmetric import ec
    except ImportError:
        with tempfile.NamedTemporaryFile() as f:
            f.write(data); f.flush()
            return subprocess.run(["openssl", "dgst", "-sha256", "-sign", path, f.name], capture_output=True, check=True).stdout
    key = serialization.load_pem_private_key(open(path, "rb").read(), None)
    return key.sign(data, ec.ECDSA(hashes.SHA256()))

def token():
    kid, iss, path = os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_PATH"]
    now = int(time.time())
    signing = b64u(json.dumps({"alg": "ES256", "kid": kid, "typ": "JWT"}).encode()) + "." + b64u(json.dumps({"iss": iss, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}).encode())
    return signing + "." + b64u(der_to_raw(sign_der(path, signing.encode())))

def call(method, path, body=None):
    url = path if path.startswith("http") else "https://api.appstoreconnect.apple.com" + path
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read(); return r.status, (json.loads(raw) if raw else None)
    except urllib.error.HTTPError as e:
        raw = e.read(); return e.code, (json.loads(raw) if raw else None)

if __name__ == "__main__":
    m, p = sys.argv[1], sys.argv[2]
    b = json.loads(sys.argv[3]) if len(sys.argv) > 3 else None
    st, js = call(m, p, b)
    print(json.dumps({"status": st, "body": js}, ensure_ascii=False))
