# ROB-00A · D7 Findings and ROB-00B handoff (V01)

**Status:** exploratory, single-run, unpromoted. Not human-adjudicated. Not independently verified. No canonical promotion, no deployment, no protected-set access (D2 manifest: `protected_sets_accessed = 0`).
**Parent:** W1-H, frozen. Engine diff limited to read-only accessors (D1 §4).
**Verification gates:** S01 parity 0/40 mismatches; P2 parity 0/192 mismatches; golden `gen-golden verify` 7,120 checked, 0 mismatches.

## 1. Findings

### 1.1 Observation census (D3)

**P2 — controlled counterfactual instrument (48 worlds, 6 families, 768 pairs; 312 relevant).**

| Level | Classes | Singleton mass | Conflicting classes | Conflicting-collision mass | In-sample ceiling | LOO class accuracy | Majority baseline | LOO gain | Calibration |
|---|---|---|---|---|---|---|---|---|---|
| V0 | 72 | 0.005 | 10 | 0.333 | 0.844 | 0.759 | 0.594 | +0.165 | calibrated |
| V1 | 101 | 0.009 | 0 | 0.000 | 1.000 | 0.999 | 0.594 | +0.405 | uncalibrated |
| V4 (as realised) | 101 | 0.009 | 0 | 0.000 | 1.000 | 0.999 | 0.594 | +0.405 | uncalibrated |

First failing boundary (relevant pairs): delivered 312/312.

**S01 — natural corpus (1 world, 150 passages, 40 queries, 6,000 pairs; 166 relevant, 2.8%).**

| Level | Classes | Singleton mass | Conflicting classes | Conflicting-collision mass | In-sample ceiling | LOO class accuracy | Majority baseline | LOO gain | Calibration |
|---|---|---|---|---|---|---|---|---|---|
| V0 | 896 | 0.089 | 40 | 0.369 | 0.991 | 0.972 | 0.972 | −0.0002 | uncalibrated (one-item margin) |
| V1 | 1,355 | 0.199 | 16 | 0.355 | 0.995 | 0.972 | 0.972 | 0.000 | calibrated |
| V4 (as realised) | 1,482 | 0.207 | 19 | 0.260 | 0.995 | 0.972 | 0.972 | −0.0002 | uncalibrated (one-item margin) |

First failing boundary (relevant pairs): delivered 130 (78%); touched_not_scored 21 (13%); not_accessible_lexically 15 (9%).
Observation availability: coverage 0.469; score 0.147; inventory_rank 0.194.

Grade distribution S01: 0: 5,834; 1: 88; 2: 38; 3: 40.

### 1.2 Defect controls (D5 calibration table)

- **C-ID (identifier substitution, passage order reversed):** partitions identical at V0, V1, V4 on both instruments. No identifier leakage detected in any exported key.
- **C-DEST (grade destruction, 100 seeded permutations within each query):** mean LOO gain ≤ 0 at all levels on both instruments. The LOO metric responds to label correspondence.
- **C-SHORT (unique-value injection):** detected at P2·V0 and S01·V1; not detected at P2·V1/V4 (ceiling already 1.0) and at S01·V0/V4 (LOO margin of one item).
- **Label-path checks (P2):** role reversal 24/24, negation scope 24/24, identity swap 24/24, cross-entity conjunction 8/8 with the intended grade difference.
- **C-PREM (withheld premise):** not implementable without a V5 oracle.

### 1.3 Hypothesis outcomes (D6)

| H | Status |
|---|---|
| H1 collapse | Supported (descriptive) on calibrated cells: P2·V0 and S01·V1. Out-of-sample gain on S01 is zero. |
| H2 positional | Parked: V2 not exported; V1 already contains order-sensitive scores. |
| H3 source-backed | Rejected as realised (source_type only; in-sample gain only). Source-backed test untested. |
| H4 underdetermination | Parked: no V5 oracle. |
| H5 fragmentation | Supported (descriptive): 24/24 meaning-preserving query variants split at every level; no retrieval harm observed on P2. |

### 1.4 Negative and null findings (reported at the same weight)

1. **S01 observations carry no out-of-sample label information beyond the base rate** (LOO gain 0.000 at V1). The 0.995 in-sample ceiling is an artefact of singleton classes.
2. **Order-sensitive scores already separate role reversals at V1.** The exported observation is not structure-free, so the V1/V2 distinction in the pre-registration is not realised.
3. **The V4 "as realised" reduces in-sample conflict mass (0.355 → 0.260) without any out-of-sample gain**, and the injection control reproduces that fall. The apparent gain is an artefact.
4. **The P2 instrument is too easy at V1** (LOO 0.999). Any V1 separation claim on P2 is withheld.
5. **No meaning-preserving split caused a delivery loss on P2.** This is a negative for the harm hypothesis, given the instrument.

