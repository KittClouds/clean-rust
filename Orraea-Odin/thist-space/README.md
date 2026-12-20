# thist-space: Sprint 3 (attempt thist-space-a003)

Package thist_space (Odin). Campaign ginger-kitsune-odin-lab-v01. Sprint 3 inherits a001 (SHA-256 6b69fe9b4d6b265f039692cff78a75952287de352e6e34b30f179a4c66df1186) and a002 (SHA-256 b9a2f3d0b0fe5d640b04b32fb838d818b834b51bffe8883ea6bec5ea8d9277c3); both receipts are preserved.

Status: completed. M1-M5 and M4-v2 pass. Authority: proposed. Qualification: HOLD. Review: AI-only, not human-adjudicated and not independently verified. No production qualification is claimed. Uncommitted for owner review.

Sprint 3 adds deterministic semantic product cells, exact tree-subtree and hub-shell floors, dual semantic cap/AABB bounds, and best-first grouped top-k search. Existing Sprint 2 M1-M5 gates remain in the run.

## Sprint 3 build and receipt

Build with Orraea-Odin/thist-space/build.ps1, then run:

    C:/thist-space-target/thist-space-cli.exe --out C:/thist-space-target/THIST-SPACE-SPRINT3-RECEIPT.json

Toolchain: C:/Tools/Odin/dev-2026-12; flags -o:speed -microarch:native -vet -vet-packages:thist_space, bounds checks enabled. The seven-test suite passes. Two official CLI runs produced byte-identical canonical JSON. Receipt SHA-256: b0b3e9b2f6c1c3a3cf63f4951fc42fa304d675e38e1cec3e786e8d19804d94e4 (12,540 B). The CLI refuses both Sprint 1 and Sprint 2 receipt names; both refusal checks returned exit code 2 and the original files remained byte-identical. The first Sprint 3 attempt, partial because the sidecar output subdirectory was not created, is preserved under C:/thist-space-target/attempts/thist-space-a003-run1-partial-before-m3-dirfix/.

### M4-v2 result

Each pool has 1,024 items, 16-dimensional unit semantic vectors, and 128 fixed queries. The structured pool uses multi-topic, branch-correlated vectors with centered noise; the stress pool uses isotropic vectors. Tree-LCA uses a 121-node ternary tree. Hyperbolic-Hub uses a 121-node H^8 forest and eight declared wells.

The theorem-backed floors rely on:

- Tree entry: outside a group's rooted subtree, every candidate route crosses its root, so d(q,x) = d(q,r) + d(r,x); inside it, the exact tree interval selects the applicable subtree case and the group minimum root offset bounds ancestor-well routes.
- Hub shells: metric triangle inequalities give d(q,x) >= |d(q,h)-d(h,x)|; intersecting all declared hub shells with the structural ball tightens the direct floor without assuming a shared Lorentz chart.
- Semantic enclosure: the spherical cap and coordinate AABB independently upper-bound u_q dot u_x; their minimum yields a conservative angular lower bound.
- Best-first search: groups are ordered by lower bound and stop only when the next lower bound exceeds the current kth outward upper bound.

| Structured pool ablation | Tree skip ratio | Hub skip ratio |
|---|---:|---:|
| Sprint 2 structural cells, ball floor, cap only, unsorted scan | 0.347679 | 0.000000 |
| + best-first order | 0.639862 | 0.000000 |
| + exact subtree-entry / hub-shell floor | 0.867821 | 0.027962 |
| + joint structural-semantic cells | 0.874184 | 0.645081 |
| + dual cap/AABB bound | 0.875900 | 0.759636 |

All five structured lanes returned exact top-10 IDs and distances for 128/128 queries on each base, with zero false exclusions. Final skip ratios exceeded 0.50 on both bases and strictly beat the Sprint 2 baseline.

| Isotropic stress pool | Tree skip ratio | Hub skip ratio |
|---|---:|---:|
| Structural baseline | 0.356056 | 0.000000 |
| Final product cells + exact floors + dual bound | 0.874947 | 0.693184 |

The isotropic lane is descriptive; its gate is exact top-k and zero false exclusions, not minimum pruning. All baseline/final lanes returned 128/128 exact top-k results with zero false exclusions.

