# TRANSIT · GREENFIELD I · Native Rust Computational Economics

Release-profile (`D:/transit-greenfield-01-target/release/transit-harness.exe`) measurements and workspace verification (`cargo test --offline -p transit-kernels`: `5/5` passed in `0.17s`; `cargo clippy --offline --all-targets -- -D warnings`: `0` warnings).

| Kernel Operation | Measured Latency (`us`) | Memory Footprint | Notes |
| --- | --- | --- | --- |
| `SpectralChannel::apply_centered` (`768D, r=16`) | **16.49 us** | `30720`–`52224` B (`F16` `r=16`) | Pure query-side affine spectral map (`cos_drift <= 2.8e-8` F16) |
| `ImplicitPosteriorWoodbury::dual_matrix` (`768D, r=16`) | **99.65 us** | `r x r` Cholesky dual (`< 16 KB`) | Avoids `768x768` explicit matrix inversion |
| `greedy_select_budgeted` (`16D`, 8 candidates, B=4) | **87.84 us** | `O(c d^2)` | Computes `Delta I / c` or `Delta MSE_L / c` per step |
| `h0_scale` Exhaustive exact `f32` (`5,040 x 768D`) | `425.6`–`501.4 us` | `15.48 MB` | Unpruned SIMD dot scan baseline |
| `h0_scale` `TQ4` mmap (`5,040 x 768D`, `.b4.phxq1`) | **`251.4`–`285.7 us`** | **`1.996 MB`** | Beats region split bounds by **15x–19x** latency at `0.95` Top-10 |
| `h0_scale` Region Split-Bound (`469` docs, `F32` warm) | `4,939.5`–`4,983.9 us` | `8.65 MB` (`4.33 MB` F16) | Exact `1.000`, `0` violations, defeated economically on diffuse text |
