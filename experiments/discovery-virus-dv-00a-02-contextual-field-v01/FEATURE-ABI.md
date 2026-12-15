# DV-00A.2 Contextual Representation & Feature ABI (`FEATURE-ABI`)

**Campaign:** `discovery-virus-dv-00a-02-contextual-field-v01`  
**Implementation:** [`src/features.rs`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/src/features.rs)  
**Shared Token Layout:** Inherited frozen `TokenSpan` (`#[repr(C)]`, `start_byte: u32`, `end_byte: u32`, `norm_id: u32`, `shape: u8`, `sentence_id: u32`) from [`src/token.rs`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/src/token.rs).

---

## 1. Anti-Leakage Vocabulary & IDF Discipline

- **Base vocabulary (`base_vocab_len`):** Sealed strictly over `Split::Acquisition` and `Split::Qualification` tokens (plus R05 registry tokens only inside the performance-only `A0`/`A1_COMBINED` lanes). Zero tokens from `Split::Calibration` or `Split::Eval` exist in the frozen base dictionary.
- **Per-scan isolation (`Vocab::fork`):** Every scan allocates into a scan-local overlay (`extra_map`) without mutating shared base state. Any token with `norm_id >= base_vocab_len` maps deterministically to `OOV_SENTINEL` (`0x0FFF_FFFE`) inside context features rather than colliding with local OOV indices from unrelated scans.
- **Train-only IDF:** `idf[token_id] = ln((N_train + 1) / (df_train + 1)) + 1.0`, derived solely from acquisition + qualification documents.

---

## 2. Collision-Free 64-Bit Packed `FeatureKey` Layout

Every emitted feature key packs into an exact symbolic `u64` (zero lossy hashing collisions):

```text
  [63..60] (4 bits)  : FeatureLane discriminant (0..=5)
  [59..56] (4 bits)  : Sub-feature kind within lane (0..=15)
  [55..28] (28 bits) : Primary argument `a` (vocab id, sentinel BOS/EOS/OOV, shape bitmask, or bucket)
  [27..0]  (28 bits) : Secondary argument `b` (paired token id, shape pair, or `0`)
```

### Lane Definitions (`C0`–`C4`)

| Bit | Lane | Purpose & Guardrail | Emitted Kinds & Weights |
|---|---|---|---|
| `0` | `C0_SHAPE` | Candidate surface geometry & orthography (**no** lexical identity) | `k=0` span length (`1..=6`); `k=1/2` first/last token shape flags; `k=3` `(all_title, all_lower)`; `k=4` `(at_sent_start, at_sent_end)`; `k=5` `(oov_bucket, any_digit)` (`w=1.0`) |
| `1` | `C0_SURFACE` | Candidate's own normalized tokens (**quarantined** for ablation) | `k=0` span token `norm_id` (or `OOV_SENTINEL`); `k=1` head token; `k=2` internal token bigram (`w=1.0`) |
| `2` | `C1_WINDOW` | Directional lexical windows within sentence (`BOS`/`EOS` safe) | `k=0..2` left `L1/L2/L3` (`1.0 / 0.7 / 0.5`); `k=3..5` right `R1/R2/R3` (`1.0 / 0.7 / 0.5`); `k=6` `(L1_shape, R1_shape)`; `k=7` trailing comma & quote wrap flags |
| `3` | `C2_FRAME` | Bounded masked relational frames & trigger skeleton | `k=0` `(L1, R1)` circumfix (`1.0`); `k=1` `(L2, L1)`; `k=2` `(R1, R2)`; `k=3` `(L2, R1)` (`0.8`); `k=4` `(L1, R2)` (`0.8`); `k=5` sentence negation/distractor trigger flag (`1.0`); `k=6` matched `A1` `pattern_id` (`0.8`) |
| `4` | `C3_SENTENCE` | Masked sentence bag (**strictly excludes `[tok_start..tok_end)`**) | `k=0` binned sentence token length; `k=1` non-candidate sentence token `norm_id` weighted by `(0.35 * train_idf).min(2.0)` |
| `5` | `C4_SECTION` | Masked section/±2-sentence environment (**strictly excludes candidate**) | `k=0` section/adjacent-sentence token `norm_id` weighted by `(0.25 * train_idf).min(1.5)` |

---

## 3. Execution Storage & Accumulation Paths Measured

1. **Materialized Arena (`extract_materialized`):** Allocates an owned `Vec<(u64, f32)>` per candidate, sorts and coalesces duplicate keys.
2. **Reusable Scratch Buffer (`FeatureScratch`, `extract_into_scratch`):** Reuses one pre-reserved `Vec<(u64, f32)>` across all candidates in a scan (zero inner-loop allocations after warmup).
3. **Zero-Allocation Streamed Linear (`LinearScorer::score_streamed`):** Evaluates `emit_candidate_features` via inline callback accumulating directly into `[f64; 5]` class logits without constructing, sorting, or retaining per-candidate sparse vectors (`0` feature allocations).
