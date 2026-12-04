#!/bin/sh
# Usage on LM2: backup/restore-zeiterfassung.sh <zeiterfassung-YYYYMMDD-HHMM.db.age> <age key file>
# Runbook: monitoring/runbooks/zeiterfassung-restore.md
set -eu
[ $# -eq 2 ] || { echo "usage: $0 <backup.db.age> <age key file>" >&2; exit 2; }
backup=$(realpath "$1")
key=$(realpath "$2")
cd "$(dirname "$0")/.."
SERVICE=zeiterfassung
VOLUME=${VOLUME:-zeiterfassung_zeiterfassung-data}
HEALTH_URL=${HEALTH_URL:-http://localhost:8080/health}

start=$(date +%s)
echo "$(date -Iseconds) restore start from ${backup##*/}"
work=$(mktemp -d)
chmod 755 "$work"
trap 'rm -rf "$work"' EXIT
age -d -i "$key" -o "$work/zeiterfassung.db" "$backup"
chmod 644 "$work/zeiterfassung.db"

docker compose stop "$SERVICE"
# recreates a deleted volume, the copy below needs it
docker compose up --no-start "$SERVICE"
image=$(docker inspect -f '{{.Config.Image}}' "$(docker compose ps -aq "$SERVICE")")

# check before touching /data, a broken backup must not replace a db that may still be good
docker run --rm --entrypoint python -v "$work:/r:ro" "$image" -c '
import sqlite3
db = sqlite3.connect("file:/r/zeiterfassung.db?immutable=1", uri=True)
ok = db.execute("PRAGMA integrity_check").fetchone()[0]
if ok != "ok":
    raise SystemExit(f"backup broken, integrity_check: {ok}")
print("backup ok: %s stamps, newest stamp %s" % db.execute("SELECT COUNT(*), MAX(ts) FROM stamps").fetchone())
'

# an existing db is kept next to it instead of overwritten, in case the wrong file was picked
docker run --rm --user 0 --entrypoint sh -v "$VOLUME:/data" -v "$work:/r:ro" "$image" -c '
set -e
if [ -f /data/zeiterfassung.db ]; then
  old=/data/before-restore-$(date +%Y%m%d-%H%M%S)
  mkdir "$old"
  mv /data/zeiterfassung.db* "$old"/
  echo "old db moved to $old"
fi
cp /r/zeiterfassung.db /data/zeiterfassung.db
chown -R 10001:10001 /data
'

docker compose up -d "$SERVICE"
i=0
until curl -fs -o /dev/null "$HEALTH_URL"; do
  i=$((i + 1))
  [ "$i" -le 60 ] || { echo "health still failing after 120 s, see runbook" >&2; exit 1; }
  sleep 2
done
end=$(date +%s)
echo "$(date -Iseconds) /health 200, restore took $((end - start)) s"
docker compose exec -T "$SERVICE" python -c '
import sqlite3
db = sqlite3.connect("/data/zeiterfassung.db")
print("restored: %s stamps, newest stamp %s" % db.execute("SELECT COUNT(*), MAX(ts) FROM stamps").fetchone())
'
echo "delete the key from this machine again: rm $key"
