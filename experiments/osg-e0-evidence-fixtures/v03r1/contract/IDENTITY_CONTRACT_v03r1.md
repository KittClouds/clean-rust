# OSG-E0 v03r1 evidence contract: identity, rendering equivalence, and explicit transitions

Version: `v03r1`. Status: pre-registered with the v03r1 fixtures before the first v03r1 checker run. Implemented in `../checker/`, outside `osg_engine`. The engine is unchanged. This contract does not authorise production use.

## 0. What changed from v03, and why

v03 (`../../v03/contract/IDENTITY_CONTRACT_v03.md`) is unchanged and remains as registered. v03r1 applies one owner ruling to it:

- **Owner ruling (recorded as "Exclude observed_at (recommended)"):** `observed_at` is removed from the identity key. It is kept in the audit.

Everything else is carried over from v03 without change: the rendering contract RE-v03, the explicit transitions, the order-free quarantine, the raw digests, and the audit of raw digests. The engine and the other fields are unchanged.

## 1. Rendering-equivalence contract RE-v03 (unchanged from v03)

`render3(span)`:

1. Split on Unicode whitespace and join with one ASCII space.
2. If the result ends with a single full stop `.` that is not part of a `..` run, remove that final `.` and trim trailing whitespace.
3. Nothing else is changed.

Only the terminal full stop is rendering-only. All other punctuation is meaningful. Abbreviations are not special-cased.

## 2. Identity-bearing fields (amended)

Two ingest records sharing an evidence ID are **replays** only if every identity-bearing field agrees. Identity-bearing fields are every field of the record except four:

- the raw span text, which is compared through `render3` only;
- `content_digest`, which is derived from the raw span and kept for audit;
- `lifecycle_status`, which must be `Active` at ingest;
- **`observed_at`, which is excluded from identity by the owner ruling and kept for audit (§5).**

So identity covers: proposition, polarity, epistemic status (modality), applicable window `from`/`until` (temporal applicability), scope, source identity and revision (attribution), provider, origins, provenance ancestors, dependence groups (provenance), `ancestry_known`, evidence authority class (authority), integrity status (integrity), and provider-local features.

Set-valued fields (origins, ancestors, dependence groups) are compared as sets.

sfc-v02 alone never establishes replay. It is unchanged from v02 and is informational only.

## 3. Evidence-ID reuse (unchanged from v03)

For each evidence ID, over the valid record events (those that pass §4):

1. **All events agree on identity** (one identity class): a replay group of size n. Admit one copy and count n−1 idempotent replays. The admitted copy is the representative with the lexicographically least raw span. It is content-determined, so it is order-free.
2. **Two or more identity classes:** a genuine collision. Quarantine **all** valid events with that ID. A diagnostic is kept for each class, including its raw digests and its `observed_at` values.

Re-observation is now a replay. Two events with the same identity and different `observed_at` values are idempotent: one is admitted and the other counts as a replay. The `observed_at` values of the group are preserved in the audit.

Any difference in an identity-bearing field still makes a collision. The exclusion of `observed_at` does not weaken the other checks. Examples: different scope, provenance, attribution, authority, integrity, modality, temporal window, or meaningful punctuation.

## 4. Explicit state transitions (unchanged from v03)

- Records must arrive `Active`. A record carrying `Superseded` or `Withdrawn` is rejected as `implicit_lifecycle_change`.
- Transition events are separate stream items: `supersede(target, by)`, `withdraw(target)`, `revoke_authority`.
- Validity is set-based and order-free. Identical transitions collapse. Conflicting transitions on one target are all invalid (`ambiguous_transition`). An absent or quarantined target is invalid. `not_newer_revision`, `self_transition`, and `unsupported_chain` (single level only) are invalid.

## 5. Raw digests and audit

- `content_digest` on every admitted record is `BLAKE3(raw span bytes)`, never normalised.
- For each replay group the audit keeps: the distinct raw digests, the distinct `observed_at` values, and occurrence counts. It is recorded for integrity review. It is not part of the invariant outcome, because raw bytes and `observed_at` values are inputs that transforms may legitimately change.

## 6. Classification and selection (unchanged from v03)

- In force: lifecycle `Active`, integrity `Verified`, scope match, `from ≤ t ≤ until`.
- Factual contradiction: both asserted (`ObservedConfirmed`), opposite polarity, both in force. Qualified opposition: opposite polarity with at least one qualified record.
- Witness selection: minimum declared priority among satisfied paths. Ties are `AMBIGUOUS_WITNESS`. Undeclared priority is `ESCALATE_UNDECLARED_PRIORITY`.
- Authority `Revoked` or `Prohibited`: `BLOCKED_AUTHORITY`. Other non-Active: `NONE`.

## 7. Change log, v03 to v03r1

| Item | v03 | v03r1 |
|---|---|---|
| `observed_at` in identity key | included | **excluded** |
| `observed_at` in audit | not kept | **distinct values kept per replay group** |
| Re-observation under the same ID with the same content | collision | **idempotent replay** |
| Other identity fields, RE-v03, transitions, quarantine | as stated | unchanged |

## 8. Interpretations (for the record)

1. Excluding `observed_at` treats a re-observation of the same claim as the same evidence. This is what the owner chose.
2. The audit keeps the observed times, so an integrity review can still see when each copy was observed.
3. A re-observation that also changes scope, provenance, attribution, authority, integrity, modality, window, or punctuation is still a collision. The owner ruling removes only the timestamp.
