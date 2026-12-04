#!/bin/sh
# Runs on LM2 from cron. LM1 pulls the result with pull-backups.sh.
set -eu
umask 077
cd "$(dirname "$0")"
CONTAINER=${CONTAINER:-zeiterfassung}
BACKUP_DIR=${BACKUP_DIR:-$HOME/backups/zeiterfassung}
RECIPIENTS=${AGE_RECIPIENTS:-./age-recipients.txt}
KEEP_MINUTES=${KEEP_MINUTES:-1440}

die() { echo "backup: $*" >&2; exit 1; }
command -v age >/dev/null || die "age missing: sudo apt install age"
[ -s "$RECIPIENTS" ] || die "$RECIPIENTS missing, see backup/README.md"
mkdir -p "$BACKUP_DIR"

name=zeiterfassung-$(date +%Y%m%d-%H%M).db.age
tmp=$(mktemp "$BACKUP_DIR/.tmp.XXXXXX")
trap 'rm -f "$tmp" "$tmp.db"' EXIT

# the db runs in WAL mode, a plain cp of the file can miss committed stamps
docker exec -i "$CONTAINER" python - <<'EOF'
import os, sqlite3
out = "/data/.backup.db"
if os.path.exists(out):
    os.remove(out)
src = sqlite3.connect("/data/zeiterfassung.db")
dst = sqlite3.connect(out)
src.backup(dst)
src.close()
# one self-contained file, a WAL copy needs a writable dir just to be read
dst.execute("PRAGMA journal_mode = DELETE")
ok = dst.execute("PRAGMA integrity_check").fetchone()[0]
stamps, newest = dst.execute("SELECT COUNT(*), MAX(ts) FROM stamps").fetchone()
persons = dst.execute("SELECT COUNT(*) FROM persons").fetchone()[0]
dst.close()
if ok != "ok":
    raise SystemExit(f"integrity_check: {ok}")
print(f"{stamps} stamps, {persons} persons, newest stamp {newest}")
EOF
docker cp -q "$CONTAINER:/data/.backup.db" "$tmp.db"
docker exec "$CONTAINER" rm -f /data/.backup.db
age -R "$RECIPIENTS" -o "$tmp" "$tmp.db"
rm -f "$tmp.db"
mv "$tmp" "$BACKUP_DIR/$name"
echo "$(date -Iseconds) $name $(du -h "$BACKUP_DIR/$name" | cut -f1)"

# LM1 keeps the history, LM2 only needs enough for the next pulls
find "$BACKUP_DIR" -name 'zeiterfassung-*.db.age' -mmin +"$KEEP_MINUTES" -delete
