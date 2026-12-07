# Trade Surveillance Agent

The Trade Surveillance Agent runs on your project's operator API: you send it a window of orders and executions, it tests the window for five market-abuse patterns, asks a platform-hosted model to score each hit, and queues the alerts as proposals that an admin approves in the platform approval queue before they become records. It adds routes for a surveillance run, alert review, drafting and filing a suspicious transaction and order report (STOR), cases, run history and erasure by account. It connects to no system outside the platform.

This page is for the evaluator and the integrator. The task-by-task path is in [usage-guide.md](usage-guide.md). Every route, record and error is in [api-reference.md](api-reference.md).

## Contents

1. [Quick start](#1-quick-start)
2. [What it does and does not do](#2-what-it-does-and-does-not-do)
3. [Requirements](#3-requirements)
4. [Install and configure](#4-install-and-configure)
5. [Troubleshooting](#5-troubleshooting)
6. [What it stores and where it sends data](#6-what-it-stores-and-where-it-sends-data)
7. [Limits](#7-limits)
8. [Placeholders](#8-placeholders)
9. [Where to go next](#9-where-to-go-next)

## 1. Quick start

The first call is `POST /surveil/run`. It needs the following in place.

- **The extension is installed and enabled** in the project (section 3). The routes answer only in that project.
- **An operator token with `PROJECT_EDITOR`**, sent as `Authorization: Bearer`. Export it as `K9O_OPERATOR_TOKEN`.
- **An admin** of the same project, who approves each proposal in the platform approval queue. Whether the admin who sent the run may also approve it depends on the project's governance mode.
- **The four collections the agent proposes into**: `alerts`, `stor_drafts`, `cases` and `runs` (section 6). The manifest grants the extension `documents` propose, read and delete on them. They hold no records until a proposal is approved, and reads return approved records only.
- **The placeholders filled**: `<gateway-url>` and `<project-slug>` from the table in section 8.
- **A regulatory regime**: set the `reg_regime` install setting to `mar`, `sec_finra` or `fca`. A run while it is `not_set` answers `412`.

`POST /surveil/run` requires `window` (`from` and `to`), `orders` and `executions` (up to 5000 each). The fields, the answer and the errors are in [api-reference.md](api-reference.md#post-surveilrun). The usage guide walks the first task step by step: [Run surveillance over a window](usage-guide.md#1-run-surveillance-over-a-window).

Set `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN` ([Placeholders](#8-placeholders)), then make the first call:

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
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
```

Next: the [usage guide](usage-guide.md) and the [snippets](snippets/).

## 2. What it does and does not do

**It does**

- Takes a window of orders and executions in the request body (`POST /surveil/run`) and tests it for `spoofing`, `layering`, `wash_trade`, `front_running` and `marking_the_close`. For each hit it asks the model for a risk score, scores the hit itself, keeps the higher of the two and classifies the alert as `stor_candidate`, `review` or `no_action`.
- Queues a proposal for each alert at risk score 70 or more, and one for the run record. Both wait for an admin to approve them in the platform approval queue.
- Queues a proposal to record a review classification and an officer note on an approved alert.
- Drafts a STOR for an approved alert, and refuses a draft whose text does not cite the alert's source orders and executions.
- Queues a proposal to record the filing of a STOR draft. An admin decides it in the platform approval queue.
- Queues a proposal to withdraw a STOR draft that is not filed or waiting to be filed, and a proposal to lengthen a draft's `retain_until`.
- Queues proposals to open a case and to close or escalate it. Lists approved alerts, STORs, cases and runs.
- Removes the approved records that name one account (`DELETE /accounts/<account-id>/records`, project admin).
- Answers the platform's subject-erasure hook (`POST /erasure`): it deletes nothing and answers `deleted: 0` and `not_found: 1`, so an erasure receipt states that no record matched the platform subject instead of showing a silent zero. The records are keyed by your account ids, and you erase them with `DELETE /accounts/<account-id>/records`.
- Shows a read-only Console page at `/extensions/trade-surveillance-agent/*` with four views: alerts, STOR drafts, cases and runs. It reads them with `GET /alerts`, `GET /stor`, `GET /cases` and `GET /runs` as the signed-in operator, 50 at a time, with a filter on classification (alerts) or status (STOR drafts, cases) and a Show more button. It writes nothing and has no button that drafts, runs, reviews or files; those are the API calls in this document, and the proposals they queue are decided in Approvals, which the page links to, as it does to the Audit log. It shows approved records only, so an alert, draft, case or run appears after an approver accepts its proposal.

**It does not**

- Write anything on its own authority. Every proposing route answers `queued`. Nothing is stored until an admin approves it in the platform approval queue. "Approved" means an admin approved the proposal. It does not mean a person in a named compliance role.
- Pull orders or executions from a trading system. It takes them from the request body, up to 5000 orders and 5000 executions per run.
- Run on a schedule. There is no intraday or end-of-day sweep; a run happens when you call it.
- Send anything to a regulator. A filing is a proposal to record it (the route answers `queued`), and no response says a STOR is filed. Filing with a regulator happens outside this extension.
- List alerts below risk score 70. The run response returns them, but only alerts at 70 or more are proposed, so `GET /alerts` does not show the others.
- Detect `insider_dealing`. The name is accepted in the `enabled_patterns` setting, but no detector exists for it.
- Monitor best execution or reconcile positions.
- Let you change the STOR-candidate or review thresholds. 70 for a STOR candidate and 40 for a review are fixed, and so is the score from which an alert is proposed for approval (70).
- Accept a model in the request. Every call uses the model in the `default_model` install setting. A `model` field in a body is ignored, and `default_model` is refused with `400`.
- Emit audit events of its own.
- Use the `cases` SQL table. Cases are proposals into a collection only (see [section 6](#6-what-it-stores-and-where-it-sends-data)).

## 3. Requirements

| Need | Detail |
|---|---|
| Project | A project with the extension installed. The extension runs as one sandbox function, `bff`, on the Bun runtime. Version 1.3.4. |
| Caller | An operator token: the access token from a Console sign-in or from CLI device login. A personal access token is refused. Reads need `PROJECT_VIEWER`, every proposing route and every route that runs the model needs `PROJECT_EDITOR`, erasure needs `PROJECT_ADMIN`. |
| Approver | An admin of the same project, working in the platform approval queue. Whether the admin who sent a request may also approve it depends on the project's governance mode. |
| Regulatory regime | The `reg_regime` install setting: `mar`, `sec_finra` or `fca`. It is not set until you choose one, and a run while it is not set fails. A request never carries it. |
| Model | `phi-3-mini` until you set the `default_model` install setting to `mistral-7b`. Both are hosted by the platform. |
| Vault, external accounts | None. |
| Permissions it holds | `documents` propose, read and delete on its four collections; `ai` generate; `tables` write on its own schema. It holds no write, file, user or webhook permission and no gate token. |
| To run the snippets | `curl`. |

## 4. Install and configure

Install the extension from the catalogue into the project. The manifest declares four install settings, all protected (changing one needs a fresh step-up) and all read by the extension from the install, never from a request:

| Setting | Values | Default |
|---|---|---|
| `reg_regime` | `not_set`, `mar`, `sec_finra`, `fca` | `not_set`: a run is refused with `412` until you choose a regime |
| `enabled_patterns` | a list of at most 5, no repeats, from `spoofing`, `layering`, `wash_trade`, `front_running`, `marking_the_close`, `insider_dealing` | the five patterns `spoofing`, `layering`, `wash_trade`, `front_running`, `marking_the_close` |
| `stor_draft_max_per_day` | a whole number from 0 to 500: the most STOR drafts a run makes in one UTC day (0 makes none) | 50 |
| `default_model` | `phi-3-mini` or `mistral-7b` | `phi-3-mini` |

If the settings cannot be read, or hold a value outside these, a run answers `503` and nothing runs; the extension never falls back to a regime or a pattern list. What you can choose per run is in the request: `instrument`, `account`, `proprietary_accounts`, `close_window_start` and `adv_by_instrument` (see [api-reference.md](api-reference.md#2-routes-and-webhooks)). A request that carries `reg_regime`, `enabled_patterns`, `mc_alert_threshold` or `stor_draft_max_per_day` is refused with `400`. A STOR draft request that carries `default_model` or `reg_regime` is refused with `400`, and a STOR draft is refused with `503` when the install settings cannot be read.

| Fixed behaviour | Value |
|---|---|
| Model | the `default_model` install setting (`phi-3-mini` until set), for every call. |
| Model output cap | 2048 tokens per call. |
| Patterns run by default | `spoofing`, `layering`, `wash_trade`, `front_running`, `marking_the_close`. |
| Alert risk score | The higher of the pattern's own score (0 to 100, plus up to 20 for size against average daily volume) and the model's score. |
| Classification | `stor_candidate` at 70 or more, `review` at 40 to 69, `no_action` below 40. |
| Unparseable model answer | The model score is 80, so the alert is a `stor_candidate`. |
| Alerts proposed | STOR-candidate alerts at 70 or more (fixed; not an install setting). |
| STOR drafts per day | At most the `stor_draft_max_per_day` install setting (50 until set) per UTC day: a run counts the approved drafts already stored today before it drafts. A draft still waiting for its checker is not counted, so drafts proposed but not yet approved do not use up the cap. If that count cannot be read, the run makes no STOR draft and says so in `stor_drafts_withheld`. |

## 5. Troubleshooting

| You see | Cause | Fix |
|---|---|---|
| `412` `TRADE_SURVEILLANCE_AGENT_REG_REGIME_NOT_SET` | The `reg_regime` install setting is `not_set`, or the STOR draft is for an alert that records no regime and the setting is `not_set`. | Set `reg_regime` to `mar`, `sec_finra` or `fca`. |
| `503` `TRADE_SURVEILLANCE_AGENT_SETTINGS_UNAVAILABLE` | The install settings could not be read, or `reg_regime` or `enabled_patterns` holds an invalid value, including a list with no pattern to run (empty, or only `insider_dealing`). Nothing ran. | Check the two settings, then send the call again. |
| `400` that names `reg_regime` or `enabled_patterns` | The request body carries an install setting. | Remove it from the body and set it in the install settings. |
| `200` with `{ "items": [] }` from `GET /alerts` after a run | The proposals are not approved yet, or the alerts scored below 70. | Approve the proposals; read low-scored alerts from the run response. |
| `404` `..._ALERT_NOT_FOUND`, `..._STOR_NOT_FOUND`, `..._CASE_NOT_FOUND` | No approved record has that reference. It may still be a proposal. | Have an admin approve it, then retry. |
| `422` `TRADE_SURVEILLANCE_AGENT_PROVENANCE_VIOLATION` | The draft cites none of the source ids, or the alert has none to cite. | Draft again, or pass `cited_order_ids` or `cited_execution_ids`. |
| `409` `TRADE_SURVEILLANCE_AGENT_STOR_ALREADY_FILED` | The STOR is filed, or its filing is already approved as pending. | None. |
| `409` `TRADE_SURVEILLANCE_AGENT_STOR_ALREADY_WITHDRAWN` | The STOR draft is already withdrawn. | Draft it again if you need it. |
| `409` `TRADE_SURVEILLANCE_AGENT_STOR_RETENTION_SHORTENED` | `retain_until` is earlier than the date the draft is already kept until. | Send a later date. |
| `409` `TRADE_SURVEILLANCE_AGENT_ERASE_QUEUED` | An approval policy queued a delete. Nothing was deleted. | Approve the queued change or lift the policy, then call again. |
| `502` `..._INFERENCE_FAILED` on a run | The model call, a table write or an alert proposal failed. | Send the run again. |
| `502` `..._WRITE_FAILED`, `..._READ_FAILED`, `..._ERASE_FAILED` | A proposal, read or delete failed. | Send the call again. Erasure is safe to repeat. |
| `400` `K9O_VALIDATION_ERROR` | A field is missing or out of range. The message names the field. | Fix the field. |

Every code, status and next step is in [api-reference.md](api-reference.md#7-errors).

## 6. What it stores and where it sends data

**Collections the routes write (after approval).** Names are `_ext_trade_surveillance_agent.<name>`.

| Collection | Holds |
|---|---|
| `alerts` | One record per proposed alert: reference, run id, pattern, instrument, account ids, risk score, classification, regulatory regime, cited order and execution ids, notional (integer minor units and currency), raise time. A review adds `classification`, `officer_note` and `reviewed_at` to the same record. |
| `stor_drafts` | One record per alert: STOR reference, alert reference, draft narrative, cited ids, status (`draft`, `under_review`, `filing_pending`, `filed`, `withdrawn`), times, `retain_until`, and after a filing proposal the officer signature and officer narrative. |
| `cases` | One record per case: reference, instrument, account ids, status, initiating alert reference, times, outcome, officer note. |
| `runs` | One record per run: run id, regulatory regime, window, event, alert and STOR-candidate counts, times. |

A proposal that changes a record (a review, a filing, a case close) carries the record's id and updates it in place after approval.

**SQL tables.** The migration creates `alerts`, `stor_drafts`, `runs` and `cases` in the extension's own schema. A run writes to two of them: one `alerts` row for every alert it finds (including those below 70) and one `runs` row for the run. These rows are written when the run executes, without a proposal. No route reads them. `stor_drafts` and `cases` are never written: a STOR draft exists only as a proposal to the `stor_drafts` collection.

**What the model sees.** The pattern, instrument, account ids, source order and execution ids, notional and regulatory regime go to the model in the prompt.

**Retention.** Records stay until you erase the account. Every STOR draft carries `retain_until`, 5 years after the draft is created; you can lengthen it with `POST /stor/<stor-ref>/retention` and never shorten it. Erasure by account does not remove run records, leaves `filed` and `filing_pending` STOR drafts unchanged, and leaves any other draft unchanged until its `retain_until` has passed.

**Erasure.** `accounts` holds the account ids of the firm's clients, which are not emails and not platform user ids, so the `alerts`, `stor_drafts` and `cases` tables and the four collections `_ext_trade_surveillance_agent.alerts`, `.stor_drafts`, `.cases` and `.runs` are declared under their full names, the first three of each `external` (`runs` holds no personal data), and the platform calls the agent's erasure hook when a subject is erased. The hook deletes nothing and answers `deleted: 0` and `not_found: 1`: the records are keyed by the caller's account ids, and the operator erases them one account at a time with `DELETE /accounts/<account-id>/records`. That route strips the account from alerts and cases it shares with other accounts, deletes the records that name only that account, and leaves STOR drafts unchanged while they are filed, waiting to be filed, or inside their `retain_until`. A draft that was never filed can be withdrawn with `POST /stor/<stor-ref>/withdraw`; once withdrawn and past its `retain_until` it is erased with its alert.

**Where it sends data.** To the gateway only: reads, deletes, proposals and model calls go to the platform's own services. Prompts go to the platform-hosted model named by the `default_model` install setting (`phi-3-mini` until set). The extension calls no external host, so there is nothing to allow-list.

## 7. Limits

| Limit | Value |
|---|---|
| Orders and executions per run | 5000 each |
| `order_id`, `execution_id`, `account`, `alert_ref`, `stor_ref`, `case_ref` | 1 to 256 characters |
| `instrument` | 1 to 128 characters |
| `proprietary_accounts` | up to 1000 entries |
| `accounts` on a case | up to 100 entries |
| `cited_order_ids`, `cited_execution_ids` | up to 200 entries each |
| `officer_note` | 1 to 2000 characters |
| `officer_signature` | 1 to 256 characters |
| `officer_narrative` | 1 to 8000 characters |
| List page size | `limit` 1 to 500, default 50 |
| Erasure scan | 20 pages of 500 records per collection |
| Model output | 2048 tokens |

The extension sets no rate limit and no body-size cap of its own.

## 8. Placeholders

Placeholders used in these pages:

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The address of your gateway, with scheme. |
| `<project-slug>` | The slug of the project the extension is installed in. |
| `K9O_OPERATOR_TOKEN` | Environment variable holding an operator token (a JWT). Snippets send it as `Authorization: Bearer`. |
| `<alert-ref>`, `<stor-ref>`, `<case-ref>` | References returned by earlier calls. |

Routes are served under `<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api`.

The snippets read these environment variables:

| Variable | Value |
|---|---|
| `K9O_GATEWAY_URL` | The value of `<gateway-url>`. |
| `K9O_PROJECT_SLUG` | The value of `<project-slug>`. |
| `K9O_OPERATOR_TOKEN` | An operator token for the project. |

## 9. Where to go next

- [usage-guide.md](usage-guide.md): the tasks an operator does, start to finish.
- [api-reference.md](api-reference.md): every route, record, setting and error.
