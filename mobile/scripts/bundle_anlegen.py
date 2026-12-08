"""Legt die App-Kennung de.huntervsrunner.app bei Apple an (Umbenennung, Antonius 26.10.: „Alles“).

Danach kann Antonius in App Store Connect die neue App „Hunter vs. Runner“ mit dieser Kennung anlegen; das geht
nicht über die API. Kann beliebig oft laufen und sagt am Ende, ob die App schon angelegt ist.
"""
from os import environ as env

from asc import BUNDLE, call, try_call

vorhanden = call("GET", f"/bundleIds?filter[identifier]={BUNDLE}")["data"]
vorhanden = [b for b in vorhanden if b["attributes"]["identifier"] == BUNDLE]
if vorhanden:
    bid = vorhanden[0]["id"]
    print("Kennung schon da:", BUNDLE)
else:
    bid = call("POST", "/bundleIds", {"data": {"type": "bundleIds", "attributes": {
        "identifier": BUNDLE, "name": env.get("JVR_KENNUNG_NAME") or "Hunter vs Runner", "platform": "IOS"}}})["data"]["id"]
    print("Kennung angelegt:", BUNDLE)

# Zeitkritische Mitteilungen und Apple-Push (App.entitlements); den Rest richtet die automatische Signierung beim Bau ein.
extra = tuple(x for x in (env.get("JVR_EXTRA_FAEHIGKEITEN") or "").split(",") if x)
for cap in () if env.get("JVR_OHNE_FAEHIGKEITEN") else ("USERNOTIFICATIONS_TIMESENSITIVE", "PUSH_NOTIFICATIONS") + extra:
    try:
        try_call("POST", "/bundleIdCapabilities", {"data": {"type": "bundleIdCapabilities",
                 "attributes": {"capabilityType": cap},
                 "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}}}}})
        print("Fähigkeit an:", cap)
    except SystemExit as e:
        print("Hinweis Fähigkeit", cap, str(e)[:300])
caps = call("GET", f"/bundleIds/{bid}/bundleIdCapabilities")["data"]
print("Fähigkeiten jetzt:", ", ".join(c["attributes"]["capabilityType"] for c in caps))
# Für den Bau: welche Zusatz-Fähigkeiten wirklich an sind (sonst Berechtigung vor dem Signieren weglassen)
if env.get("GITHUB_OUTPUT"):
    an = {c["attributes"]["capabilityType"] for c in caps}
    with open(env["GITHUB_OUTPUT"], "a") as f:
        f.write(f"kommunikation={'1' if 'USERNOTIFICATIONS_COMMUNICATION' in an else '0'}\n")
print("Team-ID:", call("GET", f"/bundleIds/{bid}")["data"]["attributes"].get("seedId"))

apps = call("GET", f"/apps?filter[bundleId]={BUNDLE}")["data"]
if apps:
    print("App in App Store Connect:", apps[0]["attributes"]["name"], apps[0]["id"])
else:
    print("App in App Store Connect fehlt noch: Antonius legt sie unter Apps → + → Neue App an "
          f"(Name „{env.get('JVR_APP_NAME') or 'Hunter vs. Runner'}“, Sprache Deutsch, Kennung {BUNDLE}, "
          f"SKU {env.get('JVR_SKU') or 'huntervsrunner'}).")
    # Hubai-App (Antonius 26.11.): ohne angelegte App kann der Bau nicht hochladen, also hier anhalten
    if env.get("JVR_MUSS_DA"):
        raise SystemExit(1)
