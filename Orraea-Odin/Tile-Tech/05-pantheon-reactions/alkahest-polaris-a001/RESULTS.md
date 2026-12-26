# PANTHEON-ALKAHEST-a001 · POLARIS Results

- **Scientific owner:** Luz · **Engineering:** Maeris · **Standing:** `proposed` / **`HOLD`** · **Review:** `ai_only_self_audit`
- **AST Zero-Float Watchdog:** `0` float hits in `PolarisKernels`
- **Donor Custody:** `134/134` files unchanged (`0/0/0`) — local Python kernels labeled honestly as local
- **Gates:** **`8/8 PASS`**

## Phase I & II · Exact Recovery & Adversarial Families
- **Embedded rank-4 recovery (`EVAL`, `seed=20261224`):** **`96/96`** exact rank-4, **`96/96`** exact function recovery across `n = 8, 12, 16`.
- **Within quadratic grammar:** **`0`** incorrect exact certificates.
- **Radical linear correction:** **`2/2`** exact (`F01_pure_linear` `k=1/1`, `F04_quad_lin_radical` `k=5/5` with `rad=4, bad_r=2`).
- **Counterfeit & noise rejection:** `F08_cubic_counterfeit` **`REJECTED`** · `F10_noisy_1flip` **`REJECTED`**.
- **Unrestricted black-box boundary:** `F09_single_addr_exc` (`1_{x=z}`) slipped past 24 random verification probes (`NONQUAD_BAD_CERT=1`) — proving why `EXACT_WITHIN_QUADRATIC_GRAMMAR` is conditional on the quadratic grammar, never unconditional.

## Phase III · Catalytic Economics vs. Direct Quadratic ANF (Mandatory Baseline)

| Ambient `n` | Latent `k` | POLARIS Queries | Direct Quad ANF Queries | Full Walsh Queries | Eval Ops (ANF -> POLARIS) | **Break-even `N*` vs. Direct ANF** |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `8` | `4` | `67` | `37` | `256` | `34 -> 42` | **`None` (does NOT pay)** |
| `12` | `4` | `113` | `79` | `4096` | `76 -> 59` | **`N* = 256`** |
| `16` | `4` | `175` | `137` | `65536` | `123 -> 74` | **`N* = 64`** |

Full amortization rows at `N in {1, 4, 16, 64, 256, 1024}`: [CATALYTIC-LEDGER.csv](CATALYTIC-LEDGER.csv).
