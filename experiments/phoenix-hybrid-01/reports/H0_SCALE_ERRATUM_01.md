# PHOENIX-HYBRID-01 · Append-Only Erratum 01 (`H0_SCALE_ERRATUM_01.md`)

**Status:** `APPEND_ONLY_ERRATUM__APPLIED_WITHOUT_MUTATION`  
**Adjudication Binding:** Dual-Scientist concurrence under `H0_SCALE_DEV_ACCEPTED_WITH_H1_V03_PATCHES` (`PERMANENT_LIBRARY_CROSS_PROVIDER_READ_VERIFIED`)  
**Bound Primary Documents (Untouched on Disk):**
- [`H0_SCALE_DEV_REPORT.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H0_SCALE_DEV_REPORT.md) (`19,122` bytes, `sha256: e57e8d0dd7f028fb86ff007fd5cb129a0ade3a0a0f064308ffc4387fbc7db52f`)
- [`H0_SCALE_RECEIPT.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H0_SCALE_RECEIPT.md) (`4,778` bytes, `sha256: 6eeb66a9ca296c6497b4d60353fcb7bbedfd6c63a02b4f29a3ce8788ae4d7de0`)
- [`H0_SCALE_RECEIPT.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H0_SCALE_RECEIPT.json) (`12,685` bytes, `sha256: ddfe799c18e06e65a8b0c917779508cb0b0d47ef4f0701ebb484dc9fb81b7386`)

> **Immutability Rule:** No bytes of `H0_SCALE_DEV_REPORT.md`, `H0_SCALE_RECEIPT.md`, `H0_SCALE_RECEIPT.json`, or any of the 10 frozen Flight H0 artifacts were edited to apply this correction. All discrepancies are recorded strictly append-only below.

---

## 1. Correction A — `PROPOSED_H1_PROTOCOL.md` SHA-256 Transcription Error (Track A Item 8)

- **Target Artifact:** [`reports/PROPOSED_H1_PROTOCOL.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/PROPOSED_H1_PROTOCOL.md) (`4,055` bytes)
- **Erroneous Transcription in `H0_SCALE_DEV_REPORT.md` (line 20):**  
  `471282497b6abeb3677b89f97e0ed9de599d3de4599d380c2aa366a80f66e9972`
- **Verified Authoritative SHA-256 on Disk (64 lowercase hex chars):**  
  `471282497b7634946abeb3677b9d10a90ed9de4599d380c2aa366a80f66e9972`
- **Exact Transcription Diff:**
  1. The 6-hex substring `763494` immediately following `471282497b` was omitted.
  2. The 6-hex substring `9d10a9` was mis-transcribed as `89f97e`.
  3. The 8-hex block `de4599d3` was duplicated in the middle of the string.
