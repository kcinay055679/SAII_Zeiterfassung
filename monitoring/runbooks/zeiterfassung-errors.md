# Runbook: Serverfehler der Zeiterfassung

Gilt für zwei Alarme in Mattermost:

- `Zeiterfassung Serverfehler (ELK)` (Kibana): mindestens 5 Antworten mit Status ≥ 500 auf demselben Pfad in 5 Minuten. Kommt meist **zuerst**, rund eine Minute nach Fehlerbeginn.
- `ZeiterfassungHighErrorRate` (Grafana): mehr als 5 % der Anfragen mit 5xx, gemessen über 5 Minuten plus `for: 5m`. Kommt erst nach mehreren Minuten, im Incident vom 04.12.2026 sogar erst nach der Behebung.

Wer einen dieser Alarme sieht, beginnt sofort mit den Prüfschritten und wartet nicht auf einen zweiten Alarm.

## Prüfschritte

1. Auf LM2 im Ordner `~/SAII_Zeiterfassung`: `curl -s -w ' %{http_code}\n' localhost:8080/health`. Ein 503 nennt die Ursache im JSON, dann direkt mit [ZeiterfassungUnhealthy](zeiterfassung-unhealthy.md) weiterarbeiten.
2. `docker compose ps zeiterfassung`: läuft der Container, steht er auf `unhealthy`?
3. In Kibana die gespeicherte Suche `zeiterfassung-fehler` («Zeiterfassung Fehler (5xx, ERROR, WARNING)») öffnen, Zeitraum auf den Alarm einschränken: welche Pfade (`url.path`), seit wann, welche Fehlermeldung (z. B. `readonly database`, `Permission denied`, `No space left on device`).
4. Alternativ auf LM2: `docker compose logs --tail 200 zeiterfassung` nach Tracebacks durchsuchen.
5. Rechte und Platz von `/data` prüfen: `docker exec zeiterfassung stat -c '%a %U' /data` (erwartet `755 appuser`) und `df -h /`.
6. In Grafana im Panel «Zeiterfassung Fehlerquote 5xx» prüfen, ob die Fehlerquote noch steigt oder schon fällt.
7. Wurde kurz vorher eine neue Version ausgerollt? Dann ist sie die wahrscheinlichste Ursache.

## Sichere Massnahme

- Falsche Rechte auf `/data`: `docker exec -u 0 zeiterfassung chmod 755 /data`. Das Volume `zeiterfassung-data` nie löschen.
- Volles Dateisystem: zuerst [LM2RootFilesystemLow](lm2-root-filesystem-low.md) abarbeiten.
- Fehler seit einem neuen Release: auf die vorherige Version zurückgehen (Image-Tag in `docker-compose.yml`, `docker compose up -d zeiterfassung`).
- Keine erkennbare Ursache: `docker compose restart zeiterfassung` (die Daten im Volume bleiben).
- Danach einen Test-Stempel nur mit einer Test-Person setzen, nicht mit echten Personen.

## Erfolgskriterium

- `/health` liefert 200, in der Suche `zeiterfassung-fehler` kommen keine neuen 5xx mehr dazu.
- In Mattermost kommt `RESOLVED` bzw. `Recovered` für alle 5xx-Alarme. Das kann bis zu 5 Minuten nach der Behebung dauern (Zeitfenster der Regeln).
- Ein `FIRING` von `ZeiterfassungHighErrorRate` **nach** der Behebung ist kein neuer Fehler, solange `/health` 200 liefert und keine neuen 5xx in Kibana erscheinen: die Regel rechnet noch mit den Fehlern der letzten 5 Minuten.
- Ursache, Zeitpunkt und Massnahme sind im Incident Report dokumentiert.
