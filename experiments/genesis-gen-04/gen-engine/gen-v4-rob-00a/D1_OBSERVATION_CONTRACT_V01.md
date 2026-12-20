# ROB-00A · D1 Observation contract (V01)

**Parent:** W1-H (V3-AB continuous admission, K_R 24, Original delivery), frozen. **Engine diff:** read-only accessors only (listed in §4). No retrieval mathematics changed.
**Harness:** `gen-engine-scale-w1/src/bin/rob00a_census.rs`. Parity gate passed on S01 (40 queries, 0 mismatches) and P2 (192 queries, 0 mismatches). Golden verifier `gen-golden verify`: 7,120 checked, 0 mismatches.

## 1. Pre-registered ladder vs what the engine exports

| Level (pre-reg) | Pre-registered content | Exported by W1-H read-only accessors | Realised in census |
|---|---|---|---|
| V0 | Lexical accessibility; prepared query representation | Yes (touched, coverage); query side is harness-computed | Yes |
| V1 | Acquisition features; winner identities; qualities; scores; coverage; rarity | Yes (scores, tiers, per-group winner strengths, admission coverage, eligible inventory order) | Yes, with caveat §3 |
| V2 | Structural features; winning positions; field and segment observations | **Not exported.** Positional structures exist in the index (`pos_store.rs`) but no accessor exposes them to the census. | **No** |
| V3 | Additional indexed occurrences, nonwinning terms, auxiliary namespaces | **Not exported.** | **No** |
| V4 | Source context; explicit identity bindings; headings; scope; metadata | **Not exported.** Only a corpus label (`source_type`) is available. | **As realised only:** V1 + `source_type` (labelled "V4 (as realised)") |
| V5 | Evaluator-only source-sufficiency oracle | **Not present.** No sufficiency labels exist in S01 or P2. | **No** |

Consequence: H2 (V1→V2), H3 (V2→V4 with source-backed observations), and H4 (V5 underdetermination) **cannot be tested** with the exported surface. They are recorded as untestable, not as rejected (see D6).

## 2. Observation keys used in the census (`analysis/quotient_census.py`, `key_of`)

Keys exclude query ids, passage ids, document ids and world ids (checked by control C-ID, MEASUREMENT_DEFINITIONS_V01 §7).

- **V0** = `(query_tokens, group_count, touched, coverage_bits if touched else NA)`
  - `query_tokens` is a **harness-computed whitespace token count** of the query text, not an engine observation. Sensitivity variant V0N removes it (see `raw/hypothesis_checks.json`).
- **V1** = V0 + `(scored, tier, score_bits, strength_bits, inventory_rank)` with NA where not computed.
  - `strength_bits` = per-group winner strengths (f32 bit patterns).
  - `inventory_rank` = position in the eligible inventory under the admission comparator (pre-truncation), NA if the passage is not in the inventory.
- **V1X** (legacy, superseded, comparison only) = V1 + `(in_menu, selected, delivered)`. **These three are retrieval outputs, not observations.** An earlier draft of the census included them in V1; that is withdrawn. V1X is reported only to show the effect of the correction.
- **V4 (as realised)** = V1 + `source_type`.

## 3. Caveat on V1: it already contains order-sensitive structure

Direct evidence (P2, family 2 "directionality", world `P2-F2-W01`, query Q1 "Which service does Sarn call during deployment?"):

| Passage | Text | coverage_bits | score_bits | strength_bits |
|---|---|---|---|---|
| 0 | "Sarn calls Pell during every deployment." | 1059605338 | 4613227465010053120 | [0,0,0,1061087555,1058585244,1061087555,1061087555] |
| 1 | "Pell calls Sarn during every deployment." | 1059605338 | 4613174623490539520 | [0,0,0,1061087555,1058585244,1061087555,1061087555] |

