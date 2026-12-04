# Runbook: ZeiterfassungDown

Prometheus erreicht `/metrics` der Zeiterfassung seit mindestens einer Minute nicht (`up{job="zeiterfassung"} == 0`). Personen können nicht stempeln. Läuft der Container nicht, feuert fast gleichzeitig auch `ZeiterfassungUnhealthy` (der `/health`-Probe scheitert ebenfalls), beide gehören zum selben Vorfall.

## Prüfschritte

1. Auf LM2 im Ordner `~/SAII_Zeiterfassung`: `docker compose ps -a zeiterfassung`. Ohne `-a` fehlt ein gestoppter Container in der Liste. `Exited (0)` heisst gestoppt (z. B. `docker stop`), `Exited (1)`/`Restarting` heisst abgestürzt.
2. Letzte Logzeilen lesen: `docker compose logs --tail 50 zeiterfassung`. `Handling signal: term` bedeutet, jemand oder etwas hat den Container regulär beendet; ein Traceback deutet auf einen App-Fehler.
3. `/health` direkt prüfen: `curl -s -m 3 -w ' %{http_code}\n' localhost:8080/health`. `000` = nichts hört auf 8080, ein 503 nennt die Ursache (meist `/data` voll oder nicht beschreibbar).
4. Bei vollem Dateisystem zuerst [LM2RootFilesystemLow](lm2-root-filesystem-low.md) abarbeiten, bei `/data`-Fehlern [ZeiterfassungUnhealthy](zeiterfassung-unhealthy.md).
5. Kurz klären, ob gerade jemand am Server arbeitet (Wartung, Deployment), bevor neu gestartet wird.

## Sichere Massnahme

- Container mit `docker compose up -d zeiterfassung` starten. Das Volume `zeiterfassung-data` bleibt erhalten, nie `docker compose down -v` ausführen.
- Startet der Container immer wieder neu, nicht weiter neu starten, sondern Logs sichern und eskalieren.

## Erfolgskriterium

- `docker compose ps zeiterfassung` zeigt `Up … (healthy)`, `curl localhost:8080/health` liefert 200.
- In Mattermost kommen `RESOLVED` für `ZeiterfassungDown` und `ZeiterfassungUnhealthy`. Wegen des Gruppenintervalls (5 min) kann das bis zu 5 Minuten nach der Behebung dauern.
- Ursache, Zeitpunkt und Massnahme sind dokumentiert.
