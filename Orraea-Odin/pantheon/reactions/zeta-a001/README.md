# PANTHEON · `ZETA-a001` · Arithmetic Alchemy

**Campaign:** `pantheon-zeta` · **Attempt:** `a001` · **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Inspiration:** Olga Holtz, `arXiv:2612.03144v1` (*The Riemann Hypothesis for humans*) — exploratory computational mathematics only; **NOT** an attempt to prove RH.

## Summary
- **Exact Python research (`Z01..Z06`):** `py/zeta_source_lock.py`, `py/zeta_research.py` (`2,071.63 ms`), `py/verify_and_assemble_zeta.py`.
- **Greenfield Odin `dev-2026-12` tile (`zeta_tile/`):** `Char_FP_16` (`16 B`, 3-op SWAR multiplicative homomorphism over 64 odd primes `3..313`), `Val_Vec_32` (`32 B`, bounded valuations over `2..53` + exact cofactor + `sat_mask`), zero-alloc `u64` mixed `χ+v` minimax fiber engine, and `n <= 6` `i128` Bareiss + `GF(2)` rank + `wedge2_d4` Plücker novelty + `v_p(max_minor)` packed into `Zeta_Receipt_64` (`64 B #align(64)`).
- **Hygiene & Determinism:** `float_hits=0 do_hits=0 src_div_hits=0` across `src/*.odin`, bounds checks ON, `5/5` Odin tests (`296.4 ms`), `0` leaks / `0` bad frees / `0` warm allocs (`10,000` iters), dual deterministic parity `RUN-01 == RUN-02` (`a737da78996efba3bc9dba919f4584d343314f86564ca906e9875d448213f396`), **`0` Python↔Odin mismatches**, **`0/5` locked donor bytes changed**.
- **Warm single-thread Odin telemetry (non-quiet-host):** `Char_FP_16` SWAR multiply **`0.636 ns/op`** (`2.67 ms` for `256 × 16,384`); `Val_Vec_32` extract `50,000` **`31.555 ms`**; `Bareiss 4×4` `10,000` `163.005 ms`; `wedge2_d4` `100,000` `671.786 ms` (uses checked `divmod_u128` per mul — `a002` fast-path candidate).

## Honest Limits & Counterexamples (`CE-Z01..CE-Z11`)
- `Char_FP_16`: **200/200** pairs `(x, x * 317^2)` bit-identical; `K=32,64` plateau at `11,681` unique (`13.2939` bits) vs `SplitMix64` `16,384` (never use as a hash).
- `Val_Vec_32`: only `14.042%` of `[1..50,000]` factor completely (`85.958%` keep exact `cofactor > 1`).
- `Z03`: `chi_only` `0.0%` on `smooth_2_3_5`; `mixed` (`χ_24, v_12≤7`) leaves `8/16` unresolved on `adv_square_317` without cofactor.
- `Z04`: `fourth_power_j4` wins on `S1` (`mae=0.00235`) & `S2` (`0.00222`), aliases on `S3` (`0.80103`), and all `5` schedules miss spike `S4` (`spike_hit=false`). Kept research-only (NOT tiled).
- `Z05`: `mod 1e9+7` & `GF(2)` exhibit false zeros/rank drop; Python `M_ov` canceled to `43` bits (non-triggering), so Odin adds `diag(10^11 × 4)` to genuinely verify `i128` overflow refusal (`overflow=true`).
- `Gematria`: `UNAVAILABLE_ON_DISK`.

## Key Files
- Source: `Orraea-Odin/pantheon/attempts/zeta-a001/`
- Target & Deliverables: `C:\orraea-odin-target\pantheon\runs\zeta-a001\` (`ARTIFACT-MANIFEST.json`, `4,303` B, SHA-256 `ccabe27b2d23fa61f4e54cc6cabde81b1893cf893f2d6d437af66d7c6b02662b`)
