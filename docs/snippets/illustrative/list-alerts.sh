#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api"
curl -sS -X GET "$BASE/alerts?classification=stor_candidate&limit=50" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
