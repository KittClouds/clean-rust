# GMN-AEROSMITH-A001 · Results Receipt
## GMN Scaling & Signaling × Tubulina-Only × One-of-Each Wire Zoo × 64 Wild Spaghetti/Nested/3D/Multi-CAP Configs

- **Campaign:** `physis-mycelium-v01` · **Attempt:** `gmn-aerosmith-a001`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit` · **Novelty:** `unassessed`
- **Hygiene:** Standalone bare-metal integer Odin (`0` external imports, `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`, `max_ledger_err=0`, `0` leaks).
- **Verification:** `odin test` **`2/2 PASS`** (`314.90 ms`, `0` leaks); CLI **`ALL_OK = true`** (`33,650` ops, `origin_root = 0x62a7cb371105fe2c`); Independent Python oracle **`GMN_AEROSMITH_A001_ORACLE_OK = true`**, dual-run `report.json` SHA-256 `ac863f64998a1f67c417bdabcabd17532d6abc8f7218b5ac8d82406d4f193827`, dual-run `wild64.csv` SHA-256 `6b675d946aca712748d5246a1644747fb30b81a3e17f035dfed429004987ff69`.

---

## 1. Arena 1 · GMN Scaling & All 6 Signaling Characteristics

| Substrate | `d=4` | `d=8` | `d=16` | `d=31` | Stealth | Scars | Xtalk Isol | PRBS-24 | Crater/Storm | Famine | `Q_8` Order |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|:---:|
| `GOO_UNCLAD` | `0` | `0` | `0` | `0` | `0` | `12` | `250` | `200` | `250` | `0` | `false` |
| `GOO_CLAD_K2` | `1000` | `0` | `0` | `0` | `0` | `0` | `500` | `900` | `400` | `0` | `false` |
| `GOO_RELAY_R6` | `1000` | `1000` | `1000` | `1000` | `850` | `0` | `1000` | `900` | `450` | `0` | `false` |
| **`TUBULINA_ONLY`** | **`1000`** | **`1000`** | **`1000`** | **`1000`** | **`960`** | **`0`** | **`1000`** | `750` | `666` *(4/4 Kin, 0/2 Dyn!)* | **`900`** | `false` |
| **`ONE_OF_EACH_ZOO`** | **`1000`** | **`1000`** | **`1000`** | **`1000`** | **`960`** | **`0`** | **`1000`** | **`1000`** | **`1000`** *(12/16 crater!)* | **`920`** | **`true`** |

- **Tubulina-ONLY vs. GOO:** Replacing GOO with 13-protofilament helical Tubulina tracks eliminates Yukawa/floor distance death across `d = 4..31` without relays, holds `0` permanent scars via exact 3-start helical `RULE_BEST` rewind repair, and survives 2,000-tick famine (`900 pm` vs `0 pm` unrelayed/uncapped GOO).
- **Biological Tip-Catastrophe Finding:** During a 20-tick catastrophe storm, `4/4` base-launched Kinesins arrive (protected by the 5 tip-clustered GTP islands), whereas `0/2` tip-launched Dyneins survive because depolymerization eats the `+` tip where Dyneins spawn (`crater_storm = 666 pm`).

---

## 2. Arena 2 · Wire Family × CAP Placement Matrix (`18` Configs, `null_ok = true`)

- **Wire Family Means (across 6 CAP modes):** `GOO_MYC = 713 pm` → **`TUB_ONLY = 793 pm (+80 pm)`** → **`WIRE_ZOO = 935 pm (+222 pm)`**.
- **Top Matrix Rows:** `WIRE_ZOO + 2_DORSAL` (`956 pm`), `WIRE_ZOO + META_CAP` (`953 pm`), `WIRE_ZOO + NO_CAP` (`937 pm`), **`TUB_ONLY + PERP_CAP` (`921 pm`, `1000 pm` on `R0/R2/R3/R4`!)**, `GOO_MYC + PERP_CAP` (`890 pm`), **`TUB_ONLY + 2_DORSAL` (`865 pm`, peak `R1` storm `812 pm`!)**.

---

## 3. Arena 3 · Top 10 of 64 Wild Aerosmith Configs (`null_all_ok = true`)

| Rank | ID | Wire Substrate | Layout | CAP Mode | CAP Route | **ALL** | `R0` Clean | `R1` Storm | `R2` Crater | `R3` Lag/`Q8` | `R4` Famine | `R5` Null | Energy | Pareto Eff |
|---:|---|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **#1** | **`W15`** | `WIRE_ZOO` | **`ISLANDS_0W`** | `META_CAP` | `RESID_BOOST` | **`959`** | `1000` | `796` | `1000` | `1000` | `1000` | `156` | `243` | `394` |
| **#2** | **`W55`** *(rand)* | `WIRE_ZOO` | **`ISLANDS_0W`** | `2_DORSAL` | `KIN_UP_DYN_DN` | **`956`** | `1000` | `781` | `1000` | `1000` | `1000` | `140` | `300` | `318` |
| **#3** | **`W40`** *(rand)* | `WIRE_ZOO` | **`ISLANDS_0W`** | `TRIAD_3` | `KIN_UP_DYN_DN` | **`950`** | `1000` | `750` | `1000` | `1000` | `1000` | `109` | `314` | `302` |
| **#4** | **`W29`** *(rand)* | **`TUB_ONLY`** | **`DORSAL_PERP`** | `2_DORSAL` | `QUORUM_SYMBIO` | **`946`** | `1000` | `734` | `1000` | `1000` | `1000` | `109` | `304` | `311` |
| **#5** | `W12` | `WIRE_ZOO` | `STAR_ORBIT` | `7_NESTED` | `ELZ_SILENT` | `943` | `1000` | `718` | `1000` | `1000` | `1000` | `125` | `506` | `186` |
| **#6** | **`W16`** *(rand)* | **`RAND_MIX`** | `SPARSE_1W` | `1_DORSAL` | `QUORUM_SYMBIO` | `943` | `1000` | `718` | `1000` | `1000` | `1000` | `125` | `344` | `274` |
| **#7** | **`W46`** *(rand)* | `WIRE_ZOO` | **`ISLANDS_0W`** | `1_DORSAL` | `RESID_BOOST` | `943` | `1000` | `718` | `1000` | `1000` | `1000` | `171` | **`218`** | **`432`** |
| **#8** | **`W20`** *(rand)* | **`RAND_MIX`** | `SPARSE_1W` | `TRIAD_3` | `DIRECT_TAP` | `940` | `1000` | `703` | `1000` | `1000` | `1000` | `140` | `341` | `275` |
| **#9** | `W05` | `WIRE_ZOO` | `BRAID_HELIX` | `TRIAD_3` | `RESID_BOOST` | `934` | `1000` | `671` | `1000` | `1000` | `1000` | `140` | `349` | `267` |
| **#10** | **`W48`** *(rand)* | **`RAND_MIX`** | **`ISLANDS_0W`** | `2_DORSAL` | `QUORUM_SYMBIO` | `931` | `1000` | `656` | `1000` | `1000` | `1000` | `171` | `261` | `356` |

### Four Emergent Discoveries From the 64-Config Wild Sweep
1. **The Zero-Wire Island Paradox (`W15`, `W55`, `W40`, `W46`, `W48`):** Five of the Top 10 overall configs have **ZERO direct inter-island wires (`ISLANDS_0W`)**, bridged exclusively through a Dorsal/Meta-CAP! Removing the horizontal bridge wire saves wire energy (`E = 218–243`), makes central craters irrelevant (`R2 = 1000 pm`), and forces upstream noise through Dorsal CAP majority-filtering before crossing to Island B! Without the Dorsal CAP (`W06`, `W62`), `ISLANDS_0W` crashes straight to **`93–106 pm`** (pure chance).
2. **Per-Edge Random Wire Diversity Crushes Homogeneous Single-Wire Networks:** Across all 64 configs, **`RAND_MIX` (`878 pm`, `n=12`)** beat every homogeneous wire family (`TUB_ONLY = 817`, `TUB_IN_MYC = 793`, `CHI_ONLY = 776`, `GOO_MYC = 690`), trailing only full `WIRE_ZOO` (`930 pm`) — random per-edge heterogeneity grants emergent crater detour + bit-repair + `Q_8` order + multi-physics `QUORUM_SYMBIO`!
3. **Tubulina-ONLY Enters Top 4 Overall & Wins Storm/Famine Specialists:** Random draw **`W29` (`TUB_ONLY + DORSAL_PERP + 2_DORSAL + QUORUM_SYMBIO`)** hit **`946 pm` (#4 overall)**; **`W01` (`TUB_ONLY + SPARSE_1W + NO_CAP`)** won BOTH **Best Storm (`R1 = 812 pm`)** and **Best Famine (`R4 = 1000 pm`)**!
4. **Best Pareto Champion (`W23` — Random Draw!):** **`GOO_MYC + 3D_SANDWICH + TRIAD_3 + RESID_BOOST`** hit **`eff = 477`** (`ALL = 812 pm` at only **`E = 170`**) by combining cheap GOO wires + predictive-coding residual-only transmission + Triad CAP famine rehydration!

### Main Effects Across All 64 Wild Configs
- **Wire:** `WIRE_ZOO = 930` > `RAND_MIX = 878` > `TUB_ONLY = 817` > `TUB_IN_MYC = 793` > `CHI_ONLY = 776` > `GOO_MYC = 690`
- **CAP:** `META_CAP = 883` ≈ `PERP_CAP = 881` ≈ `2_DORSAL = 880` ≈ `1_DORSAL = 878` > `TRIAD_3 = 870` > `COMPETE_2 = 845` > `7_NESTED = 777` >> `NO_CAP = 533`
- **Route:** `QUORUM_SYMBIO = 868` > `KIN_UP_DYN_DN = 855` ≈ `RESID_BOOST = 852` > `ELZ_SILENT = 823` >> `DIRECT_TAP = 673`
- **Layout:** `DORSAL_PERP = 884` > `STAR_ORBIT = 869` ≈ `3D_SANDWICH = 866` > `SPAGHETTI = 845` > `BRAID_HELIX = 831` > `SPARSE_1W = 793` > `RUSSIAN_DOLL = 775` > `ISLANDS_0W = 756` *(bimodal: `959` w/ Dorsal CAP vs `93` w/o)*
