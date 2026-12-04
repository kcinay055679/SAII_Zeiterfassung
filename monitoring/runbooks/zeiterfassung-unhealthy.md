# Runbook: ZeiterfassungUnhealthy

Der Blackbox-Exporter erhält seit mindestens einer Minute kein 200 von `http://zeiterfassung:8080/health` (`probe_success{job="zeiterfassung-health"} == 0`). `/health` schreibt eine Probe-Datei nach `/data` und fragt die Datenbank ab. Schlägt das fehl, scheitert meist auch das Stempeln, obwohl der Container läuft und `/metrics` antwortet (`ZeiterfassungDown` feuert dann **nicht**).

## Prüfschritte

1. Auf LM2 im Ordner `~/SAII_Zeiterfassung`: `docker compose ps zeiterfassung`. Steht `unhealthy`, sieht Docker denselben Fehler.
2. `curl -s -w ' %{http_code}\n' localhost:8080/health`. Ein 503 nennt die Ursache im JSON.
3. Logs lesen: `docker compose logs --tail 100 zeiterfassung`, oder in Kibana die gespeicherte Suche `zeiterfassung-fehler` (z. B. `readonly database`, `Permission denied`, `No space left on device`).
4. Rechte und Platz von `/data` prüfen: `docker exec zeiterfassung stat -c '%a %U' /data` (erwartet `755 appuser`, schreibbar für UID 10001) und `df -h /`.
5. Bei vollem Dateisystem zuerst [LM2RootFilesystemLow](lm2-root-filesystem-low.md) abarbeiten.

## Sichere Massnahme

- Falsche Rechte auf `/data`: ursprüngliche Rechte wiederherstellen, z. B. `docker exec -u 0 zeiterfassung chmod 755 /data`. Das Volume `zeiterfassung-data` nie löschen.
- Hängt die App ohne erkennbare Ursache: `docker compose restart zeiterfassung` (die Daten im Volume bleiben).
- Danach einen Test-Stempel nur mit einer Test-Person setzen, nicht mit echten Personen.

## Erfolgskriterium

- `curl localhost:8080/health` liefert 200, `docker compose ps` zeigt `healthy`.
- In Mattermost kommt `RESOLVED` für `ZeiterfassungUnhealthy`, kurz danach auch für allfällige 5xx-Alarme (`ZeiterfassungHighErrorRate`, `Zeiterfassung Serverfehler (ELK)`).
- Ursache, Zeitpunkt und Massnahme sind dokumentiert.
