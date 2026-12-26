# `GLOSSOGENESIS-a001` — Complete Results

**Standing:** `proposed` · Qualification: **`HOLD`** · Review: `ai_only_self_audit`  
**Splits:** `SEARCH = 64` eps · `CHOICE = 128` eps · `FINAL = 384` blind eps per arena (`160` ticks/ep)  
**Determinism:** `run1` (`29,240 ms`) and `run2` (`32,398 ms`) identical on every non-timing field · `final_chain_root = fe4d8d28642a3599` · `glossogenesis_fixtures.json` byte-exact (`78b7e861…`).

## 1. Exact $\mathcal{L}_0$ Depth-3 Census & Semantic Horizon

| Language | Acquired Faculties | Candidates Evaluated | Unique Semantics (512-pt) | `OUTSIDE_L0_DEPTH3` | Fraction Outside |
| --- | ---: | ---: | ---: | ---: | ---: |
| `L_0` (Alchemist raw) | 0 | `238,627` (exhaustive depth 1..3: `102 / 4,522 / 234,003`) | `238,627` | `0` | `0.0%` |
| `L_1` (Chemist comp slice) | 2 | `32,242` | `7,995` | **`6,471`** | **`80.9%`** |
| `L_2` (Biochemist comp slice) | 3 | `32,569` | `9,336` | **`7,824`** | **`83.8%`** |

`cbwa-v2` crystal seal of `L_2`: `ok=true`, `111 B`, SHA-256 `061a7f2ee8858319b87ff9a932681ebf86ce57f4ba4df14bd9773b23f4f59ca6` (sealed, handoff-verified, and byte-exact reconstituted via `gen_id=1`).

## 2. Stage 0 (`L_0 → L_1` Founding, `A1..A4`)

| Arena | `R0` | `L_0` | Verdict | Promoted? | Champion Expression |
| --- | ---: | ---: | --- | --- | --- |
| `A1_WalshVeil_x_CAP` | `134,696` | `134,696` | `NOT_CONFIRMED` | No | `((s+a)-(s>>3))` |
| `A2_QSTV3_x_JesterV2` | `182,329` | `245,775` | `DEFEATED` | **`F0` (`op=9`)** | `(min(b,0)+max(s,a))` |
| `A3_Axon_x_Dendrite` | `240,662` | `232,343` | `UNDEFEATED` | No | `(s-(64^(b-a)))` |
| `A4_CAP_x_Synaptogenesis` | `139,631` | `270,645` | `DEFEATED` | **`F1` (`op=10`)** | `(32^(2+min(s,a)))` |

## 3. Stage 1 (`L_1 → L_2` Chemist, `C1..C3`)

| Arena | `R0` | `L_0` | `L_1` Comp | Prims | Horizon | Promoted? | `L_1` Champion |
| --- | ---: | ---: | ---: | ---: | --- | --- | --- |
| `C1_Janus_x_Glasswing` | `-97,840` | `75,815` | **`76,035`** | `4` | `OUTSIDE_L0_DEPTH3` | **`F2` (`op=11`, `nest=2`)** | `(F0(s,a,b)+2)` |
| `C2_Kintsugi_x_Palindromia` | `-291,282` | `88,172` | `73,447` | `5` | `IN_L0_DEPTH3` | No | `((F0(8,b,16)^16)^a)` |
| `C3_Walsh_x_QST_Swapped` | `-57,148` | `119,828` | `96,440` | `7` | `OUTSIDE_L0_DEPTH3` | No | `(F1(F0(2,b,s),b)>>3)` |

*Note on `nest`:* In `C1` printout, `rec.nest_depth = 1` records the max nest depth of *called* opcodes (`F0`, depth 1); `gg_promote_faculty` assigns the newly minted `F2` `nest_depth = max_n + 1 = 2`.

## 4. Stage 2 — Blind Transfer Suite (`T0..T4`, Comp-Only AND Monotonic Superset `L_0 ∪ L_g`)

