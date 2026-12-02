# FOB V4 Expedition 0 — findings (V01)

**Predecessor:** `research:run:genesis-v4-02g:admission-geometry-step0:20261201T052355Z`
**Scope:** FOB-0A baseline consolidation (read-only), FOB-0B M1 observation infrastructure (isolated), FOB-0C developmental terrain, FOB-0D engine physics spec (design only). Not a retrieval-improvement campaign. No canonical modification. No new retrieval operator. No automatic promotion. Hard stop at review.

**Evidence classes used:** VERIFIED, MEASURED, DERIVED, RECONSTRUCTED, DESIGN_ONLY, DEVELOPMENTAL_ONLY, SINGLE_HOST_DESCRIPTIVE, UNCOMPUTED, BLOCKED_BY_TELEMETRY, NOT_QUALIFIED.

## 0. Dispositions

| Disposition | Result | Basis |
|---|---|---|
| `FOB_BASELINE_CONSOLIDATED` | **Yes, with one unresolved reconciliation** | FOB-0A manifest over 25 canonical files; six anchors VERIFIED; the ACQ v02 lock divergence is NOT_RECONCILED (§1) |
| `M1_OBSERVATION_INFRASTRUCTURE_VERIFIED` | **Yes** | Full parity (§2.2), golden 7,120/0, historical parity test 7,200/7,200, existing gates passing, cross-validation against independent ledgers (§2.4) |
| `M1_TELEMETRY_PARTIALLY_RESOLVED` | **Yes** | Per-group winner identity, per-winner quality and internal acquire split are not exported (§2.3) |
| `M1_BEHAVIORAL_PARITY_FAILED` | No | Zero mismatches across all configurations and batteries |
| `BENCH_DEV_PARTIAL` | **Yes** | SCALE-DEV: 15 run records executed; groups 64 and 128 generated only; 100 K × 512 and the 1 M analytic dry run skipped by preflight. LONGPROSE-DEV has 101 sections, below the 200–400 target (§4) |
| `RESOURCE_LIMIT_IDENTIFIED` | **Yes** | 100 K × 512 and 1 M × 64 skipped by preflight; query groups 64 and 128 not executed under cap-32 |
| `CORPUS_FIREWALL_BLOCKED` | No | Firewall satisfied by source choice and shingle-only duplicate checks (§4.3) |
| `ENGINE_PHYSICS_SPEC_COMPLETE` | **Yes (design)** | Seven contracts bound to current source; E27–E33 declared (§5) |
| `BOUND_DERIVATION_UNRESOLVED` | **Yes** | Corpus max-impact field, candidate coherence ceilings and the f32 error envelope are open (§5.3) |
| `READY_FOR_V4_01B_REVIEW` | **Recommended for scientific review only** | Lock proposal written; authorization not requested here |
| `READY_FOR_V4_SCALE_REVIEW` | **Recommended for scientific review only** | Architecture proposal written; measured storage model supports it |

## 1. FOB-0A — Baseline consolidation

