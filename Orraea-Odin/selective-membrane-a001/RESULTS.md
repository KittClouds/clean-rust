# SELECTIVE-MEMBRANE-A001 · Results Receipt
## Selective Permeability of Information & Acquired Modularity Across Complementary AEROSMITH Islands

- **Campaign:** `physis-mycelium-v01` · **Attempt:** `selective-membrane-a001`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit` · **Novelty:** `unassessed`
- **Hygiene:** Standalone bare-metal integer Odin (`float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`, `ext_imp_hits=0`, `gel_max_ledger_err=0`, `0` leaks, all prior/frozen labs untouched).
- **Verification:** `odin test` **`2/2 PASS`** (`9.18 ms`, `0` leaks); CLI **`ALL_OK = true`** (`134,500` ops, `origin_root = 0x043e36a4bc90ebbb`); Independent Python oracle **`SELECTIVE_MEMBRANE_A001_ORACLE_OK = true`** (dual-run bit-identical SHA-256 on all 3 outputs + exact PHYSIS gel parity `1ch_rx=78, 1ch_e=372, 4ch_e=1488, err=0`).

---

## 1. Arena 1 · Luz Decoy Structure vs. Relevance & Conserved Gel Bridge

- **Luz Section II Markov Decoy (`4,096` ticks):**
  - Empirical $P(D_{t+2} = D_t)$ = **`333 pm`** *(exact theory: $1/3 = 333\text{ pm}$)* vs uniform signal $x_L$ = **`247 pm`** *(theory: $1/4 = 250\text{ pm}$)*.
  - Optimal Bayes accuracy on task $Y_t = x_L \oplus (3x_R + 1)$: Decoy $D_t$ alone = **`267 pm`**, Solo $x_L$ = **`260 pm`**, Solo $x_R$ = **`260 pm`**, Joint Epistemic Symbiosis $(x_L, x_R)$ ($\sim_A \cap \sim_B$) = **`1000 pm`**.
- **Conserved `16×16` PHYSIS Gel Bridge:** `1`-channel `rx = 78`, `E = 372`; `4`-channel `E = 1,488` (exact `4×`), **`max_ledger_err = 0`**.

---

## 2. Arena 2 · 6-Arm Crucible Summary (`R0..R4` Means + B02 Wall & Null Controls)

| Arm | Mean Acc (`R0..R4`) | Late Acc (`R0..R4`) | Open Ch | Decoy Leak | Mean Energy | Pareto Eff | `R5` B02 Wall | `R6` Null |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `ARM0_SOLO_B` | `268` | `274` | `0.00` | `0` | `512` | `523` | `263` | `263` |
| `ARM1_FLOOD_4CH` | `433` | `481` | `4.00` | `1000` | `8704` | `49` | `218` | `209` |
| **`ARM2_STRUCT_TRAP`** | **`270`** | **`230`** | `1.00` | **`885`** | `3328` | `80` | `214` | `250` |
| `ARM3_FIXED_CAP` | `685` | `549` | `1.00` | `114` | `2560` | `267` | `263` | `267` |
| `ARM4_PROV_STATIC` | `844` | `715` | `1.59` | `199` | `3884` | `218` | `263` | `267` |
| **`ARM5_PLASTIC_MEM`** | **`904`** | **`990`** | **`1.32`** | **`119`** | **`3808`** | **`244`** | **`263`** | **`254`** |

### Per-Regime Convergence (`acc / late_acc`)

| Regime | `ARM1_FLOOD` | `ARM2_STRUCT` | `ARM3_FIXED` | `ARM4_PROV` | **`ARM5_PLASTIC`** | What Happened |
|---|---:|---:|---:|---:|---:|---|
| `R0_CLEAN` | `531 / 625` | `272 / 234` | `991 / 1000` | `991 / 1000` | **`991 / 1000`** | `ARM5` prunes decoy (`0`) & duplicate `ch3` → `1.00` ch (`E=3232` vs `ARM4 4608`) |
| `R1_DECOY_HEAVY` | `544 / 656` | `263 / 265` | `1000 / 1000` | `1000 / 1000` | **`1000 / 1000`** | `ARM2` traps itself on decoys (`1000` leak); `ARM5` hits `0` decoy leak |
| `R2_BYZ_CH0` | `410 / 453` | `178 / 171` | `424 / 156` | **`977 / 1000`** | `821 / 1000` | `ARM3` collapses; `ARM4` has hot backup `ch3`; `ARM5` pays 24-tick re-probe then hits `1000` |
| `R3_CH_SWAP` | `361 / 390` | `254 / 156` | `566 / 250` | `562 / 218` | **`910 / 1000`** | `ARM3` & `ARM4` collapse; `ARM5` autonomously re-wires `ch0 → ch1` (`late=1000`) |
| `R4_GAUNTLET` | `321 / 281` | `383 / 328` | `446 / 343` | `691 / 359` | **`799 / 953`** | Poison at `t=80` + swap at `t=160`: ONLY `ARM5` survives both (`veto=2, rewire=3`) |
| `R5_B02_WALL` | `218 / 203` | `214 / 234` | `263 / 281` | `263 / 281` | **`263 / 281`** | Shared blind spot ($\sim_A = \sim_B$): ALL 6 arms pinned at chance; `ARM5` shuts gates to `0.85` ch! |
| `R6_NULL` | `209 / 218` | `250 / 234` | `267 / 218` | `267 / 218` | **`254 / 109`** | Pure random target control: ALL 6 arms pinned at chance (`<= 267 pm`) |

---

## 3. Arena 3 · Economy Sensitivity Sweep on `ARM5_PLASTIC_MEM`

| `tx_cost` | `R0` Acc | `R0` Open Ch | `R0` Decoy Leak | `R3` Late Acc | `R4` Late Acc |
|---:|---:|---:|---:|---:|---:|
| **`0`** | `991` | **`2.00`** | `0` | `1000` | `953` |
| `2` | `991` | **`1.00`** | `0` | `1000` | `953` |
| `4` | `991` | **`1.00`** | `0` | `1000` | `953` |
| `8` | `991` | **`1.00`** | `0` | `1000` | `953` |
| `16` | `991` | **`1.00`** | `0` | `1000` | `953` |

Directly confirms our prediction to Luz: **at `tx_cost = 0`, the plastic membrane keeps redundant duplicate `ch3` open (`2.00` channels); as soon as physical transmission costs energy (`tx_cost >= 2`), economic pressure collapses the membrane to minimal `1.00`-channel acquired modularity without sacrificing accuracy (`991 pm`) or adaptability (`1000 / 953`).**
