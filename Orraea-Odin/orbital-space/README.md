# ORRÆNIX Orbital Space — Sprint 1

Campaign `ginger-kitsune-odin-lab-v01`, attempt `orbital-space-a001`. This is a clean-sheet Odin physiological reference that complements `thist-space`: Thist carries hierarchy and warped-path geometry; Orbital carries contextual quaternion fibers, relation transport, gauge-aware loop diagnostics, and bounded crystallizing dynamics.

**Authority:** proposed. **Scientific qualification:** HOLD. The gates below are deterministic synthetic math and engineering checks. They do not establish real-corpus utility, production readiness, or reproduction of unrecovered Rust commits `86dd6ffa` / `ea105b3b`. First Breath is not a performance target. H1 holdouts are not used. Holonomy emits review signals and never adjudicates truth. The S3-to-S2/R3 projection is display-only and is not retrieval scoring.

## Locks and formulas

### 1. Conserved identity and B4 fiber

An anchor is `(Entity_ID, Bundle_ID, b ∈ R^D)` with `D ≤ 64`. Fiber state is Cartesian `z=(w,x,y,u) ∈ B4`, radius `||z||₂` (contextual crystallization). The exact origin is a present, unframed state; missing entities and incompatible bundles have distinct `Lookup_Status` values. A left unit quaternion action `z' = qz` never changes the anchor. The real fiber score is

`<z1,z2>H = Re(conj(z1) z2) = w1w2+x1x2+y1y2+u1u2`.

Thus an origin query returns exactly zero on all fibers, with no missingness penalty. The U(1) disk is the `y=u=0` slice. The Hopf map uses spinor coordinates `z1=w+xi`, `z2=y+ui`: `(2(wy+xu), 2(xy-wu), w²+x²-y²-u²)`.

### 2. Quotient and directed transport

Quotient mode compares only conserved base anchors via spherical angle. Transport mode applies `(R_base,q)`; fiber-only relations leave `b` bitwise untouched and map `z→qz`. At the exact origin, transport explicitly seeds `e0`. Quaternion composition is Hamilton composition in application order and is non-commutative. Optional local base maps use `I + V(R-I)Vᵀ`, with `k≤8`, orthonormal columns and a local orthogonal matrix. Composition of two such compact maps is accepted only when their registered bases match; incompatible bases fail closed.

### 3. Edge connections and sheaf fallback

An edge carries a unit rotor. A path composes `Uγ=U_L…U_1`. Under node gauges `g`, states transform as `z_v'=g_vz_v` and edges as `U'_(u→v)=g_v U_(u→v) g_u⁻¹`; only `gauge_rev` advances. Cross-level relations use `E=||A z_u-B z_v||²`. In this representation, a quaternion is also the C² spinor `((w+ix),(y+iu))`; the complex C² inner product yields a nontrivial gauge-invariant Bargmann cycle phase. A scalar C¹ product would telescope to a real value, so it is not used as an orientation detector.

### 4. Holonomy and epistemic boundary

For a closed path, `H_C=U_L…U_1` and `Ω=2 acos(clamp(Re(H_C),-1,1))`. Two based loops use `Re(H1 H2 H1⁻¹ H2⁻¹)` as a gauge-invariant commutator signal. The undirected cycle rank is `β1=E−V+c`; a tree returns `Tree_No_Holonomy_Authority`. Signals carry the current cursor stamp and indicate tension only.

### 5. Crystallizing dynamics

For normalized weighted directions `ξ_m`, stable softmax weights are `α_m ∝ w_m exp(κ<z,ξ_m>)`, `μ=Σα_m ξ_m`, and `γ(s)=s/(s+s0)`. The update is `z' = R_stage ((1−η)z + η γ μ)`. Since `||μ||≤1`, `γ<1`, and `0<η<1`, the update stays strictly inside B4 without a clamp. `evidence_covariance` and a fixed-order symmetric 4×4 eigensolver expose the origin threshold `γκλmax(Σ)`.

## ORBP01 persistence

Serialization uses explicit little-endian fields, BLAKE3-256 over the complete file with the digest slot zeroed, and validates all lengths and values before returning records. One source-specification conflict was corrected openly: the requested “64-byte header” cannot contain the listed fields (68 bytes before padding), and the listed four u64 cursors + 32-byte digest + u32 contract also require 68 bytes. This implementation uses an **80-byte header** and **72-byte padded stamp block**, preserving every field, adding explicit bundle/sheaf counts, and requiring zero reserved tails. This is an implementation extension; consumers must use the constants in `src/pack.odin`, not assume a 64-byte v1 layout.

## Verification gates

`build.ps1` uses `C:\Tools\Odin\dev-2026-12\odin.exe`, `-o:speed -microarch:native -vet -vet-packages:orbital_space`, with bounds checks left enabled. Compilation occurs under `G:\orraea-odin-target\orbital-space`; binaries are copied to `C:\orbital-space-target` and the copied test runner is executed there.

