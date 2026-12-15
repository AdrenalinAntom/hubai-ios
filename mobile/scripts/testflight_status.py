"""Den hochgeladenen Hubai-Build bei Apple prüfen, ohne Tester zu ändern."""
import sys
import time

from asc import BUNDLE, call


def status(nummer):
    if BUNDLE != "de.huntervsrunner.hubai" or not nummer.isdecimal():
        raise SystemExit("Unerwartete App oder Buildnummer")
    apps = call("GET", f"/apps?filter[bundleId]={BUNDLE}")["data"]
    if len(apps) != 1:
        raise SystemExit("Hubai nicht eindeutig gefunden")
    app = apps[0]["id"]
    # Das bisherige Skript legte „Intern“ mit hasAccessToAllBuilds an.
    # Exportangabe siehe ITSAppUsesNonExemptEncryption in ios-hubai/project.yml.
    groups = call("GET", f"/apps/{app}/betaGroups")["data"]
    if not any(g["attributes"]["isInternalGroup"] and g["attributes"].get("hasAccessToAllBuilds")
               for g in groups):
        print("::warning::Keine interne Gruppe mit automatischer Verteilung gefunden. Apple-Status prüfen.")
    for _ in range(45):
        builds = call("GET", f"/builds?filter[app]={app}&filter[version]={nummer}&sort=-uploadedDate&limit=1")["data"]
        if builds:
            build = builds[0]
            zustand = build["attributes"]["processingState"]
            if zustand in ("FAILED", "INVALID"):
                raise SystemExit(f"Apple meldet {zustand}")
            if zustand == "VALID":
                info = call("GET", f"/builds/{build['id']}/buildBetaDetail")["data"]
                zustand = (info or {}).get("attributes", {}).get("internalBuildState") or "PROCESSING"
                if zustand == "IN_BETA_TESTING":
                    print(f"Hubai {nummer} ist im internen TestFlight verfügbar.")
                    return
                if zustand in ("PROCESSING_EXCEPTION", "MISSING_EXPORT_COMPLIANCE", "EXPIRED"):
                    raise SystemExit(f"Apple meldet {zustand}")
            print(f"Hubai {nummer} bei Apple: {zustand}")
        time.sleep(20)
    raise SystemExit("Upload erfolgt. Interne Freigabe noch nicht bestätigt, vor erneutem Build bei Apple prüfen.")


if __name__ == "__main__":
    status(sys.argv[1])
