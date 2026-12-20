# SHARED-DISTINCTION-ATLAS · FIREFLY XI (`SBP-09 Stage A`)

Dual exact verification (`Moore partition refinement` + `Pairwise distinguishing BFS`) verified on `100%` of reachable states and full transition tables (`REACHABLE-STATE-TRANSITIONS.json`: `430737 bytes`, `0` quotient violations).

## 1. Exact Sharing Hypergraphs & Agreement Automata (`A1`, `A3`, `A4`, `A5`)

| World | Reachable | Moore == BFS | Product Bound | Total Edges | Dup Bits | Shared Bits | Shared+Meta | Max Witness | Notes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `A1_private_K2` | 4 | 4==4 | 4 | 16 | 2 | 2 | 2 | 1 | K=2 entirely private binary factors |
| `A1_global_K2_q4` | 16 | 16==16 | 16 | 112 | 6 | 4 | 6 | 1 | K=2 globally shared factor (q=4) + private bits |
| `A1_global_K3` | 16 | 16==16 | 16 | 160 | 6 | 4 | 6 | 1 | K=3 globally shared binary factor + 3 private bits |
| `A1_pairwise_K3` | 8 | 8==8 | 8 | 72 | 6 | 3 | 5 | 1 | K=3 pairwise shared edges (01, 12, 02) |
| `A1_multi_common_K4` | 16 | 16==16 | 16 | 128 | 9 | 4 | 7 | 1 | K=4 multi-common overlap (global, pair_01, pair_23, private) |
| `A3_mutable_agreement` | 96 | 24==24 | 128 | 1152 | 8 | 7 | 9 | 2 | K=2 mutable agreement with all 8 ops + scoped write guard |
| `A4_divergence_COW` | 6 | 6==6 | 6 | 42 | 4 | 3 | 4 | 2 | Copy-on-write private overlay preserves R0 on R1 divergence |
| `A4_broken_overwrite` | 2 | 2==2 | 6 | 14 | 4 | 1 | 1 | 1 | Explicit failure control: unguarded R1 override mutates shared g for R0 |

## 2. Shared vs Duplicated Layout Comparison (`A2`, `K=4`, 8-bit common + 4-bit private/role)

| Layout | Common b | Private b | Meta/Sync b | All-In b | Notes |
| --- | ---: | ---: | ---: | ---: | --- |
| `duplicated_per_role` | 32 | 16 | 16 | 64 | 4 * 8b common + 4 * 4b priv + sync tags |
| `common_record_plus_private` | 8 | 16 | 8 | 32 | 1 shared g (8b) + 4 priv (16b) + version/scope header (8b) |
| `fixed_partial_grouping_2x2` | 16 | 16 | 12 | 44 | 2 group copies of g (16b) + priv (16b) + headers (12b) |
| `normalized_relational` | 8 | 16 | 10 | 34 | normalized common tuple + foreign key entity/gen |
| `compact_unified_bitpacked` | 8 | 16 | 4 | 28 | Strongest reference: minimal 24b data + 4b version packed |
| `shared_derived_view_only` | 8 | 16 | 6 | 30 | Stores raw g once, derives parity/projection on read |

## 3. Exact Invariant & Failure Verification (`A3` & `A4`)

- `A3_mutable_agreement`: `private_isolation=True`, `noop_defer_pure=True`, `unauth_write_blocked=True`.
- `A4_divergence_COW`: expanding divergence adds `3x` private-overlay classes (`2 -> 6` reachable), preserving `R0` reads `100%` (`cow_preserves_r0=True`).
- `A4_broken_overwrite`: unguarded overwrite causes **`2` silent `R0` read corruptions** across reachable transitions.
