# Trade Surveillance Agent: API reference

This page is for the operator and the integrator. It lists every route, record, setting and error the extension exposes. For the order to do things in, see [usage-guide.md](usage-guide.md). For what the extension is, see [README.md](README.md).

## Contents

1. [Functions](#1-functions)
2. [Routes and webhooks](#2-routes-and-webhooks)
3. [Tables](#3-tables)
4. [Schedules](#4-schedules)
5. [Settings](#5-settings)
6. [Events the extension writes](#6-events-the-extension-writes)
7. [Errors](#7-errors)

## 1. Functions

The extension has one function. It is not called directly; the gateway dispatches each route in section 2 to it.

| | |
|---|---|
| Name | `bff` |
| Runtime | Bun, in the sandbox |
| Serves | the eleven routes in section 2 |

## 2. Routes and webhooks

Base path: `<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api`. Every route needs an operator token in `Authorization: Bearer`. The extension has no webhook routes.

A failure body is always `{ "ok": false, "error": string, "code": string }`. The `error` text names a field, never its value.

A failure also carries `message` (the same text as `error`) and `context` (the other fields of the failure).

A proposing route answers `200` with the proposal as `{ "status": "queued", "proposal_id": string }` (`pending_change_id` on the filing route). The proposal waits for an admin to approve it in the platform approval queue. A read does not see the change until it is approved.

Lists return `{ "items": [...], "next_cursor"?: string }`. `limit` is an integer from 1 to 500 (default 50). `cursor` is the `next_cursor` of a previous call, 1 to 1024 characters. A list returns approved records only.

### `POST /surveil/run`

Tests a supplied window for market-abuse patterns, scores each hit with the model and queues proposals for the STOR-candidate alerts at 70 or more (a fixed score, not an install setting) and for the run.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. Each call makes a new `run_id` and new alerts. |
| Limits | 5000 orders and 5000 executions; model output capped at 2048 tokens per call |

Patterns: `spoofing` (cancelled orders within 2 ticks of the touch, larger than the opposite-side fills in the window), `layering` (3 or more distinct cancelled price levels on one side from one account), `wash_trade` (one account buys and sells the same instrument in the window), `front_running` (a proprietary account's fill ahead of a larger later order on the same side by another account; needs `proprietary_accounts`) and `marking_the_close` (2 or more fills by one account at or after `close_window_start`, or more than 1% of average daily volume; needs `close_window_start`). The run also writes rows to the extension's own SQL tables (see section 3).

The regulatory regime and the enabled patterns are install settings (`reg_regime`, `enabled_patterns`), read from the install and never from the request. A body that carries `reg_regime`, `enabled_patterns`, `mc_alert_threshold` or `stor_draft_max_per_day` is refused with 400. The daily cap and the model are install settings too; the score from which an alert is proposed is fixed at 70.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `window` | object | yes | | `from` and `to`, ISO 8601 timestamps, `from` before `to`. |
| `orders` | array of object | yes | | Up to 5000 events, see below. |
| `executions` | array of object | yes | | Up to 5000 events, see below. |
| `instrument` | string | no | all | 1 to 128 characters. Drops events for other instruments before detection. |
| `account` | string | no | all | 1 to 256 characters. Drops events for other accounts. |
| `proprietary_accounts` | array of string | no | none | Up to 1000 account ids of 1 to 256 characters. Needed for front running. |
| `close_window_start` | ISO 8601 timestamp | no | none | Needed for marking the close. |
| `adv_by_instrument` | object | no | none | Maps an instrument to its average daily volume (number). Adds up to 20 points to a score. |

An order has `order_id`, `account` (1 to 256 characters), `instrument` (1 to 128), `side` (`buy` or `sell`), `action` (`new`, `amend`, `cancel` or `fill`), `quantity` (integer, 0 or more), `price` (`{ currency, amount }`: a 3-letter currency code and an integer count of minor units), `occurred_at` (ISO 8601 timestamp) and optionally `ticks_from_touch` (number). An execution has `execution_id`, `order_id`, `account`, `instrument`, `side`, `quantity`, `price`, `notional` (same shape as `price`) and `occurred_at`.

**Output**

| Field | Type | Notes |
|---|---|---|
| `run_id` | string | `run-` and a UUID. |
| `reg_regime` | string | The `reg_regime` install setting the run used. |
| `flow_event_count` | integer | Orders plus executions kept after the filters. |
| `alert_count` | integer | Alerts found, including those not proposed. |
| `stor_candidate_count` | integer | Alerts classified `stor_candidate`. |
| `run_proposal` | object | `status` (`queued`) and `proposal_id`. |
| `enabled_patterns` | array of string | The patterns the run looked for: the `enabled_patterns` setting without `insider_dealing`. Also recorded on the run (`GET /runs` lists it; empty for a run made before 1.2.2). |
| `stor_drafts_withheld` | string or null | `daily_cap_reached` when a STOR candidate got no draft because today's approved drafts (UTC) have reached `stor_draft_max_per_day` (50 until set) (a draft still waiting for its checker is not counted); `daily_count_unavailable` when today's stored drafts could not be counted, so no draft was made; otherwise `null`. |
| `alerts` | array of object | Every alert: `alert_ref`, `run_id`, `pattern`, `instrument`, `accounts` (array of string), `risk_score` (integer 0 to 100), `classification`, `notional` (`{ currency, amount }`), `cited_order_ids`, `cited_execution_ids` (arrays of string), `raised_at`. |

An `alert_ref` is `<run_id>:<pattern>:<instrument>:<index>`. Only STOR-candidate alerts with `risk_score` at 70 or more (fixed) are proposed.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing, mistyped or out of range, or the body carries `reg_regime` or `enabled_patterns`. | Fix the named field; remove the setting from the body. |
| `TRADE_SURVEILLANCE_AGENT_REG_REGIME_NOT_SET` | 412 | The `reg_regime` install setting is `not_set`. | Set `reg_regime` in the install settings. |
| `TRADE_SURVEILLANCE_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read, or hold an invalid value (including `stor_draft_max_per_day` or `default_model` outside its bounds), or `enabled_patterns` has no pattern to run (empty, or only `insider_dealing`). Nothing ran. | Check the settings, then send the run again. |
| `TRADE_SURVEILLANCE_AGENT_PROVENANCE_VIOLATION` | 422 | A STOR draft made during the run did not cite its source ids. | Send the run again. |
| `TRADE_SURVEILLANCE_AGENT_INFERENCE_FAILED` | 502 | The model call, a table write or an alert proposal failed. | Send the run again. |
| `TRADE_SURVEILLANCE_AGENT_WRITE_FAILED` | 502 | The run record proposal failed. | Send the run again. |

**Example**: `snippets/illustrative/run-surveillance.sh`

### `GET /alerts`

Lists approved alerts.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` in the project |
| Idempotent | yes (read only) |
| Limits | `limit` 1 to 500 |

**Input** (query string)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `classification` | string | no | all | `no_action`, `review` or `stor_candidate`. |
| `instrument` | string | no | all | 1 to 128 characters. |
| `limit` | integer | no | 50 | 1 to 500. |
| `cursor` | string | no | first page | From a previous `next_cursor`. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `items` | array of object | Each has `alert_ref`, `run_id`, `pattern`, `instrument`, `accounts`, `risk_score`, `classification`, `cited_order_ids`, `cited_execution_ids`, `raised_at` and, when stored, `notional`. |
| `next_cursor` | string | Present when more items follow. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A query value is invalid. | Fix the parameter. |
| `TRADE_SURVEILLANCE_AGENT_READ_FAILED` | 502 | The read failed. | Send the call again. |

**Example**: `snippets/illustrative/list-alerts.sh`

### `POST /alerts/<alert-ref>/review`

Queues a proposal that sets a review classification and an officer note on an approved alert.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. Each call queues a proposal. |
| Limits | none set by the extension |

The proposal updates the alert record in place after approval: `classification`, `officer_note` and `reviewed_at`. The response carries the alert as it is now, so its `classification` does not change until approval; the proposed value is in `review`.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `alert_ref` (path) | string | yes | | 1 to 256 characters. |
| `classification` | string | yes | | `no_action`, `review` or `stor_candidate`. |
| `officer_note` | string | yes | | 1 to 2000 characters. |

**Output**: the fields of an alert item from `GET /alerts`, plus `review`.

| Field | Type | Notes |
|---|---|---|
| `review.classification` | string | The proposed classification. |
| `review.status` | string | `queued`. |
| `review.proposal_id` | string | The proposal. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or out of range, or the body carries `reg_regime`. | Fix the named field. |
| `TRADE_SURVEILLANCE_AGENT_ALERT_NOT_FOUND` | 404 | No approved alert has this reference. | Approve the alert proposal, then retry. |
| `TRADE_SURVEILLANCE_AGENT_READ_FAILED` | 502 | The alert could not be read. | Send the call again. |
| `TRADE_SURVEILLANCE_AGENT_WRITE_FAILED` | 502 | The proposal failed, or the stored alert has no id. | Send the call again. |

**Example**: `snippets/illustrative/review-an-alert.sh`

### `POST /stor/draft`

Drafts a STOR narrative for an approved alert and queues it as a proposal with status `draft`.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | partly. The `stor_ref` is `stor:<alert_ref>`, so a second draft for the same alert proposes an update to the same record. A filed STOR is refused. |
| Limits | model output capped at 2048 tokens |

The narrative must contain at least one cited order id (when there are order ids) and at least one cited execution id (when there are execution ids), exactly as written. A draft that fails this is not proposed.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `alert_ref` | string | yes | | 1 to 256 characters. |
| `cited_order_ids` | array of string | no | the alert's order ids | Up to 200 ids of 1 to 256 characters. |
| `cited_execution_ids` | array of string | no | the alert's execution ids | Up to 200 ids of 1 to 256 characters. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `stor_ref` | string | `stor:<alert_ref>`. |
| `alert_ref` | string | Echo of the input. |
| `narrative` | string | The draft. |
| `cited_order_ids`, `cited_execution_ids` | array of string | The ids required for citation. |
| `status` | string | `draft`. |
| `retain_until` | string, ISO 8601 | The draft is kept until this time: 5 years after creation, or the date it already carries when you draft it again. |
| `proposal` | object | `status` (`queued`) and `proposal_id`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or out of range. | Fix the named field. |
| `TRADE_SURVEILLANCE_AGENT_ALERT_NOT_FOUND` | 404 | No approved alert has this reference. | Approve the alert proposal, then retry. |
| `TRADE_SURVEILLANCE_AGENT_REG_REGIME_NOT_SET` | 412 | The alert records no regime and the `reg_regime` install setting is `not_set`. | Set `reg_regime` in the install settings. |
| `TRADE_SURVEILLANCE_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read or hold an invalid value; a STOR draft reads them for its model and, when the alert records no regime, for the regime. | Check the settings, then send the call again. |
| `TRADE_SURVEILLANCE_AGENT_PROVENANCE_VIOLATION` | 422 | No source ids to cite, or the narrative cited none. | Pass `cited_order_ids` or `cited_execution_ids`, or draft again. |
| `TRADE_SURVEILLANCE_AGENT_STOR_ALREADY_FILED` | 409 | The STOR for this alert is `filed` or `filing_pending`. | None. |
| `TRADE_SURVEILLANCE_AGENT_READ_FAILED` | 502 | A read failed, or the stored alert has no known pattern. | Send the call again. |
| `TRADE_SURVEILLANCE_AGENT_INFERENCE_FAILED` | 502 | The model call failed. | Send the call again. |
| `TRADE_SURVEILLANCE_AGENT_WRITE_FAILED` | 502 | The proposal failed. | Send the call again. |

**Example**: `snippets/illustrative/draft-a-stor.sh`

### `POST /stor/<stor-ref>/file`

Queues a proposal that records the filing of an approved STOR draft: status `filing_pending`, the proposal time, the officer signature and the officer narrative. The answer is `202` `queued`: the filing is proposed, not recorded. This route never answers `filed`. Read `GET /stor` to see a filing after an admin approves it in the platform approval queue.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. Until the first proposal is approved the STOR still reads as a draft, so a second call queues a second proposal. The approver is the control. |
| Limits | none set by the extension |

Nothing is transmitted to a regulator. The extension holds no gate token.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `stor_ref` (path) | string | yes | | 1 to 256 characters. |
| `officer_signature` | string | yes | | 1 to 256 characters. |
| `officer_narrative` | string | yes | | 1 to 8000 characters. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `stor_ref` | string | Echo of the path. |
| `status` | string | Always `queued` (HTTP 202). Nothing is filed or recorded yet. |
| `proposed_status` | string | `filing_pending`: the status the STOR takes if the proposal is approved. |
| `pending_change_id` | string | The proposal. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or out of range. | Fix the named field. |
| `TRADE_SURVEILLANCE_AGENT_STOR_NOT_FOUND` | 404 | No approved STOR draft has this reference. | Approve the draft proposal, then retry. |
| `TRADE_SURVEILLANCE_AGENT_STOR_ALREADY_FILED` | 409 | The latest approved status is `filed` or `filing_pending`. | None. |
| `TRADE_SURVEILLANCE_AGENT_STOR_ALREADY_WITHDRAWN` | 409 | The draft is `withdrawn`. | Draft it again. |
| `TRADE_SURVEILLANCE_AGENT_READ_FAILED` | 502 | The STOR could not be read. | Send the call again. |
| `TRADE_SURVEILLANCE_AGENT_WRITE_FAILED` | 502 | The proposal failed, or the stored draft has no id. | Send the call again. |

**Example**: `snippets/illustrative/file-a-stor.sh`

### `POST /stor/<stor-ref>/withdraw`

Queues a proposal that withdraws an approved STOR draft that is not filed. The answer is `202` `queued`; the draft reads as `withdrawn` from `GET /stor` only after an admin approves the proposal in the platform approval queue. A withdrawn draft is not a filing record: erasure by account removes it once its `retain_until` has passed. A draft whose status is `filed` or `filing_pending` is never withdrawable.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. Until the proposal is approved the draft still reads as it did, so a second call queues a second proposal. |
| Limits | none set by the extension |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `stor_ref` (path) | string | yes | | 1 to 256 characters. No body. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `stor_ref` | string | Echo of the path. |
| `status` | string | Always `queued` (HTTP 202). |
| `proposed_status` | string | `withdrawn`. |
| `pending_change_id` | string | The proposal. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `stor_ref` is empty or longer than 256 characters. | Fix the path. |
| `TRADE_SURVEILLANCE_AGENT_STOR_NOT_FOUND` | 404 | No approved STOR draft has this reference. | Approve the draft proposal, then retry. |
| `TRADE_SURVEILLANCE_AGENT_STOR_ALREADY_FILED` | 409 | The status is `filed` or `filing_pending`. | None: a filing is never withdrawn. |
| `TRADE_SURVEILLANCE_AGENT_STOR_ALREADY_WITHDRAWN` | 409 | The draft is already `withdrawn`. | None. |
| `TRADE_SURVEILLANCE_AGENT_READ_FAILED` | 502 | The STOR could not be read. | Send the call again. |
| `TRADE_SURVEILLANCE_AGENT_WRITE_FAILED` | 502 | The proposal failed, or the stored draft has no id. | Send the call again. |

### `POST /stor/<stor-ref>/retention`

Queues a proposal that sets a later `retain_until` on an approved STOR draft. Every draft is kept until `retain_until`, 5 years after it was created unless changed. Erasure by account leaves a draft until that time has passed, filed or not. The date can only be lengthened.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | yes in effect: the same date proposed twice leaves the same record. |
| Limits | none set by the extension |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `stor_ref` (path) | string | yes | | 1 to 256 characters. |
| `retain_until` | string | yes | | ISO 8601 date and time. Not earlier than the draft's current `retain_until`; the same date is accepted. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `stor_ref` | string | Echo of the path. |
| `status` | string | Always `queued` (HTTP 202). |
| `proposed_retain_until` | string | The date as UTC ISO 8601. |
| `pending_change_id` | string | The proposal. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `retain_until` is missing or not a date and time. | Fix the named field. |
| `TRADE_SURVEILLANCE_AGENT_STOR_NOT_FOUND` | 404 | No approved STOR draft has this reference. | Approve the draft proposal, then retry. |
| `TRADE_SURVEILLANCE_AGENT_STOR_RETENTION_SHORTENED` | 409 | `retain_until` is earlier than the date the draft is already kept until. | Send a later date. |
| `TRADE_SURVEILLANCE_AGENT_READ_FAILED` | 502 | The STOR could not be read. | Send the call again. |
| `TRADE_SURVEILLANCE_AGENT_WRITE_FAILED` | 502 | The proposal failed, or the stored draft has no id. | Send the call again. |

### `GET /stor`

Lists approved STOR drafts and filings.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` in the project |
| Idempotent | yes (read only) |
| Limits | `limit` 1 to 500 |

**Input** (query string): `status` (`draft`, `under_review`, `filing_pending`, `filed` or `withdrawn`; default all), `limit` and `cursor`, as for `GET /alerts`.

**Output**

| Field | Type | Notes |
|---|---|---|
| `items` | array of object | Each has `stor_ref`, `alert_ref`, `narrative`, `cited_order_ids`, `cited_execution_ids`, `status`, `retain_until`, and `withdrawn_at` on a withdrawn draft. |
| `next_cursor` | string | Present when more items follow. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A query value is invalid. | Fix the parameter. |
| `TRADE_SURVEILLANCE_AGENT_READ_FAILED` | 502 | The read failed. | Send the call again. |

**Example**: `snippets/illustrative/list-stors.sh`

### `POST /cases/open`

Queues a proposal for a new case with status `open`.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. Each call queues a new case with a new `case_ref`. |
| Limits | `accounts` up to 100 entries |

The route does not check that `initiating_alert_ref` names an approved alert.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `instrument` | string | yes | | 1 to 128 characters. |
| `initiating_alert_ref` | string | yes | | 1 to 256 characters. |
| `accounts` | array of string | no | empty | Up to 100 account ids of 1 to 256 characters. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `case_ref` | string | `case-` and a UUID. |
| `instrument`, `accounts`, `initiating_alert_ref` | | Echo of the input. |
| `status` | string | `open`. |
| `opened_at` | ISO 8601 timestamp | |
| `proposal` | object | `status` (`queued`) and `proposal_id`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or out of range. | Fix the named field. |
| `TRADE_SURVEILLANCE_AGENT_WRITE_FAILED` | 502 | The proposal failed. | Send the call again. |

**Example**: `snippets/illustrative/open-a-case.sh`

### `POST /cases/<case-ref>/close`

Queues a proposal that closes an approved case, or escalates it to counsel.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. Each call queues a proposal. |
| Limits | none set by the extension |

The outcome `escalated_to_counsel` proposes status `escalated`; any other outcome proposes `closed`. Both set the closing time. A case that is `closed` or `escalated` cannot be closed again. The outcome `stor_filed` does not check that a STOR exists. The response shows the case as it is now (`status` unchanged until approval); the proposed state is in `proposed`.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `case_ref` (path) | string | yes | | 1 to 256 characters. |
| `outcome` | string | yes | | `stor_filed`, `no_action`, `escalated_to_counsel` or `false_positive`. |
| `officer_note` | string | yes | | 1 to 2000 characters. |

**Output**: the fields of a case item from `GET /cases`, plus:

| Field | Type | Notes |
|---|---|---|
| `proposed.status` | string | `closed` or `escalated`. |
| `proposed.closed_at` | ISO 8601 timestamp | |
| `proposed.outcome` | string | Echo of the input. |
| `proposal` | object | `status` (`queued`) and `proposal_id`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or the outcome is not listed. | Fix the named field. |
| `TRADE_SURVEILLANCE_AGENT_CASE_NOT_FOUND` | 404 | No approved case has this reference. | Approve the case proposal, then retry. |
| `TRADE_SURVEILLANCE_AGENT_CASE_ALREADY_CLOSED` | 409 | The latest approved status is `closed` or `escalated`. | None. |
| `TRADE_SURVEILLANCE_AGENT_READ_FAILED` | 502 | The case could not be read. | Send the call again. |
| `TRADE_SURVEILLANCE_AGENT_WRITE_FAILED` | 502 | The proposal failed, or the stored case has no id. | Send the call again. |

**Example**: `snippets/illustrative/close-a-case.sh`

### `GET /cases`

Lists approved cases.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` in the project |
| Idempotent | yes (read only) |
| Limits | `limit` 1 to 500 |

**Input** (query string): `status` (`open`, `closed` or `escalated`; default all), `limit` and `cursor`.

**Output**

| Field | Type | Notes |
|---|---|---|
| `items` | array of object | Each has `case_ref`, `instrument`, `accounts`, `status`, `opened_at` and, when set, `initiating_alert_ref`, `closed_at`, `outcome`. |
| `next_cursor` | string | Present when more items follow. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A query value is invalid. | Fix the parameter. |
| `TRADE_SURVEILLANCE_AGENT_READ_FAILED` | 502 | The read failed. | Send the call again. |

**Example**: `snippets/illustrative/list-cases.sh`

### `GET /runs`

Lists approved run records. Within a page the newest `started_at` comes first.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` in the project |
| Idempotent | yes (read only) |
| Limits | `limit` 1 to 500 |

**Input** (query string): `limit` and `cursor`.

**Output**

| Field | Type | Notes |
|---|---|---|
| `items` | array of object | Each has `run_id`, `reg_regime`, `window_from`, `window_to`, `flow_event_count`, `alert_count`, `stor_candidate_count`, `enabled_patterns` (empty for a run made before 1.2.2), `started_at`, `completed_at`. |
| `next_cursor` | string | Present when more items follow. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `limit` or `cursor` is invalid. | Fix the parameter. |
| `TRADE_SURVEILLANCE_AGENT_READ_FAILED` | 502 | The read failed. | Send the call again. |

**Example**: `snippets/illustrative/list-runs.sh`

### `DELETE /accounts/<account-id>/records`

Removes the approved records that name one account.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN` in the project |
| Idempotent | yes. A rerun finds nothing left and answers zero counts. |
| Limits | scans 20 pages of 500 records per collection or table |

It works on the approved records and on the rows of the extension's own SQL tables (`alerts`, `stor_drafts`, `cases`).

- An alert or case that lists other accounts beside this one is shared: the account is stripped from its `accounts` list and the record stays. An alert or case that lists only this account is deleted.
- A STOR draft is deleted only when the erased account is the only one it lists. A draft that lists other accounts is stripped of the erased account and kept, even when its alert is deleted. Never deleted or changed: a draft whose status is `filing_pending` or `filed` (a filed or filing STOR is a regulatory record and is never changed or deleted, even when it lists the account) and any draft whose `retain_until` has not passed, filed or not, and any draft with no readable `retain_until` or `drafted_at`. A `withdrawn` draft is not protected by its status: it is deleted once its `retain_until` has passed.
- A draft that lists the account beside others is stripped like an alert.
- A case opened from a deleted alert is deleted when it lists no other account.
- In the collections the extension holds no write permission, so a strip is a proposal that waits for a checker in Approvals; the account stays on the record until it is approved, and `pending_approval` counts those proposals. A strip in a SQL table is applied at once. Calling again before approval proposes the change again.
- Alerts are removed last, so a call that stops part-way can be repeated. Run records are not touched. A proposal that is still pending is not reachable and is not removed.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `account_id` (path) | string | yes | | 1 to 256 characters. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `account_id` | string | Echo of the path. |
| `deleted` | object | `alerts`, `stor_drafts` and `cases`, each an integer count removed by this call (collections and tables together). |
| `stripped` | object | `alerts`, `stor_drafts` and `cases`, each an integer count of shared records that lost the account. |
| `kept` | object | `stor_drafts`: the number of STOR drafts that name the account and were left unchanged because they are `filing_pending` or `filed`, or because their `retain_until` has not passed. |
| `pending_approval` | integer | Strips proposed in the collections that wait for approval. `0` when every change is applied. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `account_id` is not 1 to 256 characters. | Fix the id. |
| `TRADE_SURVEILLANCE_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a delete. It was not applied, no counts are returned, and earlier removals stay removed. | Approve the queued change or lift the policy, then call again. |
| `TRADE_SURVEILLANCE_AGENT_ERASE_FAILED` | 502 | A read or delete failed, or there are more records than one call scans. | Call again; it continues. |

**Example**: `snippets/illustrative/erase-account-records.sh`

### `POST /erasure`

The subject-erasure hook. The platform calls it when a subject is erased; an operator cannot call it, and it has no operator role. The manifest declares it as the extension's `erasure_hook`, and the `alerts`, `stor_drafts` and `cases` entries in `personal_data`, for the tables and for the collections `_ext_trade_surveillance_agent.<name>`, are `external` (the `runs` collection declares no personal data): the records are keyed by the caller's own account ids, which are neither emails nor platform user ids, so the platform cannot match them to a subject.

| | |
|---|---|
| Called by | the platform's erasure process |
| Needs | no operator role |
| Idempotent | yes. Every call answers the same. |

**Input** (JSON body)

| Field | Type | Required | Notes |
|---|---|---|---|
| `deliveryId` | string | yes | 1 to 256 characters. Stable across retries of one call. |
| `erasureId` | string | yes | 1 to 256 characters. |
| `subjectId` | string | yes | 1 to 256 characters. The platform's opaque id for the subject. |

**What it does.** It deletes nothing and reads nothing. The platform's subject id is not an account id, and matching the two could remove alerts shared with other account holders and filed STOR drafts. It answers `deleted: 0` and `not_found: 1`, so the receipt states that no record matched. The operator erases the records of an account with `DELETE /accounts/<account-id>/records`.

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `status` | string | `done`. |
| `outcome.deleted` | integer | `0`. |
| `outcome.not_found` | integer | `1`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A body field is missing or out of range. | The platform sends a valid body; check the call. |

## 3. Tables

### Collections the routes write

Names are `_ext_trade_surveillance_agent.<name>`. Write: only through an approved proposal. Read: through the routes in section 2, approved records only; a list returns at most 500. Delete: through the erase route, for `alerts`, `stor_drafts` and `cases`; the same route strips an account from a shared record by proposal. Every record has a gateway-assigned `id`. No expiry, except that a STOR draft carries `retain_until` (5 years after creation, only lengthened) and erasure keeps it until then. The extension defines no index.

**`alerts`**

| Field | Type | Nullable | Meaning |
|---|---|---|---|
| `alert_ref` | string | no | `<run_id>:<pattern>:<instrument>:<index>`. |
| `run_id`, `instrument` | string | no | |
| `pattern_type` | string | no | One of the five patterns. |
| `accounts` | array of string | no | |
| `risk_score` | number | no | 0 to 100. |
| `classification` | string | no | `no_action`, `review` or `stor_candidate`. A review proposal replaces it. |
| `raised_at` | ISO 8601 timestamp | no | |
| `reg_regime` | string | no | `mar`, `sec_finra` or `fca`. |
| `cited_order_ids`, `cited_execution_ids` | array of string | no | |
| `notional_minor_units` | integer | no | Integer minor units. |
| `notional_currency` | string | no | 3-letter currency code. |
| `officer_note`, `reviewed_at` | string, ISO 8601 timestamp | yes | Set by a review. |

**`stor_drafts`**

| Field | Type | Nullable | Meaning |
|---|---|---|---|
| `alert_ref`, `stor_ref` | string | no | `stor_ref` is `stor:<alert_ref>`. |
| `draft_narrative` | string | no | Free text that can name accounts and transactions. Plain text. |
| `cited_order_ids`, `cited_execution_ids` | array of string | no | |
| `status` | string | no | `draft`, then `filing_pending` after a filing proposal is approved, or `withdrawn` after a withdrawal is approved. |
| `retain_until` | ISO 8601 timestamp | no | 5 years after creation; only ever lengthened. Erasure keeps the draft until it has passed. |
| `withdrawn_at` | ISO 8601 timestamp | yes | Set by a withdrawal proposal; `null` after the draft is made again. |
| `drafted_at` | ISO 8601 timestamp | no | |
| `filed_at` | ISO 8601 timestamp | yes | Always `null`; no route sets it. |
| `filing_proposed_at`, `officer_signature`, `officer_narrative` | ISO 8601 timestamp, string, string | yes | Set by a filing proposal. |

**`cases`**

| Field | Type | Nullable | Meaning |
|---|---|---|---|
| `case_ref` | string | no | |
| `instrument` | string | no | |
| `accounts` | array of string | no | |
| `status` | string | no | `open`, `closed` or `escalated`. |
| `initiating_alert_ref` | string | no | |
| `opened_at` | ISO 8601 timestamp | no | |
| `closed_at`, `outcome` | ISO 8601 timestamp, string | yes | Set by a close proposal. |
| `officer_note` | string | yes | Set by a close proposal. |

**`runs`**

| Field | Type | Nullable | Meaning |
|---|---|---|---|
| `run_id` | string | no | |
| `reg_regime` | string | no | |
| `window_from`, `window_to` | ISO 8601 timestamp | no | |
| `flow_event_count`, `alert_count`, `stor_candidate_count` | integer | no | |
| `started_at`, `completed_at` | ISO 8601 timestamp | no | |

### SQL tables in the extension's own schema

The migrations `001_initial` to `003_stor_draft_withdraw_retain` create these tables. A run writes `alerts` and `runs` (upserts on the unique column named); no route reads them; the erase route deletes and strips their rows. `stor_drafts` and `cases` are not written.

| Table | Columns | Unique | Indexes |
|---|---|---|---|
| `runs` | `id` bigserial primary key; `run_id` text; `reg_regime` text, one of `mar`, `sec_finra`, `fca`; `window_from`, `window_to` timestamptz; `flow_event_count`, `alert_count`, `stor_candidate_count` integer, default 0; `started_at` timestamptz, default now; `completed_at` timestamptz, nullable; `created_at` timestamptz, default now | `run_id` | `started_at`; `reg_regime` |
| `alerts` | `id` bigserial primary key; `run_id`, `alert_ref`, `instrument` text; `pattern_type` text, one of the five patterns or `insider_dealing`; `accounts` jsonb, default `{}`; `risk_score` numeric(5,2); `classification` text; `evidence` jsonb, default `{}`; `notional_minor_units` bigint, default 0; `notional_currency` text, default `USD`, 3 characters; `model_provenance` jsonb, default `{}`; `pending_change_id` text, nullable; `raised_at`, `created_at` timestamptz, default now | `alert_ref` | `run_id`; `classification`; `risk_score`; `instrument`; `raised_at` |
| `stor_drafts` | `id` bigserial primary key; `alert_ref`, `stor_ref`, `draft_narrative` text; `cited_order_ids`, `cited_execution_ids` jsonb, default `{}`; `status` text, default `draft`, one of `draft`, `under_review`, `filing_pending`, `filed`, `withdrawn`; `drafted_at` timestamptz, default now; `retain_until` timestamptz, default 5 years from now; `withdrawn_at` timestamptz, nullable; `filed_at`, `filing_proposed_at` timestamptz, nullable; `officer_signature`, `officer_narrative` text, nullable; `created_at` timestamptz, default now | `alert_ref` | `status`; `drafted_at` |
| `cases` | `id` bigserial primary key; `case_ref`, `instrument` text; `accounts` jsonb, default `{}`; `status` text, default `open`, one of `open`, `closed`, `escalated`; `initiating_alert_ref` text, nullable; `opened_at` timestamptz, default now; `closed_at` timestamptz, nullable; `outcome` text, nullable; `created_at` timestamptz, default now | `case_ref` | `status`; `instrument`; `opened_at` |

`model_provenance` holds the model, a hash of the prompt, a hash of the input data, the operator who ran it and the time of the run. The hashes are short non-cryptographic checksums.

## 4. Schedules

None. The extension runs nothing on a schedule.

## 5. Settings

The manifest declares four protected install settings and no feature flags. The score from which a STOR-candidate alert is proposed for approval is not a setting: it is fixed at 70, and a lower alert is only in the run response. Each is read from the install on every request and never from a request body. A value outside its bounds, or a setting that cannot be read, answers `503` and nothing runs.

| Setting | Type and bounds | Default | Effect |
|---|---|---|---|
| `reg_regime` | `not_set`, `mar`, `sec_finra`, `fca` | `not_set` | The regime of a run and of a STOR draft; `412` while not set. |
| `enabled_patterns` | list of at most 5, no repeats | the five launch patterns | The patterns a run looks for. |
| `stor_draft_max_per_day` | whole number, 0 to 500 | 50 | The most STOR drafts per UTC day; 0 makes none. |
| `default_model` | `phi-3-mini` or `mistral-7b` | `phi-3-mini` | The model for every run and STOR draft. |

## 6. Events the extension writes

None. The extension writes no events of its own.

## 7. Errors

Every failure the function returns has the body `{ "ok": false, "error": string, "code": string }`; `COLLECTION_MISSING` adds a `collection` string. No error carries a `reason` field; where a code covers more than one condition, the `error` text tells them apart, as listed.

| Code | Status | When | A retry can succeed | What to do |
|---|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing, mistyped or out of range, a body carries `reg_regime` or `enabled_patterns`, or a `status`, `classification`, `limit` or `cursor` is invalid. The text names the field. | after the fix | Fix the named field. |
| `TRADE_SURVEILLANCE_AGENT_REG_REGIME_NOT_SET` | 412 | The `reg_regime` install setting is `not_set` (a run), or a STOR draft for an alert that records no regime while it is `not_set`. | after the setting is changed | Set `reg_regime`. |
| `TRADE_SURVEILLANCE_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read, or an install setting holds an invalid value. A STOR draft reads them too, for its model. Nothing ran. | yes | Check the settings, then retry. |
| `TRADE_SURVEILLANCE_AGENT_PROVENANCE_VIOLATION` | 422 | STOR draft. `The alert has no source order or execution IDs to cite; pass cited_order_ids or cited_execution_ids.`: nothing to cite. `The STOR narrative did not cite its source orders and executions.`: the text named none. A run answers `A STOR draft did not cite its source orders and executions.` | yes | Pass ids, or draft again. |
| `TRADE_SURVEILLANCE_AGENT_ALERT_NOT_FOUND` | 404 | No approved alert has the reference. It may still be a proposal. | after approval | Have an admin approve it, then retry. |
| `TRADE_SURVEILLANCE_AGENT_STOR_NOT_FOUND` | 404 | No approved STOR draft has the reference. | after approval | As above. |
| `TRADE_SURVEILLANCE_AGENT_CASE_NOT_FOUND` | 404 | No approved case has the reference. | after approval | As above. |
| `TRADE_SURVEILLANCE_AGENT_STOR_ALREADY_FILED` | 409 | A draft or a withdrawal for a STOR that is `filed` or `filing_pending`, or a filing for one. | no | None. |
| `TRADE_SURVEILLANCE_AGENT_STOR_ALREADY_WITHDRAWN` | 409 | A filing or a second withdrawal for a draft that is `withdrawn`. | no | Draft it again, or none. |
| `TRADE_SURVEILLANCE_AGENT_STOR_RETENTION_SHORTENED` | 409 | A `retain_until` earlier than the draft's current one. | no | Send a later date. |
| `TRADE_SURVEILLANCE_AGENT_CASE_ALREADY_CLOSED` | 409 | Close of a case that is `closed` or `escalated`. | no | None. |
| `COLLECTION_MISSING` | 409 | A read, proposal or delete reached a collection that does not exist in the project. The body adds `collection`, the name of the missing collection, and the text reads `The collection "<name>" does not exist in this project. An operator creates it in the Console (Data > Collections) before this route can be used.` | after the collection exists | Have an operator create the named collection in the Console (Data > Collections), then send the call again. |
| `TRADE_SURVEILLANCE_AGENT_ERASE_QUEUED` | 409 | An approval policy queued a delete during erasure; nothing was applied and the erasure is not complete. | after approval | Approve the queued change or lift the policy, then call again. |
| `TRADE_SURVEILLANCE_AGENT_INFERENCE_FAILED` | 502 | The model call failed. On a run it also covers a failed table write or alert proposal. | yes | Send the call again. |
| `TRADE_SURVEILLANCE_AGENT_WRITE_FAILED` | 502 | A proposal failed or was not accepted as pending, or a stored record has no id. | yes | Send the call again. |
| `TRADE_SURVEILLANCE_AGENT_READ_FAILED` | 502 | A read failed, or a stored alert has no known pattern. | yes | Send the call again. |
| `TRADE_SURVEILLANCE_AGENT_ERASE_FAILED` | 502 | A read or delete failed during erasure, or there are more records than one call scans. Records already removed stay removed. | yes | Call again; it continues. |
