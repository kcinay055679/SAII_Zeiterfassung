#!/bin/sh
set -eu
cd "$(dirname "$0")"
KIBANA=${KIBANA:-http://localhost:5601}
ELASTIC=${ELASTIC:-http://localhost:9200}

# single node: replicas can never be assigned, the indices would stay yellow
curl -fs -X PUT "$ELASTIC/_component_template/logs@custom" -H 'Content-Type: application/json' \
  -d '{"template":{"settings":{"index.number_of_replicas":0}}}' >/dev/null
curl -fs -X PUT "$ELASTIC/logs-*/_settings?expand_wildcards=all" -H 'Content-Type: application/json' \
  -d '{"index":{"number_of_replicas":0}}' >/dev/null
echo "replicas set to 0"

until curl -fs "$KIBANA/api/status" | grep -q '"level":"available"'; do
  echo "waiting for Kibana..."; sleep 10
done

for view in logs-* logs-zeiterfassung-* logs-lm2-system-* logs-lm2-docker-*; do
  if curl -fs "$KIBANA/api/data_views" | grep -qF "\"title\":\"$view\""; then
    echo "data view $view exists"
    continue
  fi
  curl -fs -X POST "$KIBANA/api/data_views/data_view" \
    -H 'kbn-xsrf: true' -H 'Content-Type: application/json' \
    -d "{\"data_view\":{\"title\":\"$view\",\"name\":\"$view\",\"timeFieldName\":\"@timestamp\"}}" >/dev/null
  echo "data view $view created"
done

# data view ids are random per install, the file references them by title
views=$(curl -fs "$KIBANA/api/data_views")
python3 -I -c '
import json, sys
ids = {v["title"]: v["id"] for v in json.loads(sys.argv[1])["data_view"]}
for line in open("kibana/saved-searches.ndjson"):
    o = json.loads(line)
    for r in o["references"]:
        r["id"] = ids[r["id"]]
    print(json.dumps(o, ensure_ascii=False))
' "$views" | curl -fsS -X POST "$KIBANA/api/saved_objects/_import?overwrite=true" -H 'kbn-xsrf: true' \
  -F 'file=@-;filename=saved-searches.ndjson' | grep -q '"success":true'
echo "saved searches imported"
