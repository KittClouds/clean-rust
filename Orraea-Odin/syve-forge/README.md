# `Orraea-Odin/syve-forge` (Attempt `syve-forge-a001`)

High-throughput, low-RAM parallel cold builder and zero-parse `SYVF02` binary format for **Syve Ring 1 (`a018`) + Ring 2 (`a020`)**, preserving **100% bit-exact parity** (`doc_id` order and IEEE-754 `f32` score bits via `transmute(u32)`).

* **Campaign:** `ginger-kitsune-odin-lab-v01`
* **Attempt:** `syve-forge-a001`
* **Disposition:** `proposed` / `HOLD` (uncommitted pending owner review; frozen siblings `syve`, `syve-weave`, `syve-bridge`, `syve-span`, `syve-resolve`, `rust/`, and `rust-native/` untouched)
* **Compiler:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-packages:syve_forge`, bounds checks enabled)

---

## Causal Levers Implemented (`B0` Autopsy → `B1`–`B4`)

1. **Step 0 (`B0` Autopsy at 50K / 127.7 MB raw text):**
   `B0` (`syve_weave.weave_build_index` → `syve.syve_build_index`) spent `5,055.4 ms` e2e (`449.31 MiB` peak live, `733.40 MiB` peak WS):
   - `t_block_pack_and_stats_ms = 2,231.502 ms` (`42.9%` — evaluated 5 scorers per posting + full `syve_retune_scorer` block decode pass)
   - `t_lex_stem_compound_ms = 2,089.246 ms` (`40.1%` — per-token `doc_lit_tf` map probing & `[dynamic]Raw_Posting` reallocs)
   - `t_posting_accum_and_sort_ms = 883.171 ms` (`17.0%` — `ext_to_int` remap & per-term `slice.sort_by`)
2. **`B1` (`lexer_arena.odin`):** Pre-sort docs by `(acl_mask, doc_len_bucket, ext_doc_id)` before lexing -> zero posting sorting and zero `ext_to_int`; LUT-fused `next_token_lut`; open-addressed `Vocab_Table` + contiguous `String_Arena`; epoch-reset `Doc_TF_Table` (`0` hash lookups per token occurrence); monotonic single-pass `max_t_ib` / `max_t_mlm` + zero-decode `Tracked_Block_Hint` (exact `syve_retune_scorer` parity without re-decoding matching-slot blocks).
3. **`B2` (`stem_merge.odin`):** Tracks minimum global caller order key `(src_i << 32) | tok_seq` so both `M04.2b` stemming and `COMPOUND_V02` canonicalization run strictly **once per unique literal** AFTER lexing (matching `B0`'s first-encounter casing semantics 100%); streams postings into geometrically grown compressed `Slab_Arena` chunks (`46` total heap allocs at 50K, `117.51 MiB` peak live vs `449.31 MiB` for `B0`, `59` allocs vs `205,677` on 56K-term mixed/code).
4. **`B3` (`parallel_forge.odin`):** Contiguous `internal_doc_id` shard workers (`P = 1, 2, 4, 8`) -> deterministic global vocab merge (`0..P-1`) -> parallel balanced term-range block packing & finalize. Cuts `50K` cold build from `5,931.7 ms` (`p50`) to **`410.4 ms`** (`14.45×`), and builds `100K` (`256 MB` raw text) in **`848.1 ms`**. Byte-identical `SYVF02` across `P = 1, 2, 4, 8`.
5. **`B4` (`syvf02.odin`, `flat_search.odin`):** `SYVF02` 64-byte-aligned container with 8-chunk parallel BLAKE3 verification and zero-parse `Flat_Term_Table` (`24 B` open-addressed slots at `<= 0.65` load + contiguous `key_bytes`). Zero map rebuilds on open (`48.1 ms` vs `113.8 ms` at 50K, `2.36×` faster open, `1.86×` faster save), `0` leaks, `0` warm query allocations.

---

## Measured Benchmark Highlights (Gate F2 & F3)

| Metric | `B0` / `SYVF01` | `syve-forge` (`B4_P8` / `SYVF02`) | Speedup / Delta |
| --- | --- | --- | --- |
| **1K Cold Build (5-rep p50)** | `116.282 ms` | `11.960 ms` (`B3_P8: 11.926 ms`) | **`9.72×`** (`9.75×`) |
| **10K Cold Build (5-rep p50)** | `1,159.204 ms` | `85.030 ms` (`peak_live: 31.67 MiB`) | **`13.63×`** (`3.26×` lower live RAM) |
| **50K Cold Build (5-rep p50)** | `5,931.723 ms` | **`405.247 ms`** (`p95: 420.858 ms`) | **`14.64×`** (`2.92×` lower live RAM in `B4_P8`; `3.82×` in `B2`) |
| **100K Cold Build (5-rep p50)** | — | `858.083 ms` (`B3_P8: 848.050 ms`) | `< 0.9 s` for 256 MB |
| **10K Mixed/Code 56K-term Build** | `489.447 ms` (`205,677` allocs) | `106.692 ms` (`375` allocs) | **`4.59×`**, **`548×` fewer allocs** |
| **50K Disk Save / Open (p50)** | `146.963 ms` / `113.779 ms` | `78.826 ms` / **`48.132 ms`** | `1.86×` save / **`2.36×` open** |
| **10K Disk Open / Warm 200-Q Ratio** | `25.540 ms` / `103.087 ms` | **`10.497 ms`** / **`98.962 ms`** | **`2.43×` open** / `0.960×` query |

## Build & Verify

```powershell
powershell -ExecutionPolicy Bypass -File Orraea-Odin/syve-forge/build.ps1
```
