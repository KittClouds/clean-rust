# Gate 4 — fresh open-Library evaluation protocol (V01)

**Status:** `PREPARED — NOT EXECUTED`. This protocol was written and frozen **before** any GEN-ACQ v02 measurement, independently of v02 outcomes. Execution requires the owner's authorization (§8). No GEN-ACQ policy may be tuned on Gate 4 outcomes.

## 1. Purpose

Gate 4 measures GEN-ACQ against matched lexical baselines on material that GEN-ACQ development never used. It is the first evaluation that can speak to transfer beyond NEON S01. A single fresh evaluation is still developmental-grade evidence, not production qualification.

## 2. Corpus (frozen)

- **File:** `gate4_corpus_v01.json` (NEON S01 schema), 183 excerpts from 48 workspace Markdown files in 36 experiment directories.
- **Manifest:** `GATE4_CORPUS_MANIFEST_V01.json` records every rule and the corpus file's SHA-256 (`4d4699c4…`; the manifest holds the full value).
- **Builder:** `build_gate4_corpus.py`. It is deterministic (fixed seed), append-only, and prints counts and hashes only.
- **Exclusions:**
  - every NEON S01 origin directory;
  - all `experiments/genesis-gen-*` and `experiments/neon-standalone` material;
  - paths or text carrying protected, custody, sealed, held-out, confirmatory, prospective or credential vocabulary;
  - credential-like patterns.
- **Revision families:** four are seeded so revision-sensitive questions are possible.
- **Exposure:** the GEN-ACQ developer did not read excerpt text. The material is fresh to GEN-ACQ development. It is **not** guaranteed unseen by every agent or person in the workspace; report it as "fresh to development", not "blind".
- **Source authorization:** owner confirmation is still required that these workspace excerpts count as *authorized open-Library material* (manifest status `AWAITING_OWNER_SOURCE_AUTHORIZATION`). If the owner prefers Library-hosted documents instead, rebuild under a new versioned manifest. Never edit V01.

## 3. Questions (to be authored; not yet written)

**Authors** must not have seen any GEN-ACQ, QPS, GEN or FTS5 output on this corpus. The GEN-ACQ developer must not author or judge, because they designed the operators under test.

**Quota:** 48 questions, frozen before any system is run.

| Category | n | Construction rule |
|---|---:|---|
| Answerable | 12 | Directly answered by one or more excerpts, natural phrasing, with lexical overlap allowed but not required |
| Corpus-absent | 8 | Plausible for this workspace, but no excerpt answers it. Authors must confirm absence; exhaustive judgment will verify it (every pair graded 0). |
| Ambiguous | 6 | Underspecified entity, version or scope, where several excerpts are partially responsive. The intended reading is recorded. |
| Complementary | 8 | A complete answer needs two or more excerpts. `required_components` are recorded as in S01. |
| Directional | 6 | Role or direction matters (A gates B vs B gates A, producer vs consumer), with a reversed-role distractor present where the corpus allows |
| Revision-sensitive | 8 | Answer differs between versions of a seeded revision family. The question names the version or time ("current", "V02", "after the amendment"). |

**Constraints:**

- Each question stores `query_id`, `primary_stratum`, `query_text`, `requested_operation` and, where relevant, `intended_reading` and `required_components`.
- No question may quote a whole excerpt verbatim. Identifiers may appear as written in the corpus or in another natural notation, which must be recorded.
- **Observability label**, frozen with the question: `lexically_observable`, `low_overlap`, `zero_overlap` or `corpus_absent`.

## 4. Judgments (exhaustive, frozen before evaluation)

- **Coverage:** every question × excerpt pair (48 × 183 = 8,784) is graded with the NEON S01 rubric (`experiments/neon-standalone/instrument/s01_annotation_rubric.md`): grades 0–3 plus relation tags.
- **Revision rule:** an excerpt from the wrong version is tagged `scope_difference`, or `contradiction` where it conflicts.
- **Ambiguity rule:** grade against the recorded intended reading. Other readings are tagged `scope_difference`.
- **Corpus-absent rule:** every pair must be 0. Any non-zero grade reclassifies the question before freeze.
- **Review:** two independent annotators, blind to system outputs, each produce raw files. Disagreements are adjudicated and logged as in S01.
- **AI annotators:** permitted. They must run in separate sessions with no access to GEN-ACQ code, results or this flight's reports. They are labelled `AI-annotated`, and the result must not be described as human-adjudicated unless a human did adjudicate.
- **Freeze:** `freeze_gate4.py` validates completeness, writes `GATE4_FREEZE_RECEIPT_V01.json` with corpus, question, raw-annotation and qrels hashes, and refuses to overwrite.

## 5. Systems (matched inputs and resources)

All systems run on the same 183 excerpts and 48 questions, on one host, in one process session, with identical top-24 depth, a 24-item / 32 KiB delivery budget, and warm-cache timing (median of 11 sweeps).

| System | Configuration |
|---|---|
| SQLite FTS5 | OR-prefix query, `bm25(2.0, 1.0)`, same as the S01 bench |
| Canonical Phoenix QPS V2.01 | Same field configuration as the S01 bench |
| GEN (frozen) | `FrozenProfile::Gen` |
| GEN-ACQ | The composite the owner authorizes after the v02 decision (default: `GEN-ACQ-v02`), plus its `+META` variant |
| Scoped hybrid retrieval | Only if an endpoint accepting a corpus scope exists at execution time. The global-corpus hybrid service is excluded, as in ARMORFORGE. |

No system receives question-specific configuration. Neural inference and external retrieval stay outside every GEN-ACQ arm.

## 6. Metrics (fixed now)

**Per system, overall and per category:**

- Recall@10 and nDCG@10 (macro);
- hit@10;
- returned top-10 slots (the actual denominator);
- relevant precision over returned slots;
- grade-0 count;
- `unrelated`-tag count and proportion (the `unrelated` tag is not all non-relevance);
- complete component delivery for complementary questions;
- rank-1 role-reversal errors on directional questions;
- version-correct rank-1 on revision questions;
- Tier-2 provenance counts;
- warm p50/p95 latency;
- index bytes;
- allocation per query.

**Corpus-absent questions,** reported separately and excluded from recall and nDCG macros:

- non-empty menus;
- mean top-1 score;
- Tier-2 entries;
- whether any grade > 0 was returned (it never can be, by construction).

Bootstrap 95% CIs (10,000 resamples, query-level) are reported for paired differences GEN-ACQ − GEN and GEN-ACQ − FTS5. No significance threshold is used as a verdict. Results are descriptive.

## 7. Independence and stop rules

- No GEN-ACQ parameter, policy, arm or scoring rule may change after this protocol's hash is recorded. A change would need a new versioned protocol and a *different* fresh set.
- Gate 4 is scored once. Re-runs are allowed only for operational failure, are recorded as separate attempts, and must reproduce identical rankings.
- Gate 4 outcomes cannot trigger a tuning cycle on Gate 4 material.

## 8. Execution preconditions (all required)

1. Owner authorization recorded (`GATE4_OWNER_AUTHORIZATION.json`, written by the owner, never by an agent). It must name the GEN-ACQ composite to be evaluated.
2. Owner confirmation of corpus source authorization (§2).
3. `GATE4_FREEZE_RECEIPT_V01.json` present, with hashes matching the files.
4. The protocol hash and the GEN-ACQ composite source hashes recorded in the run receipt.
