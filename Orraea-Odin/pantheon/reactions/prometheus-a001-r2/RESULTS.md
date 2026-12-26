# RESULTS · PANTHEON-PROMETHEUS-a001-R2 (Attempt a002)

**Engineering completion status:** **`COMPLETE`** (18/18 mandatory gates `R2-G00`–`R2-G17` satisfied)  
**Scientific qualification:** **`HOLD`** · **Authority:** `proposed` · **Review:** `ai_only_self_audit`  
**Preserved prior attempt:** `a001` archived immutably under `attempts/attempt1-invalid/` and registered as `failed` (`INVALID`) in ORRÆNIX R02 (`research:run:ginger-kitsune-odin-lab-v01:prometheus-a001-r2-a001:6e6826438ed9f5976a1c`).

---

## 1. Headline Scale & Native Donor Participation (600.059 s Monotonic Principal Run)

| Metric | Measured Value (`a002`) |
|---|---:|
| Principal monotonic runtime (5 phases) | `600,059 ms` (`60,011 / 180,003 / 180,015 / 120,013 / 60,014 ms`) |
| Complete trials / Environmental ticks | `14,899,685` trials · `1,907,159,680` ticks |
| Distinct canonical configs / Independent histories | `255` configs · `10,127,519` histories (`min_dev_hists = 28,895` per retained specimen) |
| **QST-V3** (`qst_v3.parity_step` + `One_Hot`) | `1,799,399,552` calls · `506,358,954` transforms · `1,293,040,598` skips (**71.86% skip rate**) |
| **WALSHVEIL** (`stream_run` + `spectral_forward` + `parseval_holds`) | `1,550,336,256` calls · `7,275,639,808` probes · `1,550,336,256 / 1,550,336,256` (**100.00% Parseval exact**) |
| **DENDRITE** (`da_pred_m1_slot`, `da_slot_learn`, `da_gs_add/proj_i128`, `da_slots_dup`) | `2,616,117,088` slot preds · `2,892,978,728` slot learns · `940,974,733` GS adds · `938,842,787` GS projs · `2,972,470` dup prunes |
| **AXON** (`axt_spsc_*`, `axt_xbar_*`, `axt_win_*`, `axt_lin_*`) | `2,104,643,837` enqueues == `2,038,670,013` delivered + `65,973,824` pending + `0` discarded (**residual = `0`**, **`0` violations**) |
| Separately tracked AXON controls / dormant / wire dups | `14,550,399` ctrl ops · `25,904,106` dormant zero-BW suppressions · `52,789,502` wire dups injected |
| Receiver defenses fired | `52,927,849` dup rejects · `35,891,531` seq OOW rejects · `6,075,511` epoch fence rejects · `1,403,944` integrity rejects · `883,384,447` lineage cycle hits · `7,372,275` contested ambiguities · `101,210` retraction hits |
| Explicit field-level ABI conversions (`abi_axt_to_da`, 0 transmutes) | `1,819,088,495` calls (`~134 ns/conv` calibrated) |

---

## 2. Frozen Holdout Results (Seed Band `900e9..949e9`, Disjoint from Dev `100e9..499e9`)

