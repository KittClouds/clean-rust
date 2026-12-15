# ORRÆA × CRYSTALLIS Engineering Handoff

- **Campaign Status:** Complete (`HOLD` scientific qualification preserved for `C00` & `C01`)
- **Predecessor Integrity (`C00`/`C01`):** `25/25` and `17/17` SHA256SUMS verified untouched
- **`crystal-compact` (`G5`):** Admitted (`~163 MiB` VRAM, full 768/512/256 MRL parity, `EVICT_VRAM` -> 0 MiB verified)
- **`crystal-ingest` (`G3`):** Independent full-model parity verified (`Admitted`)
- **`crystal-cpu` (`P3`) & `crystal-cpu-ingest` (`P5`):** Operational via `phoenix-embedd` without ONNX Runtime DLL (`0 MiB` VRAM)
- **Cross-Space SQLite Bridge (fail-closed default, opt-in provenance):** `true`
- **Generation-Integrity Adversarial Suite (`11/11` controls):** `true`
- **Process Restart Zero-Reembed Idempotency & Fail-Closed Rollback:** `true`
- **Foreground G5 p50 under Background G3 Bulk Ingest:** `1.65 ms`
