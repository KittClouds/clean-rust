# Negative Results & Preserved Exclusions

1. **`crystal-p6` (`P6 PairActLut`):** Permanently **Rejected** (`cos ~0.002` collapse from C01 paired activation i16 saturation). Actively refused at `CrystallisRuntime::open`, `phoenix-embedd --profile crystal-p6`, `BackendRegistry::select_backend`, and `ingest_chapter_manuscript` (`stderr: phoenix-embedd: rejected backend profile 'crystal-p6': REJECTED C01 candidate: pair-LUT i16 overflow/quantization collapse (measured cos ~0.002).`).
2. **`crystal-device` (`G5 DeviceResidentF16`):** Preserved as **Diagnostic Only** because it keeps the ~235 MiB embedding table resident on GPU instead of host-pinned streaming (~266 MiB total VRAM vs ~33 MiB for `crystal-compact`).
3. **Unbridged Cross-Space Queries:** Queries from `crystal-compact` against Sovereign or `crystal-ingest` indexes **fail closed** (0 bridged candidates returned) unless `CompatibilityPolicy` or `compatible_numerical_spaces` explicitly opts in.
4. **Integrated Seam Bugs Found & Fixed:**
- `orraea-recall/src/index.rs`: `vector_cache` previously hashed raw text only without `(space_id_hex, configuration_sha256, dimension)`.
- `orraea-recall/src/index.rs`: `normalized` checked `== "l2"`, marking Plug `"unit_l2"` vectors as unnormalized (`false`).
