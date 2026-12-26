# `SYMBIOGENESIS-P2` — Inspection and Cleanup Receipt

- **Inspected:** All files in `symbiogenesis-p2/src/`, `cli/main.odin`, `oracles/verify_p2.py`, `build.ps1`, plus live frozen donors `cap-frozen` (`080`) and `synaptogenesis-frozen` (`081`) verified untouched.
- **Defects caught & repaired during `P2`:**
  1. Hex literal typo `0x594D_B2P2_0001` → `0x594D_B2F2_0001` in `cli/main.odin`.
  2. `PLAIN_UNREG` initially reused `Ctx_Bank` with flags off; repaired to call single-slot `sg2_gda2_sparse_step_q20` directly (unconfounded ablation).
  3. **`FANO_MUTANT` constant-array copy bug:** `cfg.lines = P2_FANO_LINES` yielded `[0,0,0,0,0,0,0]` (`Edges=0, Pairs=0/21`) in Odin `dev-2026-12`; replaced with explicit element-wise copy loop `fl := P2_FANO_LINES; for li in 0..<P2_LINES { cfg.lines[li] = fl[li] }`, verified by unit test (`edges > 0 && pairs_covered > 0`).
  4. Aligned `P_LEN = 128`, `8` keys, and steady-state `B1_10%` measurement window to `synaptogenesis-frozen`'s exact benchmark schedule (`B1_10% = 98.63%` vs `93.75%` `PLAIN_UNREG`).
- **Verified checks:** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0` · `odin test src` `3/3` (`204.8587ms`, `0` leaks, `0` warm allocs) · `run1 == run2` SHA-256 `74b06007748df040fcdbc6487f755cfedb995146e1a19618f4a98dbbbdd683c1` · `P2_ORACLE_OK=True` (`10/10` checks).
