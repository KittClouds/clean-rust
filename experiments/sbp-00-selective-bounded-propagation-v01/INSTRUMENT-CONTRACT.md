# INSTRUMENT CONTRACT · `SBP-00`

1. **Physical Isolation:** `CUDA_VISIBLE_DEVICES=""` enforced before importing PyTorch; `torch.cuda.is_available()` asserted `False`; CPU intra-op threads capped at `2` (`interop=1`); process priority lowered to `BELOW_NORMAL_PRIORITY_CLASS` (`Ryzen 7 5800X3D`, host free RAM `4.63 GiB`, primary GPU expedition prioritized).
2. **Determinism:** Every generator and trainer binds explicit `seed` values and logs generator specs, split counts, and exact sha256 hashes into `REPRODUCTION-RECEIPTS.json`.
3. **Disjoint Train/Dev Contract:** For all learned mechanisms (Expeditions B & D), training families and seeds (`TRAIN`, e.g., seeds `[10_000..11_536)`) are strictly disjoint from evaluation families (`DEV_IN`, `DEV_SIZE`, `DEV_DENSITY`, `DEV_DEPTH`, `DEV_ADV`, seeds `[50_000..51_024)`), with `0` overlapping canonical world signatures checked programmatically.
4. **Oracle Diagnostic Separation:** Oracle relevance masks (`oracle_mask`) are never supplied to ordinary learned models and may appear ONLY in isolated reference arms (`*_oracle_diagnostic`).
5. **Anti-Shortcut Requirement:** Every propagation mechanism must be tested on weak-evidence accumulation, conjunctive satisfaction, conflicting evidence, and `UNKNOWN` abstention — never solely single-dominant-signal inputs.
