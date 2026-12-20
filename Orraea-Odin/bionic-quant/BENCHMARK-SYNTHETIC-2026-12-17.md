# BionicQuant Optimization & Stress Bake-Off — 2026-12-17

## Environment

- CPU: AMD Ryzen 7 5800X3D, 8 cores / 16 logical processors.
- RAM: 32 GiB visible to Windows.
- Odin compiler: `dev-2026-12` (`709b1cf`), `-microarch:native -o:speed`.
- Rust compiler: `rustc` + `cargo build --release` against `experiments/orraenix-foundry-fdr04-05-v01/crates/foundry-first-breath` (`quantize_tq4`, `score_tq4_dot`, `rayon` parallel scan).
- Outputs: `C:\bionic-quant-target`.
- Corpus and queries are synthetic heavy-tailed outlier-channel + tight-margin (`cos gap < 0.02`, 80 planted neighbors/query) fixtures generated identically in Odin and Rust; no live Foundry corpus was read.

## 240,546 × 768 Stress & Paired Bake-Off Results (100 Queries, 5 Rotated Reps)

| Engine / Path | ACL Mode | Threads | Mean Recall@10 | p50 | p99 |
|---|---|---:|---:|---:|---:|
| Odin `Had-TQ4` + AVX2 `u16` slab scan + exact 64→10 | 100% ACL | 1 | **1.0000** | **5.01 ms** | **6.65 ms** |
| Odin `BQ1-Funnel-512` + `Had-TQ4` + exact 64→10 | 100% ACL | 1 | 0.9900 | **3.05 ms** | **3.97 ms** |
| Odin `BQ1-Funnel-1024` + `Had-TQ4` + exact 64→10 | 100% ACL | 1 | **1.0000** | — | — |
| Rust `foundry-first-breath` (`score_tq4_dot`, Rayon) | 100% ACL | 16 | 0.7760 | 17.33 ms | 19.92 ms |
| Rust `foundry-first-breath` (`score_tq4_dot`, 1-core) | 100% ACL | 1 | 0.7760 | 179.19 ms | — |
| Odin scalar TQ4 port (unrotated `max/7`) | 100% ACL | 1 | 0.7760 | 172.72 ms | — |
| Odin `Had-TQ4` + AVX2 slab scan | 1% ACL (2,406 rows) | 1 | — | **2.00 ms** | **2.52 ms** |
| Odin `BQ1-Funnel-512` + `Had-TQ4` | 1% ACL (2,406 rows) | 1 | — | **0.71 ms** | **1.28 ms** |
| Rust `foundry-first-breath` (`score_tq4_dot`, Rayon) | 1% ACL | 16 | — | 0.68 ms | 1.01 ms |
| Rust `foundry-first-breath` (`score_tq4_dot`, 1-core) | 1% ACL | 1 | — | 2.37 ms | — |

Key observations from the 240,546 × 768 run (`mean_rank10_to_11_cos_gap = 0.00088`):

- **Throughput & latency**: Single-core Odin `Had-TQ4` (`5.01 ms` p50) is **2.63× faster** than the initial `13.15 ms` AVX2 baseline, **35.76× faster** than single-core Rust `foundry-first-breath` (`179.19 ms`), and **3.46× faster** than 16-thread Rayon Rust (`17.33 ms`).
- **Quantization separation & MSE**: On vectors with persistent outlier channels (4 channels ×18) and 80 tight-margin neighbors per query, unrotated `max/7` TQ4 (both Rust and Odin) collapses to **0.7760 Recall@10**, while `Had-TQ4 + 64→10` holds **1.0000 Recall@10**. Original-space MSE improved from `0.000456162` (unrotated TQ4) to `0.000011466` (`Had-TQ4`), a **39.784×** reduction (`1.768×` rotated-domain codebook ratio on this fixture).
- **1%-restricted ACL**: Slab-level `acl_mask_or` skipped `5,112` slabs (`2,406` rows scored), cutting `Had-TQ4` to `2.00 ms` p50 and `BQ1-Funnel-512` to `0.71 ms` p50 on a single core.

## 16,384 × 768 Sanity Check

- `Had-TQ4` (100% ACL): Recall@10 `1.0000`, `304.70 us` p50 (`642.00 us` p99).
- `Had-TQ4` (1% ACL): `112.90 us` p50 (`232.80 us` p99), `348` slabs ACL-skipped.
- `BQ1-Funnel-512` (1% ACL): `103.40 us` p50 (`201.30 us` p99).
- `fixture_build_ms`: `254.38 ms` (down from `590.98 ms` before SIMD FWHT + branchless quantization).

## Reproduction

```powershell
./bionic-quant/build.ps1
C:\Tools\Odin\dev-2026-12\odin.exe build ./bionic-quant/bench `
  -out:C:\bionic-quant-target\bionic-quant-bench-240546.exe `
  -microarch:native -o:speed -define:BQ_BENCH_ROWS=240546
C:\bionic-quant-target\bionic-quant-bench.exe
C:\bionic-quant-target\bionic-quant-bench-240546.exe
C:\bionic-quant-target\rust-bakeoff\target\release\bionic-quant-rust-bakeoff.exe 240546
```
