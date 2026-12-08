"""Kleiner Zugang zur App Store Connect API (Schlüssel aus den Secrets ASC_*)."""
import json, os, time, urllib.error, urllib.request

import jwt  # PyJWT

API = "https://api.appstoreconnect.apple.com/v1"
env = os.environ
# JVR_KENNUNG=de.jaegervsrunner.app: dieselben Skripte für die alte App (alter TestFlight-Link).
BUNDLE = env.get("JVR_KENNUNG") or "de.huntervsrunner.app"


def token():
    now = int(time.time())
    return jwt.encode(
        {"iss": env["ASC_ISSUER_ID"], "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
        env["ASC_KEY_P8"], algorithm="ES256", headers={"kid": env["ASC_KEY_ID"], "typ": "JWT"},
    )


def call(method, path, body=None):
    req = urllib.request.Request(
        path if path.startswith("http") else API + path, method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        text = e.read().decode(errors="replace")
        raise SystemExit(f"{method} {path} → {e.code}\n{text}")


def try_call(method, path, body=None):
    try:
        return call(method, path, body)
    except SystemExit as e:
        if "409" in str(e).split("\n")[0]:
            print("  (schon vorhanden)", str(e).split("\n", 1)[1][:400])
            return None
        raise
