# DRAGONFLY-II · Owner acceptance and first-flight closeout · `dragonfly-nfa` v0.1.0

**Directive:** DRAGONFLY-II-DN-01-V01 · **Campaign:** dragonfly-nfa-v01 · **Date:** 2026-12-06
**Record type:** the single documentary acceptance record the owner authorized. It records decisions and verifies identities. It runs no measurement and no qualification.
**Accepted disposition:** `DRAGONFLY_II_PRODUCTION_QUALIFIED_SCOPED`

## 1. Owner decision

The owner accepted `DRAGONFLY_II_PRODUCTION_QUALIFIED_SCOPED` for `dragonfly-nfa` 0.1.0. The terminal disposition's `owner_decision_pending` field is resolved by this record. The disposition file itself is not edited, because its registered hash is evidence.

## 2. Preserved identities

Each identity below was checked against git at closeout.

| Item | Identity |
|---|---|
| Implementation commit | `9139f07e7082830b24757995ac8dc0bf0237a4d5` |
| Local annotated tag `dragonfly-ii-v0.1.0` | tag object `9f98b4e17e8f1764d8fff1ec8877c23031a839d9`; resolves to `9139f07e` |
| Release records commit | `06e8f443f92ca9edcc8adfe0d53bbea3ef6782f2` |
| Frozen contract commit | `bb9021c919a0663340126ba9d836b71eb805e197` |
| Source manifest (19 files) | `b01658df4bc841bd89706fc922f4651dc8db93bec96031ffd8568dbd6539cb4f` |
| Crate package (15 files) | `3e27c7a06e436a921c09b321c6f13301342130eb5abc74703f34c0ec232a7fdf` |
| Source archive of record | `b471dec663659d1b6a0a289efbd15cf34bd853e95b4d88132145eb5eda0401bb` |
| `rust/dragonfly/Cargo.lock` | `0e93973509245a4bec131533a0344b5aaa66fc3f644d0d4e5b3489522aa04583` |

All successful, failed and superseded experimental evidence is preserved. That includes screen A1 (failed), clean-export attempt 01 (failed), and clean-export attempt 02 and screen A2 (succeeded).

## 3. Resolution of the contract departures

The owner resolved each departure listed in the qualification report, section 5, as follows.

| # | Departure | Owner resolution |
|---|---|---|
| 1 | Oracle location: `src/oracle.rs` under `cfg(test)`, not `tests/` | Accepted. Its independence from the production compiler and executor is the governing responsibility. |
| 2 | Normalization and generation recorded on the result buffer, not on each match | Accepted. Consumers extracting individual matches must preserve their originating source and generation associations. |
| 3 | PF-5 (Discovery Virus comparison) not exercised | Accepted as unexercised. No relative performance claim against Discovery Virus is authorized. |
| 4 | Common-anchor limitation, about 0.47 M prepared tokens/s | Accepted. Preserved as a future optimization opportunity. |
| 5 | Clean-export procedure | Accepted. Requires the tracked sibling `rust/incremental-fst` and a byte-preserving LF export (`git archive` with `core.autocrlf=false`). |
| 6 | Dragonfly I concurrency test (60 seconds, `#[ignore]`) | Accepted. It remains ignored during this qualification. |
| 7 | Review classification | Retained: exploratory, AI-only. No human adjudication is claimed. |

## 4. Predecessor paperwork

### 4.1 Dragonfly I DA-06 acceptance record

- The record `experiments/dragonfly-aho-v01/reports/DRAGONFLY-I-FIRST-FLIGHT-ACCEPTANCE-v01.md` (sha256 `feeb82de81ea82bcb9037d127f295cd1cd958b145547d089d8de901b772c14eb`, 7,283 bytes) and its Library manifest are committed by explicit path at `673325c7e4d66ee973ed5d75aac448a72af86551`. The file is unchanged.
- Its Library run `research:run:dragonfly-aho-v01:da06-owner-acceptance-v01:a001` was registered earlier with status `succeeded`. It is not altered.

### 4.2 `da06-qualification-record-v01`: superseded submission

Library readback at closeout:

| Run | Status | Artifacts | Linkage |
|---|---|---|---|
| `research:run:dragonfly-aho-v01:da06-qualification-record-v01:a001` | `planned` (history: `planned`) | 0 | `retried_by` a002 |
| `research:run:dragonfly-aho-v01:da06-qualification-record-v01:a002` | `succeeded` (history: `planned`, `succeeded`) | 11 | `retry_of` a001 |

- The first submission was refused with `INVALID_ARGUMENT`. A later submission under the same key returned `CONFLICT`. The successful submission is the linked retry a002.
- **a001 was superseded by the successful retry a002. It is preserved as it stands in `planned`, with no artifacts.** No terminal execution status is assigned to it, and nothing in its registration is overwritten. This record makes no claim that a001 completed or failed.
- The relationship is carried by the Library's own `retry_of` and `retried_by` links.

## 5. Closeout

- No additional performance measurements were made. No qualification was repeated. No source change was made to reconcile documentary wording.
- No tag was moved. There was no remote push, public publication or downstream deployment.
- Both completed Dragonfly eyes are preserved as protected predecessors:
  - Dragonfly I: `DRAGONFLY_I_PRODUCTION_QUALIFIED_SCOPED`, tag `dragonfly-i-v0.1.0`, commit `4906b5a56aea0cbe99c1bc709138aad7d74a823b`, tag object `876f3ddc65565a14bb0e04157624eef339e5dd74`. Verified unchanged at closeout.
  - Dragonfly II: release commit `9139f07e`, tag `dragonfly-ii-v0.1.0`, records commit `06e8f443`.
- Double Wing remains deferred until the third eye is complete.

The owner's closing line for this closeout: **DRAGONFLY II · FIRST FLIGHT CLOSED.**
