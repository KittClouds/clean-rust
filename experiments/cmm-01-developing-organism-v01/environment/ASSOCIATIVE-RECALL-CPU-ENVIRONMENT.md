# Associative-recall CPU execution environment

**Attempt:** `A3-assoc-recall-cmm-vs-ctm-cpu-screen-20261212-01`  
**Environment:** `D:\cmm-01-developing-organism-v01\envs\cmm-cpu`  
**Python:** 3.13.15  
**Torch:** 2.6.0+cpu  
**Torchvision:** 0.21.0+cpu  
**NumPy:** 2.4.4

The pinned CMM source checkout's `uv.lock` was synchronized with uv 0.13.15. That synchronization removed the existing CPU Torch wheels despite the skip-package options. Training was not started during that setup attempt. Torch and torchvision were then restored explicitly from the PyTorch CPU wheel index at their lock-compatible versions. The final environment was checked with `torch.cuda.is_available() == False`; the training runs also used `device=-1`, `CUDA_VISIBLE_DEVICES=''`, and four OpenMP/MKL threads.

The exact final installed package set is recorded in [cmm-assoc-recall-cpu-execution-freeze-2026-12-12.txt](cmm-assoc-recall-cpu-execution-freeze-2026-12-12.txt). The earlier `cmm-cpu-requirements.lock.txt` remains the minimal cell-smoke environment snapshot; it is not the full benchmark environment.

The benchmark task generated associative-recall examples in memory. No model checkpoints, pretrained weights, or external datasets were downloaded. Checkpointing and W&B logging were disabled. Training metrics, test summaries, Hydra configs, and console logs were retained under the attempt artifact directory.
