# PERFECT-CELL-A001 · GOO-V4 / GMN-2 — Results Receipt
## First-Principles 4-Layer Synthesis · The Cell Games · Zero-Dead-Weight Ablation · Linear Fault-Tolerant Scaling (`N = 7..64`)

- **Campaign:** `physis-mycelium-v01` · **Attempt:** `perfect-cell-a001`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit` · **Novelty:** `unassessed`
- **Hygiene:** Standalone bare-metal integer Odin (`float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`, `ext_imp_hits=0`, `gel_max_ledger_err=0`, `gel_neg_clamps=0`, `0` leaks, `CORE_BYTES(N=64) = 4,160 B << 65,536 B`, all prior/frozen labs untouched).
- **Verification:** `odin test` **`2/2 PASS`** (`41.54 ms`, `0` leaks); CLI **`ALL_OK = true`** (`487,850` ops, `origin_root = 0x8b0ae8b79ddff5a2`); Independent Python oracle **`PERFECT_CELL_A001_ORACLE_OK = true`** (dual-run bit-identical SHA-256 on all 4 outputs + exact Biphasic Gel parity `xtalk=0, soft_rx=80, scars=0, cryst=2, regress=3, err=0`).

---

## 1. Arena 1 · First-Principles Physical Kernels

- **Layer 1 · Biphasic Vascular Gel (`16×16` Conserved Lattice, `err = 0`, `neg_clamps = 0`):**
  - `K = 2` Cladding crosstalk at `sep = 1`: **`0`** (`100%` isolation).
  - Soft PHYSIS Gel wireless moat (`u <= 248`): **`soft_rx = 80`**, **`0` scars**.
  - Vascular Differentiation & Anti-Calcification Homeostasis: **`2/3` bonds crystallized** to `HARDENED_VEIN` under $V(Z) > C_{\text{tx}}$; **`3/3` regressed** cleanly back to `K = 2` cladding when $V(Z) = 0$.
- **Vascular Vein Physics:** Rear-anchored 7-island GTP-Shield jumps 20-tick catastrophe storm survival **`333 → 1000 pm`** (`RULE_BEST = true`); Chiralia `12/16` deep crater detour = **`1000 pm`**; $Q_8$ Wilson loop = **`true`**; Luz Decoy lag-2 = **`320 pm`**.
- **Layer 4 · Self-Healing 3-Copy Nucleus:** **`64/64`** single-bit cosmic-ray flips scrubbed live; honest 2-copy simultaneous same-bit limit verified (`nuc_2bit_limit = true`). Core footprint at `N = 64` organs: **`4,160 B`** (`64 B` per organ slot).

---

## 2. Arena 2 · THE CELL GAMES (`4` Competitors × `13` Regimes)

| Competitor | Mean Acc (`R0..R10`) | Late Acc (`R0..R10`) | Open Ch | Mean Energy | Pareto Eff | `R11` B02 Wall (Open Ch) | `R12` Null |
|---|---:|---:|---:|---:|---:|---:|---:|
| `IMPERFECT_V3` (`GOO-V3`) | `472` | `417` | `1.00` | `3072` | `153` | `214` (`1.00`) | `200` |
| `SEMIPERF_ALL7` (`A002 C14`) | `723` | `660` | `1.81` | `7342` | `97` | `236` (`2.00`) | `214` |
| `CAPLESS_C42` (`A002 C42`) | `766` | `732` | `1.00` | `1792` | `427` | `214` (`1.00`) | `200` |
| **`PERFECT_V4` (`GOO-V4/GMN-2`)** | **`958`** | **`998`** | **`1.19`** | **`3075`** | **`318`** | **`209` (`0.50`, `molt=1`)** | **`272`** |

### Per-Regime Scoreboard (`overall / late_acc`)

| Regime | `IMPERFECT_V3` | `SEMIPERF_ALL7` | `CAPLESS_C42` | **`PERFECT_V4`** | Perfect Notes |
|---|---:|---:|---:|---:|---|
| `R0_CLEAN` | `1000 / 1000` | `1000 / 1000` | `1000 / 1000` | **`1000 / 1000`** | `open = 1.00` |
| `R1_STORM` | `250 / 234` | `852 / 812` | `986 / 1000` | **`986 / 1000`** | Vascular 2-bit rewind + GTP shield |
| `R2_CRATER` | `241 / 265` | `950 / 984` | `995 / 1000` | **`995 / 1000`** | Chiral crater auto-detour |
| `R3_LAG_Q8` | `455 / 406` | `919 / 937` | `991 / 1000` | **`991 / 1000`** | Native 3-bit $Q_8$ phase tag |
| `R4_FAMINE` | `267 / 359` | `964 / 1000` | `995 / 1000` | **`995 / 1000`** | Ballistic hardened vein |
| `R5_DECAP` | `535 / 250` | `937 / 953` | `995 / 1000` | **`995 / 1000`** | Headless Phoenix shadow reflex |
| `R6_POISON` | `437 / 171` | `982 / 1000` | `437 / 171` | **`888 / 1000`** | Live re-probe revokes `ch0 → ch3` |
| `R7_SHIFT` | `915 / 1000` | `415 / 78` | `915 / 1000` | **`883 / 984`** | Zero Symphonia clash; `ag = 3` |
| `R8_SWAP` | `566 / 312` | `473 / 156` | `566 / 312` | **`879 / 1000`** | Autonomous re-wire `ch0 → ch1` |
| **`R9_JNTXOR`** | `267 / 343` | `241 / 140` | `267 / 343` | **`941 / 1000`** | **Stage-2 XOR escalation (`open=2.14`)** |
| **`R10_COSMIC`** | `263 / 250` | `223 / 203` | `281 / 234` | **`991 / 1000`** | **`64/64` live nucleus scrubs** |
| `R11_B02` | `214 / 281` | `236 / 234` | `214 / 281` | **`209 / 281`** | **EXUVIA molt (`molt=1`), `open = 0.50`** |
| `R12_NULL` | `200 / 218` | `214 / 312` | `200 / 218` | **`272 / 328`** | **EXUVIA molt (`molt=1`), `open = 0.50`** |

---

## 3. Arena 3 · Clean-Room Ablation Audit (Zero Dead Weight Proof)

| Variant | Mean Acc (`R0..R10`) | Delta vs Full | Worst-Hit Target Regime | Worst Delta | Mean Energy | Pareto Eff |
|---|---:|---:|---|---:|---:|---:|
| **`FULL_PERFECT`** | **`958`** | `+0` | — | `+0` | `3075` | `318` |
| `-VASCULAR_VEIN` | `754` | **`-204`** | `R1_STORM` | **`-763`** | `2976` | `249` |
| `-SELECTIVE_MEM` | `862` | **`-96`** | `R9_JNTXOR` | **`-718`** | `2304` | `374` |
| `-STAGE2_XOR` | `895` | **`-63`** | `R9_JNTXOR` | **`-696`** | `2827` | `311` |
| `-CROWN_SHADOW` | `916` | **`-42`** | `R5_DECAP` | **`-460`** | `3262` | `296` |
| `-Q8_PHASE_TAG` | `888` | **`-70`** | `R3_LAG_Q8` | **`-773`** | `3024` | `295` |
| `-NUCLEUS_SCRUB` | `901` | **`-57`** | `R10_COSMIC` | **`-625`** | `3232` | `293` |

Every single layer in `PERFECT_V4` hits its exact designed target regime by **`-460` to `-773 pm`** when removed — **zero dead weight.**

---

## 4. Arena 4 · Linear Fault-Tolerant Scaling (`N = 7..64` × `0%..70%` Destruction + Coordinated Byzantine Traitors)

| Scale `N` | Core Bytes | Ops/Tick | Fault `0%` (Imp / Semi / **Perf**) | Fault `40%` (Imp / Semi / **Perf**) | Fault `60%` (Imp / Semi / **Perf**) | Fault `70%` (Imp / Semi / **Perf**) |
|---:|---:|---:|---|---|---|---|
| `7` | `512 B` | `14` | `1000 / 992 / 992` | `0 / 828 / 992` | `281 / 593 / 945` | `210 / 0 / 937` |
| `16` | `1,088 B` | `32` | `1000 / 1000 / 1000` | `281 / 984 / 1000` | `351 / 0 / 984` | `281 / 0 / 984` |
| `32` | `2,112 B` | `64` | `1000 / 1000 / 1000` | `234 / 992 / 1000` | `265 / 0 / 992` | `296 / 0 / 984` |
| **`64`** | **`4,160 B`** | **`128`** | `1000 / 1000 / 1000` | `218 / 1000 / 1000` | `242 / 0 / 992` | **`257 / 0 / 984`** |

Strictly linear $O(N)$ memory (`4,160 B` at `N = 64`) and exact linear $O(N)$ compute (`ops(64) = 4 × ops(16) = 128`), surviving **`70%` simultaneous hardware destruction + coordinated Byzantine traitors (`984 pm`)** where static majority (`SEMIPERF_ALL7`) shatters to **`0 pm`** past the `50%` Byzantine wall!
