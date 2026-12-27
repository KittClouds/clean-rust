# `MNEMOGENESIS-A001` · Mandatory Inspection & Cleanup Receipt

- **Date:** 2026-12-26 · **Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## 1. What Was Inspected
- **Preflight Donors:** Read actual source of `cbwa-v2/src/continuation_envelope.odin`, `cbwa-v2/build-a007.ps1`, `twintsugi-beam-a001/src/tt1_core.odin`, `twintsugi-beam-a001/src/tt1_beam.odin`, and `dioscuri/README.md`. Verified zero edits to any frozen donor.
- **Lean 4 Formalization:** Executed `lean/Mnemogenesis_S01.lean` (`source_sha256 = 523338c6a0958e941dcfee082c05348951d23f7b659fdcededbc7c59b59172dd`) inside sealed `orraenix_lean`; audited every `statement`, `axioms`, and `own` list (`12/12` `proved`, `Lean kernel` + `con-leche`, standard axioms only, only `evalAffine` and `evalQuad` in `own`).
- **Post-Implementation Static & Runtime Audit:**
  - Verified blind boundary: `mn_consolidate.odin` contains **`0`** occurrences of `truth_expr`, `truth_lut`, or `family_tag` (`truth_leak_hits = 0`).
  - Verified native hygiene across all `src/*.odin`: **`float_hits = 0`, `do_hits = 0`, `src_div_hits = 0`, `src_mod_hits = 0`**.
  - Verified exact division-free `fp257_reduce` over all `40,001` integers `[-20000..20000]` in `mn_test.odin`.
  - Verified `0` memory leaks across `3/3` Odin unit tests (`2.06 s`) and bit-exact dual-run JSON determinism (`SHA-256 = 463c7489b2ec8abd0d8d761e444fb3dcfc887e65044fc843488cb64f4806d71a`).

## 2. Defects Discovered & Repaired During Build
1. **Canonical `PARAM` Slot Ordering (`mn_consolidate.odin`):** Anti-unification could invert `PARAM(0)` / `PARAM(1)` order if the first differing pair varied `b` before `a`. Added `expr_canonicalize_params` enforcing left-to-right `0, 1, 2` parameter indexing across all templates and matched `run_solver_compose_peel` to canonical `(k, a, b)`.
2. **4-Bit XOR-Affine Alias on `6*(x^15) + 7` (`A1`, `23/24 → 24/24`):** Initial affine falsifiers `{2, 5, 13}` all satisfied $x < 16$ where $x \oplus 15 = 15 - x$ is affine. Replaced with full-width bit-spanning falsifiers `{21, 42}` (`0b010101`, `0b101010`) in both affine and quadratic solvers, eliminating the silent misclassification (`0` silent OOF misses).
3. **Dioscuri Twin Pair Stalling in `A3` (`6/7 → 7/7`):** `disguises[0] = x+x` and `disguises[1] = x<<1` both normalized to `2*x+0`, causing `expr_anti_unify(cluster[0], cluster[1])` to skip slot 0. Fixed Stage 3 to scan `cluster[1..clen-1]` for the first differing normalized partner, collapsing all `7/7` disguised worlds into `1` generator (`192 B` vs `448 B` naive).
4. **Scholar Fallback Double-Search & MDL Ordering (`mn_consolidate.odin`):** Added `skip_mask` to prevent `mn_raw_blind_search` from re-searching families already tested in `mn_scholar_search`, and ordered `mn_scholar_search` to test 1-stage generators before 2-stage compositions.
5. **Kitsune Collection Flag (`build-mnemogenesis-a001.ps1`):** Added `-collection:kitsune=...` required by live unmodified `cbwa-v2/src`.

## 3. What Was Preserved as Honest Negative Results (NOT Hidden)
- `O2_Scholar`'s real M2 out-of-family inductive-bias search tax (`48,223` OOF ops vs `25,802` Virgin on `A1`, recorded explicitly as `scholar_oof_tax_observed = true` and documented in `NEGATIVE-RESULTS.md`).
- Template-indexed solver synthesis scope, finite-domain exhaustiveness boundary, and header-only TwinTsugi inline FEC scope.

## 4. Rerun & Final Verification
- Reran full `build-mnemogenesis-a001.ps1` after all repairs: `3/3` Odin tests PASS (`0` leaks), dual-run JSON bit-identical (`463c7489b2ec8abd0d8d761e444fb3dcfc887e65044fc843488cb64f4806d71a`), `STATIC_SCAN` `0/0/0/0/0`, **`MNEMOGENESIS_A001_ORACLE_OK = true`**.
- All binaries and JSON outputs reside strictly under `C:\orraea-odin-target\mnemogenesis-a001\` (zero disposable artifacts inside the git repo).
