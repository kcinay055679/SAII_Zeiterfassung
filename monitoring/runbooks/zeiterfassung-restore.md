# Runbook: Zeiterfassung aus Backup wiederherstellen

Wenn die Daten der Zeiterfassung weg oder kaputt sind: Volume gelöscht, `zeiterfassung.db` defekt, falsche Daten eingespielt. Typischer Einstieg ist `ZeiterfassungDown` oder `ZeiterfassungUnhealthy` in Mattermost, und die Prüfschritte dort zeigen, dass ein Neustart nicht reicht. Kundenvorgabe: RTO höchstens 1 h, RPO höchstens 1 h während der Bürozeit.

Backups: jede Stunde 07 bis 19 Uhr und um 23 Uhr, verschlüsselt, auf LM2 24 h in `~/backups/zeiterfassung/`, auf LM1 länger (Details in `backup/README.md`). Der Schlüssel zum Entschlüsseln liegt nur im Passwortmanager des Teams.

## Prüfschritte

1. Startzeit notieren, ab hier läuft die RTO.
2. Auf LM2 in `~/SAII_Zeiterfassung`: `docker compose ps -a zeiterfassung` und `docker volume ls | grep zeiterfassung-data`. Fehlt das Volume oder meldet `/health` einen DB-Fehler, weiter mit Restore. Läuft nur der Container nicht, zuerst [ZeiterfassungDown](zeiterfassung-down.md).
3. Neustes Backup suchen: `ls -t ~/backups/zeiterfassung | head -3`. Ist LM2 selbst leer oder neu aufgesetzt, auf LM1 suchen (`ls -t ~/backups/zeiterfassung | head -3`) und von LM1 aus kopieren: `scp ~/backups/zeiterfassung/<datei> vmadmin@192.168.120.60:` (LM2 kommt nicht ins LAN, also immer von LM1 aus).
4. Zeitpunkt im Dateinamen notieren, alles danach ist verloren (Datenverlust für das Protokoll).

## Sichere Massnahme

1. Schlüssel aus dem Passwortmanager nach LM2 in eine Datei im RAM legen: `nano /dev/shm/backup-key.txt`, danach `chmod 600 /dev/shm/backup-key.txt`.
2. `backup/restore-zeiterfassung.sh ~/backups/zeiterfassung/<datei> /dev/shm/backup-key.txt`. Das Skript stoppt die App, prüft das Backup, verschiebt eine vorhandene DB nach `/data/before-restore-<zeit>/` statt sie zu überschreiben, spielt das Backup ein und startet die App.
3. Schlüssel sofort wieder löschen: `rm /dev/shm/backup-key.txt`.
4. Bricht das Skript mit `backup broken` ab, das nächstältere Backup nehmen. Die laufende DB wurde in dem Fall nicht angefasst.

## Erfolgskriterium

- Skript endet mit `/health 200, restore took … s` und zeigt Anzahl Stamps und den neusten Stamp.
- `docker compose ps zeiterfassung` zeigt `Up … (healthy)`.
- Im Status board sind die Stamps bis zum Backup-Zeitpunkt sichtbar, ein neuer Test-Stamp geht durch.
- In Mattermost kommen `RESOLVED` für die offenen Alarme.
- Start, Ende, RTO und Datenverlust sind im Kanal `alerts` gepostet und im Incident dokumentiert.
