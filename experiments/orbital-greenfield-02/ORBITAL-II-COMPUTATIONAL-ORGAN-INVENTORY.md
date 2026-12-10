# ORBITAL II · Computational Organ Inventory

**Campaign:** `orbital-greenfield-02` (`C:\code land\clean-rust\experiments\orbital-greenfield-02`, target `D:\orbital-greenfield-02-target`)  
**Custody Posture:** Zero changes to [`experiments/orbital-greenfield-01`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01), [`phoenix-hybrid-01`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01), canonical crates (`phoenix-hyperbolic`, `phoenix-hybrid-space`, `phoenix-turboquant`), visual `phoenix-hopf-space`, ORRÆA, or confirmatory `H1`.

---

## 1. Native Rust Organs (`crates/orbital-kernels-v2`)

All verified clean with `cargo clippy --offline --all-targets -- -D warnings` (`0` warnings) and `5/5` passing integration tests in [`v2_identities.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/crates/orbital-kernels-v2/tests/v2_identities.rs). Release latencies on real `768D` vectors ([`rust_v2_kernel_benchmarks.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/rust_v2_kernel_benchmarks.json)):

| Module | Symbols | Responsibility | Release Latency (Gemma / Jina) | Recommendation |
|---|---|---|---|---|
| [`polygon_aperture.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/crates/orbital-kernels-v2/src/polygon_aperture.rs) | `polygon_max_norm_on_unit_disk`, `run_greedy_polygon_overlaps`, `PolygonBoundResult`, `GreedyApertureOutcome` | Exact FP64 unit-disk polygon bound (`U_P < tau_K`), parallel/degenerate/empty handling, adaptive corner-cutting + escape hatch | 8-plane solve: **`1.98 µs` / `1.60 µs`**; precomputed-ab greedy: `1.52 / 1.59 ms`; **cold F32 greedy: `23.62 / 23.00 ms`**; **cold TQ4 greedy: `2.00 / 1.87 ms`** (`45.5 / 43.8` refined, `0.9875 / 0.9917` R@10) | **Promote Indexed / TQ4 Pair** (do NOT run over cold F32 scans!) |
| [`orbit.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/crates/orbital-kernels-v2/src/orbit.rs) | `LocalOrbitalTransform`, `SubspaceShiftRotation::apply_block_normalized` & `apply_globally_normalized` | Subspace-restricted rotation and shift-plus-rotation; separates `rank=6,8,16` execution and conserves exact complement `x_perp` & total norm | `rank=6`: `6.54 / 6.11 µs`; `rank=8`: `6.44 / 5.86 µs`; `rank=16`: `9.79 / 10.55 µs`; `rank=8 block_norm`: **`6.36 / 6.42 µs`** | **Promote Candidate** (`ord_shift_rot` / `block_norm`) for Gemma-like spaces with `T >= 10` template diversity & `W` metric |
| [`tq_residual.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/crates/orbital-kernels-v2/src/tq_residual.rs) | `round_up_f64`, `refine_with_residual_bounds`, `ResidualCertifiedOutcome` | Conservative upward-rounded residual refinement in descending upper-bound order covering omitted items | Verified correctness; economically unsuitable for 4-bit TQ4 (`8.90 ms` due to `r_d ≈ 0.10`) | **Keep Utility / Do Not Pair with TQ4** unless backed by AVX2 INT8 (`< 1 ms`) |
| [`geodesic.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/crates/orbital-kernels-v2/src/geodesic.rs) | `spherical_log_map`, `spherical_exp_step`, `normalize_f64_vec` | Clipped spherical log/exp feedback step on unit hypersphere | 1 neighbor `log+exp`: **`4.71 µs` / `4.64 µs`** | **Negative Retrieval Evidence** — keep as math primitive, not H0-SCALE search policy |

---

## 2. Rust Verification Harness (`crates/orbital-harness-v2`)

Compiled release binary (`D:\orbital-greenfield-02-target\release\orbital-harness-v2.exe`) with 4 subcommands:
- `export-phxe1` ([`corpus_io.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/crates/orbital-harness-v2/src/corpus_io.rs)): Exports verified `.phxe1` span/query embeddings and **typed graph edges** (`ast_parent`, `ast_sibling`, `v3_kind_*`).
- `tq-census` ([`tq_census.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/crates/orbital-harness-v2/src/tq_census.rs)): Audits actual `.b4.phxq1` headers, codes, scales, Hadamard rotations, Lloyd-Max centroids, exact ADC LUT rounding errors, PCA subspace splits, and all 10 search policies.
- `embed-corpus` ([`embed_corpus.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/crates/orbital-harness-v2/src/embed_corpus.rs)): Embeds arbitrary JSON corpora cleanly via `gemma300_q4` and `jina_v5_nano_q4f16`.
- `bench-kernels` ([`bench_kernels.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/crates/orbital-harness-v2/src/bench_kernels.rs)): Separates `rank=6, 8, 16` timings and measures v2 primitives in release mode.

---

## 3. Experimental Python Instruments (`python/`)

- [`orbital_aperture_polygon_study.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/orbital_aperture_polygon_study.py) (`T15`) & [`orbital_greedy_aperture.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/orbital_greedy_aperture.py) (`T16`).
- [`stream_b_autopsy.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/stream_b_autopsy.py) & [`stream_b_experiments.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/stream_b_experiments.py) (+ [`build_claim_polarity_corpus.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/build_claim_polarity_corpus.py)).
- [`stream_c_gf1_anatomy.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/stream_c_gf1_anatomy.py) & [`stream_c_experiments.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/stream_c_experiments.py) (+ [`build_factorial_corpus.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/build_factorial_corpus.py)).
- [`stream_d_geodesic.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/stream_d_geodesic.py) & [`generate_manifest_v2.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/generate_manifest_v2.py).
