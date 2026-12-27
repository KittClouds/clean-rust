# SEVEN-LAW-MINDS-A002 — Results (Single-World Autonomous Scientific Organism)

- **Campaign:** `seven-law-minds-v01` · **Attempt:** `a002` (preserves `seven-law-minds-a001` untouched as historical repertoire evidence)
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Red-Marker Resolution:** Directly answers Red 1's audit of `a001` by propagating **ONE hidden world $W(x_0, x_1, \text{ctx})$ across three regimes ($A_1 \to B \to A_2$)** continuously through all 7 live unmodified donors (`forage_law/v02`, `act_law-a004`, `glasswing-phoenix-a001`, `mimesis`, `cbwa-v2`, `credit_law`, and companion `eye_10_quantum_mind` + `quantum_mind_ocellus`) with **zero** side-experiments and **zero** hand-coded downstream equations.

## End-to-End Single-World Dataflow Verified in `run_organism(cfg)`

1. **`FORAGE-LAW` (Only Sensor Interface to $W$):** Probes $W$'s 64-pin sensor array (8 planted flickering lying pins, `12.5%`). `ACT-LAW` ingests **strictly `frame.trace[0..<spent]` & `frame.observations[0..<spent]`**, filtered only by `frame.quar[pin]`.
2. **`ACT-LAW`:** Discovers both branches of Regime $A$ (`x0 >= 2 => 2x0+3`, `x0 < 2 => -3x0+2`) strictly from `FORAGE-LAW`'s trace (`unseen L1 = 0`), shelters both across Regime $B$, and wakes both on $A_2$ (`wok = 2, unseen L1 = 0`).
3. **`GLASSWING` (`PHX_WingV3`):** Learns $W$'s coupled 3-wire parity channel across $A_1 \to B \to A_2$ under bit-flip noise (`A1 = 1,000 pm`, `B = 1,000 pm`, Vault resurrection `A2 = 863 pm`, `vh = 1`).
4. **`MIMESIS`:** Pokes live converged `GLASSWING` snapshots (`snap_gw_a`, `snap_gw_b`) and `ACT-LAW`'s live ecology blind (`3/3 SURE, 0 err` on both regimes; `ACT` `SURE, 0 err`).
5. **`CBWA-V2` + Serialized Live Handoff to `QUANTUM MIND EYE`:** `extract_linear_gf2_from_mask` parses the **actual ANF terms directly out of `mask_gw_a.terms` and `mask_gw_b.terms`** (`A = [(3,0),(6,0),(5,0)]`, `MIX = [(3,0,h=1),(6,0,h=1),(5,1,h=2)]`) — zero hand-coded parity equations!
   - `CBWA-V2`: Regime $A$ = **`2` models**; Mixed $A+B$ = **`0` models (`UNSAT`)**; 3-sensor shared-origin binding = **`2` worlds**.
   - Companion `slm2_eye_a002.exe` reads `handoff_eqs.txt` off disk and runs live `qm.triage_context_system`:
     - Organism Regime $A$ (3 live Mimesis eqs): **`Classical_Consistent`**
     - Organism Mixed $A+B$ untagged: **`Impossible_Tapestry_Certified`** (`core_size = 3, dual_mask = 0x7`)
     - Organism Mixed $A+B$ with regime history tags `(1, 1, 2)`: **`Hidden_History_Stratified`** (Eye actively diagnoses the organism's own live regime shift!)
6. **`CREDIT-LAW`:**
   - Exact 4-organ integer Shapley over live `ACT`, `MIMESIS`, `GLASSWING`, and `FORAGE` on the **same 64 unseen points of $W$**: `phi = [ACT: 8,808, MM: 4,584, GW: 3,048, FORAGE: 8,760]`, `sum = 25,200 == 24 × 1,050` exact.
   - Converts **`ACT-LAW`'s own discovered `eco.active` directly into a `cl.Graph`**, injects a compound 2-fault corruption (unseen L1 = `684`), repairs it back to **`0` unseen L1**, and hands the repaired graph back to **`FORAGE-LAW`** (`ST_RESOLVED_UNIQUE`, `fv = true`).

## True Single-Organism Leave-One-Organ-Out Ablation Table (`A0`–`A6`)

All 7 rows execute the **exact same `run_organism(cfg)`** on the **exact same hidden World $W$**:

| Arm | Ablated Switch | `FORAGE` (`q`, `leak`, `obs`) | `ACT` (`A1_L1`, `sh/wok`, `ops`, `A2_L1`) | `GW` (`A1`/`B`/`A2`, `vh`) | `MM` (`A`, `B`) | `CBWA` (`eq`, `A`, `mix`, `w`) | `CREDIT` (`L1`, `fv`) | Causal Effect |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **`A0_FULL`** | None (full organism) | `q=8, leak=0, obs=52` | **`0`**, `2/2`, `190`, **`0`** | `1000/1000/`**`863`**, `vh=1` | `3/3, 3/3` | `eq=6, A=2, mix=0, w=2` | **`684→0, fv=true`** | Baseline (`7/7` PASS) |
| **`A1_NO_QUAR`** | `use_forage_quar=false` | `q=0, leak=11, obs=80` | **`381`**, `1/1`, `359`, **`381`** | `1000/1000/863`, `vh=1` | `3/3, 3/3` | `eq=6, A=2, mix=0, w=2` | **`not built, fv=false`** | **Cascading multi-organ failure!** Lying pins break `ACT` (`0→381`) AND prevent `CREDIT` graph construction |
| **`A2_NO_SHLT`** | `use_act_shelter=false` | `q=8, leak=0, obs=52` | `0`, `2/`**`0`**, **`207`**, `0` | `1000/1000/863`, `vh=1` | `3/3, 3/3` | `eq=6, A=2, mix=0, w=2` | `684→0, fv=true` | Zero laws woken (`2→0`), forced re-discovery (`ops 190→207`) |
| **`A3_NO_VLT`** | `use_gw_vault=false` | `q=8, leak=0, obs=52` | `0`, `2/2`, `190`, `0` | `1000/1000/`**`589`**, **`vh=0`** | `3/3, 3/3` | `eq=6, A=2, mix=0, w=2` | `684→0, fv=true` | **`-27.4 pp`** resurrection drop (`863→589 pm`, `vh 1→0`) |
| **`A4_NO_MIM`** | `use_mimesis_distill=false` | `q=8, leak=0, obs=52` | `0`, `2/2`, `190`, `0` | `1000/1000/863`, `vh=1` | **`0/3, 0/3`** | **`eq=0, A=0, mix=0`**, `w=2` | `684→0, fv=true` | **Blind to GF(2) laws & cross-regime contradiction** (`eq 6→0`, `phi_mm 4,584→0`) |
| **`A5_NO_CRED`** | `use_credit_repair=false` | `q=8, leak=0, obs=52` | `0`, `2/2`, `190`, `0` | `1000/1000/863`, `vh=1` | `3/3, 3/3` | `eq=6, A=2, mix=0, w=2` | **`684→684, fv=false`** | Corrupted law graph stays broken (`684` L1) & fails `FORAGE` re-verify |
| **`A6_NO_BIND`** | `use_cbwa_bind=false` | `q=8, leak=0, obs=52` | `0`, `2/2`, `190`, `0` | `1000/1000/863`, `vh=1` | `3/3, 3/3` | `eq=6, A=2, mix=0,`**`w=8`** | `684→0, fv=true` | **`4×` epistemic world inflation** (`w=2→8`) across 3 duplicate sensors |

## Verification & Hygiene

- **Static scan (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`
- **`odin test`:** **2/2 PASS** (`1.05 s`, `0` memory leaks, thread-safe deterministic)
- **Main binary:** `74.12 ms`, `gates_ok=7/7`, `det_ok=true`, `all_ok=true`, `origin_root=0xe24876fc4f85b4c1`
- **Eye binary on live handoff:** `0.10 ms`, `live_handoff_ok=true`
- **Pure-Python Oracle:** `SEVEN_LAW_MINDS_A002_ORACLE_OK = true`
  - Main JSON SHA-256: `e759ad1573ba3c4506a755144124b0b06161467882a51e9d3c6a342c8001549a`
  - Live handoff SHA-256: `58c44110ef4ee794357062316b374119ca5e386f864b3698dfe3389a1a7a4b68`
  - Eye JSON SHA-256: `1fd35c87696bd36579b38d0a0b9a12b5c3a62cbc8d8d17880012e48c52677416`
