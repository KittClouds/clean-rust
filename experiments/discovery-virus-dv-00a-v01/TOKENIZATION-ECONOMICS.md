# DV-00A · Tokenization Economics & Sentence Geometry Reconciliation

**Campaign:** `discovery-virus-dv-00a-v01` (V02 Closeout)  
**Receipts:** `artifacts/receipts/TOKENIZATION-TELEMETRY.json`, `artifacts/receipts/SENTENCE-GEOMETRY-RECONCILIATION.json`, `artifacts/receipts/INDEPENDENT-OFFSET-CONTROLS.json`, `artifacts/receipts/RESOURCE-FRONTIER.json`, `artifacts/receipts/bench-summary.json`  

## 1. `TokenSpan` Physical Layout & `u32` Sentence Representation

`TokenSpan` (`src/token.rs`) uses `#[repr(C)]` with a 32-bit `sentence_id` rather than a `u16` field so documents exceeding `65,535` sentences never silently truncate:

| Field / Property | Measured Value | Notes |
|---|---:|---|
| `std::mem::size_of::<TokenSpan>()` | **20 bytes** | `start_byte: u32`, `end_byte: u32`, `norm_id: u32`, `shape: u8` (+3 B align pad), `sentence_id: u32` |
| `std::mem::align_of::<TokenSpan>()` | **4 bytes** | Contiguous pointer-free `Vec<TokenSpan>` |
| `sentence_id` width | **32 bits** | Verified by `token::tests::sentence_ids_do_not_truncate` |
| Max `sentence_id` observed (Shortrun V02) | **2,203** | `2,204` sentences total |
| Max `sentence_id` observed (Fixtures) | **8** | Across `72` fixture documents |

For Shortrun (`26,179` tokens), `Vec<TokenSpan>` occupies `26,179 × 20 = 523,580 bytes` (~511 KiB).

## 2. Independent Offset Verification (`OC01–OC10`)

To satisfy G0 without circularly deriving expected spans from `canonicalize` or `tokenize`, `src/offset_controls.rs` (`artifacts/receipts/INDEPENDENT-OFFSET-CONTROLS.json`) verifies **10/10** verbatim UTF-8 literal controls using `str::find` and direct UTF-8 slice equality (`&text[start..end] == needle`), covering:
- 4-byte astral emoji & mathematical bold (`"🚀 𝔐ira Tass"`, byte offset `[12..24]`),
- 2-byte umlaut & 3-byte CJK (`"Zoë Vale"`, `"東京 Gate"`),
- curly quotes & possessives (`"“Ask Ryan’s friend,” said Quicksave."`),
- normalization collisions (`"T’ssa Kor"`, `"Mar—El Point"`),
- period & blank-line sentence boundaries (`OC05`, which caught and led to fixing the V01 blank-line loop bug in `token::sentence_ranges`),
- slot width `6` vs. `7` boundary, overlapping candidates, lowercase slot admission vs. `A0` proper-name gate, OOV scan-local `Vocab` isolation, and ambiguous vs. alias resolution.

## 3. Shortrun Stream, Vocabulary Overlay & Stage Breakdown (V02)

- **Input:** `159,398` raw UTF-8 bytes → `148,454` canonical bytes (`26,182` whitespace words → `26,179` tokens).
- **O(1) `Vocab::fork()` overlay:** `Arc`-backed base (`4,862` entries, identical to cold empty-base interning) forks in **100 ns** (`0–100 ns` measured p50) with zero cross-scan OOV leakage (`OC09`).

Instrumented stage latencies on Shortrun (`5` warmups + `30` reps, separate from timed `bench`):

