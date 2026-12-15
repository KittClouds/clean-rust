# GLiNER 2.5 Runner Candidate Freeze Certificate (v01)

**Freeze Pack ID:** `gliner25-base-and-small-runner-freeze-v01`  
**Parent Experiment:** `research:experiment:gliner25-base-and-small-runner-v01:20261210`  
**Disposition:** `PROPOSED_FROZEN_CANDIDATE` (immutable research custody freeze; **not** production-promoted without a custody ceremony)  
**Verified Integrity:** `40/40` unique files verified (`0` failed) via [`verify_freeze.py`](verify_freeze.py)  
**Frozen Binary (read-only):** `D:\phoenix-models\gliner25-frozen-v01\bin\gliner25-fast-runner.exe` (`4,360,704 B`, SHA-256 `a16e6bfed5d9bda2518d6f7bb62438e9e791429118d76c8648a7c89876b32cfb`)  
**Master Manifest:** [`FREEZE-MANIFEST.json`](FREEZE-MANIFEST.json) (`27,285 B`, SHA-256 `5dd15235f6759eec3d1fa41c79f084d2fc0b4897b98d39e0cc9dd49b274dd042`)

---

## 1. Owner-Selected Preferred Default (`FREEZE-01-SMALL-HYBRID-ARMD`)

| Responsibility | Selected Candidate |
|---|---|
| **Model** | GLiNER 2.5 Small (`fastino/gliner2.5-small-v1`, 74M, DeBERTa-v3-xsmall, `H=384`, 12L) |
| **Runtime** | Native `FastBoundaryEngine` (`gliner25-fast-runner.exe`) |
| **Encoder** | FP16 (`encoder_fp16.onnx`, `keep_io_types=True`, FP32 `last_hidden_state` on GPU) |
| **Boundary head** | FP32 (`gather_boundary_L{64,128,256,320,384,448,512}_fp32.onnx`) |
| **GPU batching** | Configurable `B=8` (VRAM-balanced default, `+1,296 MiB`) / `B=16` (bulk throughput, `+2,082 MiB`); min GPU batch `B >= 4` |
| **Deterministic rescue** | **Enabled (Arm D default)** — exact registry rescue before/after neural decoding |
| **Neural inference coverage** | **Full (`100%`) by default** — avoids assuming unfamiliar entities must be capitalized |
| **Selective routing `n=1`** | Optional (`--mode selective --min-novel-to-route 1`) |
| **Selective routing `n=2/3`** | Experimental (`--mode selective --min-novel-to-route 2\|3`) |

### Measured Envelope (`FREEZE-01-SMALL-HYBRID-ARMD`)
- **Disk bundle:** `179.70 MiB` (`-76.2%` vs Base FP32 `755.06 MiB`; encoder `143.02 MB`)
- **GPU VRAM delta:** `+1,296 MiB` (`B=8`, `-58.2%` vs Base FP32) / `+2,082 MiB` (`B=16`)
- **Shortrun (`110` windows):** `754.41 ms` (`6.86 ms/win` at `B=8`) / **`678.24 ms`** (`6.17 ms/win` at `B=16`)
- **Exploratory 36-passage gold probe (`160` single-annotator entities; not human-adjudicated ground truth):** `P=0.572, R=0.919, F1=0.705, RegisteredR=126/132 (0.955), NovelR=21/28 (0.750)`
- **Profile JSON:** [`freeze_01_small_hybrid_armd.json`](freeze_01_small_hybrid_armd.json)

---

## 2. Frozen Next Best 3 Candidates

