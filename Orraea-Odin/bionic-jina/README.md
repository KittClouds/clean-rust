# Bionic-Jina (`Orraea-Odin/bionic-jina`)

Bare-metal Odin + `sm_86` PTX 8.7 (`nvcuda.dll` via `Orraea-Odin/kitsune-cuda`) replacement for Jina Embeddings v5 Text Nano (`c6b_frozen_v1.crbin`), featuring `BJIN01` single-file BLAKE3 crystals (`Q8_Row` and `F16_Row`), zero-alloc BPE tokenization, shared `d_shared_arena` CUDA Graph execution, multi-threaded AVX2 `P3_Packed_Cpu` fallback, and a fused GPU `H*D` + TQ4/BQ1 epilogue feeding straight into `Orraea-Odin/bionic-quant`.

## Measured Parity & Performance (NVIDIA RTX 3080, Windows CUDA 13.3 / NVRTC 12.8)

| Metric | Sovereign FP16 (`ORT/CUDA`) | Rust `C01 G5_host` | Odin `bionic-jina` (`Q8_Row` default) | Odin `bionic-jina` (`F16_Row`) |
| --- | --- | --- | --- | --- |
| Asset footprint (disk) | ~405 MiB ONNX + DLLs | `55 MiB crbin + 405 MiB ONNX` | **155.04 MiB single crystal** | 248.74 MiB single crystal |
| CUDA DLL dependencies | `cudart` + `cublas` + `ort` | `cudart` + `cublas` | **`nvcuda.dll` only (0 DLL bloat)** | **`nvcuda.dll` only (0 DLL bloat)** |
| Cold load time (`B1`) | `1,605.80 ms` | `323.30 ms` (+ ONNX open) | **883.57 ms** (`189.38 ms` GPU init) | `1,328.95 ms` |
| Resident VRAM delta (`B=24, T<=2048`) | `>420 MiB` | `196.0 MiB` | **122.00 MiB** (`55.90` w + `42.13` arena) | **122.00 MiB** |
| Matched `SQ` (`14` toks) / `Q32` (`496` toks) | `0.991 ms` / `4.222 ms` | `0.996 ms` / `4.920 ms` | `1.028 ms` / `5.796 ms` | `1.030 ms` / `5.714 ms` |
| Matched `DOCS_24` (`2,574` toks) | `28.826 ms` (`89,293 tok/s`) | `31.871 ms` (`80,763 tok/s`) | **30.356 ms (`84,795 tok/s`)** | `31.457 ms` (`81,825 tok/s`) |
| Gate J1 BPE tokenizer parity (`548` texts) | HuggingFace `tokenizers` | Rust `tokenizers` | **548/548 exact (13.81 ms, 0 warm allocs)** | **548/548 exact** |
| Gate J2 `h0` (`20` q / `507` spans @ `768d`) | `R@10=0.7875, nDCG@10=0.7154` | `R@10=0.7958, nDCG@10=0.7040` | **`R@10=0.7958`, `cos vs F16V = 0.9999`** | **`R@10=0.7958, nDCG@10=0.7040`** |
| Gate J3 Fused TQ4 (`1,000` real Jina-768) | — | — | **100.00% nibble match, `3.32x` MSE win** | — |
| CPU fallback (`P3_Packed_Cpu`, 8 threads) | — | `24.21 ms` SQ / `3,064.0 ms` D24 | **17.53 ms SQ / 3,039.6 ms D24 (`846.8 tok/s`)** | — |

## Build & Verify

```powershell
# Compile kernels.cu -> bionic_jina.ptx (sm_86) and pack BJIN01 crystals
python "C:\code land\clean-rust\Orraea-Odin\bionic-jina\tools\pack_bjin01.py" --pack-all

# Build C:\bionic-jina-target\bionic-jina-bench.exe, stamp BLAKE3, and run all 4 tests
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\bionic-jina\build.ps1"
```
