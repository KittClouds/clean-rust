# Palindromia-A002 — Mandatory Inspection & Cleanup Receipt

**Campaign:** `palindromia-v2v3-v01` · **Attempt:** `palindromia-a002`  
**Audit Standard:** Repository `AGENTS.md` Mandatory Preflight, Post-Implementation, Cleanup & Adversarial Self-Review  
**Status:** `proposed` · `HOLD` · `ai_only_self_audit`

---

## 1. Preflight Inspection (Before Implementation)

- Read all 6 frozen source files in [Orraea-Odin/palindromia/src/](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia/src) (`pal_types.odin`, `pal_engine.odin`, `pal_codec.odin`, `pal_retrodict.odin`, `pal_logic.odin`, `pal_store.odin`) plus `RESULTS.md` and `NEGATIVE-RESULTS.md`.
- Recorded exact baseline SHA-256 custody hashes of all 6 frozen V1 files and verified clean `git status` before creating `Orraea-Odin/palindromia-a002/`.
- Confirmed V1's 5 concrete architectural ceilings from actual source code:
  1. Unkeyed `FEISTEL2X2` with `VAULT_4X4` (`12,870` codewords, `0%` valid-codeword swap detection).
  2. No mid-flight cosmic-ray localization past `T=16` avalanche (`radius = 40`).
  3. `MAX_ERASED = 14` global brute-force retrodiction cap (`FLAG_NOT_ENUMERATED` above 14).
  4. `411,840 B` (`402.2 KiB`) brute-force codebook for nonlinear `FEISTEL2X2` `[256, 14]` decoding.
  5. Fixed `16×16` (`32 B`) topology with no native `32×32` (`128 B`) engine, sparse light-cone patching, or self-healing BBM computation.

## 2. Post-Implementation & Adversarial Self-Review — Defects Found & Repaired

Every defect below was discovered by tracing execution paths and testing edge cases, then repaired and re-verified:

1. **Hidden full-grid fallback in draft `p3_lightcone_patch.odin` (Severity: High — Honesty Violation):**
   - *Finding:* The first draft computed `lightcone_counterfactual_patch32` by running full `step32` inside the helper while only *counting* touched blocks.
   - *Repair:* Replaced completely with true sparse-block `step32_sparse_blocks` driven by exact backward dependency envelopes `dep[0..steps]` (zero full-grid evolution calls inside the patcher), verified bit-exact (`96 / 96` across `T = 2, 4, 6, 8`, all 6 rules) against independent full-grid re-simulation.
2. **`32×32` `BBM` antipodal `(16, 16)` diagonal aliasing on trial `tr = 3` (Severity: High — Real Geometric Bug):**
   - *Finding:* Initial Crucible 7 scored `255 / 256` on 4-gate BBM healing. Tracing `tr = 3` (`fault_t = 4`, strikes at `(26, 7)` and `(10, 23)`) proved that exact antipodal faults (`Δr = 16, Δc = 16` on `32×32`) preserve identical `row/col/diag` parities across `BBM` empty-block shifts, allowing the wrong antipodal pair `{(26, 23), (10, 7)}` to pass unconstrained breadcrumb rewind.
   - *Repair:* Added fixed 8-cell circuit input port mask `bbm_quad_input_mask()` (topology only; zero knowledge of input bit values `a, b`) and passed `check_vault = true` to `spacetime_surgery32`. Re-run achieved **`256 / 256`**, and the `(N/2, N/2)` antipodal symmetry of `row/col/diag` parities on even-$N$ tori is documented explicitly in [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/NEGATIVE-RESULTS.md).
3. **Pass-1 / Pass-2 collapse ordering & single-step 2-bit→1-bit gauge equivalence in `p2_spacetime_surgery.odin` & `cli/main.odin` (Severity: Medium):**
   - *Finding:* Interleaving 1-bit and 2-bit checks at the same tick caused premature false rejects; after separating Pass 1 (1-bit) before Pass 2 (2-bit), `11 / 256` 2-bit `FEISTEL2X2` faults collapsed to weight-1 after 1 step and were healed via `REPAIRED_1BIT` (`0` origin/final-state failures).
   - *Repair:* Separated Pass 1 / Pass 2 cleanly and updated `cli/main.odin` to count exact origin + clean final state (`256 / 256`) while explicitly reporting `repaired_2bit_via_1bit_collapse = 11` in both stdout and JSON.
4. **Excessive stack frame in draft `p2_lightcone_retrodict.odin` (Severity: Medium):**
   - *Finding:* Compiler flagged a large stack allocation for `comp_ones: [64][14][65]u64`.
   - *Repair:* Replaced with on-demand per-component `local_ones: [14][65]u16` (`1,820 B` stack).
5. **Expected custody hash transcription typo in `oracles/check_pal_a002.py` (Severity: Low — Harness Bug):**
   - *Finding:* Two transposed hex digits in the hardcoded expected hash for `pal_types.odin` (`192d`/`790e` instead of `19d2`/`79e0`).
   - *Repair:* Verified `git status --short Orraea-Odin/palindromia` empty and corrected the expected digest in `check_pal_a002.py`; custody check now passes **`6 / 6` exact SHA-256**.
6. **Single-merged-cone retrodiction cost crossover (`n = 12`, `T = 4`, `BBM`) (Severity: Low — Honest Tradeoff):**
   - *Finding:* Confirmation JSON showed `v2_n12_mean_cost = 16,388.0` vs `v1_n12_mean_cost = 398.9` on single-merged-cone `n = 12` under mass-conserving `BBM` (because V1 applies Gosper mass-slicing globally while V2 enumerates per-component without single-component Gosper pruning).
   - *Action:* Preserved exact measurements verbatim in [RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/RESULTS.md) and documented the exact crossover in [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/palindromia-a002/NEGATIVE-RESULTS.md) instead of hiding it.

## 3. Engineering Cleanup Verification

- Verified `Orraea-Odin/palindromia/` is **100% untouched** (`git status --short Orraea-Odin/palindromia` empty; `6/6` SHA-256 match).
- Verified zero binaries, `.pdb`, `.obj`, or scratch outputs were left inside `Orraea-Odin/palindromia-a002/`; all build artifacts live strictly under `C:\orraea-odin-target\palindromia-a002\`.
- Verified static source hygiene across all 7 files in `src/*.odin`: `float_hits = 0`, `do_hits = 0`, `alloc_hits = 0`.
- Re-ran the complete pipeline (`build-palindromia-a002.ps1`) after the final edit:
  - `8/8` Odin unit tests PASS (`7.37 ms`, `0` memory leaks)
  - Dual-run byte-for-byte SHA-256 identity: `ff0ef157b7c2d9d6d64d7796132f09d0cf8e50433196ea382846a39bbd992009`
  - Independent Python oracle: **ALL CHECKS PASSED (`0` mismatches)**

## 4. Open / Unresolved Boundaries (Not Closed Silently)

1. Adding a 4th non-antipodal parity word `(2*r + c) & 31` (`16 B/tick`) to `Breadcrumb12_32` for unconstrained non-vault `BBM` grids remains a clean future enhancement.
2. Fast-pathing `num_comps == 1` under conserved-mass rules in `pal_retrodict_lightcone` to delegate to Gosper mass-sliced enumeration would recover V1's `41×` speed advantage on merged cones while keeping V2's `65,281×` advantage on disjoint cones.
3. No external human review or cryptographic audit has occurred; disposition remains **`proposed` / `HOLD` / `ai_only_self_audit`**.