| Rank | Freeze ID | Role | Model & Precision | Disk Bundle | VRAM Delta (`B=8`) | Shortrun (`110` win) | Key Strength / When to Select |
|---:|---|---|---|---:|---:|---:|---|
| **2** | **`FREEZE-02-BASE-HYBRID-RESCUE`** | Next Best #1 — High-Capacity Fallback | Base (`194M`) · Hybrid FP16 Enc + FP32 Head · `B=8/B=16` · Optional Rescue | `405.75 MiB` (-46.3%) | `+2,016 MiB` (-35.0%) | `1,124.98 ms` (`B=8`) / `1,099.82 ms` (`B=16`) / `1,235.28 ms` (Rescue) | Cold-start zero-registry recall (`R=0.831`, `Type=0.895`) and highest rescued recall (`R=0.944`, `130/132` registered + `21/28` novel); `0.9951` Shortrun Jaccard vs CPU A1. |
| **3** | **`FREEZE-03-SMALL-FP32-STRICT`** | Next Best #2 — Strict IEEE FP32 & CPU Fallback | Small (`74M`) · Strict FP32 (`tf32=false`) · CUDA `B=8` / CPU `8t` · Arm D Rescue | `313.67 MiB` (-58.5%) | `+1,830 MiB` (-41.0%) | `996.64 ms` (CUDA `B=8`) / `23,757.18 ms` (CPU `8t`) | Sub-second strict-FP32 Small with zero batch drift (`B1 == B8` BLAKE3 `041c31fc...`), verified `60/60` PyTorch parity, and `2.40×` faster CPU-only fallback on non-GPU hosts. |
| **4** | **`FREEZE-04-BASE-FP32-STRICT`** | Next Best #3 — Audit-Grade Reference Oracle | Base (`194M`) · Strict FP32 (`tf32=false`) · CUDA `B=8` | `755.06 MiB` (baseline) | `+3,102 MiB` (baseline) | `1,686.43 ms` (`15.33 ms/win`) | Highest-fidelity numerical oracle: zero batch drift across `B=1/4/8` (`db364053...`), matching `2,438/2,438` unmodified CPU A1 mentions within `max_delta = 2.98e-6` at `33.8×` CPU speedup. |

Individual machine-readable profiles:
- [`freeze_02_base_hybrid_rescue.json`](freeze_02_base_hybrid_rescue.json)
- [`freeze_03_small_fp32_strict.json`](freeze_03_small_fp32_strict.json)
- [`freeze_04_base_fp32_strict.json`](freeze_04_base_fp32_strict.json)

---

## 3. Canonical Invocation Recipes (Frozen Binary)

Required GPU runtime env:
```powershell
$env:ORT_DYLIB_PATH = "D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-nuget\extracted\runtimes\win-x64\native\onnxruntime.dll"
$env:PATH = "D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-nuget\extracted\runtimes\win-x64\native;D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-python\nvidia\cu13\bin\x86_64;D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\ort130-gpu-python\nvidia\cudnn\bin;$env:PATH"
```

- **#1 Preferred Default (`FREEZE-01-SMALL-HYBRID-ARMD`):**
  ```powershell
  & "D:\phoenix-models\gliner25-frozen-v01\bin\gliner25-fast-runner.exe" fast-census `
    --arm freeze01_small_hybrid_armD `
    --model "D:\phoenix-models\gliner2.5-small-v1-onnx-fast" `
    --device cuda --precision fp16-enc-fp32-head --io-binding true --batch-size 8 `
    --registry "<registry.json>" --mode rescue `
    --schema "<schema.json>" --document "<doc.md>" --output-jsonl "<out.jsonl>" --receipt "<receipt.json>"
  ```
  *(Use `--batch-size 16` for bulk throughput; add `--mode selective --min-novel-to-route 1` only when explicitly opting into selective routing.)*

- **#2 High-Capacity Fallback (`FREEZE-02-BASE-HYBRID-RESCUE`):** Swap `--model "D:\phoenix-models\gliner2.5-base-v1-onnx-fast"` (keep `--precision fp16-enc-fp32-head --io-binding true --batch-size 8` and `--mode rescue` or `--mode full`).
- **#3 Strict FP32 / CPU Fallback (`FREEZE-03-SMALL-FP32-STRICT`):** Use `--model "D:\phoenix-models\gliner2.5-small-v1-onnx-fast" --precision fp32` (`--device cuda --batch-size 8` or `--device cpu --io-binding false --batch-size 1 --threads 8`).
- **#4 Audit Oracle (`FREEZE-04-BASE-FP32-STRICT`):** Use `--model "D:\phoenix-models\gliner2.5-base-v1-onnx-fast" --device cuda --precision fp32 --io-binding true --batch-size 8 --mode full`.

---

## 4. Integrity Verification

Re-verify all 40 unique frozen files (release binary, Rust/Python source custody, source checkpoints, and all 4 candidate ONNX bundles) at any time:
```powershell
& "D:\phoenix-upstream\gliner25-eval-20260825\py312\Scripts\python.exe" "C:\code land\clean-rust\experiments\gliner25-base-and-small-runner-v01\frozen\verify_freeze.py"
```
Expected output: `Freeze integrity check: 40 unique files VERIFIED, 0 FAILED.`
