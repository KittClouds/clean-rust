# Looking Glass DB · a004

**Disposition:** the engineering gates pass on the pinned Odin build. Evidence is
`proposed / HOLD`; exact oracle parity does not establish scientific or product
qualification.

## What a004 adds

- `semantic_cow_bridge.odin` binds the real Bionic-Quant `Cow_Directory` to
  768D f32 rows, its TQ4 codec, a local Q8 outward-error sidecar, row residual
  norms, and 32D residual-atlas cells. Two-pass modified Gram-Schmidt builds
  the shared basis. Exact mode uses outward cell and Q8 bounds, then fetches
  exact CoW f32 rows for final ranking. The opt-in TQ4 lane is stamped
  `certified = false`.
- `lawvere_pathfinder.odin` supplies directed forward/undo edge costs,
  half-open tick windows, time-dependent shortest paths, conservative grouped
  semantic bounds, and relocation-history replay. The a009 243-to-162 quotient
  counterexample is rejected unless transition, undo-cost, and remaining-window
  classes are preserved.
- `bitemporal_boundary.odin` keeps continuation, viability, and directed cost
  as separate candidate coordinates. Confident untouched candidates settle in
  hot Stage 1; ambiguous or retraction-touched candidates call the verified
  Stage 2A reader and Stage 2B continuation path. Mixed-generation clocks and
  protected disclosures fail closed.

## A4-G1 through A4-G6

All **14/14 tests passed**, with bounds checks enabled, zero reported tracking
allocator leaks, and zero bad frees. The suite includes the seven inherited
a002/a003 tests and seven a004 gates.

| Gate | Result | Measured evidence |
| --- | --- | --- |
| **A4-G1 · Frozen inputs and inherited behavior** | **PASS** | Stage 2 lock `b2750cd360ab3041a5d4f0bbaf64f23a4ec488f782fe23d86e5dcada5e20e470`; 70 dependency entries, including 10 Bionic-Quant files, match before and after. a002 and a003 receipts and sidecars remain unchanged. Continuation compatibility adapter matches the frozen Stage 2B test oracle. |
| **A4-G2 · 768D CoW and residual atlas** | **PASS** | 1,024 structured 768D rows, 32D basis, 32 cells, 128 exact top-10 queries, zero mismatches, zero tested envelope/Q8 interval violations. Structured item skip exceeded 60%. Three Q8 checks cover exact cosines in `[0.995, 1.0]`. TQ4 fast mode reports uncertified. One-row CoW update widens its owning cell without rebuilding; historical envelope restoration passes. |
| **A4-G3 · Real H0-SCALE** | **PASS** | 5,040 spans and 24 judged query vectors per model; exact top-10 parity against exhaustive f32: **0 mismatches** for Gemma and Jina. Gemma: 337/768 groups skipped (**43.88%**); 118,458/120,960 items avoid exact f32 refinement (**97.93%**); 2,502 exact refinements (**2.08%** of 120,550 Q8-scored rows). Jina: 216/768 groups skipped (**28.13%**); 118,902/120,960 items avoid exact f32 refinement (**98.30%**); 2,058 exact refinements (**1.70%** of 120,720 Q8-scored rows). “Avoid exact refinement” includes cell-bound and Q8 row-bound rejections; Q8-scored rows may also be rejected before f32 access. |
| **A4-G4 · Directed Lawvere and vantage replay** | **PASS** | Forward and backward costs remain distinct; half-open expiry is unreachable. The a009 trap returns exact directed costs 5 and 6 rather than 14/unreachable. 33 vantage cuts across edge relocation replay the matching pre/post snapshots. Fused semantic-cell and directed-path top-10 matches exhaustive ranking. |
| **A4-G5 · Stage-1 to Cold-H escalation** | **PASS** | 1,000 observations and 50 retractions: 950 confident untouched candidates settled hot with **0 resolver reads**; 50 retraction-touched and one separate boundary candidate escalated (**51** total). Cold-H setup read 25,648 bytes and checked 7 chunk digests. The warmed candidate pass added **0 disk bytes and 0 digest checks**, with 53,652 verified-cache hits and 0 misses. All 50 retractions reconstituted; Q40 reports 0 warm allocations. Raw mixed-generation clocks were rejected. |
| **A4-G6 · Warm allocation and determinism gates** | **PASS** | 1,000 end-to-end fused semantic, directed-path, and bitemporal calls use caller-owned workspace: 0 warm heap allocations, 0 leaks, 0 bad frees. G: CLI ran twice with byte-identical receipt output; the C: linked smoke run matched. |

## Frozen dependency custody and build

The Stage 2 consumer lock is
`Orraea-Odin/mnemosyne-bc01/custody/STAGE2-FROZEN-LOCK-V01.json`, SHA-256
`b2750cd360ab3041a5d4f0bbaf64f23a4ec488f782fe23d86e5dcada5e20e470`.
The dependency-source baseline is SHA-256
`577541219d2f35fcb0335a2f36e375d40cc6d5572cfe24981ea3bfe3e224e740`.
The two earlier a002/a003 receipt files retain their pinned hashes.

`compat/mnemosyne-continuation.odin` remains because frozen Stage 2B does not
export the requested Rat128 selective-replay and Q40 prefix-reconstitution
procedures. `compat/hmm_interval.consumer-compat.odin` is a package-local,
compiler-compatibility copy used only by the target overlay; its frozen source
is pinned and unchanged. The G: overlay also excludes unrelated imported
fiber-space and dependency test-only sources that do not participate in this
consumer build. No sibling or frozen files were edited.

The a004 run compiled to `G:\looking-glass-db-a004-target` and smoke-tested
from `C:\looking-glass-db-a004-test`; its pinned inputs were checked before
and after that run. The current `build.ps1` belongs to a005 and writes its
separate receipt under `G:\looking-glass-db-a005-target`.

The deterministic receipt is
`G:\looking-glass-db-a004-target\LOOKING-GLASS-DB-A004-RECEIPT.json`.
Its hash is produced by the build and readback-verified against the adjacent
`.sha256` sidecar.

## Scope limits

The real H0-SCALE gate proves exact ranking parity with the exhaustive f32
oracle on this frozen DEV query set; it does not demonstrate judged-relevance
improvement over flat cosine. Skip rates vary by model and are reported as
measured. The Cold-H candidate workload is a pinned 1,000-observation fixture,
not a production corpus soak. The multi-facet graph and timing economy are not
qualified here. Scientific qualification remains **HOLD**.

