#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api"
curl -sS -X POST "$BASE/alerts/<alert-ref>/review" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "classification": "stor_candidate",
  "officer_note": "Cancelled near-touch size against a small opposite fill; escalate."
}'
