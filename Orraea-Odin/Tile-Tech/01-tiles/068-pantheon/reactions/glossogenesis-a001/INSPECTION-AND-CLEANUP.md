# `GLOSSOGENESIS-a001` — Inspection & Cleanup Receipt

Mandatory receipt per `AGENTS.md` (*Mandatory · Inspect & Clean Up*).

## A. What Was Inspected (Preflight)

- Read and hash-pinned **94 frozen `.odin` files across 15 roots** (`CUSTODY-BASELINE.json`): `nemesis`, `walshveil`, `cap-frozen`, `kintsugi-fano`, `palindromia`, `qst-v3`, `jester_v2`, `synaptogenesis-frozen`, `janus`, `glasswing-tempest-a002`, `axon_tile`, `dendrite_axon`, `credit`, `cbwa-v2`, and `pantheon/reactions/reactogenesis-a001/src`.
- Verified inherited contracts: `nm.clearly_better` exact integer 3-SE test, `cbwa-v2` generation chain (`gen_id` must match `expected_prev_gen_id + 1`), `capf.Cap_Model` zero-init, `pal.Planes` explicit literal typing, and `-collection:kitsune` requirement for `cbwa-v2`.

## B. Defects Discovered & Repaired

1. **Unused imports & contextless binary search (`src/main.odin`, `src/gg_language.odin`):** Removed unused `core:slice` and `core:thread` imports in `main.odin`; replaced `slice.binary_search` in `gg_in_l0_depth3` with a zero-context binary search so `-vet -warnings-as-errors` passed cleanly.
2. **`cbwa-v2` standalone envelope `gen_id` mismatch (`src/gg_types.odin`):** `seal_generation_envelope(contract, 0, zdig)` rejected `gen_id = 3` against `expected_prev_gen_id = 0`. Fixed to `gen_id = 1` (preserving `max_causal_height = u32(lang.gen) + 1`), passing `test_cbwa_language_crystal_and_14_donors` and live reconstitution (`111 B`, SHA-256 `061a7f2ee8858319…`).
3. **Non-deterministic tie-break in `run_deep_flat_hunt` (`src/main.odin`):** Initial dual-run showed `T4_CompoundArbiter_K_P_Q` `deep_prims = 8` (`run1`) vs `4` (`run2`) at identical score `66,544`, caused by worker completion order breaking score ties. Fixed with canonical `better_idx(sa, ia, sb, ib)` preferring smaller index `id` on equal score. Re-run verified `determinism_exact = true` and byte-exact `glossogenesis_fixtures.json`.
4. **Missing monotonic language union (`src/gg_language.odin`, `src/main.odin`):** Initial run evaluated only the `~32k` compositional slice (`L1_Comp`, `L2_Comp`) without `L_0`, despite the design comment specifying `L_0 ∪ L_g_Comp`. Added `gg_run_union_hunt` and tested both the compositional slice (`L2c`, `RandM`) and the true monotonic superset (`L2f = L_0 ∪ L2c`, `RandF = L_0 ∪ RandM`) side-by-side.
5. **Missing `XOR` combinator (`src/gg_language.odin`):** Added opcode `2` (`XOR`) to `comb_ops` in `gg_generate_lang_candidates` so structured 2-step compositions include XOR combinators.
6. **Oracle upgrade (`oracles/verify_glossogenesis.py`):** Added `t0_full_noise_safe` check asserting `L_2_Full` also reports non-`DEFEATED` on `T0_Noise_Negative_Control`.

## C. What Mathematics / Interfaces Changed

- Added `gg_run_union_hunt` returning `(rec: GG_Receipt_64, from_comp: bool)` with exact `L_0` tie retention.
- `run_deep_flat_hunt` now enforces canonical index tie-breaking.
- `comb_ops` expanded from 8 to 9 base ops (adding `XOR`).
- Zero changes to any of the 94 frozen donor files (`CUSTODY-RECEIPT.json`: `94/94`, `0` modified, `0` missing).

## D. Which Experiments Were Rerun

- Full rebuild (`build.ps1`, `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`) + `odin test` (`2/2` PASS in `371.8 ms`).
- Dual-pass `glossogenesis_a001.exe --finals=12` (`run1` & `run2`) + `oracles/verify_glossogenesis.py` (`PASS`, `5/5` bit-exact AST replays, `determinism_exact=true`, `14/14` live donors, `cbwa_ok=true`, `t0_noise_safe=true`, `t0_full_noise_safe=true`).

## E. Adversarial Self-Review — Remaining Unresolved Issues

No unresolved defect is silently classified as closed:

1. **Tree-unrolled `expanded_prims` vs minimal DAG/canonical ops** (`T1` `F2((b^2),(b^2),s)`, `T3`, `T4` duplicate sub-expressions; documented in `NEGATIVE-RESULTS.md` NR-4).
2. **`C1` promotion margin** used `L1 >= L0` (`+220`, `+0.29%`) rather than paired 3-SE `L1 > L0` (`NEGATIVE-RESULTS.md` NR-5).
3. **`L_2_Full` lost `5/5` to exhaustive `L_0` depth 3** (`NEGATIVE-RESULTS.md` NR-1) — `L_0` depth 3 is not yet saturated by these 4 transfer arenas; testing genuine `L_2_Full > L_0` wins requires habitats whose optimal laws sit strictly outside `L_0` depth 3 (`depth >= 4` indivisible).
4. **No independent human review** (`ai_only_self_audit`, qualification **`HOLD`**).
5. **Minor cleanup:** `glossogenesis_results.json` stores `l2_full` summary fields without exporting `ep_l2f` trace replay separately (only `L_2c` unrolled AST traces are replayed in `glossogenesis_fixtures.json`, which exercises all acquired faculties `F0..F2`).
