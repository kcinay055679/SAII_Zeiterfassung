#!/bin/sh
# Creates admin, team "saii", channel "alerts" and one incoming webhook, then writes the
# webhook URL to ../.env (gitignored), where Grafana and setup-kibana-alerting.sh read it.
set -eu
umask 077
cd "$(dirname "$0")"
[ -f .env ] || { echo "mattermost/.env missing, copy env.example and set the values" >&2; exit 1; }
chmod 600 .env
. ./.env
MM_URL=${MM_URL:-http://localhost:8065}
TEAM=saii
CHANNEL=alerts
mmctl() { docker exec saii-mattermost mmctl --local "$@"; }

until curl -fs "$MM_URL/api/v4/system/ping" >/dev/null 2>&1; do
  echo "waiting for Mattermost..."; sleep 5
done
# the local socket comes up a moment after the HTTP listener
until mmctl system version >/dev/null 2>&1; do sleep 2; done

if mmctl user search "$MM_ADMIN_USER" >/dev/null 2>&1; then
  echo "admin $MM_ADMIN_USER exists"
else
  mmctl user create --username "$MM_ADMIN_USER" --email "$MM_ADMIN_EMAIL" \
    --password "$MM_ADMIN_PASSWORD" --system-admin --email-verified >/dev/null
  echo "admin $MM_ADMIN_USER created"
fi

if mmctl team list 2>/dev/null | grep -qx "$TEAM"; then
  echo "team $TEAM exists"
else
  mmctl team create --name "$TEAM" --display-name SAII >/dev/null
  echo "team $TEAM created"
fi
mmctl team users add "$TEAM" "$MM_ADMIN_USER" >/dev/null

if mmctl channel list "$TEAM" 2>/dev/null | grep -qx "$CHANNEL"; then
  echo "channel $CHANNEL exists"
else
  mmctl channel create --team "$TEAM" --name "$CHANNEL" --display-name "$CHANNEL" >/dev/null
  echo "channel $CHANNEL created"
fi
mmctl channel users add "$TEAM:$CHANNEL" "$MM_ADMIN_USER" >/dev/null

# mmctl prints one JSON value per webhook kind, "null" when there are none
hook_id=$(mmctl webhook list --json 2>/dev/null | python3 -Ic '
import json, sys
text, pos, hooks = sys.stdin.read(), 0, []
dec = json.JSONDecoder()
while text[pos:].strip():
    value, end = dec.raw_decode(text[pos:].lstrip())
    pos = len(text) - len(text[pos:].lstrip()) + end
    hooks += value if isinstance(value, list) else [value] if value else []
print(next((h["id"] for h in hooks if h.get("display_name") == "saii-alerts"), ""))')
if [ -n "$hook_id" ]; then
  echo "incoming webhook for $CHANNEL exists"
else
  hook_id=$(mmctl webhook create-incoming --channel "$TEAM:$CHANNEL" --user "$MM_ADMIN_USER" \
    --display-name saii-alerts --description "Grafana und Kibana" --json \
    | python3 -Ic 'import json, sys; print(json.load(sys.stdin)["id"])')
  echo "incoming webhook for $CHANNEL created"
fi

url="$MM_SITEURL/hooks/$hook_id"
touch ../.env
chmod 600 ../.env
grep -v '^MATTERMOST_WEBHOOK_URL=' ../.env > ../.env.tmp || true
echo "MATTERMOST_WEBHOOK_URL=$url" >> ../.env.tmp
mv ../.env.tmp ../.env
chmod 600 ../.env
echo "webhook URL written to .env (secret, never commit or screenshot it)"