- **Canonical identity.** `experiments/genesis-gen-04/gen-engine` is untracked by git (repository HEAD `bf00cfb0…`). Its 25 relevant files (src, tests, examples, Cargo.toml, Cargo.lock) are hashed in `FOB_V4_CANONICAL_IDENTITY_PRE.json`. Toolchain: rustc and cargo 1.96.0. Profile (verified in the isolated tree's Cargo.toml): `release` with opt-level 3, thin LTO and 1 codegen unit.
- **Anchors.** All six anchors in the directive match the current bytes (direct_runtime `51138eb2…`, pipeline `0e5ffdeb…`, acq_v01 `1d5430ca…`, v3_math `1fbf4e00…`, engine `6a207132…`, pack_eval `80a9e12c…`).
- **Historical lock divergence (NOT_RECONCILED).** The GEN-ACQ v02 arm lock records four source hashes that do not match current bytes: `direct_runtime.rs`, `pipeline.rs`, `lib.rs` and `bin/gen_acq_v01_bench.rs`. V4-02G recorded two of these divergences; this step establishes all four against current bytes. No local copy of the locked bytes was recovered, and git holds no history for the untracked tree. The current bytes are behaviourally verified against registered outputs; behavioural parity alone does not establish the locked identity.
- **Branch registry.** Five experimental trees were measured against canonical src (`branch_diff_stats.json`): G0 (4 files added, 91 lines added, 1 removed), P1B (176 added, 1 removed), V4 (capacity extension, 187 added, 26 removed), C (atomic, 45 added, 3 removed), T2a (100 added, 0 removed). `gen-engine-v4-07r` does not exist (design-only package; verified absent).
- **Artifact handles.** `art_29c799a25a1045f9` → `GEN_ACQ_V02_ARM_LOCK_V01.json` is recorded as the owner-directed mapping and marked NOT verified by content. The four other historical identifiers remain UNRESOLVED.

## 2. FOB-0B — M1 observation infrastructure

### 2.1 Architecture
A caller-owned sink (`fob_obs.rs`), held as `Option<Box<FobObs>>` in the workspace scratch. Default `None`. Enabled per workspace by `enable_fob_observation(touched_cap)`. Hooks: group weights before traversal; touched-document rows after traversal; one coherence row per computed (candidate, field) pair; pool entries after ordering; menu and delivered sets at selection and packing. Overflow of the touched record is counted and flagged, never silently dropped. The engine never reads the sink to compute output (static check over `direct_runtime.rs` and `pipeline.rs`: only take, write and clone).

### 2.2 Behavioural parity (VERIFIED)
- Reference clone (canonical cap-32, no sink API) vs instrumented sink disabled: full JSON equality, including f64 score bits, on R23 (60), S01 (40) and controls (2), for T0, T1, V3-0, V3-A and V3-AB.
- Sink enabled: identical to reference, same scope.
- Sink enabled with touched capacity zero (mutation control): identical to reference; every touched row truncated and counted.
- `telemetry.rs` byte-identical to canonical; the 512-byte compile-time assertion is unchanged.

### 2.3 Observation coverage (MEASURED, with declared gaps)
- **M1-G (groups):** group count, per-group OOV flag, item count, rarity, `r_norm`, `r_uniform` and `r_visible` (None for frozen Gen, which does not compute it). **Gap:** per-winner identity, quality and impact per (document, group) are not exported; per-document aggregates are. BLOCKED_BY_TELEMETRY for winner detail.
- **M1-O (OOV):** group count, OOV groups, visible groups. Exact frozen OOV counts are now available (§2.5).
- **M1-C (coherence):** `prox`, `ord`, `phr`, `seg`, `f_cov`, passive flag and coherence per computed (candidate, field) pair. Candidates outside the structural pool are UNCOMPUTED (no rows), not zero.
- **M1-S (stages):** touched rows, pool order with tier and final score, V3 eligible inventory, menu and delivered. Eligibility rejection reason is DERIVED offline from recorded values; the engine does not record it.

### 2.4 Cross-validation against independent records (MEASURED)
- Frozen coverage equals the G0 ledger on 10,358 of 10,358 matched rows; GEN-ACQ coverage on 10,311 of 10,311.
- GEN-ACQ OOV counts equal the engine's ACQ counter on 59 of 59 queries.
- Historical test suites: `acq_v01_gates` 11, `entropy_gates` 5, `historical_parity` 1 (asserts 7,200 query checks and 7,200 checks), `v3_math_gates` 6, library unit tests 31: all pass on the instrumented tree. Golden verifier: 7,120 checked, 0 mismatches.

### 2.5 H19 reconciliation (MEASURED, DERIVED)
- Exact frozen OOV counts equal the earlier exact-token reconstruction on 59 of 59 queries (the V4-02G reconstruction agreed with the ACQ counter on only 32 of 59, because the ACQ counter has different group semantics; the frozen definition coincides with exact token lookup).
- Denominator-only descriptive crossings with the **engine's f32 floor**: grade 0 945, contextual 10, strong 2. With the real value 0.2: grade 0 1,100, contextual 10, strong 2. The 155-row difference is an exact-boundary artifact of the comparison coordinate.
- No H19 arm was implemented or executed. These are descriptive counts on recorded state.

### 2.6 Resource measurement (SINGLE_HOST_DESCRIPTIVE)
Three configurations over the same workload (R23 latency; R23 and S01 stage allocation; five repeats of 31 sweeps, rotated arm order).

| Configuration | T1 warm p50 (median of 5) | Overhead vs reference |
|---|---:|---:|
| Reference clone | 50.4 µs | — |
| Instrumented, sink disabled | 53.6 µs | +6.35 % |
| Instrumented, sink enabled | 62.6 µs | +24.21 % |

- Steady-state acquire allocation is identical across configurations (5,903 calls, 266,160 bytes on R23 for T1). Cold acquire adds a few buffer-growth calls when the sink is on.
- Menu and pack allocate only with the sink on (one clone each per query).
- **Not separated:** the acquire-internal split (tokenize, group construction, pool, structural); diagnostic serialization (none is performed in the engine path). Both are UNCOMPUTED.
- The disabled-sink overhead is real on this host. The directive's sink-disabled path is not free; this is reported as measured.

## 3. FOB-0B — Outputs produced

`FOB_V4_M1_TELEMETRY_PATCH_V01.diff` (234 lines), `FOB_V4_M1_SCHEMA_V01.json`, `FOB_V4_M1_VERIFICATION_V01.json`, `FOB_V4_M1_RESOURCE_MEASUREMENTS_V01.json`, `FOB_V4_OOV_RECONCILIATION_V01.json`. Scripts: `patch_m1.py`, `fob_h19_reconcile.py`, `fob0b_build.py`, `fob_verify.rs`, `fob_resource.rs`, `fob_obs.rs` (source), with reference-tree verification records.

## 4. FOB-0C — Developmental terrain

### 4.1 SCALE-DEV-V01 (DEVELOPMENTAL_ONLY)
Deterministic generator (seeded splitmix64; vocabulary 50,000; regimes mixed, ubiquitous, moderate, rare; bursts; compound identifiers), corpus SHA-256 recorded per run. Frozen V3-A and V3-AB only.

| Stage | Executed | Notes |
|---|---|---|
| 1. Correctness at 1 K | 2 runs | Sanity: V3-A scored per query ≤ 10; V3-AB ≤ 24; menu ≤ 24; delivered ≤ menu (all passed) |
| 2. Short documents 1 K, 10 K, 100 K | 4 runs | 100 K: index 4.98 s, retained 250 MB, peak 376 MB, workspace 55 MB, warm p50 6.6 ms (V3-AB) |
| 3. Document length at 10 K | 2 runs (512, 1,500) | Retained 190 MB and 390 MB; 100 K × 512 SKIPPED (1,536 MB > 1,000 MB ceiling); 1 M × 64 analytic dry-run SKIPPED (2,368 MB > 2,000 MB) |
| 4. Query groups at 10 K | 4 configurations | 8 and 32 executed; 64 and 128 generated and preserved, NOT EXECUTED (cap-32) |
| 5. Posting density at 10 K | 3 regimes | Touched fraction 1.1 % (rare), 26 % (moderate), 99.98 % (ubiquitous); p50 0.03 ms to 1.34 ms |
| 6. Repetition at 10 K | 2 | Burst 0 and 0.5 |
| 7. Identifiers at 10 K | 2 | Identifier rate 0 and 0.5 |

Ceiling: 2,000 MB per configuration against 3.9 GB free at start (declared in `SCALE_DEV_V01_RESOURCE_PREFLIGHT.json`). The in-generator formula over-predicts retained index memory (about 39 bytes per token measured); the calibration record is preserved.

### 4.2 LONGPROSE-DEV-V01 (DEVELOPMENTAL_ONLY, PARTIAL)
- **Source:** the Python 3.13 documentation topics bundled with the interpreter (81 topics, about 77,000 words; Python Software Foundation licence). This is public technical documentation independent of GENESIS evaluation populations. **Judgement for the owner to confirm:** the directive asks for authorized open-Library documentation; this local public source was selected as the only available independent prose. If it is not accepted, LONGPROSE-DEV is BLOCKED.
- **Segmentation:** 101 sections; 100 are within 500 to 2,000 tokens (estimate: words × 1.3); the tail section LP-0049 is 221 tokens and could not be merged without exceeding 2,000 tokens. Median 1,024 tokens.
- **Target not met:** 101 sections against 200–400. Not padded.
- **Smoke instrument:** 36 deterministic structural queries (seven kinds; 4 to 32 groups). Computational stress instrument only; no relevance claim.
- **Baseline (V3-A and V3-AB):** collection vocabulary 3,809 terms, 25,825 section-term postings. Warm p50 42.9 µs (V3-A) and 72.3 µs (V3-AB). Mean touched 93.4 per query; mean structurally scored 9.5 and 21.3; mean delivered about 2.1 items. Sections are long relative to the 1,500-token packing budget, which limits delivered items; this is a budget finding, not a retrieval result.
- **Bound compression:** UNCOMPUTED (no bound telemetry for this collection).

### 4.3 Information firewall (VERIFIED for this expedition)
- No protected, sealed, custody or G0-T2 material was opened. The original `gate4/` directory was not opened; the `gate4-v02` results used are the registered exposed R23 run that earlier steps already used.
- S01 and R23 exposed corpora were read only for 8-word shingle duplicate checks against LONGPROSE sections: zero shared shingles.
- The LONGPROSE source is not a GENESIS population; no exclusion metadata was needed beyond that check.

## 5. FOB-0D — Engine physics spec (DESIGN_ONLY)

- **Seven contracts** bound to current source and the E01–E26 manifest (`GENESIS_ENGINE_PHYSICS_SPEC_V01.md`): posting representation, candidate workspace, score envelopes, structural evaluation, scheduler, diagnostic sink, resource accounting. Equations extended as E27–E33; E01–E26 not replaced.
- **Dense winner storage** verified: 16-byte slots (score, quality, 8-byte `WinnerKind`). Measured: 51.2 MB of predicted dense winner storage is 93.6 % of the 54.7 MB retained workspace at 100 K documents.

### 5.1 Bound derivation (`V4_01B_BOUND_DERIVATION_V01.json`)
- **D3 (valid by source inspection):** `best_coh ≤ 1.0` (weights sum to 1), so `final ≤ 2 · cs` for the frozen, ACQ and V3 arms without the entropy additive term or metadata multipliers.
- **Empirical tightness (DERIVED from recorded M1 observations):** no violations across 3,301 scored candidates. The observed maximum final-to-key ratio is **1.7** (median 1.31 to 1.53). The global envelope is therefore valid but loose by about 15 to 50 percent on these populations.

### 5.2 Architecture proposal (`V4_SCALE_ARCHITECTURE_PROPOSAL_V01.md`)
Dense and touched-only workspaces both kept as arms. Touched-only pays only at small touched fractions (rare regime 1 %), not in mixed or ubiquitous regimes (84 to 100 %). Scheduler contracts `FixedDepth`, `Exhaustive`, `CompetitiveBound`. Diagnostic sink and resource accounting are shared.

### 5.3 Open items (BOUND_DERIVATION_UNRESOLVED)
1. Corpus maximum impact `M_e` requires an index-time corpus pass (new field).
2. Candidate-specific coherence ceilings need positional computation; their cost is unmeasured, and the coherence components are not exported.
3. The f32 error envelope over the full accumulation chain is not proven; the constants of E32 are unfixed. The Q30/DOC-028 accumulation boundary is the known example.
4. Entropy additive arms have no envelope (UNSUPPORTED).

### 5.4 V4-01B lock proposal (`V4_01B_EXPERIMENT_LOCK_PROPOSAL_V01.md`)
Five arms (A0 fixed V3-A K_R 10; A1 fixed V3-AB K_R 24; A2 exhaustive; A3 exact competitive top-10; A4 exact competitive top-24), matched budgets, controls (envelope violations as hard failures; tie controls; zero-visible; beta instrument; entropy excluded), acceptance measurements. **Not authorized.**

## 6. Unresolved assumptions and blockers

- **Historical lock divergence** for four files (§1): the ACQ v02 lock cannot be reproduced from any local bytes; behaviour is verified, identity is not.
- **Winner-level telemetry** (M1-G detail) and the acquire-internal split are not exported.
- **Corpus source judgement** for LONGPROSE-DEV (§4.2) requires owner confirmation.
- **Scale ceiling:** 100 K × 512 and 1 M documents were not executed under the 2 GB per-configuration ceiling.
- **Query groups 64 and 128** were generated but not executed under cap-32; V4-01A's extended capacity is a separate, unmerged extension and was not used.
- **Historical identifiers** remain UNRESOLVED except the owner-directed `art_29c799a25a1045f9` mapping.

## 7. Confirmations

- **Canonical source unmodified:** the 25-file identity manifest is identical before and after the expedition (`FOB_V4_CANONICAL_IDENTITY_POST.json`).
- **No canonical build configuration change:** Cargo.toml and Cargo.lock hashes are in the same manifest.
- **No new retrieval operator implemented.** M1 is observation only; FOB-0D is design only; H19 was not implemented or executed; V4-01B and V4-SCALE were not implemented.
- **Hard stop:** not proceeding automatically into Expedition 1. Results and open questions are for Scientist 1 and Scientist 2 review.
