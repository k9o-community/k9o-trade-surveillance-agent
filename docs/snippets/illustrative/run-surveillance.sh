#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api"
curl -sS -X POST "$BASE/surveil/run" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "window": {
    "from": "2026-03-02T09:00:00Z",
    "to": "2026-03-02T17:30:00Z"
  },
  "orders": [
    {
      "order_id": "ord-1",
      "account": "acc-1",
      "instrument": "ACME",
      "side": "buy",
      "action": "cancel",
      "quantity": 500,
      "price": {
        "currency": "USD",
        "amount": 10050
      },
      "ticks_from_touch": 1,
      "occurred_at": "2026-03-02T10:00:05Z"
    },
    {
      "order_id": "ord-2",
      "account": "acc-1",
      "instrument": "ACME",
      "side": "sell",
      "action": "fill",
      "quantity": 50,
      "price": {
        "currency": "USD",
        "amount": 10060
      },
      "occurred_at": "2026-03-02T10:00:07Z"
    },
    {
      "order_id": "ord-3",
      "account": "acc-2",
      "instrument": "BRAVO",
      "side": "sell",
      "action": "cancel",
      "quantity": 100,
      "price": {
        "currency": "USD",
        "amount": 5010
      },
      "ticks_from_touch": 5,
      "occurred_at": "2026-03-02T11:00:01Z"
    },
    {
      "order_id": "ord-4",
      "account": "acc-2",
      "instrument": "BRAVO",
      "side": "sell",
      "action": "cancel",
      "quantity": 100,
      "price": {
        "currency": "USD",
        "amount": 5020
      },
      "ticks_from_touch": 6,
      "occurred_at": "2026-03-02T11:00:02Z"
    },
    {
      "order_id": "ord-5",
      "account": "acc-2",
      "instrument": "BRAVO",
      "side": "sell",
      "action": "cancel",
      "quantity": 100,
      "price": {
        "currency": "USD",
        "amount": 5030
      },
      "ticks_from_touch": 7,
      "occurred_at": "2026-03-02T11:00:03Z"
    }
  ],
  "executions": [
    {
      "execution_id": "exe-1",
      "order_id": "ord-2",
      "account": "acc-1",
      "instrument": "ACME",
      "side": "sell",
      "quantity": 50,
      "price": {
        "currency": "USD",
        "amount": 10060
      },
      "notional": {
        "currency": "USD",
        "amount": 503000
      },
      "occurred_at": "2026-03-02T10:00:07Z"
    }
  ]
}'
