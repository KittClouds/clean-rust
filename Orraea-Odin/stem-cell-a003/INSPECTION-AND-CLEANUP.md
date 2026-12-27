# STEM-CELL-A003 · Mandatory Inspection & Cleanup Receipt

- **Campaign / Attempt:** `stem-cell-v01` / `stem-cell-a003`
- **Standing:** `proposed` · `HOLD` · `ai_only_self_audit`

## 1. Red-Marker Audit Closure (From `STEM-CELL-A002`)
1. **Closed Red Marker #1 (Sample-by-Sample vs Batch Truth-Table HC):** Replaced batch truth-table loss hillclimbing with genuine **1-sample-at-a-time online local flux plasticity** (`train_sample_by_sample` in `src/sc3_membrano.odin`) as the primary arm (`N = 1, 2, 4, 8` and `Ident4`), and separated the single-cell truth-table HC witness strictly into the labeled comparator `SC3-G6`.
2. **Closed Red Marker #2 (Persistent Live `K` vs Temporary `kk` Copy):** Explicitly implemented and measured all three regimes side-by-side in `SC3-G4`: `FROZEN_PURE` (`16/16`, `0` eval scars), `PERSISTENT_LIVE_K` with zero `kk` copy (`.PHYSIS = 10/16`, `.TERO = 11/16`, `.HYBRID = 11/16`), and labeled `ELASTIC_TRANSIENT_TERO` (`14/16`).
3. **Closed Red Marker #3 (Direct Cloned GMN Pool):** Cloned `gmn-a001`'s exact 2D `Gmn_Pool` physics and `Gmn_Energy_Ledger` directly into `src/gmn_clone.odin` (preserving frozen `gmn-a001` 100% SHA-256 unchanged!) and ran every single experiment inside `Gmn_Clone_Pool` with exact conservation (`max_lerr = 0`, `neg_clamps = 0`).

## 2. Preflight & Post-Implementation Inspection
- **Isotropy Audit:** Removed an initial prototype's `r0 != r1` vertical-edge check before writing Odin; implemented 100% isotropic opposing-push (`pos > 0 && neg > 0`) + opposing-polarity interface (`morph[a] * morph[b] < 0`) stress updates identically on both horizontal (`kh`) and vertical (`kv`) edges.
- **Conservation Audit:** Verified that voltage-gated selective pores (`ke = 64` if `ad >= 80` else `2`) subtract the exact same integer flux `fm` from `u[i0]` that they add to `u[i1]`, preserving `gmn_clone_lerr == 0` identically across all `39,522,016` ops.
- **Donor Custody Audit:** Verified frozen `gmn-a001` (`16/16`), `stem-cell-a001` (`14/14`), and `stem-cell-a002` (`15/15`) SHA-256 unchanged.
- **Hygiene & Independent Verification:** `STATIC_SCAN`: `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0 twintsugi_hits=0`; `odin test`: **1/1 PASS** (`502 ms`, `0` memory leaks); dual-pass byte-identical `origin_root = 0xb4ec2dccde74f4d1`; independent Python 3 oracle (`oracles/verify_sc3.py`, independently reproducing `N = 4` `A0_OPEN` and `A3_SELECT` bit-for-bit): **`STEM_CELL_A003_ORACLE_OK = true` (6/6)**.

## 3. Open / Unresolved Items
- Scientific qualification remains **`HOLD`** (`ai_only_self_audit`).
- Point-soma diffusing morphogen fields (replacing elongated 2-row trophic rails), online learning of downstream `C2` pore connectivity, and homeostatic maintenance of `PERSISTENT_LIVE_K` against `16`-query living drift (`10–11/16 → 16/16`) remain open for `a004`.
