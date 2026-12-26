# `PANTHEON-R1-a001` — Reaction R1 (`echomantia × walshveil`)

Native Odin (`dev-2026-12`) composition of frozen **`echomantia`** and **`walshveil`** libraries across a single 1-callback bridge (`R1_Port.eval_linear_vec`).

- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Target Output Root:** `C:\orraea-odin-target\pantheon\runs\r1-a001\`
- **Charter:** [PANTHEON-R1-a001.md](../../charters/PANTHEON-R1-a001.md)

## Structure

- `src/r1_types.odin` — `R1_Port`, `R1_Receipt_64` (`64 B`, `#align(64)`), `R1_Scratch`, chained receipt helpers
- `src/r1_diff_op.odin` — `walshveil.Wv_Operator` adapter for `D(x) = A_live x - A_chart x` (zero allocations)
- `src/r1_isomers.odin` — `ECHO_ONLY`, `ISO_A_SEQ`, `ISO_B_REG` (+ ghost-edge guard), `ISO_C_FEEDBACK`, `ISO_D_PARALLEL` (+ Cayley `chart_acquire` escalation & 1-random-sign mitigation helper)
- `cli/main.odin` — blind-spot suite, $\mathbb{Z}_2^4$ Cayley adversary, adjacent-twin ghost control, 250-trial stress benchmark, far Cayley residual negative control, p50/p95 timings, `--verify-snapshot` (`exit=4` on byte flip)
- `tests/r1_test.odin` — ABI & 10,000 hot-call zero-allocation test + ghost-edge/repair test
- `oracles/verify_r1.py` — clean-room stdlib-only Python verifier (`python -I -B`)
- `build-r1.ps1` — end-to-end hygiene, test, build, determinism, byte-flip, oracle, and donor post-hash verification

## Reproduce

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\pantheon\attempts\r1-a001\build-r1.ps1"
```
