#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api"
curl -sS -X GET "$BASE/stor?status=filing_pending" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
