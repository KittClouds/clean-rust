# PERFORMANCE ATLAS · MEMORPHOSIS M01 MONOID vs M00 vs PrismML

## 1. End-to-End Parity Verification Summary
- Passed receipts: **5 / 5** (`max_abs <= 1.5e-6`, `cos = 1.00000000` on `blk.3` attention)
- Live GPU snapshot during run: `NVIDIA GeForce RTX 3080, 1950 MHz, 9501 MHz, 69, 340.23 W, 99 %, 10048 MiB, 2044 MiB`

## 2. M01 (`A5`) End-to-End 27B Decode Scaling (RTX 3080 12GB)

| Context L | Bucket | M00 A0 tok/s | M01 A5 tok/s | M01 p50 (ms) | M01 p95 (ms) | M01 Attn-16 (ms) | Gain vs M00 |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 64 | 256 | 44.91 | 46.34 | 21.58 | 22.97 | 0.441 | 1.03x |
| 128 | 256 | - | 46.31 | 21.59 | 23.16 | 0.447 | - |
| 256 | 512 | - | 43.81 | 22.83 | 23.68 | 0.455 | - |
| 512 | 1024 | 38.84 | 44.11 | 22.67 | 23.27 | 0.444 | 1.14x |
| 1024 | 2048 | 32.96 | 44.38 | 22.53 | 23.52 | 0.487 | 1.35x |
| 2048 | 4096 | 24.27 | 46.67 | 21.43 | 22.42 | 0.621 | 1.92x |
| 3584 | 4096 | 17.32 | 46.09 | 21.70 | 23.53 | 0.820 | 2.66x |
| 4096 | 8192 | 16.81 | 43.31 | 23.09 | 24.75 | 0.983 | 2.58x |

## 3. Matched PrismML Reference (`llama-bench` FP16 + `llama-completion` `-c 4096 -fa on`)

