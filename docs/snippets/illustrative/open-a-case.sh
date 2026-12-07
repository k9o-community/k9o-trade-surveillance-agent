#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api"
curl -sS -X POST "$BASE/cases/open" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "instrument": "ACME",
  "accounts": [
    "acc-1"
  ],
  "initiating_alert_ref": "<alert-ref>"
}'
