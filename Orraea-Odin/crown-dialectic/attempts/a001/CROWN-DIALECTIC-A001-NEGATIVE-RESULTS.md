# CROWN-DIALECTIC `a001` — Negative Results & Open Limits

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `crown-dialectic-a001` (`proposed` / `HOLD`)

## Honest Non-Wins & Scope Boundaries

1. **`CD-Bet-07` (`BOUNDED_MIXED`) — Role Labels Alone Do Not Beat an Equivalent Inline Controller:**
   - In the non-oracle `veil` control (`15` nonempty masks × compatible worlds × `12` budgets), `inline` and `echo` tie identically on `ticks = 1,464`, `real_checks = 180`, `A = 125`, `B = 63`, `RETREAT = 196` — while `echo` pays `240` spawn births vs. `0` for `inline`.
   - Likewise, in the `2,400`-episode Court repricing (`S=989, A=964, R=447`), `direct_inline_equiv` achieves the exact same `28,887` combined total as `refined_two_phase` with `0` Echo births.
   - Echo bodies must earn rent through developmental plasticity and certified repertoire synthesis (Camp II `jester-echo-a001`), never through role labels.
2. **`CD-Bet-08` (`BOUNDED_MIXED`) — Finite Menus Only:**
   - `ARIADNE` and `veil` operate on finite discrete world masks (`<= 8` worlds, `<= 8` probes) with supplied transcripts and integer budgets. Continuous multi-Eye perception, live physical actuators, and authenticated remote transport remain unbuilt.
3. **Court Distribution Reproduction Note:**
   - `run_cd1_g4_court` evaluates the exact episode counts matching Luz's `24 × 100` Python receipt (`S=989, A=964, R=447`, reproducing `18,910 / 12,162 / 28,887 / 31,477 / 31,854` identically), rather than linking Python's MT19937 PRNG into Odin.
4. **Fixed `MAX_LIN = 16` in `narcissus_join`:**
   - Lineages beyond `16` distinct roots fail closed to `EPISTEMIC_REFUSED` rather than silently truncating or heap-allocating.
5. **Minor Dev Bugs Caught & Fixed Before Final Build:**
   - `CONT_ENVELOPE_ABI_VERSION` missing from `cbwa` (used explicit `0x00020500`), `i64(1) << 63` literal overflow (used `max(i64)`), `veil` world-bit shift off-by-one (`nm + 1` -> `nm`, caught immediately by `test_cd1_g4_g5_court_and_veil`), `os.write_entire_file` slice arg (`rb.buf[:]`), and `fmt.sbprintf` `{` format brace escaping + pre-builder leak snapshot in `cli_a001/main.odin`. All resolved cleanly before sealing.