- `llama-completion -c 4096 -fa on -ngl 99`: **63.28 tok/s** (`15.80 ms/tok`)
```json
{
  "available": true,
  "command": "llama-bench.exe -p 0 -n 32 -d 64,512,1024,2048,3584 -fa 1 -r 2 -ngl 99 -o json",
  "exit_ok": true,
  "results": [
    {
      "avg_ns": 446426000,
      "avg_ts": 72.843641,
      "backends": "CUDA",
      "build_commit": "cefef7c9d",
      "build_number": 12368,
      "cpu_info": "AMD Ryzen 7 5800X3D 8-Core Processor           ",
      "cpu_mask": "0x0",
      "cpu_strict": false,
      "devices": "auto",
      "embeddings": false,
      "fit_min_ctx": 0,
      "fit_target": 0,
      "flash_attn": 1,
      "gpu_info": "NVIDIA GeForce RTX 3080",
      "lazy_mode": "auto",
      "load_mode": "auto",
      "main_gpu": 0,
      "model_filename": "D:\\models\\bonsai-2.5-heretic\\Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf",
      "model_n_params": 27320697856,
      "model_size": 6221697024,
      "model_type": "qwen35 27B PTQ1_0 - 1.75 bpw ternary (group 128)",
      "n_batch": 2048,
      "n_cpu_moe": 0,
      "n_depth": 64,
      "n_gen": 32,
      "n_gpu_layers": 99,
      "n_prompt": 0,
      "n_threads": 8,
      "n_ubatch": 512,
      "no_host": false,
      "no_kv_offload": false,
      "no_op_offload": 0,
      "poll": 50,
      "repack": true,
      "samples_ns": [
        502839900,
        390012100
      ],
      "samples_ts": [
        63.6385,
        82.0487
      ],
      "split_mode": "layer",
      "stddev_ns": 79781302,
      "stddev_ts": 13.017971,
      "tensor_buft_overrides": "none",
      "tensor_split": "0.00",
      "test_time": "2026-12-13T05:40:35Z",
      "type_k": "f16",
      "type_v": "f16"
    },
    {
      "avg_ns": 382653500,
      "avg_ts": 83.986618,
      "backends": "CUDA",
      "build_commit": "cefef7c9d",
      "build_number": 12368,
      "cpu_info": "AMD Ryzen 7 5800X3D 8-Core Processor           ",
      "cpu_mask": "0x0",
      "cpu_strict": false,
      "devices": "auto",
      "embeddings": false,
      "fit_min_ctx": 0,
      "fit_target": 0,
      "flash_attn": 1,
      "gpu_info": "NVIDIA GeForce RTX 3080",
      "lazy_mode": "auto",
      "load_mode": "auto",
      "main_gpu": 0,
      "model_filename": "D:\\models\\bonsai-2.5-heretic\\Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf",
      "model_n_params": 27320697856,
      "model_size": 6221697024,
      "model_type": "qwen35 27B PTQ1_0 - 1.75 bpw ternary (group 128)",
      "n_batch": 2048,
      "n_cpu_moe": 0,
      "n_depth": 512,
      "n_gen": 32,
      "n_gpu_layers": 99,
      "n_prompt": 0,
      "n_threads": 8,
      "n_ubatch": 512,
      "no_host": false,
      "no_kv_offload": false,
      "no_op_offload": 0,
      "poll": 50,
      "repack": true,
      "samples_ns": [
        407707700,
        357599300
      ],
      "samples_ts": [
        78.4876,
        89.4856
      ],
      "split_mode": "layer",
      "stddev_ns": 35431989,
      "stddev_ts": 7.776782,
      "tensor_buft_overrides": "none",
      "tensor_split": "0.00",
      "test_time": "2026-12-13T05:42:24Z",
      "type_k": "f16",
      "type_v": "f16"
    },
    {
      "avg_ns": 408700300,
      "avg_ts": 78.485508,
      "backends": "CUDA",
      "build_commit": "cefef7c9d",
      "build_number": 12368,
      "cpu_info": "AMD Ryzen 7 5800X3D 8-Core Processor           ",
      "cpu_mask": "0x0",
      "cpu_strict": false,
      "devices": "auto",
      "embeddings": false,
      "fit_min_ctx": 0,
      "fit_target": 0,
      "flash_attn": 1,
      "gpu_info": "NVIDIA GeForce RTX 3080",
      "lazy_mode": "auto",
      "load_mode": "auto",
      "main_gpu": 0,
      "model_filename": "D:\\models\\bonsai-2.5-heretic\\Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf",
      "model_n_params": 27320697856,
      "model_size": 6221697024,
      "model_type": "qwen35 27B PTQ1_0 - 1.75 bpw ternary (group 128)",
      "n_batch": 2048,
      "n_cpu_moe": 0,
      "n_depth": 1024,
      "n_gen": 32,
      "n_gpu_layers": 99,
      "n_prompt": 0,
      "n_threads": 8,
      "n_ubatch": 512,
      "no_host": false,
      "no_kv_offload": false,
      "no_op_offload": 0,
      "poll": 50,
      "repack": true,
      "samples_ns": [
        428731000,
        388669600
      ],
      "samples_ts": [
        74.6389,
        82.3321
      ],
      "split_mode": "layer",
      "stddev_ns": 28327687,
      "stddev_ts": 5.439959,
      "tensor_buft_overrides": "none",
      "tensor_split": "0.00",
      "test_time": "2026-12-13T05:42:26Z",
      "type_k": "f16",
      "type_v": "f16"
    },
    {
      "avg_ns": 417404500,
      "avg_ts": 76.759889,
      "backends": "CUDA",
      "build_commit": "cefef7c9d",
      "build_number": 12368,
      "cpu_info": "AMD Ryzen 7 5800X3D 8-Core Processor           ",
      "cpu_mask": "0x0",
      "cpu_strict": false,
      "devices": "auto",
      "embeddings": false,
      "fit_min_ctx": 0,
      "fit_target": 0,
      "flash_attn": 1,
      "gpu_info": "NVIDIA GeForce RTX 3080",
      "lazy_mode": "auto",
      "load_mode": "auto",
      "main_gpu": 0,
      "model_filename": "D:\\models\\bonsai-2.5-heretic\\Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf",
      "model_n_params": 27320697856,
      "model_size": 6221697024,
      "model_type": "qwen35 27B PTQ1_0 - 1.75 bpw ternary (group 128)",
      "n_batch": 2048,
      "n_cpu_moe": 0,
      "n_depth": 2048,
      "n_gen": 32,
      "n_gpu_layers": 99,
      "n_prompt": 0,
      "n_threads": 8,
      "n_ubatch": 512,
      "no_host": false,
      "no_kv_offload": false,
      "no_op_offload": 0,
      "poll": 50,
      "repack": true,
      "samples_ns": [
        432138600,
        402670400
      ],
      "samples_ts": [
        74.0503,
        79.4695
      ],
      "split_mode": "layer",
      "stddev_ns": 20837164,
      "stddev_ts": 3.831915,
      "tensor_buft_overrides": "none",
      "tensor_split": "0.00",
      "test_time": "2026-12-13T05:42:28Z",
      "type_k": "f16",
      "type_v": "f16"
    },
    {
      "avg_ns": 408889300,
      "avg_ts": 78.631267,
      "backends": "CUDA",
      "build_commit": "cefef7c9d",
      "build_number": 12368,
      "cpu_info": "AMD Ryzen 7 5800X3D 8-Core Processor           ",
      "cpu_mask": "0x0",
      "cpu_strict": false,
      "devices": "auto",
      "embeddings": false,
      "fit_min_ctx": 0,
      "fit_target": 0,
      "flash_attn": 1,
      "gpu_info": "NVIDIA GeForce RTX 3080",
      "lazy_mode": "auto",
      "load_mode": "auto",
      "main_gpu": 0,
      "model_filename": "D:\\models\\bonsai-2.5-heretic\\Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf",
      "model_n_params": 27320697856,
      "model_size": 6221697024,
      "model_type": "qwen35 27B PTQ1_0 - 1.75 bpw ternary (group 128)",
      "n_batch": 2048,
      "n_cpu_moe": 0,
      "n_depth": 3584,
      "n_gen": 32,
      "n_gpu_layers": 99,
      "n_prompt": 0,
      "n_threads": 8,
      "n_ubatch": 512,
      "no_host": false,
      "no_kv_offload": false,
      "no_op_offload": 0,
      "poll": 50,
      "repack": true,
      "samples_ns": [
        436955800,
        380822800
      ],
      "samples_ts": [
        73.234,
        84.0286
      ],
      "split_mode": "layer",
      "stddev_ns": 39692024,
      "stddev_ts": 7.632956,
      "tensor_buft_overrides": "none",
      "tensor_split": "0.00",
      "test_time": "2026-12-13T05:42:30Z",
      "type_k": "f16",
      "type_v": "f16"
    }
  ]
}
```

## 4. Microbenchmark Kernel Frontier (`L = 3584` & `L = 8192`)
- `L=3584` `A4_r6` (`r=6, C=64, P=56`): **61.44 us** (`p95=105.47 us`, **238.9 GB/s** unique KV BW)
- `L=8192` `A0_m00_24cta` (`r=1, C=0, P=1`): **5378.05 us** (`p95=5972.03 us`, **6.2 GB/s** unique KV BW)
- `L=8192` `A4_r6` (`r=6, C=128, P=64`): **94.21 us** (`p95=177.15 us`, **356.2 GB/s** unique KV BW)