The two passages have the same bag of words, the same coverage and the same strength vector, but **different score bits**. The exported score is sensitive to word order, so V1 already separates a role reversal. Therefore V1 is not "V2-free", and the pre-registered V1/V2 separation is not realised by the exported fields. The census reports this as a ladder finding, not as a V2 result.

## 4. Read-only exporters used (engine side)

All take `&self` and a read-only scratch or workspace reference. None mutates retrieval state.

| Accessor | File:line | Exposes |
|---|---|---|
| `QueryWorkspace::candidate_tiers_into` | `gen-engine-scale-w1/src/pipeline.rs:449` | ext id, score (f64), tier (u8) for scored pool |
| `QueryWorkspace::pool_features_into` | `src/pipeline.rs:469` | ext id, score, per-group winner strengths (f32) |
| `QueryWorkspace::touched_coverage_into` | `src/pipeline.rs:485` (delegates to `direct_runtime.rs:4497`) | ext id, admission coverage (f32) for touched documents |
| `QueryWorkspace::group_count` | `src/pipeline.rs:492` | query concept-group count |
| `QueryWorkspace::menu_ids` | `src/pipeline.rs:672` | menu ids (**retrieval output**) |
| `QueryWorkspace::packed_ids` | `src/pipeline.rs:162`, `:676` | delivered ids (**retrieval output**) |
| `GenEngine::v3_inventory_into` | `src/pipeline.rs:277` → `direct_runtime.rs:4397` | ranked eligible inventory (ext ids), complete and pre-truncation; sorts a copy only |
| `GenEngine::v3_selected_into` | `src/pipeline.rs:281` → `direct_runtime.rs:4417` | V3 adaptive selection (**retrieval output**) |

Census harness: `rob00a_census.rs:45–80` (`run_query`) calls only these accessors and the public `acquire_score`, `select_menu`, `pack`. The census path (`observe = true`) and the parity path (`observe = false`) run the same retrieval calls; parity compares menus and delivered sets exactly.

**Audit limitation:** the file-and-line audit above covers the exported surface. I did not complete a line-level *stored/consumed* audit of the internal positional structures (`pos_store.rs`, `DensePos`). Those fields are not exported, so under the pre-registered rule (§5, "invisible to the census") they are excluded from the contract. The consumed/stored classification for them is therefore **not claimed**.

## 5. Field audit table (exported observation fields)

The "Consumed" and "Stored" columns are taken from the accessor doc comments and from the accessor bodies. They were not independently traced through every retrieval step, so they are stated as read from source comments, not as verified dataflow.

| Field | Exported (cite) | Consumed by retrieval | Stored | In V-level |
|---|---|---|---|---|
| query_tokens | harness (`rob00a_census.rs:115`) | n/a (harness) | n/a | V0 (harness, see §2) |
| group_count | `pipeline.rs:492` | yes (menu selection and packing, per accessor doc) | yes | V0 |
| touched / coverage_bits | `pipeline.rs:485`, `direct_runtime.rs:4497` | admission (coverage) | yes | V0 |
| scored / tier / score_bits | `pipeline.rs:449` | scoring and tier backfill | yes | V1 |
| strength_bits | `pipeline.rs:469` | winner-state scoring | yes | V1 |
| inventory_rank | `direct_runtime.rs:4397` | admission order (pre-truncation) | sorted copy only | V1 |
| in_menu, selected, delivered | `pipeline.rs:672`, `:676`, `direct_runtime.rs:4417` | outputs | outputs | **not in any observation key** (V1X comparison only) |
| source_type | harness (world file) | n/a | corpus label | V4 (as realised) |

## 6. Missing observations

`NA` is written literally for any field not computed (`touched == False` removes coverage; `scored == False` removes tier/score; `inventory_rank` is NA when absent from the inventory). NA is a value in a key, never a zero. Availability per field is reported with each census (`observation_availability` in the summaries).

## 7. Versioning

Any change to this contract after a census is a new version (V02) with a new census run. No prior census is overwritten.
