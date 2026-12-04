#!/bin/sh
# Runs on LM1 from cron. LM2 sits in the DMZ and can't open connections into the LAN,
# so LM1 pulls. The key only gets read access on LM2 (rrsync -ro), a hacked LM2 can't touch these copies.
set -eu
umask 077
SOURCE=${BACKUP_SOURCE:-vmadmin@192.168.120.60}
SSH_KEY=${BACKUP_SSH_KEY:-$HOME/.ssh/backup_lm2}
BACKUP_DIR=${BACKUP_DIR:-$HOME/backups/zeiterfassung}

mkdir -p "$BACKUP_DIR"
rsync -a --ignore-existing --include='zeiterfassung-*.db.age' --exclude='*' \
  -e "ssh -i $SSH_KEY -o BatchMode=yes" "$SOURCE:/" "$BACKUP_DIR/"

# hourly 48 h, the 23:00 one 14 days, the sunday 23:00 one 8 weeks
now=$(date +%s)
for f in "$BACKUP_DIR"/zeiterfassung-*.db.age; do
  [ -e "$f" ] || continue
  ts=${f##*/zeiterfassung-}; ts=${ts%.db.age}
  day=${ts%-*}; hm=${ts#*-}
  hours=$(( (now - $(date -d "$day ${hm%??}:${hm#??}" +%s)) / 3600 ))
  keep=no
  [ "$hours" -lt 48 ] && keep=yes
  if [ "$hm" = 2300 ]; then
    [ "$hours" -lt 336 ] && keep=yes
    [ "$(date -d "$day" +%u)" = 7 ] && [ "$hours" -lt 1344 ] && keep=yes
  fi
  if [ "$keep" = no ]; then
    rm -f -- "$f"
    echo "pruned ${f##*/}"
  fi
done
echo "$(date -Iseconds) $(ls "$BACKUP_DIR" | grep -c '\.db\.age$') backups, newest $(ls "$BACKUP_DIR" | grep '\.db\.age$' | tail -1)"
