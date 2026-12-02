# PHOENIX-HYBRID-01 (Assembly Flight H0) — Build and Run Guide

**Workspace Boundary:** Everything for this flight lives exclusively inside [`experiments/phoenix-hybrid-01/`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01). No canonical Phoenix crates, `kammi-v3` state, Custody V02 records, or legacy evaluation harnesses are modified.

## Prerequisites (Host Verification)

- **Repository Root:** `C:\code land\clean-rust` (branch `loopus-qwen35-08b-2026-10-02`, HEAD `4daf48d04c9930255f2df05139f97343cc0c0f04`)
- **Pinned ONNX Runtime 1.30.0 DLL:**
  `C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs\vendor\onnxruntime-1.30.0\onnxruntime.dll` (SHA-256 `5e58353170677b13f05d867f93648c8783b11ac9146f330651d281701180c186`)
- **Local Embedding Assets:**
  - EmbeddingGemma 300M Q4: `D:\phoenix-models\embeddinggemma-300m-ONNX`
  - Jina v5 Nano Q4F16: `D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval`
  - BGE-small-en-v1.5 Q: `program-infrastructure\kammi-ledger\vendor\runtime-v1\embedding-cache\models--Qdrant--bge-small-en-v1.5-onnx-Q\snapshots\aa8f8b060edb00e03bfdd08813a2949946c8ba55\model_optimized.onnx`
  - ModernBERT NLI Q4F16: `D:\phoenix-models\modernbert-base-nli-onnx`
  - DeBERTa-v3-small NLI: `D:\phoenix-models\nli-deberta-v3-small`
- **Known Offline Blockers Preserved (Non-blocking for H0):**
  - `mdbr-leaf-mt` (`D:\phoenix-models\mdbr-leaf-mt`) absent on host (`blocked_asset_missing`).
  - `rust-native/phoenix-spikes/vector-wgpu-kernel` cannot compile `--offline --locked` (`bit-set v0.10.0` used by `wgpu 30.0.0` is absent from local offline Cargo cache).

## 1. Export Authorized Corpus (Workstream A)

Optional regeneration (output already committed in [`corpus/`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/corpus)):

```powershell
python "C:\code land\clean-rust\experiments\phoenix-hybrid-01\scripts\export_authorized_corpus.py"
```

Note: Live Kammi V3 export requires local read-only Worker daemon (`http://127.0.0.1:4193/mcp`) reachable; if absent, preserve the already-exported immutable manifests in `corpus/`.

## 2. Build `wild-bridge` Sub-Crate (Workstream D Bridge)

Built as a separate Cargo workspace so `phoenix-wild-02` + `phoenix-wild-01-ref` compile cleanly alongside `phoenix-qps-revc-adapter` without path/lockfile collisions:

```powershell
$env:CARGO_TARGET_DIR = 'D:\cargo-targets\phoenix-hybrid-01'
cargo test --release --offline --manifest-path "C:\code land\clean-rust\experiments\phoenix-hybrid-01\crates\wild-bridge\Cargo.toml"
cargo build --release --offline --manifest-path "C:\code land\clean-rust\experiments\phoenix-hybrid-01\crates\wild-bridge\Cargo.toml"
```

Binary output: `D:\cargo-targets\phoenix-hybrid-01\release\wild-bridge.exe`.

## 3. Build, Test, and Execute `phoenix-hybrid-01`

Use `--release --offline` (note: Windows MSVC `dev`/`test` debug PDB linking against RocksDB/OverGraph exceeds 2.9 GB linker memory; `--release` avoids PDB bloat cleanly and executes the optimized kernels):

```powershell
$env:CARGO_TARGET_DIR = 'D:\cargo-targets\phoenix-hybrid-01'
$env:ORT_DYLIB_PATH = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs\vendor\onnxruntime-1.30.0\onnxruntime.dll'

cargo test --release --offline --manifest-path "C:\code land\clean-rust\experiments\phoenix-hybrid-01\Cargo.toml"
cargo build --release --offline --manifest-path "C:\code land\clean-rust\experiments\phoenix-hybrid-01\Cargo.toml"

# Normal run: cryptographically verifies & reuses existing .phxe1 pages if unchanged,
# then rebuilds/benchmarks C, D, E, F end-to-end.
& 'D:\cargo-targets\phoenix-hybrid-01\release\phoenix-hybrid-01.exe'

# Full fresh ONNX re-embedding from scratch (approx. 4 minutes on CPU):
& 'D:\cargo-targets\phoenix-hybrid-01\release\phoenix-hybrid-01.exe' --force-embed
```

## 4. Produced Artifacts

- Component manifest: `reports/component_identity_manifest.json`
- Corpus & exclusions: `corpus/authorized_corpus.json`, `corpus/corpus_manifest.json`, `corpus/corpus_exclusions.json`, `corpus/kammi_v3_authorized_graph.json`
- Embeddings & stores: `indexes/phxe1/*.phxe1`, `indexes/phxq1/*.phxq1`, `indexes/phxann2/*.phxann2`, `indexes/overgraph_smoke/`
- Quantitative outputs: `reports/workstream_{b,c,d,e,f}_*.json`, `reports/all_methods_comparison.json`, `reports/per_query_eval_matrix.json`, `reports/channel_traces.json`
- Narrative deliverables: `reports/INITIAL_DEV_REPORT.md`, `reports/PROPOSED_H1_PROTOCOL.md`, `reports/CONSOLIDATED_RECEIPT.md`, `reports/CONSOLIDATED_RECEIPT.json`
