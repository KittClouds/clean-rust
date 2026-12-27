# NOETICA-A001 · Inspection & Cleanup Receipt

Mandatory preflight, post-implementation, engineering cleanup, and final adversarial self-review receipt per `AGENTS.md`.

---

## 1. What Was Inspected

1. **Preflight & Design Specifications:**
   - Read `Orraea-Odin/Tile-Tech/concepts/pentad-first-light/NOETICA-PREFLIGHT-V01.md` and `NOETICA.md` in full before writing any code.
   - Verified every mathematical bound, formula, counterexample, and both approved locks (Lock #2: cumulative displacement pacing; Lock #3: mandatory uniform-random baseline & Lacey unknown-support control).
2. **All Source & Oracle Files:**
   - `noetica-a001/src/noetica_types.odin`
   - `noetica-a001/src/noetica_spectral.odin`
   - `noetica-a001/src/noetica_physics.odin`
   - `noetica-a001/src/noetica_crucibles.odin`
   - `noetica-a001/src/noetica_test.odin`
   - `noetica-a001/cli/main.odin`
   - `noetica-a001/py_oracle/verify_noetica_a001.py`
3. **Adversarial Audit Checklist Executed:**
   - **No hidden scar peeking:** Verified `observer_select_safe_amp` and `observer_advance` do NOT accept `World_State` or `Step_Outcome` as parameters; compile-time structural isolation prevents reading `hidden_h`, `z_disp`, `perm_damage`, or `channel_invert`.
   - **No `H` shrinking on cancellation:** Verified `court_merge_masks` counts original alive `H` in `st.orig_h` before merging/zero-weight filtering, and both `court_build_sparse_spectrum` (`H^2 - sum w_r^2`) and `eval_direct_la_d` use `st.orig_h`. Tested explicitly on `(0, 0)+(0, 1)` (`H=2, w_0=0 => D(x)=4`), `(0x05,0/1)+(0x1A,0/1)` (`H=4 => D(x)=16`), and `N01` (`32` extra opposite-bias hypotheses on `0x303`).
   - **Honest full op billing:** Verified every hash probe, insertion, accumulation, `A(A-1)/2` pair update, peak live key before cancellation, compaction inspection, and per-address parity evaluation is incremented inside the live loops (no hardcoded formulas, no unbilled preprocessing).
   - **Memory budget & leak check:** `#assert(size_of(Noetica_Core) <= 65536)` verified at `58,176 B`; 100% of auxiliary tables (`merge_*`, `spec_*`, `term_*`, `sub_*`, `visited_bits`, `epi_alive`) charged inside `Noetica_Core`; `odin test` passed `5/5` with `0` memory leaks.
   - **Static hygiene scan:** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`, `ext_import_hits=0` across all `src/*.odin` (and zero `../../` imports in `cli/*.odin`).
   - **Frozen repository isolation:** Verified via `git status` that zero existing/frozen packages (`dendraclave-a001`, `metachimera-a001`, `autophonia-a001`, `pentad-first-light/`) were modified, and all build/JSON outputs reside strictly under `C:\orraea-odin-target\noetica-a001\`.

---

## 2. Defects Discovered During Adversarial Self-Review

1. **Defect #1 — Asymmetric `a = 0` scoring in `observer_select_safe_amp` (`src/noetica_physics.odin`):**
   - *Discovery:* During adversarial trace of `N04` fixed-pulse pacing (`L=3, B=5, rho=1`), when residual displacement reached `z = 3 >= L` and the observer abstained (`a = 0`), `world_step` returned a read because `w = z + 0 = 3 >= L` (exact `N04` physics). In the initial draft, `observer_select_safe_amp` initialized `a = 0` with `d_gain = 0` and `term_scar = 0` rather than evaluating `w_pub_lo = obs_z_hat_lo + 0 >= L` and `term_scar_0 = max(0, obs_z_hat - rem*rho)`. Had `z_hat_lo >= L` occurred in an adaptive episode, `a = 0` would have been under-scored relative to `a = 1`.
   - *Repair:* Updated `observer_select_safe_amp` to score `a = 0` using the exact same public `w_pub_lo >= L` and `term_scar_0` formula as `a >= 1`.
2. **Defect #2 — Linear-probe clustering bias in without-replacement random sampling (`src/noetica_crucibles.odin`):**
   - *Discovery:* In the initial draft of `N02` (uniform random without-replacement baseline & NOETICA global fallback) and `N06` (random mask generation), visited collisions resolved via `(x + 1) & ADDR_MASK`, which introduces slight spatial clustering bias rather than exact uniform sampling without replacement.
   - *Repair:* Replaced all 5 collision loops with exact uniform rejection sampling (`for visited_get(core, x) { x = u16(rng_next(&rng)) & ADDR_MASK }`).

---

## 3. What Mathematics or Interfaces Changed

- `observer_select_safe_amp` now evaluates `a = 0` and `a >= 1` symmetrically under the exact public `N04` equations and zero-division objective `D(q) - 2*H*(lambda*C(q) + mu*S_pub(q))`.
- Without-replacement sampling in `N02` and `N06` is now mathematically exact uniform rejection sampling.
- No public API signatures or core mathematical invariants were weakened; no donor interfaces were touched.

---

## 4. Verification Rerun After Repairs

After applying both repairs, all checks were re-executed end-to-end:
- `odin test` (`src/`): **5/5 passed**, **0 memory leaks**.
- `odin build -o:speed` (`cli/`): clean build to `C:\orraea-odin-target\noetica-a001\noetica_a001.exe`.
- CLI execution: **6/6 crucibles passed**, `core_bytes = 58,176 B`, `origin_root = 0x9e3a7c2fccf14e2c`.
- Independent Python oracle (`py_oracle/verify_noetica_a001.py`):
  - `STATIC_SCAN: float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0 ext_import_hits=0`
  - Dual-run JSON SHA-256 bit-exact match: `a70c41683fc776f79c4e2a5d954292821c253f8be162f71c0e808c43f2410436`
  - Independent sparse Walsh `N01` check (all 1,024 addresses + Walsh sums), `N03`/`N04` physics simulation, `N05` transcript indistinguishability, and `N06` dense-loss check all passed (`ORACLE_PASS`).

---

## 5. What Remains Unresolved / Open

- **Standing remains `proposed` / `HOLD`:** Independent human / external reviewer qualification has not yet occurred.
- **Noisy sensors & nonuniform priors:** Out of scope for `NOETICA-A001` (locked to equally weighted deterministic binary courts and exact `N04` integer physics per preflight).
- **Large dense courts at $d \in \{11, 12\}$:** Courts whose pre-cancellation XOR support exceeds `SPEC_CAP = 2048` set `stats.overflow = true` cleanly (increasing `SPEC_CAP` to `4096` with `i64` coefficients would exceed the `65,536 B` `Noetica_Core` budget).
