# CRYSTALLIS C00 · Frozen Authorization Charter

- **Campaign:** `crystallis-c00-representation-native-encoder-v01`
- **Authorization:** Issued via `OWNER GO · CRYSTALLIS C00 — The Semantic Crystal` (`crystallis-c00-owner-go-draft`, revision `r-orraenix-10f0e75dd21d2a3e323ab45d512713e68e4c413dd6ed2130ca1c361481a95d54`)
- **Qualification:** `HOLD` (isolated numerical mathematics and native inference research; no production replacement, no commercial deployment, no production re-embedding, no ORRÆA index mutation)
- **Primary Language:** Rust (CPU AVX2/FMA/F16C intrinsics + GPU SM 8.6 pure-Rust NVRTC/CUDA Driver/Graphs)
- **Workspace Isolation:** Source & small deliverables in `C:\code land\clean-rust\experiments\crystallis-c00`; Cargo target directory `D:\cargo-targets\crystallis-c00`; derived weight/PTX artifacts `D:\crystallis-c00-artifacts`
- **Pinned Reference Checkpoint:** `D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval` (immutable local assets; zero new model downloads; zero training/fine-tuning)
- **Hardware Envelope:** AMD Ryzen 7 5800X3D (8c/16t, 96 MiB L3 V-Cache, AVX2/FMA/F16C, ~32 GiB DDR4) + NVIDIA GeForce RTX 3080 12 GiB (SM 8.6, 12,288 MiB VRAM; concurrent Bonsai GPU runs completed prior to launch)

## Scientific & Engineering Boundaries

1. **Quality Precedes Expensive Kernel Optimization:** Every numerical representation (`C2..C10`) must pass semantic & Matryoshka (`768 / 512 / 256`) fidelity gates against FP16 (`C0`) and incumbent Q4F16 (`C1`) before native kernel optimization proceeds.
2. **Predecessor Custody:** All predecessor runtimes (`phoenix-embed`, `kammi-embed`, `cuda_eurobert.rs`, `phoenix-turboquant-owned`, `phoenix-memory-embeddings`, `kammi-link-v01`) remain completely unmodified.
3. **Zero Full-Trunk Dequantization Hot Path:** CPU-native (`Exp D`) and GPU-native (`Exp E`) execution must compute directly from packed/rotated quantized representations via register/tile reconstruction — never by materializing the complete FP16/FP32 transformer trunk.
4. **Statistical & Split Hygiene:** Calibration activations (`Σ_x`) and empirical codebooks are extracted strictly from a disjoint calibration corpus (`calibration_texts`), completely separated from held-out retrieval evaluations (`dev_queries_h0`, `dev_queries_h0_scale`, `dev_queries_b3_fresh_dev`, `dev_queries_p3_fresh_dev`).
5. **Upstream Licensing Note:** Upstream `jinaai/jina-embeddings-v5-text-nano-retrieval` carries a CC BY-NC 4.0 license notice; commercial deployment remains unauthorized pending separate legal/license review.
