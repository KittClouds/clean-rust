# Semantic Backend Selection Guide

| Profile | Execution Engine | Status | D=768 SQ Median (ms) | D=768 Bulk-64 (ms) | Query Min Cos vs FP16 | VRAM (MiB) |
|---|---|---|---:|---:|---:|---:|
| `legacy` / `sovereign` | Sovereign ORT CUDA FP16 | Default (Frozen) | 1.28 | 74.74 | 1.000000 | 404 |
| `crystal-compact` (`G5`) | Tensor Crystal MMA Host-Async | **Admitted** | 1.41 | 95.04 | 0.972330 | 163 |
| `crystal-ingest` (`G3`) | Proj-Local cuBLAS Host-Async | **Admitted** | 1.65 | 82.32 | 0.972356 | 180 |
| `crystal-cpu` (`P3`) | C01 AVX2 int8 M=4 N=2 | Experimental / CPU | 283.97 | 109420.05 | 0.972214 | 0 |
| `crystal-cpu-ingest` (`P5`) | C01 Proj-Local FP32 CPU | Experimental / CPU Bulk | 35.25 | 9853.27 | 0.972387 | 0 |
| `crystal-p6` (`P6`) | Pairwise Activation LUT | **Rejected (Refused)** | — | — | ~0.002 (C01) | — |

## Selection Rules
- Default `legacy` remains unchanged unless `--profile` is explicitly supplied.
- Use `--profile crystal-compact` for interactive low-VRAM (`~163 MiB` total engine VRAM incl. workspace, `0 MiB` on `EVICT_VRAM`) GPU search.
- Use `--profile crystal-ingest` for bulk chapter/manuscript GPU ingestion (`82.32 ms` vs `95.04 ms` for 64 chunks).
- Use `--profile crystal-cpu` or `--profile crystal-cpu-ingest` on CPU-only hosts without ORT DLL.
