#!/bin/sh
# Mattermost connector and the ELK alert rules (Tag 12). Needs MATTERMOST_WEBHOOK_URL in ../.env,
# written by mattermost/setup-mattermost.sh. Safe to rerun: the connector is updated, the rules are replaced.
set -eu
cd "$(dirname "$0")"
KIBANA=${KIBANA:-http://localhost:5601}
ELASTIC=${ELASTIC:-http://localhost:9200}
RUNBOOKS=https://github.com/kcinay055679/SAII_Zeiterfassung/blob/main/monitoring/runbooks
[ -f ../.env ] && . ../.env
[ -n "${MATTERMOST_WEBHOOK_URL:-}" ] || { echo "MATTERMOST_WEBHOOK_URL missing in .env, run make mattermost-up first" >&2; exit 1; }

kb() { curl -fsS -H 'kbn-xsrf: true' -H 'Content-Type: application/json' "$@"; }

# the webhook connector needs more than the basic license
if ! curl -fs "$ELASTIC/_license" | grep -q '"type" *: *"\(trial\|platinum\|enterprise\|gold\)"'; then
  curl -fsS -X POST "$ELASTIC/_license/start_trial?acknowledge=true" >/dev/null
  echo "trial license started (30 days)"
fi
curl -fs "$ELASTIC/_license" | sed -n 's/.*"expiry_date" *: *"\([^"]*\)".*/license expires \1/p'

until curl -fs "$KIBANA/api/status" | grep -q '"level":"available"'; do
  echo "waiting for Kibana..."; sleep 10
done

CONNECTOR=saii-mattermost
# the URL goes in through stdin, so it never shows up in ps. The .webhook connector keeps it in
# config, not in the encrypted secrets (those are only user/password), so Kibana users can read it
connector_body() {
  printf '{"name":"Mattermost alerts",%s"config":{"url":"%s","method":"post","hasAuth":false,"headers":{"Content-Type":"application/json"}},"secrets":{}}' \
    "$1" "$MATTERMOST_WEBHOOK_URL"
}
if kb "$KIBANA/api/actions/connector/$CONNECTOR" >/dev/null 2>&1; then
  connector_body '' | kb -X PUT "$KIBANA/api/actions/connector/$CONNECTOR" -d @- >/dev/null
  echo "connector $CONNECTOR updated"
else
  connector_body '"connector_type_id":".webhook",' | kb -X POST "$KIBANA/api/actions/connector/$CONNECTOR" -d @- >/dev/null
  echo "connector $CONNECTOR created"
fi

# rule <id> <name> <index> <lucene query> <fires above count> <window minutes> <group field> <runbook> <what text> <hit line>
rule() {
  body=$(python3 -I - "$CONNECTOR" "$RUNBOOKS" "$@" <<'PY'
import json, sys
connector, runbooks, rid, name, index, query, above, window, field, runbook, what, hit = sys.argv[1:]
link = f"[Runbook]({runbooks}/{runbook})"
def swiss(var):
    return "{{#FormatDate}}{{" + var + "}}; Europe/Zurich; DD.MM.YYYY HH:mm:ss{{/FormatDate}}"
fired = "\n".join([
    f":red_circle: **FIRING** · **{name}** · Priorität warning",
    what,
    "**Wo:** LM2, Umgebung dmz",
    f"**Gruppe ({field}):** {{{{context.group}}}} · **Anzahl:** {{{{context.value}}}} in {window} Minuten (Schwelle ≥ {int(above) + 1})",
    "**Zeit:** " + swiss("context.date"),
    "**Treffer:**",
    "{{#context.hits}}- " + swiss("_source.@timestamp") + " · " + hit + "\n{{/context.hits}}",
    f"**Nächster Schritt:** Runbook abarbeiten. {link} · [Kibana]({{{{context.link}}}})",
])
recovered = "\n".join([
    f":large_green_circle: **RESOLVED** · **{name}**",
    f"**Gruppe ({field}):** {{{{alert.id}}}} · keine Häufung mehr in den letzten {window} Minuten",
    "**Zeit:** " + swiss("date"),
    link,
])
def action(group, text):
    return {"group": group, "id": connector,
            "frequency": {"summary": False, "notify_when": "onActionGroupChange", "throttle": None},
            "params": {"body": json.dumps({"username": "Kibana", "text": text}, ensure_ascii=False)}}
print(json.dumps({
    "name": name, "rule_type_id": ".es-query", "consumer": "alerts",
    "schedule": {"interval": "1m"}, "tags": ["saii", "mattermost"],
    "params": {
        "searchType": "esQuery", "index": [index], "timeField": "@timestamp",
        "esQuery": json.dumps({"query": {"bool": {"filter": [{"query_string": {"query": query}}]}}}),
        "size": 10, "threshold": [int(above)], "thresholdComparator": ">",
        "timeWindowSize": int(window), "timeWindowUnit": "m", "aggType": "count",
        "groupBy": "top", "termField": field, "termSize": 10, "excludeHitsFromPreviousRun": False,
    },
    "actions": [action("query matched", fired), action("recovered", recovered)],
}, ensure_ascii=False))
PY
)
  kb -X DELETE "$KIBANA/api/alerting/rule/$1" >/dev/null 2>&1 || true
  kb -X POST "$KIBANA/api/alerting/rule/$1" -d "$body" >/dev/null
  echo "rule $2 created"
}

rule saii-ssh-failed-logins "LM2 SSH-Fehlversuche" "logs-lm2-system-*" \
  'event.action:"ssh-login" AND event.outcome:"failure"' 2 5 source.ip lm2-ssh-failed-logins.md \
  '**Was:** mindestens 3 fehlgeschlagene SSH-Logins derselben Quell-IP auf LM2 in 5 Minuten' \
  'Host {{_source.host.name}} · Person {{_source.user.name}} · Quell-IP {{_source.source.ip}}'

rule saii-app-5xx "Zeiterfassung Serverfehler (ELK)" "logs-zeiterfassung-*" \
  'service.name:"zeiterfassung" AND http.response.status_code:>=500' 4 5 url.path zeiterfassung-errors.md \
  '**Was:** mindestens 5 Antworten mit Status 5xx auf demselben Pfad in 5 Minuten, Personen können evtl. nicht stempeln' \
  '{{_source.http.request.method}} {{_source.url.path}} → {{_source.http.response.status_code}}'
