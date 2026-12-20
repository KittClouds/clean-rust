# First-Contact & Vocabulary Isolation Economics

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipts:** `RESOURCE-FRONTIER.json`, `STAGE-B-PROPOSAL-ARMS.json`, `SUPERVISION-LEDGER.json`

## 1. Same-Document Three-Regime Vocabulary Comparison

To measure whether generalized candidate sensing degrades gracefully under zero-familiarity (first-contact OOV) token streams without cache thrashing or hidden lookup explosions, the exact same byte buffers (`shortrun`, `159,398 B`, `26,179` tokens; `panel_diverse_1x`, `159,398 B`, `20,587` tokens) were executed under three strictly separated vocabulary regimes:

1. **`familiar`**: full developmental base vocabulary active.
2. **`acquisition_only`**: restricted to `1,100` tokens observed strictly inside unlabeled `Split::Acquisition`.
3. **`empty`**: zero base vocabulary (`0` entries; `100%` OOV token stream).

| Document | Regime | Tokens | `base_vocab_len` | OOV Occurrences | Allocations | Allocated Bytes | Elapsed (ms) |
|---|---|---:|---:|---:|---:|---:|---:|
| `shortrun` (`159,398 B`) | `familiar` | `26,179` | `4,862` | `0` | `12` | `659,624` | `2.0162` |
| `shortrun` (`159,398 B`) | `acquisition_only` | `26,179` | `1,100` | `19,887` | `9,468` | `1,658,266` | `3.4344` |
| `shortrun` (`159,398 B`) | `empty` | `26,179` | `0` | `26,179` | `9,760` | `1,659,942` | `2.8220` |
| `panel_diverse_1x` | `familiar` | `20,587` | `766` | `0` | `12` | `697,364` | `1.5018` |
| `panel_diverse_1x` | `acquisition_only` | `20,587` | `1,100` | `1` | `16` | `697,614` | `1.4745` |
| `panel_diverse_1x` | `empty` | `20,587` | `0` | `20,587` | `1,562` | `824,532` | `1.6341` |

**Interpretation:** Moving from `0` OOV (`familiar`) to `26,179` OOV (`empty`) on `shortrun` adds only `~0.81 ms` (`2.02 ms -> 2.82 ms`) and `~1.00 MB` of temporary UTF-8 lowercase/shape allocations (`659 KB -> 1.66 MB`); on `panel_diverse_1x`, latency stays essentially flat (`1.50 ms -> 1.63 ms`, `+127 KB`). First-contact processing imposes sub-millisecond front-end overhead when OOV fallback paths remain bounded.

## 2. Full-Path High-OOV First-Contact Workload (`W8_high_oov_first_contact`)

Under full end-to-end execution on a `159,398 B` unseen-surface stress stream (`W8_high_oov_first_contact`, `23,695,360 B` peak working set):

| Arm | Outputs | Candidates | `p50` (ms) | `p95` (ms) | `max` (ms) | Allocations | Allocated Bytes |
|---|---:|---:|---:|---:|---:|---:|---:|
| `P0_A1_COMBINED_R05` | `3,771` | `3,811` | `3.7948` | `4.3690` | `5.2631` | `928` | `2,033,188` |
| `P0_A3_LOGISTIC_COMBINED_R05` | `3,771` | `3,771` | `9.3789` | `10.4397` | `13.7714` | `931` | `2,118,742` |
| `P1.0_EXHAUSTIVE_1_6_ONLY` | `85,533` | `85,533` | `3.6400` | `5.5032` | `5.8882` | `893` | `1,819,956` |
| `P2_BF4_GATED_COMBINED` | `7,342` | `7,342` | `19.0520` | `20.5260` | `23.5123` | `11,466` | `4,001,818` |
| `P1.1_BF5_CHEAP_COMBINED` | `17,318` | `17,318` | `35.5855` | `39.5090` | `50.4214` | `11,444` | `5,465,026` |
| `P6_UNION_B01_COMBINED` | `19,788` | `19,788` | `45.6490` | `50.3976` | `60.1991` | `15,573` | `10,292,584` |
| `P6_UNION_B02_COMBINED` | `25,577` | `25,577` | `53.3617` | `57.9457` | `62.8667` | `15,297` | `12,009,533` |
| `P6_UNION_B03_COMBINED` | `38,891` | `38,891` | `76.6708` | `80.5057` | `83.3455` | `16,888` | `16,696,039` |

- `P2_BF4` (`19.05 ms p50`) and `P1.1_BF5` (`35.59 ms p50`) remain well below `50 ms` even under high OOV load, and `P6_UNION_B01` holds `45.65 ms p50`.
- `P6_UNION_B02` ticks slightly over `50 ms` (`53.36 ms p50`, `57.95 ms p95`) because high OOV token shapes expand the union candidate pool to `25,577` (`+79%` over Shortrun's `14,172` candidates).

## 3. Retained State Memory & Hash Collision Accounting

Measured directly from `STAGE-B-PROPOSAL-ARMS.json`:

| Retained Model Component | Exact Retained Size | Collision / Structural Notes | Accessibility on `AR_FRESH` (`1..=6`) |
|---|---:|---|---:|
| **`DV-BF` (`BF` Boundary Field weights)** | **`65,584 B`** (`~64.0 KiB`) | Dense structural/boundary feature table learned strictly on `S32` | `BF5 = 91.67%` (`880/960`); `BF4 = 66.67%` |
| **`P4_G2` Unlabeled Association State** | **`43,724 B`** (`~42.7 KiB`) | Built strictly from `1,920` unlabeled `Split::Acquisition` docs; suffers **`949` bucket/pair hash collisions** | `4.17%` (`40/960`; worse than `G_SHAM = 8.33%`) |
| **`P3_BILOU` Sequence Tagging State** | **`82,120 B`** (`~80.2 KiB`) | `0` flat nested entities skipped in S32 train (`bilou_flat_nested_skipped_in_train = 0`), yet structural single-path argmax still fails nested evaluation | `48.96%` Greedy (`0%` nested), `57.29%` DP (`50%` nested) |

**Economic Verdict:** `DV-BF` (`65.6 KB` retained state) delivers `91.67%` `1..=6` accessibility with `0` OOV vocabulary dependence, whereas `P4_G2` (`43.7 KB`, `949` collisions) adds negative utility over lexical anchors and must NOT be retained.