- **O1:** base conservation over 64×128×16 operator applications; 1,000 left-invariance cases; U(1) inner-product checks; zero-score origin checks; missing/bundle/stale-cursor distinctions; display Hopf orbit invariance.
- **O2:** 256 inverse/directed-departure cases; non-commutative witness; 128 local rank-2 orthogonal round trips in D=64; synthetic role/template decoupling control.
- **O3:** 128 gauge-transform and three-hop recruitment trials; top three transported facets retain the correct role; rank-2 sheaf and unitary sheaf special-case checks.
- **O4:** cycle twist and base-point checks, gauge invariance, equal-overlap spinor Bargmann orientation reversal, commuting/non-commuting loop sensor, and a corrupted-tree honesty guard.
- **O5:** 64 starting states for unanimous, bipolar, 3-stage and cross-polytope regimes at `(γ,κ,η)=(0.9,2.5,0.5)`; origin spectral thresholds; deterministic antipodal 64-pole near-isotropic control; ORBP01 disk-byte round trip; seven bit-flip/truncation/extension refusals; 1,000 warmed calls on each of five hot functions, zero tracker allocations and bad frees.

The local low-rank mapping, role/template factorial, gauge/recruitment fixture and pack corruption corpus are bounded synthetic controls, not corpus-wide claims. The sample graph has four nodes; no scale, recall-quality, or scientific-validity claim follows from these gates.

## Hooks and limits

Next integration hooks are typed `Entity_ID`/`Bundle_ID` adapters from `thist-space`, source/evidence binding to `orraea-memory`, and a downstream consumer for `Holonomy_Tension_Signal`. No adapter is wired into those systems in this sprint. No external model, process, named pipe, BM25 scorer, or mapped-file API is used in this package.

## Sprint 2 — Astrolabe and Sextant (`orbital-space-a002`)

Sprint 2 adds train-only quotient/role-lift math, antipode-safe query preparation, full-pool weight feasibility checks, additive transported-candidate retrieval, joint base × B4 orbit cells, exact top-k branch-and-bound, U(1) support bounds, and route-consensus ranking. Sprint 1 records and the ORBP01 wire format are preserved. The Sprint 2 CLI rejects Sprint 1 receipt paths and any path inside `real-dev-crucible`.

Run `build.ps1` to compile under `G:\orraea-odin-target\orbital-space`, copy Sprint 2-only binaries to `C:\orbital-space-target`, execute the copied test binary, and emit a deterministic receipt with a SHA-256 sidecar. The canonical JSON has no wall-clock fields.

**Verified engineering checks:** all 6 tests passed with bounds checks enabled, `-vet`, zero tracking-allocator leaks and zero bad frees. O1–O5 passed. O6 synthetic subchecks passed: D=64 Woodbury whitening matched an independent dense reference within `1e-12`; the role projection was orthonormal and its lift stayed strictly inside B4; unframed scoring equaled base cosine; chord-difference probes passed at obtuse and antipodal angles; and the full-pool weight statuses matched their fixtures. Across 128 queries over each of structured and isotropic 1,024-record fixtures, Sextant returned exact top-10 parity with zero false exclusions. The structured run skipped 122,880 of 131,072 item visits (93.75%). Five required hot entry points plus the integrated consensus path each ran 1,000 warmed calls with zero allocations and bad frees. A 64-entity synthetic graph test confirms that additive search combines two transported routes, raises the target score, and attaches the cycle's `Holonomy_Tension_Signal` to the hit. U(1) top-k uses the exact closed-form support `|g|`; the requested greedy corner-cutting loop is not implemented, so this part of O6 remains an explicit implementation deviation.

**Remaining O6 seam:** the caller-buffered `astrolabe_search_additive_consensus` path now feeds route-transported states into the attractor, applies a nonnegative bounded score boost, and carries tension evidence on each affected hit. The O6 receipt remains `partial` because U(1) uses its exact closed-form solution instead of the requested polygon corner-cutting procedure.

**O7 is blocked.** Four explicitly allowlisted preprocessed DEV binaries were hashed and header-read only. No source/task manifest, task labels, or raw 768D train/evaluation vectors were available in that approved input set, so the five matched real-DEV arms were not run. Their metadata-only inventory is `C:\orbital-space-target\real-dev-astrolabe\DEV-BOUNDARY-REPORT.json`. **O8 is blocked** pending approved frozen Gemma/Jina embeddings and structure-derived facets/edges for at least 16 DEV modules. No handcrafted vectors were substituted. The H1/reserved split was neither enumerated nor read.

