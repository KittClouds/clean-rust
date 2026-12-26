# CYTOCAP-A001 · Results Receipt
## Developmental Computational Tissue $\mathcal{A}_t = (P_t, K_t, C_t, W_t)$: Adaptive CAP Membership, Competing & Mitotic CAPs, Honest Total-Communication Billing & Theseus Survival

**Campaign:** `physis-mycelium-v01`  
**Attempt:** `cytocap-a001` (strictly standalone under `Orraea-Odin/cytocap-a001/`; all prior and frozen tiles untouched)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Verification:** `elapsed=3,861.02 ms`, `neg_clamps=0`, `det_ok=true`, `origin_root=0xa51d273d516ae03d`, `H5=11.8%–12.1%`, `CYTOCAP_A001_ORACLE_OK=True`

---

## 1. Full 7-Arm Results (With 100% Honest Total Communication Billing)

Every explicit wire read, mycelium wave delivery, CAP member read, and CAP member write is billed in `Total Comm` (zero unbilled logical-access shortcuts):

| Arm | **All-14** | Clean-7 | Noisy-20 | `H3` | `H6` | `H7n` | **Theseus (3/7 Wipe)** | **Total Comm** `(w / m / cap)` | Mitosis | Comm Div |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `M0_OUROBOROS_15W` | **89.68%** | 92.10% | 87.25% | 93.6% | 90.8% | 89.4% | **93.04%** | `1,920` `(1920 / 0 / 0)` | 0.0% | 0.00 |
| `M1_MYC_ONLY_1W` | 86.37% | 88.03% | 84.71% | 93.0% | 80.4% | 87.9% | 88.16% | `361` `(128 / 233 / 0)` | 0.0% | 0.00 |
| `M2_STATIC_ON_TOP_2CAP` | **88.29%** | 90.63% | 85.95% | 93.3% | 91.1% | 90.2% | 90.05% | **`3,333`** `(128 / 218 / 2987)` | 0.0% | 0.00 |
| `M3_PYLARA_HYBRID` | 88.19% | 90.45% | 85.94% | 93.2% | 90.4% | 89.4% | 90.02% | `2,758` `(128 / 219 / 2411)` | 0.0% | 0.00 |
| **`M4_ADAPTIVE_CT_1CAP`** | **88.22%** | **90.65%** | 85.78% | 93.1% | **91.2%** | 89.0% | **90.53%** | **`1,803`** `(128 / 221 / 1454)` | 0.0% | 0.00 |
| **`M5_LUZ_COMPETE_2CAP`** | 88.09% | 90.46% | 85.73% | 93.3% | 91.1% | 89.2% | 90.35% | `1,935` `(128 / 221 / 1586)` | 0.0% | **`4.82/7`** |
| **`M6_LUZ_MITOSIS_CAP`** | 88.08% | 90.49% | 85.67% | 93.1% | 90.6% | 89.1% | 90.34% | **`1,902`** `(128 / 222 / 1553)` | **`62.2%`** | **`3.52/7`** |

---

## 2. Verdict on Every Blackboard Hypothesis

1. **Green One's Peer-Audit Catch Vindicated:** Once every logical read/write is billed honestly, static `M2_STATIC_ON_TOP_2CAP` uses **`3,333` total comm ops/ep** (`1.74×` *more* than 15-wire `OUROBOROS_Y`'s `1,920`!).
2. **Green One's Adaptive $C_t$ (`M4_ADAPTIVE_CT_1CAP`) Wins the Efficiency + Theseus Frontier:** Starting from a blank constituency (zero hardcoded roles), `M4` matches static `M2` (`88.22%` vs `88.29%`, highest Clean-7 `90.65%`, `H6 = 91.2%`) while slashing total communication by **`-45.9%` (`3,333 → 1,803`, strictly below `OUROBOROS_Y`'s `1,920`!)** AND leading all CAP arms on **`T_THESEUS` 3/7 organ-replacement survival (`90.53%`, `+2.37 pp` over mycelium-only `88.16%`)**.
3. **Luz's Competing & Dividing CAPs Work Autonomously:** `M5_LUZ_COMPETE_2CAP` spontaneously partitioned **`4.82 / 7` organs** into distinct communities with zero hardcoded roles (`88.09%`, `1,935` comm). `M6_LUZ_MITOSIS_CAP` started as `1` CAP and **autonomously divided in `62.2%` of episodes**, carving out **`3.52 / 7` separated organs** (`88.08%`, `1,902` comm).
4. **Pylara's Hybrid (`M3`) Repaired Noisy-20:** Evidence-gating the perpendicular lag CAP restored Noisy-20 to `85.94%` (`All14 = 88.19%`, `2,758` comm), though `M4` beat it on accuracy, Theseus survival, and total comm (`-34.6%`).

## 3. Artifact Integrity (Client-Computed SHA-256)

| Artifact | Bytes | Client-Computed SHA-256 |
| --- | ---: | --- |
| `Orraea-Odin/cytocap-a001/src/cyto_tissue.odin` | `28,733` | `3e0bf59bf3de545303bb95e664edbf44320efc86adeca48f7d0d71c61dcc19ee` |
| `Orraea-Odin/cytocap-a001/cli/main.odin` | `2,796` | `1efdb6af598ac139d2c3b0d98c94002deb34aa6e3a1506a97cb46c4e2f8d4baf` |
| `Orraea-Odin/cytocap-a001/oracles/verify_cyto.py` | `1,221` | `910abc916a1544c332f7e732f149b1b9f2c01eaff90cf38fff61ca54dc40bb44` |
| `Orraea-Odin/cytocap-a001/build_and_run.ps1` | `1,419` | `97988ec256d450168143261d6644701a3c310b0b464cf5f26f93d690b8014152` |
| `C:/orraea-odin-target/cytocap-a001/cyto_results.json` | `2,036` | `164f5f99c2a9fcdb95281ce37c201ab6c1d4d5f8dcaa6cb722e4df37ead58cdc` |
