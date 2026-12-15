# Stage R1 · Native Zero-Copy Arena Port (`NR0..NR9`)

- **D8 Parity (`DA-CAL = 163`):** Offline diffs = `0` (postings `0`), Causal diffs = `0` (postings `0`), `NR8` Zero-Evidence diffs = `0`, `NR9` Disabled-Base diffs = `0`.
- **`W1_shortrun` Profile (ms):** `RV_E3 p50=36.26/p95=41.74` | `DD4 p50=38.63/p95=43.84` | `D8 Copied-Doc p50=184.80/p95=196.99` | `NR4 Zero-Copy Arena p50=37.75/p95=90.53` | `NR7 p50=36.37/p95=41.21`
- **Heap Allocs After Warmup (`W1_shortrun`):** `DD4_alloc_calls = 45528` (`4509906 B`) vs `NR4_ARENA_alloc_calls = 45519` (`4501730 B`)

| Arm | `DA-CAL` Joint F1% | `r` | `l` | `a` | `f` | `U_event` `(lam=2)` | Postings |
|---|---:|---:|---:|---:|---:|---:|---:|
| `NR0_FROZEN_BASE` | 28.547 | 0 | 0 | 0 | 0 | +0 | 0 |
| `NR1_DD4_BASELINE` | 29.325 | 32 | 3 | 21 | 36 | +20 | 9514 |
| `NR2_DD4_AT2_EXACT_EXIT` | 29.325 | 32 | 3 | 21 | 36 | +20 | 3736 |
| `NR3_CAUSAL_PREFIX_DD4` | 28.975 | 20 | 4 | 18 | 26 | +2 | 2806 |
| `NR4_PORT_WM01D_FROZEN` | 29.100 | 21 | 2 | 2 | 22 | +35 | 3223 |
| `NR5_L3_ONLY` | 29.364 | 31 | 3 | 3 | 33 | +52 | 1653 |
| `NR6_SCALAR_L4_ONLY` | 29.104 | 21 | 2 | 2 | 23 | +36 | 3736 |
| `NR7_L3_PLUS_SCALAR_L4` | 29.100 | 21 | 2 | 2 | 22 | +35 | 1653 |
| `NR8_STRICT_ZERO_EVIDENCE` | 28.547 | 0 | 0 | 0 | 0 | +0 | 0 |
| `NR9_DISABLED_BASE` | 28.547 | 0 | 0 | 0 | 0 | +0 | 0 |
