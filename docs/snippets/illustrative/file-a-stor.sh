#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api"
curl -sS -X POST "$BASE/stor/<stor-ref>/file" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "officer_signature": "A. Officer",
  "officer_narrative": "Reviewed the cited orders and executions; recommend filing."
}'
