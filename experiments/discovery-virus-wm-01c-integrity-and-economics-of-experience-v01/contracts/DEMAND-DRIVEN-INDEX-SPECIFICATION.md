# Demand-Driven Index Specification (`DD1..DD4`, `AT1`, `AT2`)

- **Campaign:** `discovery-virus-wm-01c-integrity-and-economics-of-experience-v01`
- **Stage:** C1 (`src/demand_driven/mod.rs`)
- **Parent Sensing:** Frozen `DVRVGEN2` (`877,755` B, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`), `RV_E3` (`DenseHybrid`), deferral ON (`tau_defer = 0.40`).
- **Binding Refinements:** Refinement 1 (Zero-copy `DD1`, `FastDoc + Reset < 2 ms`), Refinement 2 (Exact lossless `AT2_EXACT_ELIGIBILITY_EXIT`), Refinement 5 (`DA-SELECT` single-pass exposure discipline).

## 1. Zero-Copy `DD1` Observation Representation & Reusable Arena
- **`BorrowedCandidate`:** Flat `Copy` struct (`184 B`) referencing `&'a str` slices directly in the source document via checked `u32` byte offsets (`start_byte`, `end_byte`) and token offsets (`tok_start`, `tok_end`). Contains **ZERO owned `String` fields and ZERO heap `Vec` pointers**.
- **Rejected-Span Bypass:** During integrated Pass 1 (`extract_borrowed_from_engine`), the ~92% `P6` spans failing `q < tau_exist (0.24)` are never materialized into `BorrowedCandidate`, never interned, and never written to postings.
- **`SurfaceInterner`:** Contiguous flat `bytes: Vec<u8>` arena + `(u32, u32)` span table + power-of-two open-addressed hash table with **exact byte equality verification** (100% immune to 64-bit hash collisions) and O(active keys) `dirty_slots` reset retaining full capacity across documents.
- **Postings Layout:**
  - `OfflineSymmetric`: Contiguous position-sorted Compressed Sparse Row (`CsrPostings`: `offsets: Vec<u32>` + `entries: Vec<WitnessHandle>`), built in 2 linear passes with zero per-key `Vec` allocations.
  - `CausalPrefixOnly`: Strictly streaming flat intrusive `SlabPostings` (`head`, `tail`, `nodes`), O(1) append after target evaluation, zero future visibility, zero per-key `Vec` allocations.
- **Compact Inline Buckets (`CompactKeyBucket`):** Inline `[CompactWitnessSlot; 4]` and `[CompactHypSlot; 4]` cover `DR7` (`R=4, max_hyp=4, COMPETING_PRESERVING, max_keys=512`) with **zero per-bucket heap allocations**.
- **Reset Contract (`DemandScratchArena::reset`):** Clears all vectors while retaining capacity (`free()` churn = 0 in steady state) and fail-closed verifies `active_keys == 0 && active_witnesses == 0`.

## 2. Candidate Organizations (`DD1..DD4`) & Cap Policies (`CAP2` vs `CAP3`)
| Organization | Active Rules | Cap Policy | Policy Class |
|---|---|---|---|
| `DD1` | Zero-copy borrowed workspace + arena | — | Exact infrastructure |
| `DD2` | `AQ0` exact-surface CSR postings | `CAP2` | Changed policy (`EXPOSED_DEVELOPMENTAL_SELECT`) |
| `DD3_CAP3` | Full `AQ0..AQ7` lazy factorized | `CAP3` (`BoundedCap1`: 48/576/24/128 + `DR7`) | **Exact implementation parity (`0` diffs vs `DR7_SP7_RG3`)** |
| `DD3_CAP2` | Full `AQ0..AQ7` lazy factorized | `CAP2` (`UncappedCap0`: no pair caps, retains `DR7`) | Exact uncapped lazy semantics |
| `DD4` | Narrow `AQ0 + AQ2 + AQ7` lazy | `CAP2` | Changed policy (`EXPOSED_DEVELOPMENTAL_SELECT`) |

## 3. Exact Lossless Stopping Contracts (`AT1` & `AT2`)
- **`AT2_EXACT_ELIGIBILITY_EXIT` (Provably Lossless):** Evaluated on frozen Pass-1 scores *before* touching any posting list or deriving any relationship. Exits immediately with `Delta == 0` iff `SP0`, or `!admitted_post_bc1 && !can_rescue_admission`, or `EntityOutOfOntology && !allow_ooo_override`, or (`SP4/SP5/SP7` with `!enable_contradictory_override` and confident `EntityTyped` satisfying `best_tp >= preserve_tp_floor + regime.preserve_floor_shift || margin >= preserve_margin_floor`).
- **`AT1_EMPTY_BUCKET_EXIT` (Provably Lossless):** Returns `Delta == 0` immediately when no posting or neighbor exists for the target's active interned keys.

## 4. Preliminary `W1_shortrun` Sub-Stage Performance (`5 warmups + 30 reps`)
- Document: `docs/shortrun.md` (`159398 B`, `13872` P6 candidates, `1233` admitted survivors)
- `Base E3` (`RV_E3` DenseHybrid): **p50 = 30.496 ms** (p95 = 36.913 ms)
- `FastDoc` delta (zero-copy `DD1`): **p50 = 0.156 ms**
- `Reset` (capacity-retaining arena clear): **p50 = 0.0026 ms**
- **`FastDoc + Reset`: p50 = 0.159 ms (p95 = 6.249 ms) vs `< 2.0 ms` target -> PASS**
- `IndexBuild`: p50 = 4.704 ms | `LazyAcq+Read`: p50 = 2.703 ms | `Elig+Finalize`: p50 = 0.212 ms
- Full end-to-end `DD3_CAP3 + AT1 + AT2`: **p50 = 37.494 ms** (p95 = 46.928 ms) | `DD3_CAP2`: **p50 = 34.430 ms** | `DD2`: **33.257 ms** | `DD4`: **32.600 ms**
- Steady-state memory-stage (`IndexBuild + LazyAcq + Read + Elig + Reset`) heap allocations after warmup: **0 calls, 0 bytes** (vs Phase B `execute_document_lifecycle_fast` mem-only p50 = 20.338 ms).