Every retained specimen exhibits exact dev-to-holdout generalization (`<= 0.02%` gap across all 12 specimens, confirming complete elimination of Attempt `a001`'s stride-aliasing defect):

### Specimen 0 (`Generalist_Champion`: 4-Organ `R04`, `K=256`, `AXON_3VC_XBar`, `C0`, `3,755,776` Holdout Ticks)

| Arm | All 16 Habitats (`num / den`) | All 16 % | `H07` Complementary | `H08` Disagreement | `H09` Outage | Wire Bytes |
|---|---:|---:|---:|---:|---:|---:|
| **`Full_Dendrite_AXON`** | **`3,582,601 / 3,755,776`** | **`95.39%`** | **`86.08%`** | **`96.97%`** | **`97.85%`** | `516,402,176` |
| `QST_V3_Alone` | `3,528,757 / 3,755,776` | `93.96%` | `49.61%` | `83.59%` | `85.16%` | `0` |
| `WALSHVEIL_Alone` | `3,429,325 / 3,755,776` | `91.31%` | `50.08%` | `83.59%` | `86.72%` | `0` |
| `Direct_Fusion` (no DENDRITE) | `3,426,163 / 3,755,776` | `91.22%` | `46.48%` | `82.23%` | `97.85%` | `516,402,176` |
| `Direct_Call_Equiv` (zero-delay baseline) | `3,734,105 / 3,755,776` | `99.42%` | `98.51%` | `98.34%` | `100.00%` | `0` |

### Specimen 6 (`Specialist_H07_Complementary`: `C1_SampleHold`, `K=16`, `AXON_3VC_XBar`, `3,755,904` Holdout Ticks)
- **`Full_Dendrite_AXON` (`C1_SampleHold`)**: **`94.25%`** (`3,540,017 / 3,755,904`), `H07 = 86.13%`, `H08 = 95.88%`, `H09 = 97.79%`, wire bytes = **`96,730,560 B`** (**81.3% fewer wire bytes** than `C0` Specimen 0 while retaining `94.25%` vs `95.39%` accuracy!).

---

## 3. Matched Paired Ablation Proof (Phase IV, Identical Immutable Histories)

For `Specimen 0` (`17,926` matched paired histories across 16 habitats; `1,120–1,121` matched pairs per habitat):

| Ablated Control Arm | Overall Delta (W / T / L) | `H07` Complementary (W/T/L) | `H08` Disagreement (W/T/L) | `H09` Outage (W/T/L) |
|---|---:|---:|---:|---:|
| vs `QST_V3_Alone` | `+1.42%` (`6,014 / 350 / 11,562`) | **`+36.08%`** (`1,121/0/0`) | **`+13.33%`** (`1,120/0/0`) | **`+12.68%`** (`1,121/0/0`) |
| vs `WALSHVEIL_Alone` | **`+4.05%`** (`6,708 / 319 / 10,899`) | **`+36.23%`** (`1,121/0/0`) | **`+13.33%`** (`1,120/0/0`) | **`+11.12%`** (`1,121/0/0`) |
| vs `Direct_Fusion` | **`+4.16%`** (`4,756 / 11,928 / 1,242`) | **`+39.26%`** (`1,121/0/0`) | **`+14.70%`** (`1,120/0/0`) | `+0.00%` (`0/1,121/0`) |
| vs `No_Feedback` | **`+5.78%`** (`5,652 / 11,590 / 684`) | **`+34.24%`** (`1,121/0/0`) | **`+14.95%`** (`850/94/176`) | `+0.00%` (`0/1,121/0`) |
| vs `Obs_A_Removed` | **`+2.72%`** (`5,506 / 11,598 / 822`) | **`+25.45%`** (`1,121/0/0`) | **`+4.02%`** (`1,120/0/0`) | **`+14.06%`** (`1,121/0/0`) |
| vs `Obs_B_Removed` | **`+3.00%`** (`5,020 / 11,840 / 1,066`) | **`+25.20%`** (`1,121/0/0`) | **`+1.71%`** (`931/0/189`) | **`+15.37%`** (`1,121/0/0`) |
| vs `QST_OneHot_Control` | **`+3.85%`** (`13,007 / 3,166 / 1,752`) | **`+27.33%`** (`1,121/0/0`) | **`+2.77%`** (`976/143/1`) | **`+16.67%`** (`1,121/0/0`) |
| vs `AXON_C2_EventOnly` | **`+1.88%`** (`5,956 / 11,599 / 369`) | **`+7.07%`** (`1,017/104/0`) | **`+2.48%`** (`561/369/190`) | `+0.00%` (`0/1,121/0`) |
| vs `Direct_Call_Equiv` | `-4.05%` (`30 / 409 / 17,487`) | `-12.60%` (`0/0/1,121`) | `-1.37%` (`0/0/1,120`) | `-2.16%` (`0/0/1,121`) |

---

## 4. Mandatory 18-Gate Acceptance Matrix (`R2-G00`–`R2-G17`)

| Gate | Requirement | Verdict | Primary Evidence |
|---|---|---|---|
| `R2-G00` | Immutable donor & predecessor custody | **PASS** | `CUSTODY-RECEIPT.json` (`117/117`, `0/0/0`) |
| `R2-G01` | Actual execution of all 4 primary donor faculties | **PASS** | `DONOR-INVOCATION-ACCOUNTING.json` (`1.80B` QST, `1.55B` WV, `2.62B` DA slot + `939M` GS, `2.10B` AXON) |
| `R2-G02` | Explicit verified ABI adapters | **PASS** | `ABI-ADAPTER-CONTRACT.md`, `1.82B` calls, `0` transmutes, `PF00`/`PF08` |
| `R2-G03` | No receiver information bypass | **PASS** | `PF01`, `NEG1` detected, `-4.05%` honest transport gap vs `Direct_Call` |
| `R2-G04` | Genuine transport delay & suppression | **PASS** | `PF02` exact 8-tick delay, `PF03` C1/C2, `NEG3`, `1.15B` suppressed obs |
| `R2-G05` | Native DENDRITE causal contribution | **PASS** | `PF09` (`114/128` vs `56/40/57`), `+39.26%` over `Direct_Fusion` on `H07` |
| `R2-G06` | Native QST-V3 & WALSHVEIL causal contribution | **PASS** | `PF10` (`64/64` vs `20/64` raw), `PF11`, `+25.45%`/`+25.20%` over `Obs_A/B_Removed` on `H07` |
| `R2-G07` | Actual sequence, lineage & topology behavior | **PASS** | `PF06`/`PF07`/`PF13`, `52.9M` dup rej, `35.9M` seq rej, `6.08M` epoch rej, `14.55M` topo ops |
| `R2-G08` | All mandatory preflight fixtures pass | **PASS** | `PREFLIGHT-RECEIPT.json` (`18/18 PASS`) |
| `R2-G09` | Preflight negative controls detected | **PASS** | `PREFLIGHT-NEGATIVE-CONTROLS.json` (`6/6 DETECTED`) |
| `R2-G10` | Matched histories & component ablations | **PASS** | `PAIRED-ABLATIONS.csv` (`2,688` rows, `0` denominator mismatches) |
| `R2-G11` | Accurate invocation & transport accounting | **PASS** | `TRANSPORT-CONSERVATION.json` (`residual = 0`, `0` violations) |
| `R2-G12` | Multi-history candidate retention | **PASS** | `RETAINED-SPECIMENS.json` (`min_dev_hists = 28,895` per specimen) |
| `R2-G13` | Separate frozen holdout | **PASS** | Disjoint seed bands `100e9..499e9` vs `900e9..949e9`, `dev == holdout` within `0.02%` |
| `R2-G14` | Full 600-second principal execution | **PASS** | `RUNTIME-ACCOUNTING.json` (`600,059 ms`, 5 phases) |
| `R2-G15` | Independent verification & fixed-count replay | **PASS** | `PYTHON-VERIFICATION.json` (`10/10 PASS`), `DETERMINISTIC-REPLAY.json` (`all_exact_match=true`) |
| `R2-G16` | Adversarial source inspection | **PASS** | `INSPECTION-AND-CLEANUP.md` (caught & preserved `a001` stride alias; audited `a002` negative findings) |
| `R2-G17` | Verified R02 registration | **PASS** | Both `a001` (`failed`) and `a002` (`completed`) verified in ORRÆNIX R02 |