- **Cross-Document Check & Integrity Finding:** Both [`H0_SCALE_RECEIPT.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H0_SCALE_RECEIPT.json#L56-L58) and [`H1_PROTOCOL_V02_AND_H0_SCALE_PLAN.md`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_PROTOCOL_V02_AND_H0_SCALE_PLAN.md#L18) already recorded the authoritative digest (`471282497b7634946abeb3677b9d10a90ed9de4599d380c2aa366a80f66e9972`). Zero byte modification occurred on `PROPOSED_H1_PROTOCOL.md` or any frozen H0 file.

---

## 2. Correction B — `CONSOLIDATED_RECEIPT.json` Prose Transcription Error (Re-Verification Audit Finding)

During full 13-file SHA-256 re-verification for this erratum, one additional manual prose transcription defect was identified:

- **Target Artifact:** [`reports/CONSOLIDATED_RECEIPT.json`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/CONSOLIDATED_RECEIPT.json) (`4,740` bytes)
- **Erroneous Transcription in `H0_SCALE_DEV_REPORT.md` (line 22) and `H1_PROTOCOL_V02_AND_H0_SCALE_PLAN.md` (line 19):**  
  `20256056e3c604bb35289ff2c1e30751967a940c96e4b42d0df08d4a4c3bee924` (65 characters — invalid SHA-256 length due to `b42d` typo around byte offset `96e424d0`)
- **Verified Authoritative SHA-256 on Disk (and in `H0_SCALE_RECEIPT.json` line 66):**  
  `20256056e3c604bb35289ff2c1e30751967a940c96e424d0df08d4a4c3bee924` (64 hex chars)
- **Integrity Finding:** Machine-readable `H0_SCALE_RECEIPT.json` matched actual disk bytes cleanly; the defect was strictly in manual prose transcription.

---

## 3. Re-Verified 13-File Baseline Digest Ledger

All 10 frozen Flight H0 files and 3 primary `H0-SCALE` deliverables were re-hashed directly from disk bytes (`hashlib.sha256`):

| Artifact (`experiments/phoenix-hybrid-01/...`) | Cohort | Bytes | Verified On-Disk SHA-256 |
|---|---|---:|---|
| `BUILD_AND_RUN.md` | Frozen H0 | 4,539 | `d10698671768e606566f6bdb9acca1da07be9f7a5e2e92c04814558f8e51489d` |
| `corpus/authorized_corpus.json` | Frozen H0 | 952,957 | `8c74f65593085e6c3016a5be0d0696af4f8c2c4ba6ccca843661650119ea9aef` |
| `corpus/corpus_manifest.json` | Frozen H0 | 838 | `7dd696190462148777d1cd09163565137bce28126fcaf89ee8e8757359e6d275` |
| `queries/dev_queries_h0.json` | Frozen H0 | 10,396 | `ed6b9271e778f3425ad68063038e1dceac648abf2e45fc4374c104af77d74a71` |
| `reports/INITIAL_DEV_REPORT.md` | Frozen H0 | 14,063 | `373970bd2a03af75c855733cd9d0e551df3fdd3a41b910070ee2ecd17eef7645` |
| `reports/PROPOSED_H1_PROTOCOL.md` | Frozen H0 | 4,055 | `471282497b7634946abeb3677b9d10a90ed9de4599d380c2aa366a80f66e9972` |
| `reports/CONSOLIDATED_RECEIPT.md` | Frozen H0 | 4,490 | `8da679c604cde1a8ea270e312fe1b530e74e08d36b829e2376faebf2f3c71471` |
| `reports/CONSOLIDATED_RECEIPT.json` | Frozen H0 | 4,740 | `20256056e3c604bb35289ff2c1e30751967a940c96e424d0df08d4a4c3bee924` |
| `reports/all_methods_comparison.json` | Frozen H0 | 83,232 | `dd9f674c75e439c8a6f2f82d89dceb03bfdc4aa365f61a415f794837dd3c22df` |
| `reports/H1_PROTOCOL_V02_AND_H0_SCALE_PLAN.md` | Frozen H0 | 18,240 | `e2038a5e16f07486b637cb0fdd386d2b17398ce9488addf519cda04b4822ac19` |
| `reports/H0_SCALE_DEV_REPORT.md` | H0-SCALE | 19,122 | `e57e8d0dd7f028fb86ff007fd5cb129a0ade3a0a0f064308ffc4387fbc7db52f` |
| `reports/H0_SCALE_RECEIPT.md` | H0-SCALE | 4,778 | `6eeb66a9ca296c6497b4d60353fcb7bbedfd6c63a02b4f29a3ce8788ae4d7de0` |
| `reports/H0_SCALE_RECEIPT.json` | H0-SCALE | 12,685 | `ddfe799c18e06e65a8b0c917779508cb0b0d47ef4f0701ebb484dc9fb81b7386` |

---

## 4. Mandatory Procedural Guardrail Going Forward

All future Markdown hash ledgers and qualification closeout reports MUST emit SHA-256 digests and byte counts directly from programmatic tooling (`Get-FileHash -Algorithm SHA256`, Python `hashlib.sha256`, or Rust `sha2::Sha256`) accompanied by an automated length (`len == 64` hex) and equality assertion against the companion machine-readable JSON receipt. Manual typing or copy-retyping of 64-character SHA-256 digests into Markdown is prohibited.