## a005 · Slice 2 query engine

**Disposition:** engineering gates pass; evidence is `proposed / HOLD`.
This version composes the prior frozen a002–a004 consumers with a deterministic
symbolic gate, algebraic recursive readout, and CBWA-backed operational-rent
bridge. It does not promote scientific qualification or production use.

### Added modules

- `symbolic_conformal_gate.odin` provides separate support/opposition CSR
  channels, visible-edge filtering by causal cut and half-open validity tick,
  bounded one-to-two-hop traversal, and the declared finite-sample calibration
  plus Gear-1 bypass.
- `algebraic_rdr_readout.odin` implements the depth-balanced softmax readout,
  MMR pivot selection, continuation and Gram-Schmidt recovery, compensated
  summation, and deterministic Belnap ordering.
- `operational_rent_bridge.odin` routes shortcut proposals through CBWA's
  untrusted Servois intake and records acquisition, verification, use, savings,
  probe, and readmission costs in integer work units. Repeated-node and
  registry-cycle proposals are rejected before shortcut admission.
- `a005_runtime.odin` wires Gear 1, exact CoW semantic retrieval, directed
  Lawvere path search, caller-owned RDR scratch, symbolic opposition, and
  Belnap labels through one query entry point. A certified high-completeness
  Gear-1 return exits before semantic/path/RDR work.
- `a005_test.odin` adds six A5 gate tests. The inherited 14 tests remain
  unchanged; the suite passes **20/20** with bounds checks enabled.

### A5-G1 through A5-G6

| Gate | Result | Measured evidence |
| --- | --- | --- |
| **A5-G1 · Custody and regression** | **PASS** | Stage 2 lock plus all 68 manifest-pinned files and all 70 dependency-source baseline entries were checked before and after. A002, A003, and A004 receipts and sidecars remained unchanged. The inherited 14 tests and six new gates passed. |
| **A5-G2 · Split calibration and bypass** | **PASS** | Deterministic fixture: 100 calibration and 100 evaluation queries; joint evaluation recall **100/100**; Gear-1 bypass **30/100** at threshold 1.0. On bypass, Gear-2 scans, RDR expansions, and Cold-H reads were each **0**. This is a synthetic engineering panel, not an exchangeability or real-corpus guarantee. |
| **A5-G3 · RDR and four-valued polarity** | **PASS** | 64 queries over a 256-span fixture, with the RDR candidate union capped at 200. Root-only Recall@5 was **50/64**; RDR Recall@5 was **64/64**. The poisoned subset was **14/64** (21.875%): RDR recovered **14/14**. Explicit polarity controls had **0** opposition false boosts and **16/16** contested labels correct. These fixture results do not establish transfer beyond the constructed vectors and graph. |
| **A5-G4 · #SAT, quarantine, and disclosure** | **PASS** | CBWA count and exact-interval outputs matched the brute-force oracle on **64/64** queries across multi-witness, unique-assignment parity, direct contradiction, and pigeonhole/XOR cases. Scoped quarantine, protected-secret blocking, and mixed-generation refusal each passed. |
| **A5-G5 · Operational-rent regime shift** | **PASS** | 500 deterministic work-stream observations. Stationary/shifted net cash flow: **15,500 / 13,624** work units; total cash flow and summed lifetime ledgers both **29,052** (diff **0**). The run recorded **2 evictions**, **1 readmission**, **4/4** cyclic proposals rejected, **0** truth mismatches, and **0** stale active laws. Work units count executed fixture scans, probes, and lookups; they are not elapsed-time or production-cost measurements. |
| **A5-G6 · Warm query allocation and determinism** | **PASS** | **1,000/1,000** caller-buffered cycles completed through Gear 1, exact semantic and directed path search, RDR/Belnap, a warmed Cold-H read, and CBWA rent observation. RDR performed **3,000** state expansions. Tracking allocator: **0** warm allocations, **0** leaks, **0** bad frees. CLI replay ran twice on G: and once from the C: linked copy; all output bytes matched. |

The #SAT solver is exercised in its own A5-G4 gate. The A5-G6 query shape
contains no Boolean clause payload, so it does not invoke the allocating
general-purpose solver on each warm iteration. Callers that supply constraints
must account for that solver's separate work and scratch behavior.

### a005 build and evidence

Run `build.ps1` with the pinned compiler at
`C:\Tools\Odin\dev-2026-12\odin.exe`. It builds under
`G:\looking-glass-db-a005-target`, performs the C: linked smoke run from
`C:\looking-glass-db-a005-test`, compares deterministic CLI bytes, repeats
the pre/post custody checks, and writes a timestamp-free receipt plus SHA-256
sidecar. The receipt records exact source artifact hashes and keeps
`authority = proposed` and `scientific_qualification = HOLD`.

Static hygiene scans the package's Odin sources for forbidden mapping or
retrieval implementation references and external process-spawn calls; it also
checks that no temporary Python scripts remain. The target-only overlay adapts
imported frozen dependency source for the pinned compiler; dependency source
files were not modified.

### Scope limits

The a005 gates are deterministic engineering fixtures. The 256-span RDR panel
uses a constructed 200-candidate subset; the rent work stream measures explicit
fixture operations; and the conformal panel does not independently establish
exchangeability. The real H0-SCALE results remain those of a004: exact top-10
parity against exhaustive f32 on the pinned 24-query-per-model DEV panel, not a
judged-relevance advantage claim. No protected evaluation, scientific
qualification, canonical promotion, or production integration is authorized.

## a008 · Path A: Active Lawvere–Fermat Optical Space

**Disposition:** `A8-G1..A8-G7 PASS` on the default `1 MiB` Windows PE stack (`1,048,576` B, zero `/STACK:` override). Evidence is `proposed / HOLD`. Existing `a002`–`a007` (`35` tests) and earlier streaming-import `a008` (`5` tests) remain untouched; Path A adds `4` modules, `cli-a008-alpf`, `build-a008.ps1`, and `7` new tests (**`47/47` passing in `1.7048144s`**, `0` leaks, `0` bad frees, `0` warm query allocations).

