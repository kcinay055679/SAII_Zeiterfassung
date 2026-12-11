# backup

Backup and restore of the Zeiterfassung DB (SQLite in the volume `zeiterfassung_zeiterfassung-data`) on LM2. Goal: RPO ≤ 1 h during office hours, RTO ≤ 1 h.

```
LM2 cron 07-19 + 23:00   backup-zeiterfassung.sh  -> ~/backups/zeiterfassung/zeiterfassung-YYYYMMDD-HHMM.db.age (24 h)
LM1 cron :15             pull-backups.sh          -> ~/backups/zeiterfassung/ (hourly 48 h, daily 14 d, weekly 8 w)
LM2 on demand            restore-zeiterfassung.sh -> runbook monitoring/runbooks/zeiterfassung-restore.md
```

LM2 can't reach LM1 (the firewall blocks DMZ -> LAN), so LM1 pulls. Its key is restricted to read-only `rrsync` on the backup folder.

The backup is a full copy every time, the db is a few MB. It's made with SQLite's online backup inside the running container (WAL mode, a plain file copy is not safe), integrity checked, then encrypted with [age](https://github.com/FiloSottile/age) to the public key in `age-recipients.txt`. The private key is not on any VM: it lives in the team password manager and goes onto LM2 only for a restore.

Mattermost, Grafana, Elasticsearch and the config are not covered here yet (config is in Git, see the Tag 13 Gruppenarbeit for the plan).

## setup

1. on the laptop: `age-keygen -o ~/.config/saii/backup-age-key.txt`, store the file in the password manager, put the printed public key into `backup/age-recipients.txt`, commit it
2. LM1 and LM2: `git pull` in the clone
3. LM1: `backup/install.sh lm1` installs `age`, creates the pull key `~/.ssh/backup_lm2`, adds the cron job and prints the command for LM2
4. LM2: `backup/install.sh lm2 '<pull key>'` with the key from step 3. installs `age`, adds the cron job and the key to `~/.ssh/authorized_keys` as `restrict,command="rrsync -ro ~/backups/zeiterfassung"`

Both can run again, nothing gets added twice. Cron on LM2 runs `backup-zeiterfassung.sh` at `0 7-19,23`, on LM1 `pull-backups.sh` at `15 7-19,23`, logs in `~/backups/`.

Check: `make backup` on LM2, then `pull-backups.sh` on LM1 lists the new file.

## open

- no alert when a backup fails or gets old, the logs are the only trace
- the weekly copy outside the school infrastructure is not set up
