"""Interne TestFlight-Gruppe „Intern“: alle Nutzer des App-Store-Connect-Kontos bekommen jeden Build sofort,
ohne Apples Beta-Prüfung (für die Live-App, Antonius 17.11.). Kann beliebig oft laufen."""
from asc import BUNDLE, call, try_call

GRUPPE = "Intern"
apps = call("GET", f"/apps?filter[bundleId]={BUNDLE}")["data"]
if not apps:
    raise SystemExit(print(f"Noch keine App mit der Kennung {BUNDLE}.") or 0)
app_id = apps[0]["id"]

groups = call("GET", f"/apps/{app_id}/betaGroups")["data"]
group = next((g for g in groups if g["attributes"]["name"] == GRUPPE), None)
if not group:
    group = call("POST", "/betaGroups", {"data": {"type": "betaGroups",
                 "attributes": {"name": GRUPPE, "isInternalGroup": True, "hasAccessToAllBuilds": True},
                 "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})["data"]
    print("Interne Gruppe angelegt")

drin = {t["attributes"].get("email", "").lower()
        for t in call("GET", f"/betaGroups/{group['id']}/betaTesters?limit=200")["data"]}
for u in call("GET", "/users?limit=100")["data"]:
    a = u["attributes"]
    mail = (a.get("username") or "").lower()
    if not mail or mail in drin:
        continue
    try_call("POST", "/betaTesters", {"data": {"type": "betaTesters",
             "attributes": {"email": mail, "firstName": a.get("firstName") or "", "lastName": a.get("lastName") or ""},
             "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": group["id"]}]}}}})
    print("Interner Tester dazu (Konto-Nutzer)", a.get("firstName"))
print("Interne Tester:", len(call("GET", f"/betaGroups/{group['id']}/betaTesters?limit=200")["data"]))
