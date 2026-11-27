#!/bin/sh
set -eu
KIBANA=${KIBANA:-http://localhost:5601}

until curl -fs "$KIBANA/api/status" | grep -q '"level":"available"'; do
  echo "waiting for Kibana..."; sleep 10
done

for view in logs-* logs-zeiterfassung-* logs-lm2-system-* logs-lm2-docker-*; do
  if curl -fs "$KIBANA/api/data_views" | grep -q "\"title\":\"$view\""; then
    echo "data view $view exists"
    continue
  fi
  curl -fs -X POST "$KIBANA/api/data_views/data_view" \
    -H 'kbn-xsrf: true' -H 'Content-Type: application/json' \
    -d "{\"data_view\":{\"title\":\"$view\",\"name\":\"$view\",\"timeFieldName\":\"@timestamp\"}}" >/dev/null
  echo "data view $view created"
done
