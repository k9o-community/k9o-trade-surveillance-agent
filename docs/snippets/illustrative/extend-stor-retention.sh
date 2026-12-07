#!/bin/sh
# Proposes a later retain-until date for a STOR draft.
# Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN.
set -eu

curl -sS -X POST "$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/trade-surveillance-agent/api/stor/<stor-ref>/retention" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"retain_until": "2035-01-01"}'