The canonical receipt is `C:\orbital-space-target\ORBITAL-SPACE-SPRINT2-RECEIPT.json`; overall status is `partial`, authority `proposed`, and scientific qualification `HOLD`. Synthetic exactness does not qualify real-corpus utility or production use.

## Sprint 3 — Adaptive U(1), CLI memory audit, and bounded DEV replay (`orbital-space-a003`)

Sprint 3 preserves the Sprint 1 persistence layout and Sprint 2 receipt. The U(1) search now starts from an `m`-gon, raises narrow annuli to a 12-direction aperture, and greedily adds the unresolved candidate's maximizing phase. Candidate support radii are admissible upper bounds; the search returns only after the exact top-k order is certified, including deterministic ID ties. The five phase/radius distributions passed at `m=4`, `8`, and `12`: 15 searches, 209 adaptive corner cuts, zero top-10 mismatches, zero false certificates, and zero warm allocations. The exact `|g|` calculation remains the independent test oracle.

The CLI now runs O1–O6 under a tracking allocator and separately tracks its receipt writer. The bounded gate path recorded 198 allocations and 198 frees with zero outstanding allocations or bad frees. Receipt formatting recorded 9 allocations and 9 frees with zero outstanding allocations or bad frees. The final 50-iteration debug CLI process soak and exact exit-code counts are recorded in `C:\orbital-space-target\orbital-space-a003\stress\HEAP-STRESS-REPORT.json`. The earlier `0xC0000374` heap-corruption status did not reproduce in that run; this does not establish the original cause.

The fresh real-DEV replay used only the nine H0-SCALE and Observatory inputs in the pinned `REAL-DEV-CRUCIBLE-MANIFEST.json`; no H1 or reserved split was inspected. On H0-SCALE, full-pool flat cosine reached Recall@10 `0.5833` (Gemma) and `0.5556` (Jina), while the one-hop and previous S3 transport paths reached `0.1528` and `0.1875`. On Observatory DEV, the prior train-even `t0/t1` to test-odd `t2` R2 local-orthogonal arm reached Hit@10 `43/48` (Gemma) and `35/48` (Jina). A fresh Sextant replay compared exact top-10 results with exhaustive ranking for both R2 and R4, both encoders, and both full-pool and query-root-excluded views: `96/96` matches per rank/model, with zero mismatches. Real-fixture item pruning was only `1.8%–2.8%`, so the synthetic 93.75% skip result does not transfer to this candidate set.

**O7 remains partial.** The five requested Astrolabe arms—especially train-only `W_T`, chord-difference/mediant weighting, and Two-Stage Orbit Lock—were not implemented or measured in this replay. R2/R4 results are recorded as prior local-orthogonal comparisons, not as Astrolabe results. **O8 remains blocked** because an approved frozen Gemma/Jina encoder asset path for new source-derived facets has not been established. No handcrafted embeddings were substituted. Sprint 3 is engineering evidence with scientific qualification `HOLD`.

Build and verify with `build-sprint3.ps1`. Its binaries are built under `G:\orraea-odin-target\orbital-space\sprint3`, copied to `C:\orbital-space-target\orbital-space-a003`, and the deterministic canonical receipt is `C:\orbital-space-target\ORBITAL-SPACE-SPRINT3-RECEIPT.json`. The real-DEV and heap-stress reports remain outside the repository under `C:\orbital-space-target\orbital-space-a003`.

## O8 Real DEV Follow-up (`orbital-space-o8-followup-a001`)

A separate local follow-up used the existing Rust embedding runner with frozen Gemma 300M Q4 and Jina v5 Nano Q4F16 assets, then exercised the actual Astrolabe additive and consensus APIs from an external Odin harness. Its 16-module fixture has 48 source-derived facets and 28 selected import relations (`beta1 = 14`). Four entity-disjoint eval tasks per model compared flat cosine, one-hop BFS, Evidence-filtered cosine, Astrolabe additive, and Astrolabe consensus. Evidence filtering improved Hit@10 from 3/4 to 4/4 for both models; additive matched that on Gemma and reached 3/4 on Jina. Consensus did not improve MRR; it lowered Gemma MRR. No hit carried a holonomy tension signal. The Odin Q8 Jina runner's 64 vectors averaged 0.946662 cosine to Rust Q4F16 outputs; this is not exact parity.

This is exploratory evidence only: four eval entities, programmatically source-derived queries with corresponding test/receipt targets, and an import graph that is not semantically adjudicated. O8 remains partial and qualification remains HOLD. One broad repository-root `rg` launched during layout research was interrupted; zero-scan compliance with the H1 boundary cannot be certified for this follow-up. Full results and the metadata-only inventory are at `C:\orbital-space-target\real-dev-astrolabe\tier3\O8-REAL-DEV-FOLLOWUP-REPORT.md` and `O8-FOLLOWUP-ARTIFACT-INVENTORY.json`.