## 2. Deviations from the pre-registration (D-series)

| ID | Deviation | Reason and effect |
|---|---|---|
| D-1 | **P3 (24 natural-source families) not constructed.** Only S01 (2 source types, 1 world) is natural-source material. | Gold labels for 24 families would need a stated labelling protocol and independent review. Single-annotator labels would be unvalidated. Not done in this flight. H1 under the pre-registered rule (P2 and P3) is therefore not decidable. |
| D-2 | **V2, V3 and V5 not exported. V4 realised as V1 + source_type.** | D1 §1. H2, H3 (as pre-registered), H4 are untestable. |
| D-3 | **Thresholds not applied.** | Owner directive 2026-12-03. Numbers reported; no verdict rests on a threshold. |
| D-4 | **Definitions were written after the S01 census was collected, and two changes followed a viewed result.** (a) Descriptive fields and the LOO ceiling were added after the S01 in-sample ceiling had been seen. (b) The V1 key originally included `in_menu`, `selected`, `delivered`. These are retrieval outputs, and their inclusion conditioned the key on the outcome. The key was corrected after P2 results were seen. The superseded key is kept as V1X for comparison. | Disclosed in `MEASUREMENT_DEFINITIONS_V01.md`. No threshold, population or label was changed. The S01 and P2 results were re-derived from the final script. |
| D-5 | **Engine-level C-SHORT perturbation was inert.** | Appending a unique token left every observation unchanged. The control was run as an analysis-level injection (D5). |
| D-6 | **C-DEST aggregated as the mean over 100 permutations.** | Fixed in `analysis/controls.py` before control results were viewed. |
| D-7 | **Inter-annotator agreement unavailable.** | One judgment per pair (D5 rank 8). |
| D-8 | **P2 is a lexical-template instrument.** Most families are not adversarially matched at the lexical level. | D5 rank 7. P2 results are reported with that limit. |
| D-9 | **Query token count is a harness-computed field.** | Sensitivity variant V0N gives the same H5 result (D6). |

## 3. Artefacts

- Inputs: `inputs/s01_*.json`, `inputs/p2_worlds.json`, `inputs/p2_judgments.json`, `inputs/p2_doc_order.json`.
- Generators and analysis: `instruments/p2_generate.py`, `analysis/quotient_census.py`, `analysis/controls.py`, `analysis/d_outputs.py`.
- Raw outputs: `raw/s01_census_rows.json`, `raw/p2_census_rows.json`, `raw/*_census_summary.json`, `raw/*_parity.json`, `raw/controls_p2.json`, `raw/controls_s01.json`, `raw/hypothesis_checks.json`, `raw/d2_manifest.json`, `raw/d4_counterfactual_ledger_p2.json` (768 rows).
- Contracts and ledgers: `MEASUREMENT_DEFINITIONS_V01.md`, `D1_OBSERVATION_CONTRACT_V01.md`, `D5_INFORMATION_DEFICIT_ATLAS_V01.md`, `D6_HYPOTHESIS_PRUNING_LEDGER_V01.md`.

## 4. ROB-00B handoff

The next flight should not start from V2 or V4. The exported surface cannot test them. Prerequisites, in order:

1. **Construct a harder controlled instrument.** Build P2 pairs that are lexically matched on bag of words but differ in gold label. Role reversal and identity swap are already matched; extend to negation, modality and conjunction with matched vocabulary. Without this, V1 claims are not testable.
2. **Export a read-only positional observation (V2).** Expose the positional index data from `pos_store.rs` through a read-only accessor, and add it to D1 with file and line citations. Required before H2 can be tested.
3. **Build the source-sufficiency oracle (V5)**, evaluator-only, with a stated protocol and recorded disagreement. Required before H4.
4. **Construct P3 or record its absence.** If built, follow the labelling protocol and report label reliability (two independent annotators on an overlap set).
5. **Keep the leave-one-out ceiling as the headline.** Do not cite in-sample ceilings.

Recommended first ROB-00B measurement: the harder P2 instrument with V1 and V2 keys, because it tests whether V1's order-sensitive scores separate matched pairs or only separate pairs that differ in lexical content.

## 5. Library registration

Registration uses the local V03 CLI (`library register --manifest`), with fresh run slugs, metadata only (paths, sizes, hashes, media types), proposed-research authority, and the labels `review: ai_only` and `exploratory`. Two attempts are registered: a001 (the superseded V1-with-outputs key, from the `V1X` rows of the current summaries) and a002 (the current analysis). Receipts live in `receipts/`. The S01 worlds file is not registered as an artifact (it contains opened-workspace source text, which the retention rule keeps out of metadata registration). No source text, parsed documents or secrets were uploaded.