| Arena | `R0` | `L_0` (`238.6k`) | `Deep` (`48k`) | `RandM` (`~32k`) | `L_1c` (`32.2k`) | `L_2c` (`32.6k`) | `L_2c` 3-SE (`>DF` / `>RM`) | `L_2c` Horizon (prims/nest) | `L_2f` (`L_0∪L_2c`) | Origin |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | :---: | --- | ---: | --- |
| `T0_Noise_Negative_Control` | `0` | `200` | `384` | `444` | `492` | `492` (`NOT_CONFIRMED`) | `false` / `false` | `OUTSIDE_L0_DEPTH3` (6/1) | `200` (`NOT_CONFIRMED`) | `L0_RAW` |
| `T1_TripleThreat_W_C_S` | `257,897` | **`370,815`** | `278,437` | `271,482` | `282,298` | **`298,652`** | **`true` / `true`** | `OUTSIDE_L0_DEPTH3` (9/2) | `370,815` (`DEFEATED`) | `L0_RAW` |
| `T2_PoisonDecoy_A_D_G` | `320,184` | **`345,489`** | `344,368` | `336,541` | `341,610` | `336,541` | `false` / `false` | **`IN_L0_DEPTH3`** (5/1) | `345,489` (`DEFEATED`) | `L0_RAW` |
| `T3_ChiralShadow_J_P_JV2` | `-109,420` | **`235,475`** | `219,863` | `219,098` | `208,745` | **`224,645`** | **`true` / `true`** | `OUTSIDE_L0_DEPTH3` (7/1) | `235,475` (`DEFEATED`) | `L0_RAW` |
| `T4_CompoundArbiter_K_P_Q` | `-57,531` | **`138,170`** | `66,544` | `85,586` | `66,550` | `67,351` | **`true`** / `false` | `OUTSIDE_L0_DEPTH3` (9/2) | `138,170` (`DEFEATED`) | `L0_RAW` |

**Exact Champion Expressions (`T0..T4`):**
- `T0`: `L0* = (64+(a^(s-32)))` · `L2c* = F0(F0(a,b,s),b,a)`
- `T1`: `L0* = ((b^2)^(b-(b^2)))` · `L2c* = F2((b^2),(b^2),s)` → `((min(s,0)+max((b^2),(b^2)))+2)`
- `T2`: `L0* = min((s+b),(a-2))` · `L2c* = (F1(s,a)^32)` → `((32^(2+min(s,a)))^32)` *(self-canceled to `2+min(s,a)`!)*
- `T3`: `L0* = (16+(s-(b^64)))` · `L2c* = (F0(F1(8,b),s,8)-F1(8,b))`
- `T4`: `L0* = max(a,(32^(b-2)))` · `L2c* = (F2(F2(b,1,1),b,4)+F2(b,1,1))`

## 5. Stage 3 — Leave-One-Faculty-Out Causal Lesions (`L_2c` across `T1..T4`)

| Faculty | Op ID | Arity | Gen | Nest | Prims | Origin | Raw L₀ Unroll | `delta_T1..T4` |
| --- | ---: | ---: | ---: | ---: | ---: | --- | --- | ---: |
| `F0` | `9` | `3` | `1` | `1` | `3` | `A2_QSTV3_x_JesterV2` | `(min(b,0)+max(s,a))` | **`+31,143`** |
| `F1` | `10` | `2` | `1` | `1` | `3` | `A4_CAP_x_Synaptogenesis` | `(32^(2+min(s,a)))` | **`+32,061`** |
| `F2` | `11` | `3` | `2` | `2` | `4` | `C1_Janus_x_Glasswing` | `((min(b,0)+max(s,a))+2)` | **`+17,155`** |

All 3 acquired faculties carry positive causal load; zero dead faculties in `L_2c`.

## 6. Live Donor Call Ledger (`14 / 14` Non-Zero)

| Donor | Calls | Donor | Calls |
| --- | ---: | --- | ---: |
| `nemesis_ops` | `2,099,893,120` | `synapto_ops` | `460,890` |
| `credit_clamps` | `4,239,360` | `janus_ops` | `460,800` |
| `palindromia_ops` | `1,843,200` | `glasswing_cusum` | `460,800` |
| `axon_tile_ops` | `1,382,400` | `jester_v2_probes` | `460,800` |
| `cap_frozen_ops` | `1,013,760` | `dendrite_axon_ops` | `460,800` |
| `kintsugi_fano_ops` | `984,453` | `qst_v3_steps` | `552,960` |
| `walshveil_fwht` | `552,960` | `cbwa_v2_calls` | `3` |
