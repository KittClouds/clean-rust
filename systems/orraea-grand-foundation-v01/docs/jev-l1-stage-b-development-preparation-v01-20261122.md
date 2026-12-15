# JEV-L1 Stage B: Development-Comparison Preparation Package (v01)

**Date:** 2026-11-22  
**Status:** PREPARATION ONLY — NO POPULATIONS OPENED, NO CHECKPOINTS LOADED, NO EXECUTION AUTHORIZED  
**Prerequisites:** [Chief's Stage A native-mode acceptance](jev-l1-stage-a-chief-native-mode-decision-v01-20261122.md) is recorded. Stage B admission remains pending.

---

## 1. Scientific Objective (Development Mechanism Discrimination)

Stage A established that the L1 post-GELU replacement instrument, affine midpoint accounting, candidate-join guard, PCA basis/reconstruction, and exact order-statistic interval machinery pass all 38 synthetic vectors (`STAGE_A_NATIVE_FEASIBILITY_PASS`).

Stage B tests — strictly on the **development partition only** — whether **reciprocal post-GELU activation replacement** (`A_s`, `A_r`, `B_s`, `B_r`, `G = A_s - A_r`, `J = B_s - B_r`) and **common-midpoint readouts** (`W`, linked by `D = W + (B_full - A_full)/2`) make distinguishable predictions with coherent native-basis alignment and controls, and measures empirical candidate feasibility, eligibility coverage, and throughput before any held-out freeze decision.

Development results are **feasibility and fitting/selection evidence only** — never confirmatory localization claims.

---

## 2. Hard Partition & Exclusion Locks (Intact)

- **History split (normative v01 rule):** From R3 training entries root `8ebb5d9c0bbe2d66aaab14381be4e2a6c753d12bdab8e058f41ff7c9f6a21674`, sort the 192 balanced training-history seeds by `SHA256("JEV-L1-split-v01|" + UTF8(canonical_decimal_seed))` ascending, breaking digest ties by numeric seed. Exclude the 24 bridge histories. The enumerated seed and checkpoint binding remains pending.
  - **Development cohort (Stage B scope):** First **64** histories (terminal step-120 `1×` and `HALF` checkpoints only).
  - **Held-out cohort (STRICTLY EXCLUDED):** Remaining **128** histories — zero checkpoints bound, zero held-out neighborhoods constructed, zero held-out features extracted, zero exposure.
- **Original R3 evaluation panel (strictly excluded):** Under seal `71dc846afa773e06cbe0f8a43b6664f3b51299c10c798e57cf224b64bbcafa05`, the **2,000 neighborhoods and 4,000 rows**, targets, and panel-derived features are excluded as L1 inputs. The 192 training histories are checkpoint lineages. Their prior evaluation on this panel does not make the evaluation rows eligible.
- **Diagonal Split Only:** Stage B evaluates only the **64 development histories** on the **640 fresh development neighborhoods** (no off-diagonal history/population cells).

---

## 3. Exact Development Population & Matrix Specification (Not Yet Constructed)

- **Fresh Development Population Ceiling:** `640` fresh neighborhoods =
  - `4` fixed R3 families (`exposure`, `respiratory`, `salinity`, `vibration`)
  - × `2` fact-flip directions (`high_to_low`, `low_to_high`)
  - × `4` ordered high/low candidate semantic identity pairings (`2` validated high-pole IDs × `2` validated low-pole IDs, crossing semantic roles across direction)
  - × `20` neighborhoods per cell
  - × `2` views (`anchor`, `fact`) = **`1,280` model-visible state views**.
- **Candidate Semantic Catalog Ceiling:** Up to `24` unique semantic IDs (`4` families × [`2` high-pole + `2` low-pole + `2` fixed other-role]). All 4 candidates per scored example must be distinct.
- **Feature Extraction Ceiling (Frozen LFM Backbone):**
  - `≤1,280` unique state texts + `≤24` unique candidate texts.
  - Original extraction + 1 independent determinism repeat = `≤2,560` state-row encodings + `≤48` candidate-row encodings (2048-wide FP32).
- **Development Head-Vector Budget (Counted Against v02 All-In Ceiling):**

| Budget Bucket | Formula | Four-Candidate Head Vectors | Status |
|---|---|---:|---|
| Stage A synthetic fixtures | `2 × 38` (`attempt-01` and `attempt-02`) | `76` | **Spent** (of `4,096` allowance). The accepted result covers 38 distinct fixtures. |
| Stage B primary development matrix | `64 × 640 × 2 × 14` (2 intact + 10 reciprocal swaps + 2 midpoint) | `1,146,880` | Planned (unexecuted) |
| Stage B original-head parity | `64 × 640 × 2 × 2` (unmodified `CompatibilityHead` vs intact) | `163,840` | Planned (unexecuted) |
| **Stage A + Stage B subtotal** | | **`1,310,796`** | **Leaves `2,621,440` intact for 128 held-out + `4,020` unused fixture reserve** |
| Held-out stage (strictly reserved) | `128 × 640 × 2 × 16` | `2,621,440` | **Reserved / untouched** |
| **v02 All-In Ceiling** | `3,440,640 + 491,520 + 4,096` | **`3,936,256`** | Preserved |

- **Zero Uncounted Passes:** Development PCA (`FP64` SVD with deterministic sign rule), top-`k=16` coordinate ranking (native & PCA), native alignment check (`≥112/128` units with same-index Pearson `r ≥ 0.8` and within `0.05` of max cross-unit `|r|`), single fixed random controls (`PCG64` seeds `20261112` native / `20261113` PCA), and functional validity bounds (`99th` percentile L2 distance & pooled per-coordinate min/max ±10% range) **must reuse the stored/streamed intact post-GELU activations from the two primary intact development conditions**. No hidden extra mask ranking, alternate control draws, or uncounted sweeps.

---

## 4. Chief Custody & Pre-Flight Bindings Required to Admit Stage B

To admit Stage B cleanly in a single packet without iterative gate stalls, the following six concrete bindings are required before any Stage B artifact is constructed or executed:

1. **Stage A Amendment & Stage B Isolation Contract**
   - Bind the recorded [Chief Stage A decision](jev-l1-stage-a-chief-native-mode-decision-v01-20261122.md). The native substitution applies to synthetic Stage A only.
   - Explicit isolation/boundary specification for Stage B (noting Stage B loads real development checkpoints and the frozen LFM backbone on GPU, unlike synthetic Stage A).
2. **Metadata-Only Seed Table & 64-History Development Checkpoint Binding**
   - Authorized metadata-only list of the 192 balanced R3 history canonical decimal seeds so the deterministic v01 SHA-256 split can be independently verified before touching any checkpoint files.
   - Chief manifest binding **only** the first 64 development histories' terminal step-120 `1×` and `HALF` checkpoints by path + SHA-256 (explicitly omitting the 128 held-out checkpoints).
3. **Frozen Backbone & Feature Extraction Binding**
   - Exact pinned LFM backbone weights/revision and deterministic R3 feature-extraction script hash + numeric determinism tolerance for the independent extraction repeat.
4. **Candidate Semantic Identity Register & Blinded Adjudication Contract**
   - Proposed 24-identity catalog across `exposure`, `respiratory`, `salinity`, `vibration` (2 high-pole + 2 low-pole + 2 fixed other-role per family).
   - Independent blinded semantic adjudication protocol proving pole equivalence, role reversal under fact flip, and 4-way uniqueness per example. Fail-closed stop code: **`CANDIDATE_IDENTITIES_UNAVAILABLE`** (never import R3 candidate labels as substitute proof or weaken crossing).
5. **Exact 5-Field Freshness & Exclusion Authority Binding**
   - Chief-bound hash sets / exclusion authorities for all five exact freshness fields (`world_id`, `root_id`, `episode_id`, `full_rendered_input_hash`, `selector_input_hash`) covering: training, E1 (+ E1 neighborhood denylist), P-R2, Q-R2, R3 calibration panel, and the R3 confirmatory panel (plus within-L1 deduplication). Fail-closed stop code: **`FRESHNESS_NOT_EVALUABLE`**.
6. **Versioned Stage B Runner, Verifier, & Resource Admission**
   - Stage B runner extending the verified Stage A v04 core (`instrument.py`, `join_guard.py`, `reference.py`) with target-free prediction sealing prior to development target join, streaming activation/validity statistics, and independent replay verification.
   - Resource admission caps per v03: `≤10 GPU-hours` (including independent extraction repeat), `≤4 CPU-hours`, `≤8 GiB GPU` with `≥8.5 GiB` free at admission, `16 GiB` host RAM, `10 GiB` scratch/artifacts.

---

## 5. Planned Stage B Execution & Fail-Closed Stop Sequence (Once Authorized)

1. **Verify Split & Bindings:** Confirm all 64 development checkpoint hashes (and absence of all 128 held-out checkpoints), frozen backbone hash, and exclusion authorities.
2. **Candidate Adjudication & Freshness Audit:** Complete blinded semantic adjudication of the 24 candidate identities and verify exact 5-field freshness against all bound exclusion sets. Stop immediately on `CANDIDATE_IDENTITIES_UNAVAILABLE` or `FRESHNESS_NOT_EVALUABLE`.
3. **Construct & Seal 640 Development Neighborhoods + Target Separation:** Persist target-free inference manifest separately from adjudicated target/role records; seal both before feature extraction.
4. **Deterministic Feature Extraction + Repeat Check:** Run frozen LFM extraction (`≤1,280` states + `≤24` candidates) plus one independent repeat; stop if outside contracted determinism tolerance.
5. **Intact Forward Pass, Parity, & Development Basis/Mask Fit:** Run the 2 intact conditions + 2 original-head parity conditions across `64 × 640 × 2` cells (`atol = 1e-5`, `rtol = 1e-5`); compute native alignment gate (`≥112/128`), fit FP64 PCA basis `Q`, rank top-16 native/PCA masks, draw single fixed controls (`20261112`/`20261113`), and compute functional validity bounds (`99th` pct L2 + ±10% coordinate box). Freeze all fitted development objects.
6. **Target-Free Hybrid & Midpoint Evaluation + Prediction Seal:** Score the remaining 12 conditions (10 reciprocal swaps + 2 midpoints), verify raw-logit midpoint identity (`≤1e-5`) and contrast identity `D = W + (B_full - A_full)/2` (`≤4e-5`), and **seal all target-free predictions before any development target join**.
7. **Single Development Analysis & Independent Replay:** Join development targets once; report per-history `S`, `D`, `A_s`, `A_r`, `B_s`, `B_r`, `G`, `J`, `W`, native alignment diagnostics, hybrid extrapolative fractions, eligibility counts at the fixed `0.040` floor, descriptive sensitivity of the fixed `0.010` margin, and raw resource/timing measurements. Do **not** construct or touch held-out data.

**Mandatory Fail-Closed Stops (Preserve Exact Failure; Zero Silent Retries):**
- `CANDIDATE_IDENTITIES_UNAVAILABLE` / `FRESHNESS_NOT_EVALUABLE`
- Any hash mismatch, missing development checkpoint, or unintended held-out/R3 access
- Feature extraction non-determinism outside contracted tolerance
- `INSTRUMENT_INVALID` (intact parity > `1e-5`, raw midpoint > `1e-5`, contrast identity > `4e-5`, nonfinite value, or candidate-join mismatch)
- Target access before target-free prediction seal
- Head-vector cap (`1,310,720` Stage B) or GPU/CPU/RAM/scratch cap breach (stop before opening development targets and return measured throughput).
