#!/bin/bash
# Controlled fault for the 5xx alert (Tag 11, Tag 12 P3): Stamp traffic every second, after 2 min
# /data in the app container goes read-only so every Stamp fails.
#   auto   (Tag 11) the script fixes it after 7 min
#   manual (Tag 12) fix by hand along monitoring/runbooks/zeiterfassung-errors.md, the script restores after 10 min at the latest
# Traffic keeps running 9 min after the fix so the alert resolves. Logs in ~/fault-<label>*.log.
# usage: monitoring/fault-data-readonly.sh auto|manual [label]
set -u
MODE=${1:-}
LABEL=${2:-fault}
case $MODE in auto|manual) ;; *) echo "usage: $0 auto|manual [label]" >&2; exit 1 ;; esac
CONTAINER=${CONTAINER:-zeiterfassung}
URL=${URL:-localhost:8080}
LOG=~/fault-$LABEL.log
mode() { docker exec "$CONTAINER" stat -c %a /data; }
ORIG=$(mode)
restore() { [ "$(mode)" = "$ORIG" ] || docker exec -u 0 "$CONTAINER" chmod "$ORIG" /data; }
trap 'restore; kill $TP 2>/dev/null' EXIT
ts() { date '+%F %T %Z'; }
echo "$(ts) original /data mode $ORIG" >>"$LOG"
(
  a=EIN
  while true; do
    code=$(curl -s -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' -H 'Accept: application/json' \
      -d "{\"name\":\"Test Monitoring\",\"action\":\"$a\",\"note\":\"$LABEL traffic\"}" "$URL/stamp")
    [ "$code" = 201 ] && { [ $a = EIN ] && a=AUS || a=EIN; }
    curl -s -o /dev/null "$URL/board"
    echo "$(ts) stamp $code" >>~/"fault-$LABEL-traffic.log"
    sleep 1
  done
) & TP=$!
echo "$(ts) traffic start" >>"$LOG"
sleep 120
logger -t "$LABEL" "FAULT START: chmod 555 /data in container $CONTAINER (was $ORIG)"
docker exec -u 0 "$CONTAINER" chmod 555 /data
echo "$(ts) fault start, mode $(mode)" >>"$LOG"
if [ "$MODE" = auto ]; then
  sleep 420
else
  for _ in $(seq 1 600); do
    [ "$(mode)" = "$ORIG" ] && break
    sleep 1
  done
fi
if [ "$(mode)" != "$ORIG" ]; then
  restore
  logger -t "$LABEL" "FAULT FIX by script: chmod $ORIG /data in container $CONTAINER"
fi
echo "$(ts) fault gone, mode $(mode)" >>"$LOG"
sleep 540
echo "$(ts) traffic stop" >>"$LOG"
