# Runbook: LM2 SSH-Fehlversuche

Kibana-Regel `LM2 SSH-Fehlversuche`: mindestens 3 fehlgeschlagene SSH-Logins derselben Quell-IP auf LM2 innerhalb von 5 Minuten (`logs-lm2-system-*`, `event.action:"ssh-login" AND event.outcome:"failure"`, gruppiert nach `source.ip`). Kann ein vergessenes Passwort sein oder ein Angriff auf SSH.

## Prüfschritte

1. In Kibana Discover (Data View `logs-lm2-system-*`, gespeicherte Suche `lm2-ssh-failed-logins`) die Treffer der letzten 15 Minuten ansehen: Quell-IP, Benutzername, Anzahl, Zeitraum.
2. Gibt es für dieselbe Quell-IP auch erfolgreiche Logins? Suche `event.action:"ssh-login" and event.outcome:"success" and source.ip:"<IP>"`. Ein Erfolg nach vielen Fehlversuchen ist ein Sicherheitsvorfall, sofort eskalieren.
3. Quell-IP einordnen: `192.168.110.70` ist KL1 (und alle Zugriffe über den Tailscale-Tunnel), `192.168.120.70` ist KL2. Eine unbekannte IP ist verdächtig.
4. Auf LM2 gegenprüfen: `sudo grep "Failed password" /var/log/auth.log | tail -20` und `who`.
5. Im Team nachfragen, ob jemand gerade einen Login versucht oder einen Test macht.

## Sichere Massnahme

- Bekannte Person mit falschem Passwort: Person informieren, nichts sperren.
- Unbekannte oder verdächtige Quell-IP: die IP auf LM2 vorübergehend sperren, `sudo ufw deny from <IP> to any port 22` (oder auf der Firewall LF1). Eigene Verbindung (KL1 / Tailscale) nicht aussperren.
- Bei einem erfolgreichen Login nach den Fehlversuchen: Sitzungen mit `who` prüfen, betroffenes Passwort ändern, Vorfall dokumentieren und eskalieren.
- Passwörter, Tokens oder Webhook-URLs nie in Mattermost, Tickets oder diesem Runbook notieren.

## Erfolgskriterium

- In Kibana keine neuen Fehlversuche dieser Quell-IP mehr.
- Die Regel meldet in Mattermost `RESOLVED` (frühestens 5 Minuten nach dem letzten Fehlversuch).
- Ursache und Massnahme sind im Incident- oder Betriebsjournal festgehalten.