| Arm / Inventory | Canonicalize / Fork p50 | A0 Lexical Scan p50 | Tokenize + Intern + Sentences p50 (p95) | Match + Dedup/Reconcile p50 (p95) | Instrumented Total p50 (p95) |
|---|---:|---:|---:|---:|---:|
| `A0` (`REG`) | *canon alone:* 1.19 ms | *full A0 scan:* 2.43 ms (3.10 ms) | — | — | 2.43 ms (3.10 ms) |
| `A1` (`P16`, slot-only) | `fork`: 100 ns | — | 3.52 ms (5.12 ms) | 0.21 ms (0.35 ms) | 3.75 ms (5.33 ms) |
| **`A1` (`P64`, slot-only)** | `fork`: 100 ns | — | **3.64 ms** (4.29 ms) | **0.61 ms** (0.82 ms) | **4.29 ms** (5.00 ms) |
| `A1` (`P256`, slot-only) | `fork`: ~0 ns | — | 3.50 ms (4.18 ms) | 1.62 ms (2.17 ms) | 5.20 ms (5.89 ms) |
| `A1_COMBINED` (`P16`) | `canon`: 1.09 ms | 1.17 ms | *tokenize only:* 2.19 ms | 0.28 ms | 4.82 ms (5.77 ms) |
| **`A1_COMBINED` (`P64`)** | `canon`: **1.22 ms** | **1.22 ms** | *tokenize only:* **2.37 ms** | **0.72 ms** | **5.64 ms** (6.72 ms) |
| `A1_COMBINED` (`P256`) | `canon`: 1.09 ms | 1.22 ms | *tokenize only:* 2.23 ms | 1.90 ms | 6.48 ms (7.70 ms) |

### Allocation Footprint (`RESOURCE-FRONTIER.json` & `TOKENIZATION-TELEMETRY.json`)
- `A0` (`REG`): `151` allocations, `1,001,070` B allocated, `90,785` B retained.
- `A1` (`P64`, slot-only): `27` allocations (`14` in tokenize `1,456,618` B + `13` in match/materialize `65,856` B) = `1,522,474` B total allocated, `28,133` B retained.
- `A1_COMBINED` (`P64`): `178` allocations (`151` A0 + `27` A1), `1,816,346` B total allocated, `118,918` B retained (`90,785 + 28,133`). Sharing one `canonicalize` pass avoids re-canonicalizing the `159 KB` document.

## 4. Sentence Geometry Reconciliation (`2,204` DV-00A vs. `2,361` R05)

From `artifacts/receipts/SENTENCE-GEOMETRY-RECONCILIATION.json` (comparing `dv00a::token::sentence_ranges` directly against the pinned R05 structural artifact `0000000000000003-r1-g3-d840ad2fde76a498.structural.pnss` via `tools/r05-verifier`):

1. **V01 bugfix (`1,728` → `2,204`):** V01 `sentence_ranges` had a dead-code loop condition (`while` consumed `\n`/`\r` before testing for `\n`/`\r`), preventing blank-line paragraph breaks from splitting sentences. Fixing that restored the documented blank-line rule (`2,204` sentences).
2. **Remaining delta vs. R05 (`2,204` vs. `2,361`, net `-157`; `1,716` shared trimmed end offsets):**
   - **`645` R05-only boundaries (`punct_before_non_ascii_or_unsplit_token`):** dialogue lines ending in `.!?` followed by UTF-8 right curly quotes (`.”`, `!”`, `?”`, `!’`), e.g. `"...come in peace!”`. `dv00a::token::sentence_ranges` checks only ASCII closing quotes (`"`/`'`), so it does not split at `.”` until the subsequent blank line.
   - **`488` DV-00A-only boundaries:** `483` blank-line paragraph/heading breaks (`Chapter 1: Quicksave` or paragraph end after `’`/`”` where R05 ends *before* the closing quote while DV-00A ends *after* it), plus `4` abbreviation periods (`Mr.`) and `1` ASCII ellipsis (`“...`).
3. **Downstream `A1` candidate impact (policy kept unchanged per Section 4):**
   - `P16`: `604` (`dv00a`) vs. `601` (`r05` boundaries): `6` DV-only (`?" the` dialogue spills), `3` R05-only (`Quicksave\n\n...It was` across unpunctuated chapter headings).
   - **`P64`:** `1,843` (`dv00a`) vs. `1,836` (`r05` boundaries): `13` DV-only, `6` R05-only — a **0.38% net candidate count difference** (`sentence_rejected`: `331` vs. `338`).
   - `P256`: `4,253` (`dv00a`) vs. `4,185` (`r05` boundaries): `86` DV-only, `18` R05-only (`1.60%` net difference).

*Conclusion:* Do not inherit R05's per-sentence rate (`2,361`) as a DV-00A denominator; report DV-00A's `2,204` sentences explicitly and keep the documented `.!?` + blank-line policy unchanged until `A2` contextual window design.
