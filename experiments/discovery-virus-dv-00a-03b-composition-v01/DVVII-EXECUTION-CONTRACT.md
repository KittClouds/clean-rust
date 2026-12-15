# DVVII-EXECUTION-CONTRACT · Frozen Pre-Execution Specification & Resource Limits

**Campaign:** `discovery-virus-dv-00a-03b-composition-v01`  
**Title:** `DV-00A.3b-C · The Composition of Competence`  
**Authorization:** `OWNER_GO__RESPONSIBILITY_SPECIFIC_RECOGNITION_COMPOSITION`  
**Qualification Status:** `HOLD` (Exploratory Recognition Composition; Non-Promoting)  
**Authority Status:** `proposed`

## 1. Laboratory Boundaries & Frozen Resource Limits

| Boundary / Constraint | Frozen Limit / Specification | Enforcement |
|---|---|---|
| **Language** | Native Rust (`edition = "2021"`, `rustc` release `opt-level = 3`, zero external crates) | Verified by `Cargo.toml` empty `[dependencies]` |
| **Execution Mode** | CPU-only, strictly single-threaded (`1` OS worker thread during inference/bench; zero thread pools/GPU) | Verified in `stage_c6_c8.rs` & child bench |
| **Bulk Data Placement** | Strictly read-only Drive D (`D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas`) | Zero bulk data copied onto Drive C |
| **Production Integration** | Prohibited (strictly confined under `experiments/discovery-virus-dv-00a-03b-composition-v01`) | Checked by `DV7-NC29` |
| **Sensing Architecture** | Frozen `P6_UNION_B02` + `SentencePolicy::UnicodeClosingQuotes` unchanged from parent | Checked by `DV7-NC04` |
| **Approximate A5** | Prohibited (only exact-equivalent flat open-addressed lookup + deferred post-admission `W_t`/`U4`, verified `0.0` drift vs full path) | Checked by `DV7-NC26` |
| **Pretrained / Teachers** | Prohibited (`0` external models, `0` LLM teachers, `0` pretrained embeddings) | Audited in firewall receipt |
| **Persistent Adaptation / Memory Ascent** | Prohibited (pure static functional weights in `.dv7cap` capsule) | Checked in ABI & code |
| **Protected & Reserved WM Data** | `Atlas-Q`, official protected tests, `LA-02`, and `DV-BANKV2-00` strictly untouched | Materialized `dv7_natural_fresh.jsonl` verified `0` doc/root overlap against all WM-01 & exposed sets |
| **Max Execution Memory Budget** | Process peak working set `<= 2.0 GiB`; serialized runtime capsule `<= 4.0 MiB` (`P6 + head-specific U_adm/U_typ/U_onto`) | Measured in `STATE-EXPENDITURE-LEDGER.json` |
| **Max Benchmark Wall Cap** | Per-invocation child cap `5,000 ms` (`60 ms` on `W7_ORIG_RUNON_25K`); `3` processes × `5` warmups × `30` measured reps (`90` obs/case) | Logged with CPU busy % in `RAW` / `FRONTIER` |
| **Failed / Unsuccessful Preservation** | All unsuccessful treatments, failed inherited objectives, and stopped arms preserved verbatim without retroactive gate edits | Enforced in `PARENT-EVIDENCE-RECONCILIATION.json` & `GATE-DISPOSITION.json` |

## 2. Bound Inherited Scientific Lineage

- Bound Notebook Notes: `note_86bbfbc3b2bd4a05`, `note_f7a6c0f0db744a01`, `note_698eb79982d7411c`, `note_46cf532e71594acf`, `note_fab6dadbe0314fb0`
- Parent Kammi V3 Run: `research:run:discovery-virus-dv-00a-03b-admission-geometry:dv-00a-03b-r-v01:a001`
- Parent Workspace (Immutable Read-Only): `experiments/discovery-virus-dv-00a-03b-admission-geometry-v01`

## 3. Inherited Recognition & Economy Objectives (Evaluated Jointly)

- **Original Owner Thresholds (Single Operating Point):** `Precision >= 0.80` AND `Novel-Surface Recall >= 0.60` at the SAME threshold, `DEV_ORIGINAL retention >= 0.9605`, `Shortrun p50 <= 50 ms`, `Shortrun p95 <= 100 ms`.
- **Stricter Exploratory Targets (Reported Separately):** `Precision >= 0.85`, `Novel-Surface Recall >= 0.65`, `p50 <= 45 ms`, `p95 <= 55 ms`.
- **Non-Promoting Principle:** Failure on any objective yields an honest exploratory reference generation with `Qualification: HOLD`.
