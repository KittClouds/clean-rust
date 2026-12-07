# DV-00A · Anchor Economics Atlas

**Campaign:** `discovery-virus-dv-00a-v01` (V02 Closeout)  
**Receipts:** `artifacts/receipts/ANCHOR-ATLAS.json`, `artifacts/receipts/POPULATION-MANIFEST.json`, `artifacts/receipts/bench-summary.json`  

## 1. Compiled CSR Inventory Footprint

All pattern inventories are compiled into a pointer-free flat CSR representation (`anchor_offsets: Vec<u32>`, `anchor_patterns: Vec<u32>`, `patterns: Vec<Pattern>`). Each pattern selects its lowest-frequency literal anchor deterministically (`(corpus_freq, token_id, item_index)`).

| Inventory | Workload | Patterns | Distinct Anchors | Compiled Bytes | CSR Row Len (min / p50 / p95 / max) | Canonical Manifest SHA-256 |
|---|---|---:|---:|---:|---:|---|
| `P16` | Shortrun | 16 | 10 | 21,647 B | 1 / 1 / 4 / 4 | `a6126fbd8e91f464d100a4554bc050a1a8d63f1a1a1bc069bc39d9f0c1828ca1` |
| **`P64`** | **Shortrun (primary)** | **64** | **27** | **28,133 B** | **1 / 1 / 4 / 7** | `bad85966871f9cc8b6bcd099236606266b002f1eedcee22bb8d6388aca5ef95b` |
| `P256` | Shortrun | 256 | 84 | 53,976 B | 1 / 1 / 14 / 22 | `3315eab7e68115629e8201a78ba8706f61374f990c48d8cb5a42e76e123b0bdd` |
| `FX` | Fixtures | 35 | 26 | 4,800 B | 1 / 1 / 2 / 2 | (see `POPULATION-MANIFEST.json`) |

## 2. Aggregate Trigger, Slot, and Candidate Work (V02, `2,204` Sentences)

| Inventory | Anchor Occurrences | Triggered Checks | Slot Alternatives | Raw Candidates | Sentence Rejected | Unique Candidates | Unique Spans |
|---|---:|---:|---:|---:|---:|---:|---:|
| `P16` (Shortrun) | 3,439 | 5,724 | 12,083 | 730 | 126 | 604 | 486 |
| **`P64` (Shortrun)** | **5,577** | **20,885** | **40,615** | **2,174** | **331** | **1,843** | **1,156** |
| `P256` (Shortrun) | 7,399 | 63,806 | 129,231 | 5,027 | 774 | 4,253 | 2,337 |
| `FX` (Fixtures) | 240 | 312 | 246 | 216 | 0 | 216 | 186 |

## 3. Stress-Group Breakdown (`rare` vs `common` vs `concentrated`)

Each Shortrun inventory mixes three disjoint anchor-frequency regimes (`rare`: freq `<= 6`; `concentrated`: anchor freq `20..=300` with multiple patterns per anchor; `common`: both literals freq `>= 400`).

### `P16` (`16` patterns)
| Group | Patterns | Anchors | Anchor Freq (min/p50/max) | Anchor Occurrences | Triggered Checks (Share) | Slot Alternatives (Share) | Unique Candidates | Sentence Rejected |
|---|---:|---:|---|---:|---:|---:|---:|---:|
| `rare` | 4 | 4 | 1 / 1 / 1 | 4 | 4 (0.07%) | 7 (0.06%) | 4 | 0 |
| `concentrated` | 6 | 2 | 41 / 41 / 250 | 291 | 664 (11.60%) | 1,037 (8.58%) | 12 | 4 |
| `common` | 6 | 4 | 419 / 752 / 1,493 | 3,144 | 5,056 (88.33%) | 11,039 (91.36%) | 588 | 122 |

### `P64` (`64` patterns, primary)
| Group | Patterns | Anchors | Anchor Freq (min/p50/max) | Anchor Occurrences | Triggered Checks (Share) | Slot Alternatives (Share) | Unique Candidates | Sentence Rejected |
|---|---:|---:|---|---:|---:|---:|---:|---:|
| `rare` | 13 | 13 | 1 / 1 / 1 | 13 | 13 (0.06%) | 25 (0.06%) | 12 | 1 |
| `concentrated` | 25 | 7 | 21 / 168 / 250 | 934 | 3,673 (17.59%) | 6,664 (16.41%) | 88 | 23 |
| `common` | 26 | 7 | 414 / 642 / 1,493 | 4,630 | 17,199 (82.35%) | 33,926 (83.53%) | 1,743 | 307 |

### `P256` (`256` patterns)
| Group | Patterns | Anchors | Anchor Freq (min/p50/max) | Anchor Occurrences | Triggered Checks (Share) | Slot Alternatives (Share) | Unique Candidates | Sentence Rejected |
|---|---:|---:|---|---:|---:|---:|---:|---:|
| `rare` | 52 | 51 | 1 / 1 / 1 | 51 | 52 (0.08%) | 100 (0.08%) | 44 | 8 |
| `concentrated` | 102 | 26 | 21 / 84 / 281 | 2,718 | 10,822 (16.96%) | 20,642 (15.97%) | 321 | 122 |
| `common` | 102 | 7 | 414 / 430 / 1,493 | 4,630 | 52,932 (82.96%) | 108,489 (83.95%) | 3,888 | 644 |

## 4. Scaling & Anchor Concentration Takeaways

1. **Common anchors dominate check amplification:** Across `P16`, `P64`, and `P256`, the `common` group (`~38–41%` of patterns on `4–7` frequent anchors) causes **82.35–88.33%** of triggered pattern checks and **83.53–91.36%** of slot-length alternatives.
2. **Rare-anchor indexing is nearly free:** `13` rare-anchor patterns in `P64` cause only `13` triggered checks (`0.06%`); `52` rare-anchor patterns in `P256` cause only `52` checks (`0.08%`).
3. **Sublinear `16×` total latency scaling:** Scaling `P16 → P256` (`16×` patterns, `11.1×` triggered checks) adds `1.64 ms` (`3.83 → 5.46 ms`, `1.43×`) on `A1` (`A1_SLOT_ONLY`) and `1.44 ms` (`5.23 → 6.66 ms`, `1.27×`) on `A1_COMBINED`, because shared canonicalization/tokenization (`3.5–3.6 ms`) amortizes across the CSR inventory.