### Added Modules
- `src/metric_plasticity.odin` — centered spherical dispersion `R_bar_mu(h)` on `S^767` using `bridge.mean`, zero-stoplist refractive impedance `delta_optics(h)`, automatic coherent conceptual well discovery (`ACTIVE_MAX_WELLS = 16`), bounded `Active_Metric_Overlay`, plasticity circuit breaker, and exact reverse-replay `plasticity_rewind_at_clock`.
- `src/active_lawvere_csr.odin` — paired forward/reverse CSR + binary min-heap, exact `thist-space` `C^1` convex warped geodesic kernel (`active_well_geodesic`), precomputed `Active_Query_Workspace`, change-driven bounded contraction/expansion wavefronts, and asymmetric bidirectional interference (`F+ ∩ B+` `cbwa.Double_Double` flux `Phi+`, `F+ ∩ B-` opposition, and real interference-weighted `bridge_vectors`).
- `src/a008_ablation_runtime.odin` — deterministic 5-Arm `H0-SCALE` diagnostic (`5,040` spans, `24` judged DEV + `4` abstention probes; zero `H1`, zero `docs/` novels; exact Jina-v5-Nano `"Query: "` / `"Document: "` prefixes from `phoenix-embed/src/config.rs:5-6`).
- `src/a008_active_space_test.odin`, `cli-a008-alpf/main.odin`, `build-a008.ps1` targeting `G:\looking-glass-db-a008-target\`.

### A8-G1 through A8-G7 Summary
| Gate | Result | Measured Evidence |
| --- | --- | --- |
| **A8-G1 · Custody & `1 MiB` stack** | **PASS** | `STAGE2-FROZEN-LOCK-V01.json` (68 files), `dependency-source-baseline.json` (70 entries), `bionic-jina` & `thist-space` sources, and `A002`–`A007-V04` receipts matched pre/post (`0` mismatches). PE stack reserve `1,048,576` B on test & CLI exes. `47/47` tests passed. |
| **A8-G2 · Optical dispersion** | **PASS** | Zero stoplist 768D cone separation: noise hub `R=0.2492, d=1953` vs coherent lens `R=0.7475, d=220` (`8.88×` wall ratio); only coherent lens promoted (`wells=1`). |
| **A8-G3 · Asymmetric CSR + `C^1` kernel** | **PASS** | Exact parity with `thist-space::well_geodesic`; `a009` forward `5`/`6` & backward `15`; `64` asymmetric queries `0` mismatches vs brute force; One-Sided Certificate Asymmetry `0` violations. |
| **A8-G4 · Bounded wavefronts & rewind** | **PASS** | `100` mixed pulses on `512`-vertex directed graph: `0` distance mismatches vs fresh Dijkstra, **`0.88%` of `V`** mean vertices touched, `0` heap allocs, `16/16` exact curvature rewinds. |
| **A8-G5 · Bidirectional interference & RDR** | **PASS** | Asymmetric exact match (`4000`), refractive wall routes onto 2-path (4-cycle) coherent bridge (`6000`, higher `Phi+`), `F+ ∩ B-` opposition triggers friction, real `bridge_vectors` rescue multi-hop gold into top-5. |
| **A8-G6 · Circuit breaker & 5-Arm `H0-SCALE`** | **PASS** | Bounds `m_w in [250, 1000]`, `edge_friction <= delta_c_max`, truth mismatch blocks deepening. All `28` queries succeeded across all `5` arms on `cuda_sm86` with `0` active exactness mismatches. |
| **A8-G7 · Zero warm allocs & determinism** | **PASS** | `1,000` warm active cycles: `0` allocs, `0` resizes, `0` live bytes, `0` bad frees. Static hygiene clean. Two CLI runs produced byte-identical `LOOKING-GLASS-DB-A008-RECEIPT.json` (`sha256: 2b4597e583aab444e9eba78f8c69a83c8e6698c652cdd2b360ce4e6f437cc210`). |

### 5-Arm Real `H0-SCALE` Diagnostic (`5,040` spans, `14,901` nodes, `69,099` raw → `129,427` directed CSR edges, `59` judged golds)
Frozen `h0_scale_jina_v5_nano_q4f16` dense reference: **`31 / 59`**.

| Arm | Dense R@10 | Active Graph R@10 | Matched Root R@10 | Matched RDR R@10 | Gold in Union | Exactness MM | Mean Hub Deg | Mean Bridges | Abstention Max Sup (`<0.25` Unk) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Arm 0** (`raw_unprefixed`) | `15/59` | — | — | — | — | `0` | — | — | `0.7882` (`0/4`) |
| **Arm 1** (`clean_prefix_ctrl`) | **`33/59`** | — | — | — | — | `0` | — | — | `0.5431` (`0/4`) |
| **Arm 2** (`passive_69k`) | `33/59` | `28/59` | `33/59` | **`34/59`** | `37/59` | `0` | `180.83` | `50.18` | `0.2355` (`4/4`) |
| **Arm 3a** (`degree_idf_only`) | `33/59` | `28/59` | `33/59` | **`34/59`** | **`40/59`** | `0` | `131.44` | `6.39` | `0.2395` (`4/4`) |
| **Arm 3b** (`optical_active`) | `33/59` | `28/59` | `33/59` | `33/59` | **`40/59`** | `0` | **`47.61`** | **`437.57`** | `0.6517` (`0/4`) |

- **Top Optical Walls (zero stoplist, `R_bar_mu → 0`):** `"The"` (`deg=1478, R=0.1071, d_opt=10402`), `"This"` (`416, R=0.1258, 7549`), `"All"` (`262, R=0.1366, 6501`), `"DEV"` (`341, R=0.2351, 5489`), `"Exact"` (`175, R=0.1637, 5394`), `"Every"` (`162, R=0.1686, 5198`), `"Frozen"` (`291, R=0.2400, 5189`), `"Phoenix"` (`385, R=0.2802, 5017`), `"Full"` (`123, R=0.1557, 4869`), `"IDs"` (`171, R=0.2157, 4709`).
- **Top Promoted Optical Wells (`R_bar_mu >= 0.45`):** `"Cargo"` (`75, R=0.5157`), `"ProseMirror"` (`14, R=0.7754, d_opt=70`), `"BONSAI-05"` (`31, R=0.6041`), `"RTX"` (`29, R=0.6154`), `"SAME_AS"` (`10, R=0.8686, d_opt=9`), `"Angular-build"`, `"Tauri"`, `"CARGO_TARGET_DIR"`, `"G_FactorizedPred"`, `"Angular"`, `"UltraBERT-150M"`, `"Hit"`, `"P3a"`, `"AdamW"`, `"OPFS"`, `"Candle"`.
- **Timings (`TIMING-SIDECAR-A008.json`, `cuda_sm86`):** total `29.82s` (Arm 0/1 dense `0.22s` ea, Arm 2 `1.11s`, Arm 3a `0.87s`, Arm 3b `1.50s`).

### Honest Scope Limits (`HOLD`)
- Jina-v5-Nano prefixes (`"Query: "` / `"Document: "`) accounted for the bulk of the `H0-SCALE` recall jump (`15/59 → 33/59`, exceeding the frozen `31/59` reference).
- On `H0-SCALE` (predominantly 1-hop DEV queries), Arm 3b matched `33/59` RDR R@10 (1 below Arm 2/3a's `34/59`) while cutting mean hub degree traversed **`3.80×`** (`180.83 → 47.61`), raising `gold_in_union` `37 → 40/59`, and preserving `437.57` multi-path bridges (vs. `6.39` when blind Degree-IDF choked bridges).
- Injecting real `bridge_vectors` shifted abstention-probe RDR support upward (`0.6517` vs `0.2355`/`0.2395`), showing fixed uncalibrated `0.25` abstention thresholds are invalid across different readout regimes.
- Qualification remains **`HOLD`**; no production promotion or `H1` access occurred.

## a009 · Vacuum-Gated Optical Flux Readout, LOO Calibration & Streaming Plasticity

**Disposition:** `A9-G1..A9-G6 PASS` on the default `1 MiB` Windows PE stack (`1,048,576` B, zero `/STACK:` override). Evidence is `proposed / HOLD`. All `47/47` inherited `a002`–`a008` tests and `build-a008.ps1` remain untouched; `a009` adds `3` source modules, `cli-a009-hill`, `build-a009.ps1`, and `7` new tests (**`54/54` passing in `2.1373975s`**, `0` leaks, `0` bad frees, `0` warm query/wavefront allocations).

### Added Modules
- `src/optical_flux_readout.odin` — Ground-State Vacuum channel (`theta_vac`) in `cbwa.Double_Double` depth-balanced softmax (`rdr_vacuum_depth_balanced_readout`), smooth semantic floor gate (`theta_floor = 0.42`, ramp `0.15`), semantic-floored optical flux / shared well / reciprocal-bridge fusion (`optical_fused_rdr_scores`), Belnap `.Unknown` clearing on abstention, and lower-quantile LOO helper (`opt_flux_lower_quantile`).
- `src/a009_hill_runtime.odin` — predeclared `4`-row `H0-SCALE` sensitivity grid with zero-peeking Leave-One-Out (LOO) `(theta_vac, lambda_hat_plus)` calibration, real `32`-pair cross-doc/cross-heading masked-edge `2`-hop lens benchmark, and `200`-query online streaming active plasticity crucible (regime shift at `100`, partial shift-back at `160`, `cbwa-v2` rent ledger + bounded wavefronts).
- `src/a009_hill_test.odin`, `cli-a009-hill/main.odin`, `build-a009.ps1` targeting `G:\looking-glass-db-a009-target\`.

### A9-G1 through A9-G6 Summary
| Gate | Result | Measured Evidence |
| --- | --- | --- |
| **A9-G1 · Custody & `1 MiB` stack** | **PASS** | `STAGE2` (68 files), dep baseline (70 entries), `bionic-jina`, `thist-space`, and `A002`–`A008` receipts matched pre/post (`0` mismatches). PE stack reserve `1,048,576` B on test & CLI exes. `54/54` tests passed. |
| **A9-G2 · Vacuum conservation & scale rejection** | **PASS** | Exact conservation `cons_err=4.44e-16` (`<= 1e-12`). Sharp-relative OOD (`max_logit = theta_vac - 0.10`) passed `p_vac > 0.70`, `max_r < 0.25` (uniform-20 boundary check: `p_vac=0.2698`, `max_r=0.1175`). In-domain `p_vac < 0.05` and identical top-k ordering vs un-vacuumed RDR. |
| **A9-G3 · Semantic-floored optical rescue** | **PASS** | Rescues indirect gold (`cos=0.50`, `score=0.2457`, `opt=0.0862`) above surface twin (`cos=0.62`, `score=0.1594`); unrelated high-flux neighbor (`cos=0.15 < 0.42`) receives strictly `opt=0.0000` (`score=0.0003`). |
| **A9-G4 · `200`-query streaming plasticity** | **PASS** | Static frozen `R@5 = 0.00` throughout; live active climbs `0.288 → 0.800` (Regime A, `-11.5%` items), `0.288 → 0.800` (Regime B), `0.560` (shift-back). Wavefront locality **`0.33%` of `V`**, `0` Dijkstra mismatches, `rent_ledger_lifetime == rent_cash_flow == 11672` (`diff=0`), `truth_mismatches=0`, `circuit_breaker_clamps=32`, `warm_wavefront_allocs=0`. |
| **A9-G5 · `H0-SCALE` `4`-row grid & `32` masked-edge pairs** | **PASS** | All `28` queries succeeded across all `4` predeclared grid points on `cuda_sm86` (`0` exactness mismatches, `loo_zero_peeking_ok=true`, frozen Jina `31/59`, live Dense `33/59`, `promoted_well_count=16`). `32`-pair real masked-edge 2-hop lens suite completed. |
| **A9-G6 · Zero warm allocs & determinism** | **PASS** | `1,000` warm fused Vacuum-Optical-RDR cycles: `0` allocs, `0` resizes, `0` live bytes, `0` bad frees. Belnap `.Unknown` cleared on abstention. Static hygiene clean. Byte-identical double-run `LOOKING-GLASS-DB-A009-RECEIPT.json` (`6,333` B · `eda590588b9a19ef610bd29d3c5498fc8a8eebb49c61fa1422a266f9e568db17`). |

### Predeclared `4`-Row `H0-SCALE` Vacuum-Optical Grid (LOO Calibrated, Zero Peeking)
`theta_vac_all24 = 0.4481`, `theta_floor = 0.42`, `Dense@10 = 33/59`, `Active Graph@10 = 28/59`, `Gold in Union = 40/59`.

| Grid Row | `(α_flux, α_well, α_recip)` | `λ_hat+` (all-24) | Matched RDR@10 | Full RDR@10 | Rescued / Displaced | MRR@10 | nDCG@10 | Abst Unk (`/4`) | Abst Mean `P_vac` | Abst Max Sup | Judged Mean `P_vac` | False Abst (`/24`) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `grid_0_vacuum_only` | `(0.00, 0.00, 0.00)` | `0.4010` | `33/59` | `29/59` | `+1 / -1` | `0.5137` | `0.4464` | `0/4` | `0.0292` | `0.6463` | `0.0110` | `2/24` |
| `grid_1_conservative` | `(0.08, 0.04, 0.04)` | `0.2066` | `33/59` | `31/59` | `+2 / -2` | `0.4599` | `0.4156` | `0/4` | `0.0269` | `0.7486` | `0.0080` | `2/24` |
| `grid_2_moderate` | `(0.14, 0.07, 0.06)` | `0.2393` | **`34/59`** | **`32/59`** | `+2 / -1` | `0.4426` | `0.4098` | `0/4` | `0.0257` | `0.7506` | `0.0065` | `2/24` |
| `grid_3_strong` | `(0.22, 0.10, 0.08)` | `0.2003` | `33/59` | `31/59` | `+1 / -1` | `0.4363` | `0.4012` | `0/4` | `0.0242` | `0.7451` | `0.0052` | `2/24` |

### Real `H0-SCALE` `32`-Pair Cross-Doc / Cross-Heading Masked-Edge `2`-Hop Lens Suite
`mean_shared_lenses = 3.78125`, `mean_target_dense_cos = 0.4396` (zero tuning; `arm_c_optical_rdr` uses predeclared `grid_2_moderate`).

| Arm | R@5 | R@10 | MRR@10 | Gold in Union |
| --- | ---: | ---: | ---: | ---: |
| `arm_a_dense_only` | `0/32` | `1/32` | `0.0052` | `1/32` |
| `arm_b_passive_69k` | `0/32` | `5/32` | `0.0213` | `5/32` |
| **`arm_c_optical_graph`** | **`3/32`** | **`13/32`** | **`0.0739`** | **`13/32`** |
| `arm_c_optical_flux_rdr` | `3/32` | `6/32` | `0.0398` | `13/32` |

### `200`-Query Online Streaming Active Plasticity Curve (`A9-G4`)
| Window | Static Frozen R@5 | Live Active R@5 | Static Mean Items | Live Mean Items |
| --- | ---: | ---: | ---: | ---: |
| `early_0_24` | `0.000` | `0.288` | `481.20` | `444.56` |
| `late_a_75_99` | `0.000` | **`0.800`** | `481.08` | **`425.76`** |
| `post_shift_100_124` | `0.000` | `0.288` | `481.44` | `480.96` |
| `adapted_b_135_159` | `0.000` | **`0.800`** | `481.64` | `480.00` |
| `shift_back_160_199` | `0.000` | `0.560` | `481.25` | `423.50` |

- **Timings (`TIMING-SIDECAR-A009.json`, `cuda_sm86`):** total `18.01s` (`h0_prep=16.23s`, `grid=0.02s`, `masked_edge=1.41s`, `plasticity=0.34s`).

### Honest Negative Findings & Scope Limits (`HOLD`)
- **Why LOO `theta_vac` gave `0/4` abstention on live `H0-SCALE`:** `p10(judged top-1 cos) - 0.03 = 0.4481`, which sits *below* the `4` abstention probes' raw Jina-v5-Nano top-1 cosine (`0.5431` max in `a008`). Thus 1D root-cosine `theta_vac` calibrated without peeking at abstention probes cannot separate those `4` probes from the hardest judged queries (`abst_mean_p_vac = 0.0242–0.0292`, `2/24` judged false abstentions from LOO `lambda_hat_plus`).
- **Optical graph vs. cosine-floored RDR on 2-hop lenses:** `arm_c_optical_graph` jumped **`1/32 → 13/32`** (`13×` Dense, `2.6×` Passive 69k). Because `mean_target_dense_cos = 0.4396` sat barely above `theta_floor = 0.42`, `arm_c_optical_flux_rdr` dropped `7` of those `13` discoveries back below rank 10 (`6/32`) once fused with RDR's cosine backbone.
- **1-hop `H0-SCALE` trade-off:** `grid_2_moderate` lifted `matched_rdr_hits_at10` from `33/59 → 34/59` (`+2` rescued, `-1` displaced), while reducing `MRR@10` (`0.5137 → 0.4426`) and `nDCG@10` (`0.4464 → 0.4098`) relative to `grid_0_vacuum_only`.
- Qualification remains **`HOLD`**; AI-only review; no `H1` access or production promotion occurred.

## a010 · 3-Branch Direct · Dwell · Vacuum Optical Router & Relay-Coherence Gate

**Disposition:** **`PARTIAL`** (`A10-G1..A10-G4, A10-G6 PASS`; **`A10-G5 PARTIAL`**: `MRR@10 = 0.5317 / 0.5335 >= 0.50` **PASS**, `2D` abstention telemetry logged verbatim **`2/4`** vs `0/4` in `a009`, `32`-pair masked-edge `2`-hop `R@10 = 6/32 < 13/32` **NOT MET** while `R@5` improved `3/32 → 4/32` and `MRR@10` improved `0.0398 → 0.0639`). Evidence is `proposed / HOLD`. All `54/54` inherited `a002`–`a009` tests and `build-a009.ps1` remain untouched; `a010` adds `3` source modules, `cli-a010-router`, `build-a010.ps1`, and `6` new tests (**`60/60` passing in `1.7860995s`**, `0` leaks, `0` bad frees, `0` warm routed allocations). *(Note: `build-a010.ps1`'s printed banner `A10-G1..A10-G6 PASS` reflected exit code `0` for compilation, unit tests, custody, and receipt determinism—it did not assert the `R@10 >= 13/32` criterion inside `A10-G5`.)*

### Added Modules
- `src/optical_branch_router.odin` — centered 2D query geometry telemetry (`Z_peak`, `R_bar_cloud`, `margin_1_10`, `V_conf` in `bridge.mean`-centered space), zero-peeking LOO calibration (`router_calibrate_thresholds`), precomputed unit lens centroids (`Optical_Lens_Centroids`, `9,072` coherent hubs on `H0-SCALE`), `Direct` top-3 MRR Shield, `Dwell` Relay-Coherence Floor (`max(s0, min(<z0, e_h>, <e_h, e_c>))`), and `Vacuum` probability-conserving abstention (`P_vac + sum_c R+(c) == 1.0`).
- `src/a010_router_runtime.odin` — live `H0-SCALE` 3-mode comparison (`mode_a` reproducing `a009` `grid_2_moderate` verbatim, `mode_b` conservative, `mode_c` balanced), per-query telemetry for all `4` abstention probes + bottom `4` judged queries, and the `32`-pair real cross-doc/cross-heading masked-edge `2`-hop suite.
- `src/a010_router_test.odin`, `cli-a010-router/main.odin`, `build-a010.ps1` targeting `G:\looking-glass-db-a010-target\`.

### A10-G1 through A10-G6 Summary
| Gate | Result | Measured Evidence |
| --- | --- | --- |
| **A10-G1 · Custody & `1 MiB` stack** | **PASS** | `STAGE2` (68 files), dep baseline (70 entries), `bionic-jina`, `thist-space`, and `A002`–`A009` receipts matched pre/post (`0` mismatches). PE stack reserve `1,048,576` B on test & CLI exes. `60/60` tests passed. |
| **A10-G2 · 2D Vacuum on anisotropic cone** | **PASS** | `raw_c0(in=0.519, ood=0.650)`, `ood(Z=1.147, R=0.210)`: 1D `theta_vac` caught **`0/4`**, 2D `Z_peak + R_bar_cloud` caught **`4/4`** with **`0/8`** false abstentions and exact conservation (`<= 1e-12`). |
| **A10-G3 · Direct-Branch MRR Shield** | **PASS** | `top3=[0, 1, 2]` strictly locked (`0.0000` MRR loss despite high-flux distractor at index 7); companion gold index 13 rescued into tail (`rank 8`). |
| **A10-G4 · Dwell Relay-Coherence Gate** | **PASS** | Low-direct-cosine 2-hop target (`s0=0.38 < 0.42`, `relay_cos=0.66`) unlocked (`opt=0.5232`, `winner=0`, vs `0.0000` under `a009` 1-hop floor); unrelated high-flux neighbor (`s0=0.18, t_leg=0.16`) stayed strictly `opt=0.0000`. |
| **A10-G5 · Live `H0-SCALE` & `32` masked-edge pairs** | **PARTIAL** | All `28` queries + `32` pairs completed on `cuda_sm86` (`0` exactness MM, `loo_zero_peeking_ok=true`). **`MRR@10 >= 0.50` PASS** (`0.5317` / `0.5335` vs `0.4426` `a009`). 2D abstention `0/4 → 2/4` logged verbatim. **`R@10 >= 13/32` NOT MET**: `arm_d` reached `6/32` R@10 (while lifting `R@5: 3 → 4/32` and `MRR@10: 0.0398 → 0.0639`). |
| **A10-G6 · Zero warm allocs & determinism** | **PASS** | `1,000` warm 3-Branch routed cycles: `0` allocs, `0` resizes, `0` live bytes, `0` bad frees. Static hygiene clean. Byte-identical double-run `LOOKING-GLASS-DB-A010-RECEIPT.json` (`6,895` B · `72c4ee10cfed4d1a0d211c31c54d05bfabd7afce8d0948f231330f10fca8f358`). |

### Live `H0-SCALE` 3-Branch Comparison (`5,040` spans, `24` judged + `4` abstention, LOO zero-peeking)
All-24 calibration: `z_vac_hat=3.4644`, `r_cloud_vac_hat=0.5681`, `c0_vac_hat=0.3458`, `v_conf_vac_hat=0.7474`, `z_direct_hat=4.8321`. `Dense@10=33/59`, `Active Graph@10=28/59`, `Gold in Union=40/59`, `coherent_lens_count=9072`, `promoted_well_count=16`, frozen Jina `31/59`.

| Mode | Matched R@10 | Full R@10 | `+Resc / -Disp` | MRR@10 | nDCG@10 | Judged `Dir/Dwl/Vac` | Abst `Dir/Dwl/Vac` | Abst Unk (`/4`) | Abst Mean `P_vac` | False Abst (`/24`) |
| --- | ---: | ---: | ---: | ---: | ---: | :---: | :---: | ---: | ---: | ---: |
| `mode_a_a009_flat_baseline` | **`34/59`** | **`34/59`** | `+2 / -1` | `0.4426` | `0.4098` | `0 / 24 / 0` | `0 / 4 / 0` | `0/4` | `0.0257` | `0/24` |
| `mode_b_router_conservative` | `32/59` | `30/59` | `+2 / -3` | `0.5317` | `0.4536` | `12 / 10 / 2` | `2 / 0 / 2` | **`2/4`** | `0.2599` | `2/24` |
| `mode_c_router_balanced` | `32/59` | `30/59` | `+2 / -3` | **`0.5335`** | **`0.4540`** | `12 / 10 / 2` | `2 / 0 / 2` | **`2/4`** | `0.2585` | `2/24` |

### 2D Geometric Telemetry (`mode_c_router_balanced`, Zero Peeking)
| Query ID | Type | `c0` | `Z_peak` | `margin_1_10` | `R_bar_cloud` | `V_conf` | Routed Branch | `P_vac` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- | ---: |
| `QS25` | Abstention | `0.3932` | `5.2388` | `0.1269` | `0.6776` | `0.8388` | `Direct` | `0.0096` |
| `QS26` | Abstention | `0.4519` | `5.6180` | `0.1504` | `0.7336` | `0.8668` | `Direct` | `0.0044` |
| `QS27` | Abstention | `0.2696` | `3.1412` | `0.0604` | `0.5006` | `0.6430` | **`Vacuum`** | `0.5100` |
| `QS28` | Abstention | `0.2567` | `2.3007` | `0.0328` | `0.6038` | `0.5895` | **`Vacuum`** | `0.5100` |
| `QS18` | Judged (bot-1) | `0.3124` | `2.0890` | `0.0375` | `0.6040` | `0.5631` | `Vacuum` | `0.5100` |
| `QS16` | Judged (bot-2) | `0.3894` | `3.7071` | `0.0991` | `0.5681` | `0.7474` | `Vacuum` | `0.5100` |
| `QS09` | Judged (bot-3) | `0.4175` | `3.4644` | `0.1171` | `0.6553` | `0.7607` | `Dwell` | `0.0003` |
| `QS17` | Judged (bot-4) | `0.3815` | `6.2938` | `0.1411` | `0.5222` | `0.7611` | `Direct` | `0.0077` |

### Real `H0-SCALE` `32`-Pair Cross-Doc / Cross-Heading Masked-Edge `2`-Hop Lenses
`mean_shared_lenses=3.78125`, `mean_target_dense_cos=0.4396`; natural branch split under `th_all`: `Direct=8, Dwell=20, Vacuum=4`.

| Arm | R@5 | R@10 | MRR@10 | Gold in Union |
| --- | ---: | ---: | ---: | ---: |
| `arm_a_dense_only` | `0/32` | `1/32` | `0.0052` | `1/32` |
| `arm_b_passive_69k` | `0/32` | `5/32` | `0.0213` | `5/32` |
| `arm_c_a009_flat_rdr` | `3/32` | `6/32` | `0.0398` | `13/32` |
| **`arm_c_optical_graph`** | `3/32` | **`13/32`** | **`0.0739`** | **`13/32`** |
| `arm_d_a010_cons_rdr` | **`4/32`** | `6/32` | `0.0639` | `13/32` |
| `arm_d_a010_bal_rdr` | **`4/32`** | `6/32` | `0.0467` | `13/32` |

- **Timings (`TIMING-SIDECAR-A010.json`, `cuda_sm86`):** total `17.95s` (`prep=16.61s`, `modes=0.01s`, `masked_edge=1.33s`).

### Honest Negative Findings & Scope Limits (`HOLD`)
- **Why `QS25` and `QS26` defeated 2D centered geometry:** On real Jina-v5-Nano embeddings, `QS25` (`Z_peak=5.24, R_bar_cloud=0.678, V_conf=0.839`) and `QS26` (`Z_peak=5.62, R_bar_cloud=0.734, V_conf=0.867`) both form genuinely sharp, tightly clustered near-neighbor matches in `H0-SCALE`—stronger on every 2D axis than judged queries `QS18`, `QS16`, and `QS09`. Separately catching `QS25`/`QS26` requires lexical/entity-grounding or non-vector evidence beyond centered cosine cloud geometry.
- **Why `arm_d_a010` stayed at `6/32` R@10 despite lifting `R@5` (`3 → 4/32`) and `MRR@10` (`0.0398 → 0.0639`):** Additive optical terms on top of raw cosine `s0` still give high-cosine Dense distractors (`s0 ≈ 0.70–0.85`) any shared-lens bonus, leaving `2`-hop targets (`mean s0 = 0.4396`) below the `~0.35` cosine cliff, while `8/32` pairs routed to `Direct` (locking top-3 dense distractors). Reaching `>= 13/32` without tuning requires **rank-space fusion (e.g. RRF) or optical-geodesic ranking inside `Dwell`**, not additive cosine logits.
- **Qualification remains `HOLD`**; AI-only review; zero `H1` access or production promotion occurred.

## a011 · Fovea+Periphery Spectral Quantizer, Razor QJL, Compressed RDR, Multi-Space Belnap Join & Rank-Space Dwell RRF

**Disposition:** **`COMPLETED`** (`A11-G1..A11-G4` & Section 0/2 obligations verified; note the `OWNER:GO` prompt truncated after the `A11-G4` table row, so `A11-G5..A11-G7` were executed directly from Sections 0 & 2). Evidence is `proposed / HOLD`. All `60/60` inherited `a002`–`a010` tests, `Orraea-Odin/bionic-quant/`, and `build-a010.ps1` remain untouched; `a011` adds `4` source modules, `cli-a011-spectral`, `build-a011.ps1`, and `8` new tests (**`68/68` passing in `35.0557201s`**, `0` leaks, `0` bad frees, `0` warm spectral/RRF allocations).

### Added Modules
- `src/spectral_fovea_quant.odin` — orthogonal Fovea (`32` × `i8` + `f16` round-strictly-UP bound) + Periphery (`3×256` signed block Hadamard + `4`-bit TQ4 + `f16` round-strictly-UP `e_perp_i` + `96 B` 1-bit QJL sign plane), Per-Block outward-bounded `u8` LUT (`Per_Block_LUT`), Iron Gear `0`-flip early stop, Razor Gear unbiased QJL+CRN estimator, and matched Flat Had-TQ4 control.
- `src/compressed_domain_algebra.odin` — exact-isometry compressed-domain `4`-state RDR Continuation/Gram-Schmidt algebra (`0` raw `f32` row reads) and `pairwise_cancel_margin` over agreeing peripheral nibble codes.
- `src/multispace_belnap_join.odin` — disjoint `Frozen Gemma-300M Q4 × Live Bionic-Jina Q8V` Belnap `4`-valued rank/set join (`0` cross-space dot products), LOO zero-peeking cross-model abstention diagnostics, Rank-Space `Dwell` RRF Closure (`k_rrf = 20`), and live `a011_run_full_suite`.
- `src/a011_spectral_test.odin`, `cli-a011-spectral/main.odin`, `build-a011.ps1` targeting `G:\looking-glass-db-a011-target\`.

### Fovea+Periphery Iron Gear & Razor Gear QJL on Real `H0-SCALE` (`5,040 × 28` queries each)
| Model | `mean(e_fovea)` | `mean(e_perp)` | `mean(e_flat)` | Shrinkage | Iron Reads (Fov / Flat) | Reads Saved | Bracket Viol / Flips | Flat / Fov TQ4 / QJL Bias | Flat / Fov TQ4 / QJL RMSE | Top-10 Overlap (Flat / Fov / QJL) |
| --- | ---: | ---: | ---: | ---: | :---: | ---: | :---: | :---: | :---: | :---: |
| `h0_gemma300_q4` | `0.00174` | **`0.06747`** | `0.09970` | **`0.677×`** | **`193.9`** / `732.0` | **`73.5%`** | `0 / 0` | `-0.00349` / `-0.00002` / **`-6.16e-7`** | `0.00549` / `0.00237` / **`0.00180`** | `93.9%` / `95.4%` / **`96.8%`** |
| `h0_bionic_jina_live` | `0.00192` | **`0.07345`** | `0.09981` | **`0.736×`** | **`167.5`** / `482.5` | **`65.3%`** | `0 / 0` | `-0.00309` / `+0.00002` / `+0.00003` | `0.00510` / `0.00258` / **`0.00195`** | `93.2%` / `93.9%` / **`97.1%`** |

### Compressed-Domain RDR Algebra & Pairwise Residual Cancellation
- **Unit (`A11-G4`):** `ov10=0.90`, `raw_f32_reads=0`, `pairwise(tighter=1000/1000, flips=0)` (plus `A11-G2` `ratio=0.486, saved=3.8%`, `A11-G3` `bias=-0.00004, rmse 0.00342 → 0.00268`).
- **Real `H0-SCALE` (`24` judged queries, `1,000` top-10 close pairs):** `raw_f32_reads=0`, **`top10_overlap_vs_f32 = 87.1%`**, **`pairwise_tighter = 1,000 / 1,000` (`100%`)**, **`pairwise_sign_flips = 0`**, `mean_indiv_lut_bound = 0.04344` → **`mean_pair_lut_bound = 0.02210` (`1.97×` tighter)**.

### Disjoint Multi-Space Belnap Join (`Frozen Gemma-300M Q4 × Live Bionic-Jina Q8V`, `0` cross-space dots)
- **Judged Recall@10:** Gemma alone **`33/59`**, Jina alone **`33/59`**, **Joined Belnap RRF: `35/59`** (`+2` gold spans over both single encoders).
- **LOO Cross-Model Consensus:** `mean_rbo_judged=0.4791` vs. `mean_rbo_abst=0.2519` (`1.90×` lower); `rbo_vac_hat_all24=0.1361`, `comb_vac_hat_all24=0.4418`; `abst_caught_rbo=2/4`, `abst_caught_comb=2/4`, `false_abst_rbo=2/24`, `false_abst_comb=2/24`.

| Query ID | Type | `jaccard_top10` | `overlap_top20` | `rbo_top20` | `jina_v_conf` | `comb_score` | `abstain_rbo` | `abstain_comb` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| `QS25` | Abstention | `0.3333` | `7` | `0.6741` | `0.8388` | `0.7565` | `false` | `false` |
| `QS26` | Abstention | `0.1765` | `7` | **`0.1143`** | `0.8668` | `0.4905` | **`true`** | `false` |
| `QS27` | Abstention | `0.1111` | `4` | `0.1620` | `0.6430` | **`0.4025`** | `false` | **`true`** |
| `QS28` | Abstention | `0.0526` | `3` | **`0.0570`** | `0.5895` | **`0.3233`** | **`true`** | **`true`** |
| `QS09` | Judged (bot-1) | `0.1111` | `6` | `0.1273` | `0.7607` | `0.4440` | `true` | `false` |
| `QS16` | Judged (bot-2) | `0.0526` | `5` | `0.1361` | `0.7474` | `0.4418` | `false` | `false` |
| `QS18` | Judged (bot-3) | `0.3333` | `8` | `0.2139` | `0.5631` | `0.3885` | `false` | `true` |
| `QS06` | Judged (bot-4) | `0.0526` | `6` | `0.2248` | `0.8378` | `0.5313` | `false` | `false` |

### Rank-Space `Dwell` RRF Closure (`k_rrf = 20`)
- **1-hop `H0-SCALE` (`24` judged):** **`MRR@10 = 0.5514`** (up from `0.4426` `a009`, `0.5137` `grid_0`, `0.5335` `a010`), `nDCG@10 = 0.4507`, `matched_r10 = 31/59`, `Dir/Dwl/Vac = 12 / 10 / 2`.
- **`32`-Pair Real `H0-SCALE` Masked-Edge `2`-Hop Lenses:**

| Arm | R@5 | R@10 | MRR@10 |
| --- | ---: | ---: | ---: |
| `dense_only` | — | `1/32` | — |
| `passive_69k` | — | `5/32` | — |
| `opt_graph` (`a009`/`a010` ref) | `3/32` | `13/32` | `0.0739` |
| `a011_natural_dwell_rrf` | `2/32` | **`11/32`** | `0.0559` |
| **`a011_explicit_dwell_rrf`** | **`3/32`** | **`13/32`** | **`0.0776`** |

- **Receipt & Timings:** Byte-identical double-run `LOOKING-GLASS-DB-A011-RECEIPT.json` (`5,487` B · `6e1f37d9d41cf7a2a7e7b2f03d5b633ad673cf64a67ababb145f03fa4d68ec39`), `TIMING-SIDECAR-A011.json` (`110` B · `4a2b444ae7a5f3a49fa19a9c47150b9d52c9e15dff099e4a1b47cfb8bae3a1a3`, `cuda_sm86`, `22.03s`). PE stack reserve `1,048,576` B on test & CLI exes; `STAGE2` (`68`), dep baseline (`70` incl. `bionic-quant`), `bionic-jina`, `thist-space`, and `A002`–`A010` unchanged pre/post.

### Honest Scope Limits (`HOLD`)
- Cross-model RBO caught **`QS26`** (which fooled single-model Jina at `V_conf=0.8668`) and **`QS28`**, while combined `rbo + V_conf` caught `QS27` & `QS28`; **`QS25`** still passed BOTH encoders (`jaccard=0.3333, overlap20=7, rbo=0.6741, V_conf=0.8388`), reflecting genuine shared cross-model semantic overlap in `H0-SCALE`.
- `a011_natural_dwell_rrf` raised masked-edge `2`-hop `R@10` from `6/32 → 11/32` while setting a new `1`-hop `MRR@10` high (`0.5514`, `matched_r10 = 31/59` vs `33/59` Dense); explicit multi-hop `Dwell` RRF hit **`13/32`** (`MRR@10 = 0.0776`).
- An earlier `stage 6` Gemma read failure did not reproduce after switching the read path to `A006_H0_VECTORS_GEMMA` with explicit stderr diagnostics.
- Qualification remains **`HOLD`**; AI-only review; zero `H1` access or production promotion occurred.

