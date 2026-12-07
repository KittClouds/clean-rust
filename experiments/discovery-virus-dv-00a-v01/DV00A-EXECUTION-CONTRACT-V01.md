# DV-00A Execution Contract V01 (`DV00A-EXECUTION-CONTRACT-V01` — Retrospective Baseline Note)

**Campaign:** `discovery-virus-dv-00a-v01`  
**Document role:** Retrospective documentation of the V01 instrument baseline (`18:17` and `18:28` runs). Do **not** treat this document as a pre-execution freeze of the first run; see **`DV00A-EXECUTION-CONTRACT-V02.md`** for the **prospective** closeout freeze and complete chronology of implementation changes.  

## 1. V01 Pinned Inputs

- Corpus: `docs/shortrun.md` (`159,398` bytes, `26,182` whitespace words, SHA-256 `46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3`).
- Registry: `C:/phoenix-data/phoenix-library-shell-integrated-20261203-r05/entity-registry-v1.json` (`14,704` bytes, `86` entities / `100` surfaces, SHA-256 `d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7`).
- R05 Probe Report (`art_00a43560d9fec8fa`): SHA-256 `605aef2a32d4c9f5c7732eea0744e2d6f7f2009703e37195e99d705c18e56c6b`.
- R05 Probe Raw Receipt (`art_cfc1b923e9df0c86`): SHA-256 `5db7d03a01fccef7d3322c02bcaaee8b6f3113578d4550f1c210219a94d45a3b`.

## 2. V01 Arm Audit Finding

Inspection of the V01 `src/harness.rs` and `src/matcher_a1.rs` established that V01 `Arm::A1` timed **`A1_SLOT_ONLY`** (`Vocab::fork` + shared tokenization + CSR variable-slot matching + candidate deduplication + `per_pattern` materialization), without executing `A0` (`Lexicon::scan_with_stats`) or reconciling `A0` + `A1` outputs inside the timed boundary.

Per the V02 closeout directive (`PRESERVE_FIRST_RUN__REPAIR_VERIFICATION__ISOLATED_REPLAY__CLOSEOUT`), V01 `A1` (`A1_SLOT_ONLY`) is preserved with its original designation (`5.17 / 6.88 ms` at `18:17`; `4.41 / 5.44 ms` at `18:28`), and V02 adds **`A1_COMBINED`** as a separately identified arm in `DV00A-EXECUTION-CONTRACT-V02.md`.
