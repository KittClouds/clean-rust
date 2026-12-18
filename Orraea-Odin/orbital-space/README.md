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
