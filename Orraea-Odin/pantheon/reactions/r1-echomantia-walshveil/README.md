# Reaction R1 · `echomantia × walshveil` (`R1-IsoD`)

- **Status:** `crucible_logged` (`proposed` · `HOLD` · pasted Python crucible summary, **not yet rerun in this workspace or executed in Odin**)
- **Target Defects:**
  - `echomantia` `NEGATIVE-RESULTS #7` (3 origin-walk blind spots)
  - `walshveil` `NEGATIVE-RESULTS N08` (multi-source `PARALLAX` bit-cancellation blind spot)
- **Candidate Winner:** **`R1-IsoD`** (*Differential Parallax Acoustic Auditor*): `echomantia` origin moments `‖` Differential `PARALLAX` on `D(x) = A_live x - A_chart x` + undirected peeling + residual `emit_1hop_flash`.
- **Bridge Required (no new tile):** 1 callback `eval_linear_vec(x) = A_live * x` on `echomantia`'s `Probe_Port`.

## Summary of Pasted Crucible Results

- **Exact `echomantia` blind-spot cases:**
  - `same_spectrum_swap (Rook → Shrik, N=16)`: Echo `FAIL` (`1` sc) · Iso-A `det=True` (`20` vec) · Iso-C `REPAIRED` (`5` vec + `16` sc vs `17` remap)
  - `leaf_moved_to_a_twin (Tree30, 13 → 14)`: Echo `FAIL` (`1` sc) · Iso-A `FAIL` (`12` vec) · Iso-C `REPAIRED` (`6` vec + `1` sc vs `31` remap)
  - `cut_beyond_seven_steps (Line20, 7-8)`: Echo `FAIL` (`1` sc) · Iso-A `FAIL` (`12` vec) · Iso-C `REPAIRED` (`6` vec + `0` sc vs `21` remap)
  - `cut_at_seven_steps (Line20, 6-7)`: Echo `PASS` (`2` sc) · Iso-A `FAIL` (`12` vec) · Iso-C `REPAIRED` (`6` vec + `0` sc vs `21` remap)
- **Bidirectional emergence (`Z_2^4` Cayley `{1,6} → {2,5}` + static edge `(1,6)`):**
  - Diff-`PARALLAX` alone (`5` vec): `located=0, ambig_rows=0, max|base|=0` (completely blind).
  - `echomantia` origin-`0` echo alone (`1` sc): diverges at `t=3` (`m257[3]: 2 → 0`).
  - `Iso-D` (`Echo ‖ Diff-PARALLAX`): catches both sides.
- **Held-out stress (`200` trials, `50` each):** `6-Cube` 1-cut/2-cut/cut+add: Echo `50/50` (`9.38–15.24` sc) vs Iso-C `50/50` (`7.0` vec + `0.00–0.06` sc vs `65` remap); `Line32` far cut (`d=10..28`): Echo `0/50` vs Iso-C `50/50` (`6.0` vec + `0.00` sc vs `33` remap).

## Red-Marker Boundaries

1. Separate billing of `vec` vs `sc` calls (no hidden parallelism).
2. Dense-swap economic penalty: `Rook → Shrik` (`5` vec + `16` sc = `21` vs `17` blind remap).
3. Residual blind spot: a bit-balanced Cayley swap `> 7` hops from origin `0` would evade `Iso-D` until a second sign-plane or multi-origin check is added.