Across 151,552 query-cell pairs, there were zero semantic-angle, direct-structural, or full-pathfinder enclosure violations. The AABB was strictly tighter than the cap on 61,685 pairs; the cap was strictly tighter on 23,051, so both bounds contributed. A passive gauge retained the tree stamp; cut_and_link invalidated cached cells; rebuilt Euler intervals and cells returned 128/128 exact queries with zero false exclusions. The warm test ran 1,000 exact group-bound calls and 1,000 successful branch-and-bound searches (500 per base), with zero warm allocations, leaks, bad frees, or search-counter inconsistencies.

### M4-v2 limits

These are fixed-seed synthetic pools, not a real retrieval corpus or a general performance claim. The hub and tree results cover only the specified dimensions, partitioners, and 128-query workload. Skip ratios describe eliminated item evaluations, not wall-time speedup. Error envelopes use the project's outward f64 allowances; they are not interval-arithmetic proofs. The isotropic case is a stress diagnostic, not a source of tuning claims.

## Sprint 2 historical documentation

Sprint 1 built organs 0-4:
- BCI-00 exact arithmetic;
- Moving-Forest Lorentz frames;
- true Ganea entailment cones;
- the sparse multi-hierarchy registry;
- the hyperbolic sidecar.

Sprint 2 adds three locks:
1. A certified `[8]f16` sidecar (THSP02) with exact f64 re-rank.
2. Organ 5, the metric-generic warped Pathfinder.
3. Organ 6, the distinction observers, with CHIASMA Pass I-B and Layer B.

## Build and reproduce

```powershell
& "Orraea-Odin\thist-space\build.ps1"
C:\thist-space-target\thist-space-cli.exe --out C:\thist-space-target\THIST-SPACE-SPRINT2-RECEIPT.json
```

Build flags: `-o:speed -microarch:native -vet -vet-packages:thist_space`, with bounds checks on. Odin is `C:\Tools\Odin\dev-2026-12`.

`odin test src` runs the same gate procedures as the CLI (`run_m1` … `run_m5`). The result is 6 of 6 tests passing, and the runner reports no memory issues.

The receipt is deterministic: no timings and no timestamps. Two official runs, plus a third run to a separate path, are byte-identical. Receipt SHA-256: `b9a2f3d0b0fe5d640b04b32fb838d818b834b51bffe8883ea6bec5ea8d9277c3` (10,685 B).

