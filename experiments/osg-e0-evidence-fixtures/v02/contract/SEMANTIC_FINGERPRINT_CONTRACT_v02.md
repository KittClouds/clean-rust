# OSG-E0 v02 evidence contract: semantic fingerprint and ingest rules

Version: `v02`. Status: pre-registered with the v02 fixtures, before the first v02 checker run. Implemented in `../checker/`, **outside** `osg_engine`. The engine is unchanged and is not authorised for production use by this contract.

Source of the rulings: a peer session's message relaying owner rulings (a)–(d). I have not verified them against an owner record. Where a ruling left a choice open, I recorded the choice below as an interpretation for owner confirmation.

## 1. Raw content digest (ruling d)

- `raw_content_digest = BLAKE3(raw span bytes)`, computed over the span exactly as ingested.
- Raw digests are never normalised or replaced. They are stored in the record's `content_digest`. (The v01 checker stored a digest of the normalised span there; v02 changes that deliberately.)
- Two raw digests are equal iff the raw span bytes are equal.

## 2. Semantic fingerprint `sfc-v02` (ruling d)

Canonical string, fields in this fixed order, separated by `|`:

```
sfc-v02|span=<N(span)>|pol=<Support|Refute>|epi=<ObservedConfirmed|Untested|Hypothetical|Conditional>|from=<u64>|until=<u64|none>
```

- `N(s)`: split on Unicode whitespace, join with one space, strip one trailing `.`, trim trailing whitespace.
- Fingerprint: `sfc-v02:` followed by the lowercase hex of `BLAKE3(canonical string)`.
- **Included:** the normalised claim span, polarity, epistemic status, and the applicable window (`from`, `until`). These describe what is claimed and when.
- **Excluded, on purpose:**
  - identifiers (evidence, proposition, source, provider, origin, dependence group, scope), so the fingerprint is rename-invariant;
  - the raw digest;
  - lifecycle, integrity, and authority class, because they are status or attribution, not claim content;
  - ancestry and supersession declarations.
- Attribution (source, provider, origin) and scope are compared by the classification rules in §4, not by the fingerprint.
- Any change to the field set, to `N`, or to the version string requires `sfc-v03`. Versions are never mixed.
- Test vectors are emitted by the checker to `../receipts/SFC-V02-TEST-VECTORS.json`.

## 3. Evidence-ID reuse (ruling b)

An **ingest event** is a record plus an optional supersession declaration (`supersedes: <evidence_id>`). Two events are **identical** iff every field is equal, including the raw span. Identity of bytes is the test. Normalisation does not make two events identical.

For each evidence ID:

1. **Only identical events** (one distinct content, n occurrences): admit one copy. The other n−1 occurrences are idempotent replays. Outcome counts: `(admitted=1, idempotent=n−1, quarantined=0, rejected=0)`.
2. **Two or more distinct contents:** the ID is in **collision**. Quarantine **all** events with that ID, including identical copies. Outcome counts: `(0, 0, n, 0)`. A collision diagnostic is preserved for each distinct content: raw digest, fingerprint, polarity, epistemic status, proposition, source, revision, declared supersession, occurrence count.

   *Interpretation:* I chose quarantine-both rather than first-writer-wins. First-writer-wins makes the admitted set depend on arrival order, which breaks the invariance requirement under record reordering. Quarantine-both does not.

3. **Explicit supersession** is the only way one ID replaces another. An event `R` with `supersedes = O` is valid iff all of these hold. Validity is decided on the whole ingest set, not in arrival order:
   - `O` is a candidate in state (1) above, not a collision;
   - `R` is not the same ID as `O`;
   - `R.source_revision > O.source_revision`;
   - `O` declares no supersession of its own. Single-level only; chains are rejected with `target_declares_supersession_unsupported_chain`;
   - `O` is claimed by exactly one valid declarer. If two valid declarers claim it, both are rejected with `ambiguous_target`.

   Valid: `O` gets lifecycle `Superseded`, and the pair is logged as `R>O`. History is kept. `Superseded` is sticky: an identical replay of `O` does not restore it.

   Invalid declarations reject `R` (count `rejected`) with the reason logged. Reasons: `target_absent_or_quarantined`, `not_newer_revision`, `self_supersession`, `target_declares_supersession_unsupported_chain`, `ambiguous_target`.

Replaying an identical event never changes the outcome. Reordering the ingest stream never changes the multiset of counts, the collision set, or the supersession log.

## 4. Factual contradiction versus qualified opposition (ruling a)

Definitions for evaluation time `t` and active scope `S`:

- **In force:** lifecycle `Active`, integrity `Verified`, scope `S`, `from ≤ t`, and `t ≤ until` when `until` is set. The upper bound is inclusive.
- **Asserted:** epistemic status `ObservedConfirmed`. **Qualified:** `Hypothetical`, `Conditional`, or `Untested`.

For each anchor (proposition), each pair of in-force admitted records with **opposite polarity** is classified:

| Both asserted? | Class | Effect |
|---|---|---|
| yes | **FACTUAL_CONTRADICTION** | anchor is flagged as a factual contradiction |
| no (at least one qualified) | **QUALIFIED_OPPOSITION** | reported separately; never a factual flag; counted in `qualified_pair_count` |

- Same-polarity pairs have no opposition class.
- Attribution (source, provider, origin, authority class) never changes the class.
- A record that is not in force is not classified. Its exclusion is an existing engine behaviour and is not reclassified.
- Cross-check: the contract's factual set must equal the set of anchors the unchanged engine marks `Conflicted`, because the engine's applicability test implements the same rule. The checker treats any disagreement as a failure.

## 5. Witness selection by declared priority (ruling c)

- The goal declares an integer `priority` per path (lower is preferred). Priorities are declared inputs. They are never derived from identifier strings.
- Let `S` be the set of paths the engine reports as satisfied, in role space.
- If the transition authority is not Active, or `S` is empty, the disposition is `NONE`.
- If any path in `S` has no declared priority, the disposition is `ESCALATE_UNDECLARED_PRIORITY`.
- Otherwise take the minimum declared priority among `S`.
  - If exactly one path has it: `EXECUTE_FIXTURE:<path>`.
  - If several do: `AMBIGUOUS_WITNESS:[<paths>]`. The set is reported; no witness is chosen.

*Interpretation:* a tie is escalated, not broken by fingerprint or by identifier. A fingerprint tie-break would be a further owner decision.

The engine's own `check_immediate_execution` still picks the first satisfied path in identifier order. This contract does not change that code. v02 reports both results, so the gap stays visible.

## 6. Scope and versioning

- This contract is applied as a gate and selector around the unchanged engine. Nothing here is a production integration.
- v01 fixtures, expectations, and receipts are preserved unchanged. Where a v01 expectation conflicts with a ruling (for example CON-08/09/10 expected a factual flag), v02 supersedes it, and the v01 record stays as it was.
