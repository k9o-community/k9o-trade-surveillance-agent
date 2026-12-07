# Trade Surveillance Agent: usage guide

This page is for the integrator and the operator. Each task starts from a project with the extension installed and ends in a result you can see. Tasks 1 and 2 give a working result; the rest are the jobs you do afterwards. The page uses the placeholders listed in [README.md](README.md#8-placeholders).

Operators reach this extension only through the extension forwarder, signed in with a Console or CLI session. A personal access token is refused.

## Contents

0. [Create the collections](#0-create-the-collections)
1. [Run surveillance over a window](#1-run-surveillance-over-a-window)
2. [Approve the proposals and read the alerts](#2-approve-the-proposals-and-read-the-alerts)
3. [Review an alert](#3-review-an-alert)
4. [Draft a STOR and propose its filing](#4-draft-a-stor-and-propose-its-filing)
5. [Open and close a case](#5-open-and-close-a-case)
6. [Read the run history](#6-read-the-run-history)
7. [Erase the records of an account](#7-erase-the-records-of-an-account)

A concept every task relies on: every route that creates or changes something queues a **proposal** and answers `queued`. The result is not a record until an admin approves it in the platform approval queue. Reads return approved records only. A read right after a proposal answers as if the record does not exist.

## 0. Create the collections

**Goal.** Make the four collections the agent proposes into and reads from exist before first use.

An operator creates them in the Console (Data > Collections); the extension does not create them. Create these four, with these exact names:

- `_ext_trade_surveillance_agent.alerts`
- `_ext_trade_surveillance_agent.stor_drafts`
- `_ext_trade_surveillance_agent.cases`
- `_ext_trade_surveillance_agent.runs`

A route that reaches a collection that does not exist answers `409` with the code `COLLECTION_MISSING` and names the collection. Create it, then send the call again.

## 1. Run surveillance over a window

**Goal.** Send a window of orders and executions and read the alerts the agent finds.

**Before you start.**

- The extension is installed in the project.
- You hold an operator token with `PROJECT_EDITOR` and export it as `K9O_OPERATOR_TOKEN`.
- You know `<gateway-url>` and `<project-slug>`, and the regulatory regime that applies (`mar`, `sec_finra` or `fca`) is set in the extension's `reg_regime` install setting.

**Steps.**

1. Send `POST /surveil/run` with your operator token in `Authorization: Bearer`. The body names the `window` (`from` and `to`), then lists `orders` and `executions`. Prices and notionals are integer minor units: `10050` is 100.50 USD. The fields and limits are in the [API reference](api-reference.md#post-surveilrun).
2. Read the response. It carries `run_id`, `reg_regime`, `flow_event_count`, `alert_count`, `stor_candidate_count`, `run_proposal`, `stor_drafts_withheld` and `alerts`. Each alert has `alert_ref`, `pattern`, `instrument`, `accounts`, `risk_score`, `classification`, `notional`, the cited order and execution ids and `raised_at`. The risk scores combine the agent's own score with the model's, so they can differ between runs.

**Check.** `run_proposal.status` is `queued`. Every alert the run found is in the response. Only alerts with a risk score of 70 or more are proposed as records; the others exist in the response only.

**When it goes wrong.**

- `412` `TRADE_SURVEILLANCE_AGENT_REG_REGIME_NOT_SET`: the `reg_regime` install setting is `not_set`. Set it to `mar`, `sec_finra` or `fca`; a request cannot carry it.
- `503` `TRADE_SURVEILLANCE_AGENT_SETTINGS_UNAVAILABLE`: the install settings could not be read or hold an invalid value; nothing ran. Check `reg_regime` and `enabled_patterns`, then send the run again.
- `400` `K9O_VALIDATION_ERROR` with a message such as `orders[0].side must be buy or sell` or `window.from must be before window.to`: the text names the field.
- `502` `TRADE_SURVEILLANCE_AGENT_INFERENCE_FAILED`: the model call failed. Send the run again. A run creates a new `run_id` each time.

**Next.** Task 2.

## 2. Approve the proposals and read the alerts

**Goal.** Turn the proposals into records and list the approved alerts.

**Before you start.** Task 1 is done. An admin of the project is available to approve proposals.

**Steps.**

1. Before the approval, run `snippets/illustrative/list-alerts.sh` (curl twin: `snippets/illustrative/list-alerts.sh`). It asks for `stor_candidate` alerts.

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api"
curl -sS -X GET "$BASE/alerts?classification=stor_candidate&limit=50" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
```

2. An admin opens the platform approval queue and approves the alert proposal and the run proposal from task 1.
3. Run the same snippet again.

**Check.** Before the approval the list is `{ "items": [] }`, because a proposal is not a record. After it, the list holds the alerts that scored 70 or more and match the filter. Copy an `alert_ref`; later tasks use it as `<alert-ref>`.

**When it goes wrong.**

- The list is empty after approval: the alert scored below 70 and was never proposed, or `classification` or `instrument` filters it out.
- `400` `K9O_VALIDATION_ERROR` with `classification must be one of no_action, review, stor_candidate`: use one of the three.

**Next.** Task 3.

## 3. Review an alert

**Goal.** Record a review classification and an officer note on an approved alert.

**Before you start.** Task 2 is done. You hold `PROJECT_EDITOR` and have an `alert_ref`.

**Steps.**

1. Run `snippets/illustrative/review-an-alert.sh` (curl twin: `snippets/illustrative/review-an-alert.sh`) with `<alert-ref>` replaced.

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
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
```

2. Read the response. It has the fields of the alert as it is now, plus `review` with the proposed `classification`, `status` and `proposal_id`. The fields are in the [API reference](api-reference.md#post-alertsalert-refreview).

3. An admin approves the proposal.

**Check.** `review.status` is `queued`. After approval, `GET /alerts` shows the new `classification`.

**When it goes wrong.**

- `404` `TRADE_SURVEILLANCE_AGENT_ALERT_NOT_FOUND`: no approved alert has that reference. Approve the alert proposal first, or correct the reference.
- `400` `classification must be one of no_action, review, stor_candidate`: use one of the three.

**Next.** Task 4.

## 4. Draft a STOR and propose its filing

**Goal.** Draft a suspicious transaction and order report for an alert and queue the filing.

**Before you start.** Task 2 is done and the alert is approved. The alert records its regulatory regime, so the body needs only the reference.

**Steps.**

1. Run `snippets/illustrative/draft-a-stor.sh` (curl twin: `snippets/illustrative/draft-a-stor.sh`) with `<alert-ref>` replaced.

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api"
curl -sS -X POST "$BASE/stor/draft" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "alert_ref": "<alert-ref>"
}'
```

The response has `stor_ref`, `alert_ref`, `narrative`, the cited order and execution ids, `status` (`draft`) and `proposal`. The narrative is the model's text. It must name at least one of the cited order ids and one of the cited execution ids.

2. An admin approves the draft. `snippets/illustrative/list-stors.sh` (curl twin: `snippets/illustrative/list-stors.sh`) lists STORs; it filters on `status=filing_pending`, so change the query to `status=draft` to see the draft.
3. An officer reviews the narrative and runs `snippets/illustrative/file-a-stor.sh` (curl twin: `snippets/illustrative/file-a-stor.sh`) with `<stor-ref>` replaced by the `stor_ref`.

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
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
```

The filing call answers `202` with `status` `queued` and a `pending_change_id`. The filing is only proposed at this point.

4. An admin decides the filing proposal in the platform approval queue. Only then does `GET /stor?status=filing_pending` return it with `status` `filing_pending`.

**Check.** The draft response lists cited ids and status `draft`. The filing response is `202` `queued`, never `filed`. After the second approval the list shows `filing_pending`. Nothing has been sent to a regulator: transmit the report through your own channel.

**When it goes wrong.**

- `422` `TRADE_SURVEILLANCE_AGENT_PROVENANCE_VIOLATION`: either the model text named none of the source ids (`The STOR narrative did not cite its source orders and executions.`) or the alert has no ids to cite (`The alert has no source order or execution IDs to cite; pass cited_order_ids or cited_execution_ids.`). Draft again, or pass the ids.
- `412` `TRADE_SURVEILLANCE_AGENT_REG_REGIME_NOT_SET`: the alert records no regime and the `reg_regime` install setting is `not_set`. Set it; a request cannot carry it.
- `409` `TRADE_SURVEILLANCE_AGENT_STOR_ALREADY_FILED`: the STOR is already `filing_pending` or `filed`.
- `409` `TRADE_SURVEILLANCE_AGENT_STOR_ALREADY_WITHDRAWN`: the draft was withdrawn; draft it again before proposing a filing.
- `404` `TRADE_SURVEILLANCE_AGENT_STOR_NOT_FOUND` on filing: the draft is not approved yet.
- `400` `officer_signature must be a string of 1 to 256 characters`: send both officer fields.

**Next.** Task 5.

## 5. Open and close a case

**Goal.** Open a case for an alert and record its outcome.

**Before you start.** You hold `PROJECT_EDITOR` and have an `alert_ref`.

**Steps.**

1. Run `snippets/illustrative/open-a-case.sh` (curl twin: `snippets/illustrative/open-a-case.sh`) with `<alert-ref>` replaced.

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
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
```

2. An admin approves the case proposal.
3. Run `snippets/illustrative/close-a-case.sh` (curl twin: `snippets/illustrative/close-a-case.sh`) with `<case-ref>` replaced. Use the outcome `escalated_to_counsel` to escalate; any other outcome closes the case.

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api"
curl -sS -X POST "$BASE/cases/<case-ref>/close" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "outcome": "stor_filed",
  "officer_note": "STOR filing approved."
}'
```

The response shows the case as it is now (`open`) and the proposed state in `proposed` (`status`, `closed_at`, `outcome`).

4. An admin approves the close. `snippets/illustrative/list-cases.sh` (curl twin: `snippets/illustrative/list-cases.sh`) then lists closed cases.

**Check.** After the second approval the case has `status: closed` (or `escalated`) with `closed_at` and `outcome`.

**When it goes wrong.**

- `404` `TRADE_SURVEILLANCE_AGENT_CASE_NOT_FOUND`: the case is not approved yet, or the reference is wrong.
- `409` `TRADE_SURVEILLANCE_AGENT_CASE_ALREADY_CLOSED`: the approved case is already `closed` or `escalated`.
- `400` `outcome must be one of stor_filed, no_action, escalated_to_counsel, false_positive`: use one of the four.

**Next.** Task 6.

## 6. Read the run history

**Goal.** List the runs that were approved.

**Before you start.** You hold `PROJECT_VIEWER`. A run proposal from task 1 is approved.

**Steps.**

1. Run `snippets/illustrative/list-runs.sh` (curl twin: `snippets/illustrative/list-runs.sh`).

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api"
curl -sS -X GET "$BASE/runs?limit=50" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
```

**Check.** `alert_count` counts every alert the run found, including those below 70 that are not in `GET /alerts`.

**When it goes wrong.**

- `400` `limit must be an integer from 1 to 500`: use a value in range.
- An empty list: the run proposal is not approved yet.

**Next.** Task 7.

## 7. Erase the records of an account

**Goal.** Remove one account from the approved records and the SQL table rows that name it.

**Before you start.** You hold `PROJECT_ADMIN`. You know the account id. A proposal still waiting for approval is not removed; approve or reject it first.

**Steps.**

1. Run `snippets/illustrative/erase-account-records.sh` (curl twin: `snippets/illustrative/erase-account-records.sh`).

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/trade-surveillance-agent/api"
curl -sS -X DELETE "$BASE/accounts/acc-1/records" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
```

2. Run it again to confirm.

**Check.** The first call answers `account_id`, a `deleted` object with the counts for `alerts`, `stor_drafts` and `cases`, a `stripped` object with the shared records that lost the account, `kept.stor_drafts` with the STOR drafts left unchanged (filed, waiting to be filed, or not yet past their `retain_until`), and `pending_approval`. Alerts and cases that list other accounts stay without this account; the strip in a collection is a proposal, so approve it in Approvals and the account leaves the record. The SQL table rows change at once. A filed STOR draft is never changed or deleted, and neither is any draft before its `retain_until` (5 years after it was created unless lengthened). To make a draft that was never filed erasable, withdraw it with `POST /stor/<stor-ref>/withdraw` (a proposal an admin approves); it is removed by a later erase once its `retain_until` has passed. A `filed` or `filing_pending` draft cannot be withdrawn. Run records stay.

**When the platform erases a subject.** The platform calls the agent's erasure hook, `POST /erasure`, which no operator can call. The records are keyed by the caller's own account ids, so the platform cannot match them to the subject. The hook deletes nothing and answers `outcome.deleted: 0` and `outcome.not_found: 1`. The receipt therefore shows `not_found`: erase the records with this task, once for each account id that belongs to the subject.

**When it goes wrong.**

- `409` `TRADE_SURVEILLANCE_AGENT_ERASE_QUEUED`: a project approval policy queued a delete. Nothing was deleted by that step and the erasure is not complete. Approve the queued change or lift the policy, then call again.
- `502` `TRADE_SURVEILLANCE_AGENT_ERASE_FAILED`: a read or delete failed part-way. Call again; records already removed stay removed.

**Next.** [api-reference.md](api-reference.md) lists every route, record and error.