The CLI refuses to write `THIST-SPACE-SPRINT1-RECEIPT.json`. The Sprint 1 binaries and logs were copied to `C:\thist-space-target\sprint1-a001\` before rebuilding.

BLAKE3 comes from a read-only import of `../pharos-substrate` (`blake3_hash`). The static scan finds no memory mapping, no lexical scorer, no external processes, no pipes and no clock calls: 0 matches over `src/` and `cli/`.

## Files

| file | organ |
|---|---|
| `src/types.odin` | IDs, `Lookup_Status`, `Three_Cursor_Stamp` + `stamp_fresh`, `Error_Envelope`, RNG |
| `src/dyadic.odin` | Organ 0: BCI-00 exact binary32 (`Big_Int_640`) |
| `src/lorentz_frame.odin` | Organs 1-2: Moving-Forest frames, symbolic LCA, `cut_and_link`, passive gauge, Sarkar placement |
| `src/ganea_cone.odin` | Organ 3: entailment cones |
| `src/hierarchy_map.odin` | Organ 4: sparse registry, weighted LCA, product metric |
| `src/sidecar.odin` | THSP01 (kept so it can be refused) and **THSP02**: `f64_to_f16_rne`, `sidecar_interval_dot`, `sidecar_search_certified_topk` |
| `src/warped_pathfinder.odin` | **Organ 5**: `well_geodesic`, both bases, transport certificates, group lower bounds |
| `src/distinction.odin` | **Organ 6**: `Rat`, worlds, oracle, four observers, probes, Layer B, CHIASMA I-B |
| `src/space_test.odin` | gate chamber M1-M3, test entry points |
| `src/sprint2_gates.odin` | gates M3 (THSP02 part) and M4 |
| `src/sprint2_m5.odin` | gate M5 |
| `cli/main.odin` | runs M1-M5; writes the JSON receipt and `.sha256` |

## Formulas

**Organ 0 (BCI-00).**
- Every finite binary32 value is n·2^-149:
  - subnormal: n = ±fraction;
  - normal: n = ±(2^23+fraction)·2^(exp-1).
- |n| < 2^277. NaN and ±Inf fail closed with `Non_Finite_Input`.
- ±0 are numerically 0. The custody hex keeps `0x00000000` and `0x80000000` distinct.
- `dyadic_dot_f32` = Σ n(q_i)n(x_i), exact in units of 2^-298, held in a stack `Big_Int_640` (10×u64 plus sign; no heap).
- `dyadic_l1_delta_f32` = Σ|n(x'_i)-n(x_i)| on the committed stored bits, in units of 2^-149.
- `dyadic_transport_bound` is the exact min(‖q'-q‖₁‖x‖∞ + ‖q'‖∞‖x'-x‖₁, ‖q'-q‖₁‖x'‖∞ + ‖q‖∞‖x'-x‖₁).
- Each bound is validated outward in three ways:
  - it holds exactly;
  - it survives a fixed-width hex reload;
  - `big_to_f64_up` gives a binary64 value that, reconverted exactly, is ≥ the bound.

**Organs 1-2 (frames).**
- Geometry is the unit hyperboloid with J = diag(-1,+1,…) and curvature -c, with k = √c.
- Each edge has G = B(v,ℓ)·diag(1,R), where:
  - B(v,ℓ) = [[t, s vᵀ],[s v, I+(t-1)vvᵀ]];
  - t = cosh kℓ and s = sinh kℓ;
  - G⁻¹ = J Gᵀ J.
- `frame_distance`:
  1. finds the binary-lifting LCA a;
  2. composes only G(a←x)·p_x and G(a←y)·p_y, so the root-to-LCA prefix never enters floating point;
  3. returns d = (1/k)·acosh(-⟨X,Y⟩).
- Each product carries a rounding bound γ_n·Σ|G_ij v_j| plus the edge's Lorentz residual. These are summed into `local_error_sum`, propagated into a first-order `distance_error_bound`, and used to set `conditioned`.
- The stable chord replaces acosh when Q-1 < 2⁻¹⁰, when cancellation exceeds 2¹⁶, or on overflow. It sets `used_stable_fallback`:

  d = (2/k)·asinh(hypot(sinh(k(h_x-h_y)/2), √sinh kh_x·√sinh kh_y·‖u-v‖/2))

- `cut_and_link` (alias `relocate_subtree`) runs every check before its first write. These checks cover cycle, root move, edge validity and depth capacity.
  - On success it relinks one edge, rebuilds the lifting table of the moved subtree and bumps `bound_transport_rev`.
- `apply_passive_gauge(v, H_v)`:
  - G_v ← G_v·H_v;
  - each child edge G_c ← H_v⁻¹·G_c;
  - the anchor ← H_v⁻¹·anchor.

  ℓ and v are re-derived from G·e0, and `gauge_rev` is bumped.
- Sarkar placement: siblings are equally spaced around the reserved incoming parent ray, which is direction -v in the child frame. The sibling distance is (2/k)·asinh(sinh kℓ·sin(θ/2)).

**Organ 3 (cones).**
- X = (cosh h, sinh h·u) and A_X = (sinh h, cosh h·u).
- The query requires sinh h_X ≥ 2K; otherwise it returns `Inside_Exclusion_Ball` and fails closed.
- sin ψ = 2K/sinh h_X.
- cos Ξ = ⟨A_X,Y⟩_L / sinh d, where sinh d = √(q(q+2)) and q = Q-1 = ½⟨X-Y,X-Y⟩_L.
- X ≺ Y iff q > 0 and cos Ξ > cos ψ + eps (Strict) or cos Ξ ≥ cos ψ - eps (Inclusive).
- Every query carries its own `Relation_Kind`, K, policy and eps.
- `cone_chain_allowed` refuses cross-relation chaining.
- `is_ancestor_cone(a,b)` and `is_descendant_cone(a,b)` are distinct calls.

**Organ 4 (registry).**
- The registry maps (Entity_ID, Hierarchy_ID, Revision_ID) → []Frame_Handle.
- `hierarchy_distance` returns `Absent` if either entity is missing. It returns `Cross_Frame_Incomparable` across hierarchies or when the two entities share no frame. It never returns a silent 0.
- `weighted_lca_distance` sums edge lengths along the path.
- The product metric is D² = w_S·θ² + Σ_{j∈mask} w_j·d_{H,j}², with θ = arccos(clamp(⟨u_q,u_x⟩,-1,1)).
  - Weights must be strictly positive and are fixed at init.
  - A missing active factor returns `Absent`.
  - A mask bit outside the declared factors returns `Invalid_State`.

**Lock 1: THSP02 sidecar.**
- `f64_to_f16_rne` rounds once, directly from the binary64 bit fields, to nearest-even, with exact subnormals.
  - NaN, ±Inf and |x| > 65504 fail closed (`Non_Finite`). Signed zero is kept.
- A row stores only the 8 spatial coordinates as `[8]u16`: 16 B per row, so 5,040 rows take 80,640 B.
- x̂0 = √(1+‖x̃‖²) is reconstructed in f64. δ_j is half an ulp: 2^-25 for subnormals, 2^(e−26) for an exponent field e in 1..30.
- Q̂ = 1 + ½(‖q_sp−x̃‖² − ((‖q_sp‖²−‖x̃‖²)/(q0+x̂0))²). This is cancellation-free.
- Enclosure:
  - r_j = q0·x̃_j/x̂0 − q_j;
  - L1 = Σ|r_j|δ_j;
  - R2 = q0‖δ‖²/(2·max(1, x̂0−‖δ‖));
  - Q_lo = max(1, Q̂−L1−η);
  - Q_hi = Q̂+L1+R2+η.

  It follows from convexity of q0√(1+‖y‖²) (Hessian ≼ q0·I/x0). η = γ_48·(|terms|) + 4u.
- `sidecar_search_certified_topk` runs in two stages:
  1. Stage 1 brackets every row and keeps the k smallest upper bounds in a fixed array.
  2. Stage 2 re-ranks exactly in f64 only the rows with Q_lo ≤ Q_hi(k). Ties go to the smaller id.

  It allocates nothing; the caller passes the scratch.
- THSP02 layout:
  - magic `THSP02\0\0`, schema 2, row_bytes 16;
  - 64 B header plus 64 B stamp block plus rows;
  - BLAKE3 over the whole file, with the digest field zeroed.

  Every stored half must be finite. THSP01 is refused (`Bad_Magic`).

**Lock 2: Organ 5, warped Pathfinder.**
- b = √max(0, 1−(m/W)²).
- F(ℓ,m,θ) = hypot(ℓ, Wθ) if W²bθ ≤ mℓ (`Direct`), otherwise mθ + bℓ (`Dwell`).
  - F is C¹, convex and increasing in ℓ, and m-Lipschitz in θ.
  - ∂ℓF = max(b, ℓ/hypot(ℓ,Wθ)); it returns b at ℓ = θ = 0.
- `Base_Tree_LCA`:
  - every node is a well, with a monotone depth rate (0.35, 0.5, 0.65, 0.8, 0.95);
  - only the ancestor chain of a = LCA(q,x) is evaluated, with ℓ_v = d_T(q,x) + 2d_T(a,v), plus the direct route.

  Off-chain nodes are dominated: a longer ℓ and a rate no lower.
- `Base_Hyperbolic_Hub`: the direct route plus an explicit hub set, with ℓ_v = d(q,v) + d(v,x) through `frame_distance`.
- `.Absent` and `.Cross_Frame_Incomparable` propagate unchanged. `pathfinder_distance_entities` resolves entities through the registry; a DAG entity gives the min over its anchors.
- `pathfinder_distance_multi` is the min over anchors.
- Brackets are outward: F_lo = F(ℓ_lo, θ_lo) − η and F_hi = F(ℓ_hi, θ_hi) + η.
- `pathfinder_transport_certify` is stamp-checked: `cut_and_link` makes it `Stale`, while a gauge (`gauge_rev` only) does not.
  - Shared route: (C̄_w − C̲_x) + Δ + 2m·δ_θ + η < 0, where Δ is the sign-resolved slope bound over the h range and the moved θ brackets. It is exactly 0 when both candidates dwell.
  - Every other route of x needs a lower bound above D̄_w(q').
  - Verdicts: `Certified_Win`, `Uncertified_Route_Switch` or `Uncertified_Margin`.
- `pathfinder_group_lower_bound`:

  D̲_G = min(hypot(max(0,d(q,c_G)−e−R_G), Wθ̲), min_v F(d(q,v)−e+d̲(v,G), m_v, θ̲)) − η, with θ̲ = θ(u_q,u_G) − err − ρ_G.

**Lock 3: Organ 6, distinction.**
- Score sign lock s = −D_PF. Key K = (s, −ID), so ties go to the smaller ID.
- `Rat` is i128 num/den, GCD-reduced, with components capped at 2^62 so products fit. Overflow and zero denominators fail closed.
- Universe of 4-8 IDs: duplicates and size violations are refused.
- A world is exactly one entry per ID: unknown, aliased or omitted IDs are refused. An empty H gives `.Empty_World_Set`.
- The oracle reports, per world, the ordered top-k, the set, score certainty, delivery certainty, genuine underfill, and the tie worlds (equal scores inside the first k+1 positions).
- Observers decide whether x may beat w:
  - Rectangular: max_h s_x vs min_h s_w, with marginal eligibility.
  - Relational: max_h (s_x − s_w) over all worlds.
  - Conditional: the same, only over worlds where x is eligible.
  - Collective: max_h |{x ∈ G∩A(h) : K_x > K_w}|. For k = 1 it is also the margin B_G (−∞ if empty, < 0 excludes, = 0 decided by ID), cross-checked against the count.

  Each "may beat" set contains the next one, so Rect ≤ Rel ≤ Cond ≤ Coll = Oracle.
- Probes: `Change_K`, `Query_Shift`, `Predicate_Tighten`, `Admit_Candidate` and `Exact_Score_Request`. Each reports the survival deficit max(0, beaters−k+1), plus 1 if w can be ineligible.
- Layer B converts each f64 bracket outward to the dyadic grid 2^-40 (exact bit-field arithmetic, |x| < 2^20). The collective eye then counts x as a possible beater when hi_x > lo_w, or when hi_x = lo_w and x has the smaller ID.
- CHIASMA I-B, primary path:
  - `pullback_halfspace` maps the receipt r·z ≤ c to (rᵀM)p ≤ c − r·d, for every rank;
  - `enum_verts_rat` takes the vertices of P ∩ pullbacks, maximised at v = Mᵀu with offset u·d;
  - over a union, the result is the max over nonempty components, never a hull.
- CHIASMA independent reference (different code path): clip the square, take the image hull of M·p+d, clip by the receipt in z-space, then maximise u·z.

## Gate results (official receipt `b9a2f3d0…77c3`)

M1 and M2 are byte-identical to the Sprint 1 receipt fields (non-regression).

### M1 Moving Forest: PASS

- **Torture ladder** (endpoints at h = 2, angles ±π/3, shared boosts h ∈ {0,…,512}, global 0.37 rad rotation):
  - The reference 3.724203569553054 is reproduced analytically: acosh(cosh²2 + ½sinh²2) gives Δ = 0.
  - The symbolic-LCA error is 4.44e-16 at every depth through h = 512. No fallback was used, and the error bound is 7.6e-15.
- **Naive global control** (negative control):
  - error 4.0e-10 at h = 8;
  - **1.9e-3 already at h = 16**;
  - 0.937 from h = 24 through 256;
  - non-finite at h = 512.

  It fails earlier than the "past h = 32" wording in the GO.
- **Ternary tree** (121 nodes, 7,260 pairs, m = 2). Distortion max ρ/min ρ, where ρ = d_H/d_T:

  | scale | 0.5 | 1 | 2 | 3 | 4 |
  |---|---|---|---|---|---|
  | distortion | 657.86 | 55.77 | 1.701 | 1.277 | **1.1775** |

  - The drop is monotone.
  - Edge length error is ≤ 1.7e-16 and sibling-formula error ≤ 8.9e-16.
  - At scale 0.5, 6 pairs used the stable fallback.
  - The prior "about 1.18 at scale 4" agrees: 1.1775. However, the "Pass II" source document was not located. The nearest found figure is GF02's 1.182 for binary_d4.
- **Relocation** (128-node random tree, seed 19, m = 4, random SO(4) edge rotations, 32 relocations):
  - internal pair discrepancy 0 over 303 pairs;
  - stationary discrepancy 0 over 246,556 pairs;
  - root error 0;
  - exactly 1 edge mutated in 32 of 32 relocations;
  - `bound_transport_rev` bumped once in 32 of 32;
  - cycle attachments rejected with zero mutation in 32 of 32 (BLAKE3 state digest);
  - root move rejected cleanly.
- **Passive gauge** (16 SO⁺ gauges, boost ≤ 0.5 plus rotation): maximum change 4.9e-15 over 8,128 pairs, under the 1e-14 limit.
- Leaks: 0.

### M2 Cones and isolation: PASS

- **Cones** (N = 512, seed 19, h ∈ [0.35, 4], K = 0.1, Strict with eps 0):
  - 2,455 relations over 3,213 two-step paths;
  - **0 missing closures** and **0 reverse pairs**;
  - 16 of 16 exclusion-ball probes fail closed;
  - 512 of 512 self-pairs are `Coincident`;
  - 0 ancestor/descendant mismatches;
  - the cross-relation chain guard holds.
- **Legacy origin-angle control** on the same sample: 5,706 missing closures among 43,345 two-step paths.
  - The legacy figure of **153,210** was not found anywhere in the repository and was **not reproduced**.
  - Our control samples a different population, so the two counts are not comparable.
- **Isolation:**
  - cross-hierarchy query → `Cross_Frame_Incomparable`;
  - absent entity and absent revision → `Absent`;
  - the DAG entity keeps 2 handles under 1 ID;
  - weighted-LCA d_T matches brute-force BFS **bitwise** on 19,900 of 19,900 pairs, both directly and through the registry (edge weights are dyadic k/64, so path sums are exact);
  - the product metric shows 0 triangle violations in 1,000 triples (max excess -0.593);
  - a missing factor gives `Absent`, a masked-out factor gives `Present`, an undeclared mask bit gives `Invalid_State`, and a zero weight is rejected.
- Leaks: 0.

### M3 BCI-00 and THSP02 sidecar: PASS

- **BCI-00 (seed 20261214): all 100%.**
  - 2,000 of 2,000 dots match an independent oracle: a Kulisch accumulator fed through the hardware f32→f64 decode, not the bit fields.
  - 2,000 of 2,000 L1 deltas match.
  - 3,000 of 3,000 transport checks pass, 1,000 of them with joint query and vector moves.
  - 16,000 of 16,000 hex roundtrips pass.
  - 10 of 10 edge encodings decode correctly (±0, ±min subnormal, max subnormal, ±FLT_MIN, ±FLT_MAX, 1.0).
  - 3 of 3 non-finite inputs are refused.
  - Witness: a request of 1 + 3·2^-25 stores `0x3f800001` = 1 + 2^-23. The realized/requested ratio is exactly 4/3.
- **f16 rounding:**
  - 19 of 19 named cases, including the subnormal ties, the largest subnormal, the subnormal-to-normal carry and the overflow boundary;
  - **158,717 of 158,717 exhaustive checks**: every finite half and its negative round-trips, and every midpoint between consecutive halves goes to the even neighbour, with its two f64 neighbours going to the lower and upper half;
  - 7 of 7 overflow or non-finite inputs are refused.
  - Double-rounding witness 1 + 2^-11 + 2^-40: direct `0x3c01`, via f32 `0x3c00`.
- **Payload:** **80,640 B**; the file is 80,768 B. BLAKE3 `511b91be…efc7e`.
- **Enclosure:** **0 violations in 645,120 evaluations** (128 queries × 5,040 items, against the f64 on-manifold reference).
- **Certified top-10:** **0 of 128 top-1 flips** and 0 of 128 top-10 mismatches vs exact f64. These are the same items and queries as Sprint 1, where the old sidecar flipped 2.
  - Shortlist: mean 10.09, max 11.
  - Skip ratio: mean 0.99800, min 0.99782.
- **THSP02 file checks:**
  - roundtrip passes;
  - a THSP01 image is refused;
  - 1,542 of 1,542 corruptions fail closed: every header and stamp bit, 512 row bits, 5 truncations and 1 extension;
  - an on-disk single-bit corruption gives `Digest_Mismatch`.
- **Warm allocations:** 1,000 warm calls each of `frame_distance`, `ganea_contains` and `sidecar_interval_dot`, plus 16 certified searches, make **0** heap allocations.
- Leaks: 0.

### M4 warped Pathfinder: PASS (seed 20261217)

1. **Continuity, dominance and triangle:**
   - C¹ at the branch boundary over 500 trials: max relative value jump 3.3e-16, max slope jump 2.2e-16 (both < 1e-15);
   - single-well dominance: 0 violations in 500 two-well trials (33 dwell splits each);
   - triangle inequality: 0 violations in 2,000 triples on the tree-LCA base and 0 in 2,000 on the hyperbolic-hub base; max excess 0.
2. **Ancestor chain:** on a 121-node ternary tree (dyadic edges), the chain equals the exhaustive all-node search on 14,641 of 14,641 pairs, with max |diff| = 0.
3. **Clairaut sandwich** (32 pairs, w(h) = 1+β·tanh²(kh), banded lower and upper envelopes, N = 1…128):
   - 0 order violations: L ≤ U, L nondecreasing, U nonincreasing, gap nonincreasing;
   - 0 cases with L above the kernel upper route min(hypot(|a−b|,Wθ), F(a+b, 1, θ));
   - gap max 7.26 at N = 1, then 0.040 at N = 128 (mean 0.014).
4. **Pareto example** t = (0.5,0.5), d1 = (0.1,0.8), d2 = (0.8,0.1):
   - t wins under 0 of 1,001 linear weights;
   - m = 0.85 gives t = 0.7071 < d1 = 0.7327;
   - m = 0.60 flips to d1 = 0.56 < t = 0.70;
   - tan φc = m/(W²b) = 1.6136, and the branch switches there.
5. **Anchors and missingness:**
   - the two-anchor min matches in 200 of 200 cases;
   - an absent anchor or an absent semantic vector gives `Absent`;
   - an unknown entity gives `Absent`, and an entity only in another frame gives `Cross_Frame_Incomparable`;
   - a DAG entity takes the min over its anchors.
6. **Joint moves:** 1,000 moves, 250 of them traps.
   - Verdicts: 429 `Certified_Win`, 410 `Uncertified_Route_Switch`, 161 `Uncertified_Margin`.
   - **0 false certificates.**
   - Slack on dwell shared-well moves: **0** over 81 moves.
   - The increment is never above the naive 2d(q,q'); it is strictly sharper on 202 moves. 86 certificates would fail with the naive margin.
   - A gauge preserves the certificate; `cut_and_link` makes it `Stale`.
7. **Group exclusion:** 128 queries on each base.
   - Exact top-10 on 128 of 128 for both; **0 false exclusions** on either.
   - Skip ratio: 0.0084 on the tree-LCA base and 0.0 on the hyperbolic-hub base. The bound is sound but weak at this configuration (see limits).

   Warm allocations are 0: 1,000 calls each of `pathfinder_distance` (both bases), `pathfinder_group_lower_bound` and `pathfinder_transport_certify`.
- Leaks: 0.

### M5 distinction: PASS

- **Fixtures** (10 of 10). They were reconstructed from the GO's stated properties because the original ARGUS specimen file was not located.
  1. Specimen A = t, B = t−1, C = 2t+2 (B and C eligible iff t ≤ −3), plus a never-eligible D, with t = −10…10 and k = 1, w = A.
     - Certified: Rect no, Rel no, Cond yes, Coll yes, Oracle yes.
     - Excluded competitors: 1, 2, 3, 3.
     - So Cond = Coll = Oracle > Rel > Rect.
  2. Mutually exclusive witness (k = 3, A = 10, B = 5, C = D = 8, a_C + a_D ≤ 1): Coll = Oracle certify B (max 2 beaters); Cond does not (3).
  3. Zero-margin ID tie, both outcomes: margin 0 is decided by ID, and margin decision equals count decision.
  4. Genuine underfill is reported, and w is still delivered.
  5. Empty H gives `Empty_World_Set`, from the oracle, the observers and an exact-score probe.
  6. Duplicate ID, universe size 3 or 9, aliased world entry and admitting an existing ID are all refused.
  7. Omitted ID, unknown ID and a zero denominator are refused.
  8. Score, order and delivery certainty separate in three sub-tables.
  9. Unordered set certainty with order uncertainty.
  10. Probes on the specimen:
      - `Change_K` 1→2 exposes exactly one tie world (t = −3) and 13 underfill worlds, t ∈ [−2,10].
      - Deficits: Query_Shift 0→1, Predicate_Tighten 0→0, Admit_Candidate 0→1, Exact_Score_Request 0→0 (one world left).
- **Battery** (256 random tables, 4,590 decisions):
  - **0 false certainties**, 0 monotonicity violations, 0 collective/oracle mismatches, 0 margin/count mismatches;
  - certified Rect/Rel/Cond/Coll/Oracle = 165 / 192 / 210 / 254 / 254.
- **CHIASMA I-B** (seed 20261215, 192 cases, 64 per rank, 1-3 components): primary and polygon-image reference agree on all of the following.
  - **192 of 192 unions** and 379 of 379 components agree; 59 unions are empty.
  - 192 of 192 true claims are accepted and 192 of 192 wrong bounds are rejected.
  - Negative controls both refused:
    - the disconnected-hull false receipt: the hull gives 0, the union is empty;
    - false shared-symbol aliasing: the true min of 1+e1−e2 is −1, and the claim of 1 is refused.
- **Layer B** (64 instances, 1,155 decisions, 96 certified): **0 false certificates** and 0 outward-conversion violations. Non-finite input is refused.
- Warm allocations: 1,000 observer, oracle and bracket-eye calls, plus 20 probes, make 0. Leaks: 0.

### Sprint 1 record (attempt a001, superseded for M3)

- The Sprint 1 `[9]f16` sidecar (via f32): 90,720 B payload and **2 of 128 top-1 flips**, both within the certified f16 quantisation bound. That M3 was PARTIAL. Its BLAKE3 receipt and THSP01 file are preserved unchanged.

## Development record (kept, not hidden)

**Sprint 2 (a002)**, off-repo under `C:\thist-space-target\dev-a002\`:
- **Dev run 1** (receipt sha `de740f16…8973`): M5 passed; M3 and M4 failed. Both failures were in the harness, not in the organs.
  - M3 had 17 of 18 named RNE cases right. The expected value for 2^-14 − 2^-24 was written as `0x0400`, but that input is the largest subnormal (`0x03ff`); Python's IEEE half conversion confirms this. The case was corrected and the intended midpoint (2^-14 − 2^-25 → `0x0400`) added. The 158,717 exhaustive checks had already passed.
  - M4 had 9 "increment above naive 2d(q,q')" hits. All were moves with q' = q, where the well-shift brackets carried rounding widths of about 1e-16 while d(q,q') = 0 exactly. The move construction now sets the shifts to exactly 0 when there is no structural step.

  No thresholds changed.
- **Dev run 2** (sha `b9a2f3d0…77c3`): identical to the official receipt.

**Sprint 1 (a001):**
- Dev run 1 hit the M2 coincidence defect, fixed in `ganea_contains`.
- Dev run 2 matched the official a001 receipt.

## Known limits

- The η terms are γ-style forward error estimates, not interval-arithmetic proofs. The M3 enclosure is checked against an f64 reference that uses the same cancellation-free formula on the original spatial coordinates. "Exact" there means the on-manifold f64 value, with x0 recomputed from the spatial coordinates.
- The Clairaut sandwich uses banded lower and upper warp envelopes, solved by a Lagrange (Clairaut-constant) dual and primal pair. The continuous geodesic itself is not computed. At N = 128 the gap is converging (max 0.040) but not closed.
- Transport certificates are implemented for the hyperbolic-hub base only; `pathfinder_candidate` refuses the tree base. Group exclusion runs on both bases.
- Group exclusion skip ratios are low (0.8% and 0%). The test groups have random semantics, so the semantic caps are wide. The bound is sound but weak here, and this has not been tuned.
- The M5 fixtures and the four observer definitions are reconstructions written here. The ARGUS BCI-01 plan, the Constellation note and the "Thist A,B,C specimen" were not located (archive search and repository grep).
- The CHIASMA cases come from splitmix64 seeded 20261215, following the inherited generator's distributions. They are not Python's Mersenne-Twister stream, so they are different cases from the inherited 384-case study. Both the primary path and the reference are Odin code written in this attempt.
- `Rat` is i128 with a 2^62 component cap (overflow fails closed); `Big_Int_640` is not used here. The Layer B grid is 2^-40 with |x| < 2^20.
- From Sprint 1: `distance_error_bound` is first-order, Sarkar placement for m > 2 is planar, and the THSP stamp sits in a second 64-byte block.
