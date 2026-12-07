#!/bin/sh
# Proposes withdrawing a STOR draft.
# Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN.
set -eu

curl -sS -X POST "$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/trade-surveillance-agent/api/stor/<stor-ref>/withdraw" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
