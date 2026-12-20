# CONFLUENCE-PERSISTENCE-CONTRACT-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`  
**Flight:** `CF-04 · The Vessel`  
**Milestone:** `GENESIS-PHYSICAL-CANDIDATE-V01`  
**Receipt:** `receipts/CONFLUENCE-VESSEL-SCALE100K-RECEIPT-V01.json`  
**Date:** `2026-12-06`

---

## 1. Format Contracts

1. **`GNRF v1` (Baseline / Fallback):** 156-byte header (`GNRF0001`), dual SHA-256 + BLAKE3 section integrity over JSON metadata (`genesis.compiled-generation/v1`) + serialized state, whole-artifact SHA-256 verification before decode via `open_compiled_bytes`.
2. **`GNRF v2` (Compact Owned Binary Vessel):** 40-byte header (`GNRF0002`), 2 × 72-byte directory (`section_id`, `offset`, `len`, `record_count`, SHA-256), binary checked little-endian decoding under `CompiledAdmissionLimits` (`DecodeBudget` charging bytes and record counts before allocation, strict `metadata_records == state_records == sources.len()` cross-check).

---

## 2. Actual Successor `SCALE100K` Regeneration & Pin Verification (Closes `R-SCALE-REGEN` and `R-4`)

Executed directly on Confluence Physical Edition V01 release binary (`vessel_qualify.exe`, seed-102 100,000-document corpus, verified input SHA-256 `76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef`):

| Metric / Verification | Result |
|---|---|
| Regenerated `GNRF v1` size & SHA-256 | `282,103,911` bytes · `d18490bde97f46999333f5fc9c65cff7c746f9f7dccd327dd28a096a27b68d0c` (**byte-identical to Casting pin**) |
| Regenerated `GNRF v2` size & SHA-256 | `148,063,221` bytes (-47.51%) · `48a69520fee3aa13465b117a9cd7577ff2e37ca34d9ea1e4189d92d8d3057dca` (**byte-identical to Casting pin**) |
| Direct reopen of Casting `scale100k-v2.gnrf` | **PASS** (`source_index_build_count == 0`) |
| Logical `generation_sha256` | `06ff7bf840f1d20f6f4a9cb35c874fc855aeb8edd0110f34c1fba5a1ac257f08` |
| 32-query digest across in-memory / v1 / v2 / Casting pin | **4/4 equal:** `b14f2b8e9a6266a32d271c7d502636e85ee6146e11ff8a2ad271856f277c1e1f` |

---

## 3. Exact 512 MiB & `max_records` Admission Boundaries Measured on `SCALE100K`

1. **`max_decoded_state_bytes` on `SCALE100K v2`:**
   - Binary search across `open_compiled_v2_bytes` measured the **exact minimum decoded-state budget**: **`624,362,538` bytes (`595.44 MiB`)**.
   - `624,362,537` bytes (`threshold - 1`) is **rejected**, and **`512 MiB` (`536,870,912` bytes) refuses `SCALE100K v2`** because cumulative `DecodeBudget` accounting includes intermediate decode buffers alongside final vectors (`452.6 MB` modeled runtime live bytes < `595.44 MiB` cumulative charges).
   - **Operational rule for Memory Ascent:** A `512 MiB` decoded-state cap is appropriate for corpora up to ~75K similar documents; opening `SCALE100K`-class corpora requires configuring `max_decoded_state_bytes >= 768 MiB` and `max_records >= 64M` (since `max_records` bounds every posting/positional/term vector entry decoded, which failed cleanly under a `1,000,000` cap when tested empirically).
2. **14/14 Targeted `SCALE100K` GNRF v2 Malformed Controls Passed:**
   - Verified fail-closed rejection on: `max_artifact_bytes - 1`, `max_records = 99,999`, `max_section_bytes - 1`, rehashed truncated tail, whole-artifact SHA-256 mismatch, generation ID mismatch, configuration ID mismatch, logical manifest SHA-256 mismatch, rehashed bad magic, rehashed `metadata_records = 0`, rehashed `state_records = 99,999`, rehashed corrupt section header/entry, rehashed 1-byte state bitflip, and rehashed trailing byte.

---

## 4. Candidate Boundary Statement

Confluence Physical Edition satisfies **`GENESIS-PHYSICAL-CANDIDATE-V01`** for Memory Ascent over both `GNRF v1` (baseline fallback) and `GNRF v2` (compact default) within SQLite WAL BLOB limits tested up to 148 MB (`SCALE100K` file) and embedded DB persistence validated up to Memory Ascent lifecycle scale.
