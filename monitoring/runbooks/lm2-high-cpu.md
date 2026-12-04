# Runbook: LM2HighCpuUsage

Die CPU-Auslastung auf LM2 liegt seit mindestens einer Minute über 85 % (`rate` über 1 Minute). LM2 hat nur 1 vCPU, Last wirkt sich deshalb sofort auf alle Dienste aus, zuerst auf die Antwortzeit beim Stempeln.

## Prüfschritte

1. Im Grafana-Dashboard prüfen, seit wann die CPU-Auslastung hoch ist und ob die Stempel-Latenz (p95) mitsteigt.
2. Auf LM2 mit `top -o %CPU` (oder `ps aux --sort=-%cpu | head`) den verursachenden Prozess suchen.
3. Container mit `docker stats --no-stream` kontrollieren (Elasticsearch, Logstash, Kibana und Mattermost sind die grössten Nachbarn).
4. Prüfen, ob gerade `apt`/`unattended-upgrades`, ein Image-Pull oder ein Stack-Neustart läuft: `pgrep -a apt; pgrep -a dpkg`.

## Sichere Massnahme

- Geplante Arbeit (Updates, Pulls, Neustarts) abwarten oder auf ein ruhiges Zeitfenster verschieben.
- Einen fehlerhaften Prozess oder Container nur gezielt beenden bzw. neu starten, nie den ganzen ELK-Stack auf einmal (Neustart erzeugt selbst Last).
- Ursache dokumentieren.

## Erfolgskriterium

- CPU-Auslastung im Dashboard wieder unter 85 %, Load unter 1.5 (`uptime`).
- In Mattermost kommt `RESOLVED` für `LM2HighCpuUsage`.
- `/health` der Zeiterfassung antwortet 200.
