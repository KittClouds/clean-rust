# CONFLUENCE-SOURCE-INHERITANCE-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`
**Flight:** `CF-00 · The Inheritance`
**Date:** `2026-12-06`
**Engineering authority:** Kammi
**Workspace:** `C:\code land\clean-rust\experiments\genesis-confluence-physical-v01`

---

## 1. Common Source Seed

The Confluence Physical Edition workspace initializes from an exact, unmodified copy of the **Assayer Return isolated successor** (`experiments/genesis-foundry-i-b-assayer-return-20261205-v01/workspace`):

- **Source directory:** `C:\code land\clean-rust\experiments\genesis-foundry-i-b-assayer-return-20261205-v01\workspace`
- **Destination directory:** `C:\code land\clean-rust\experiments\genesis-confluence-physical-v01\workspace`
- **File verification:** 50 of 50 files matched byte-for-byte via SHA-256 (`seed_mismatches: 0`), recorded in `receipts/CONFLUENCE-PROTECTED-SOURCE-RECEIPT-V01.json`.
- **Assayer closeout provenance:** Registered run `research:run:genesis-standalone:casting-assayer-return-v01-20261205:a002` (`proposed`, historical disposition `CASTING_ASSAYER_PARTIAL` preserved unmodified).

---

## 2. Owner Adjudication on Slipstream & Historical Lineage Residuals (§5)

In accordance with Owner Adjudication §5 of `GENESIS-CONFLUENCE-PHYSICAL-V01`:

1. **Missing Slipstream delta-inventory document (`2e32d0699072e00930258047aacd514726de807d749169ee42fbdc9e67cb4f6b`):**
   - File-level parent source correspondence established in `ASSAYER-LINEAGE-RECEIPT-V01.json` (`sha256: a7b40316857c7ec9b531587c3138784025a01daa3459e47466bb2c21d3f48020`) is **accepted** as the lineage basis for Engineering Consolidation (48 parent files matched, 9/9 modified parent files matched Slipstream SHA-256 bindings, lockfile `1ea7a9a6bf99ea8ed23b00995b3667ede9cf479716303be09a1a68179125f146` matched, Slipstream manifest `7cb07ee4e334bddfc738efc1aae3663995e76241d6091bb339cb0b0e30912ca2`).
   - The missing `2e32d069...` document remains explicitly preserved as an unrecovered historical discrepancy record; no repeated search or another Final Assay closeout run was performed.

2. **Two historical Casting report corrections (`R-2`):**
   - Preserved as append-only historical discrepancy notes referencing `CASTING-ADMISSION-AND-INTEGRITY-CONTRACT-V01.md` and `CASTING-MALFORMED-ARTIFACT-CONTROLS-V01.md` inside `ASSAYER-LINEAGE-RECEIPT-V01.json`; predecessor Casting artifacts were left untouched.

---

## 3. Additional Inherited & Reference Lineages

All reference sources remain **unmodified and protected** in place:

| Lineage Role | Path | Observed Reference Pin (SHA-256) |
|---|---|---|
| Assayer release manifest (final) | `experiments/genesis-foundry-i-b-assayer-return-20261205-v01/receipts/ASSAYER-RELEASE-MANIFEST-FINAL-V01.json` | `09d7f09f3ffba0635155d980de5347debd9f39dbc5e8404c7919c9aa91b872d6` |
| Assayer lineage receipt | `experiments/genesis-foundry-i-b-assayer-return-20261205-v01/receipts/ASSAYER-LINEAGE-RECEIPT-V01.json` | `a7b40316857c7ec9b531587c3138784025a01daa3459e47466bb2c21d3f48020` |
| Pinned Casting SCALE100K GNRF v1 | `experiments/genesis-foundry-i-casting-20261205-v01/measurements/scale100k-v1.gnr` (282,103,911 B) | `d18490bde97f46999333f5fc9c65cff7c746f9f7dccd327dd28a096a27b68d0c` |
| Pinned Casting SCALE100K GNRF v2 | `experiments/genesis-foundry-i-casting-20261205-v01/measurements/scale100k-v2.gnrf` (148,063,221 B) | `48a69520fee3aa13465b117a9cd7577ff2e37ca34d9ea1e4189d92d8d3057dca` |
| Memory Ascent BC1-02 Cargo manifest | `experiments/memory-ascent-bc1-02-20261204/Cargo.toml` | `b3d7db8946d3f2346ac90fdac50b010eed1aa578b40a359387ed09dc5e97b40d` |
| Memory Ascent BC1-02 Cargo.lock | `experiments/memory-ascent-bc1-02-20261204/Cargo.lock` | `aa4ae52748d356f4000cf42583d731480f1ee42888bac0acb74a8b4467e1d1ad` |
| MONOLITH Convergence `doc_id_ef.rs` (CT1) | `experiments/genesis-gen-04/camp-iv-monolith-convergence-20261205/source-convergence/src/doc_id_ef.rs` | `f57900e35e902c4a0a356a5abb64844d831e4a7b60c1617038444180283bfb37` |
| MONOLITH Convergence `impact_codec.rs` (A1-P) | `experiments/genesis-gen-04/camp-iv-monolith-convergence-20261205/source-convergence/src/impact_codec.rs` | `092e7d405fdf034768e45cd9f7a4c50aaf0d9f7ad0e87c68b9abb51b0f5de559` |
| Frozen GENESIS reference crate | `experiments/genesis-standalone-v01/crates/genesis-core/Cargo.toml` / `src/lib.rs` | `64c5cfb0...` / `bf41beb0...` |

---

## 4. Protected Boundary Commitments

- Zero edits will be made to `genesis-foundry-i-b-assayer-return-20261205-v01`, `genesis-foundry-i-casting-20261205-v01`, `genesis-refinery-polish-ii-slipstream-20261205-v01`, `genesis-standalone-v01`, `camp-iv-monolith-convergence-20261205`, `memory-ascent-bc1-02-20261204`, `memory-ascent-ii-02b-persistent-geometry-20261204`, or any authoritative Phoenix/Memory Ascent runtime database.
- `genesis-core` continues without SQLite, ONNX, or WGPU runtime dependencies; SQLite persistence lives strictly in the Memory Ascent adapter crate (`memory-ascent-adapter`).
