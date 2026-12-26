# RESULTS · `PANTHEON · MORPHOGEOMETRIA-a002`

**Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`  
**Causal Preflight:** **`8/8` mandatory checks PASSED** (`2/2` test suites, `35.23 ms`, `0` leaks)  
**Independent Python 3 Oracle:** **`MORPHOGEOMETRIA_A002_ORACLE_OK=True`**  
**Cold-H (`400 B`, `CBWA_ABI_V2_5`):** **`verified=true`**, `pred_parity=true`, rejects malformed magic & bad ledger  
**Predecessor Custody:** `morphogeometria-a001`, `gw-polymer-a001`, `cap-frozen`, `synaptogenesis-frozen` untouched.

## 1. All 21 Byte-Pair Territories (`TERRITORY-21-SWEEP.csv`)
| Geometry | Solved (exact `1000‰`) | Share |
| --- | ---: | ---: |
| **`FANO_7`** (`PG(2,2)`) | **`21 / 21`** | **`100.0%`** |
| `RING_7` | `14 / 21` | `66.7%` |
| `STAR_7` | `13 / 21` | `61.9%` |
| `PYRAMID_3` | `8 / 21` | `38.1%` |
| `DISJOINT_7` | `0 / 21` | `0.0%` |

## 2. Repaired Primary Reactions (`PRIMARY-REACTIONS-A002.csv`, `64` paired seeds)
| Reaction | Result | Control / Comparison | Key Discovery / Exact Accounting |
| --- | --- | --- | --- |
| **`R01 · GW × PW`** (`w=6` & `w=16 div`) | **`1000‰` (`64/64` exact `pw_res.tt`)** | `tt_acc=1000‰` | **Root cause of `a001`'s `53/64` failures found:** passing `obs_mask` (marking `944` unobserved entries as don't-care) yields **`64/64`** exact compiled circuits even at `w=6`! |
| **`R02 · CS → GW`** (serial) | **`1000‰` (`64/64` exact lag)** | `GW-only=501‰`, corrupt-lag=`561‰` | Live `CS_Echo` detects unknown lag `1..8`, builds delayed bus `[x_t, x_{t-tau*}]`, feeds live `GW`. |
| **`R03 · Blind JESTER → GW`** | **`1000‰` (`64/64` blind support)** | Passive GW `499‰` | Concealed 4-XOR support found over `C(6,4)=15` cubes with **0 precomputed table**, **`2,098` total billed queries (`32.8/seed`)**, fed back into live `GW_SupportLut6`. |
| **`R04 · Shared CAP-a002`** | **`3/3` leaves conserved, `0` drifts** | `788` MDL bits saved | Distributed `C_i = P_i F + E_i` across overlapping leaves with reverse & wake verified. |
| **`R05 · GW × HOLO` regen** | **`1000‰` (`64/64` exact wire match)** | Destroyed=`887‰`, Orig=`1000‰` | Virgin leaf reconstructed purely from HOLO superposition (`exact_state_restore=false`). |

## 3. Real 8-Way Infrastructure Factorial (`INFRASTRUCTURE-FACTORIAL-A002.csv`)
- **Zero synthetic `base_hit` bonuses**, exact `A{axon}{dendrite}{tubulina}` bit-order labels, **`8/8`** `ledger_balanced=true`, **`real_acc_pm = 1000‰`**.
- **Causal negative controls:**
  - `CTRL_AXON_BLOCKED`: `1,024` blocked frames → **`1000‰ → 749‰`**
  - `CTRL_DEND_PRUNED`: `1` pruned link → **`1000‰ → 749‰`**
  - `CTRL_TUB_BLOCKED`: `1,024` denied credits → **`1000‰ → 0‰`**
