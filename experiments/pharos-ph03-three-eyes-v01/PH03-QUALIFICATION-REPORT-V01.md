# PH-03 · The Three Eyes — Qualification Report

**Campaign:** `pharos-ph03-three-eyes-v01`  
**Notebook Anchor:** `note_e3368ac5f8474732`  
**Contract:** [PH03-FROZEN-CONTRACT-V01.md](file:///C:/code%20land/clean-rust/experiments/pharos-ph03-three-eyes-v01/PH03-FROZEN-CONTRACT-V01.md)  
**Terminal Disposition:** `PHAROS_PH03_THREE_EYES_COMPLETE_SCOPED` (`authority_status: proposed`, `production_promoted: false`, `review: ai_only`)

## 1. Executive Summary & Terminal Disposition

Pharos PH-03 has successfully unified Exact (`dragonfly-aho`), Structural (`dragonfly-nfa` Attempt II), and Approximate (`dragonfly-lev` + `dragonfly-lev-chrysalis` Attempt II) recognition into a single coherent native organ in `pharos-lexicon` inside the isolated experiment workspace, leaving `rust/` (`git diff --stat -- rust/` empty) and all predecessor experiment directories unmodified, with `#![forbid(unsafe_code)]` enforced throughout.

All **136 workspace tests** (`135` unit/integration tests + `1` doc-test), `cargo fmt --check`, `cargo clippy --workspace --all-targets --offline -- -D warnings`, the 10-scenario native demo ([final-demo.txt](file:///C:/code%20land/clean-rust/experiments/pharos-ph03-three-eyes-v01/receipts/final-demo.txt)), and the release benchmark/memory screen (`40.437 s` pass 2; `81.593 s` cumulative of `900.0 s` ceiling) completed with exit code `0`.

Disposition is scoped (`PHAROS_PH03_THREE_EYES_COMPLETE_SCOPED`) strictly because:
1. All work remains exploratory inside `experiments/pharos-ph03-three-eyes-v01` pending human/custody review (no production promotion or `rust/` edit).
2. Explicit contract bounds remain enforced rather than unbounded (`65,536`-byte prepared source cap, `256`-byte admitted surface cap, `16,384`-key private bulk limit vs `4,096`-key public limit, and preserved `dragonfly-chrysalis` behavior under legacy `v1`/`v2` profiles).

## 2. Candidate Admission & Custody Verification

- Full verification details: [PH03-CANDIDATE-ADMISSION-V01.json](file:///C:/code%20land/clean-rust/experiments/pharos-ph03-three-eyes-v01/PH03-CANDIDATE-ADMISSION-V01.json)
- `CANDIDATE-FREEZE-V01.json` clerical count typo (`33` vs `32`) resolved against disk inventory (`13` in `dragonfly-nfa` + `10` in `dragonfly-lev` + `9` in `dragonfly-lev-chrysalis` = `32`); **32/32** files verified at exact SHA-256 parity (`0` mismatches).
- Workspace source manifest (`57` files): [PH03-SOURCE-MANIFEST-V01.sha256](file:///C:/code%20land/clean-rust/experiments/pharos-ph03-three-eyes-v01/PH03-SOURCE-MANIFEST-V01.sha256).

## 3. Quantitative Performance & Memory Evidence

Source receipts: [PH03-PERFORMANCE-RECEIPT-V01.json](file:///C:/code%20land/clean-rust/experiments/pharos-ph03-three-eyes-v01/PH03-PERFORMANCE-RECEIPT-V01.json), [PH03-MEMORY-RECEIPT-V01.json](file:///C:/code%20land/clean-rust/experiments/pharos-ph03-three-eyes-v01/PH03-MEMORY-RECEIPT-V01.json), [PH03-BUDGET-LEDGER-V01.json](file:///C:/code%20land/clean-rust/experiments/pharos-ph03-three-eyes-v01/PH03-BUDGET-LEDGER-V01.json).

- **Exact Preservation (`25k` identities, `1 KiB` text):** `v2` recognise `11.600 us` vs `v3` recognise `11.500 us` (`0.9914x` ratio, `26` matches preserved); `v3` register `144.852 ms` (vs `v2` `233.234 ms`); `v3` build `127.321 ms` (vs `v2` `123.752 ms`); `v3` metadata-only mutation `7.000 us` (improved from `71.8 ms` on Pass 1 via `entries_epoch` fast path); `v3_zero_structural_and_approx_on_exact_only: true`.
- **Structural Scanning (`25k` generation, `dragonfly-nfa`):** Rule compile `0.078 ms` (`324` packed bytes); first-use tokenization `37.200 us` (`1 KiB`) / `419.900 us` (`16 KiB`); Thompson scan `24.700 us` (`1 KiB`, `52` witnesses) / `194.300 us` (`16 KiB`, `820` witnesses).
- **Approximate Index (`25k` surfaces, `dragonfly-lev-chrysalis`):** Lazy first-use index build `66.594 ms` (`25,000` keys indexed); selective query `4.900 us` (`Radius::ONE`) / `89.800 us` (`Radius::TWO`); dense `Radius::TWO` query `660.300 us` (`592` matches, `Complete`).
- **Selective Cooperation (`4 KiB` mixed document):** `AcquisitionMode::Composed` finished in `70.900 us` (`0` regions tokenized/scanned via mandatory anchor skip) vs `AcquisitionMode::Diagnostic` at `126.900 us` (`103` regions visited) — **`1.79x` speedup** with **`output_equivalent: true`**.
- **200k Scale Envelope & Memory:** `register_ms: 1582.753`, `build_ms: 1570.139`, `recognise_1kib_us: 18.800`, `select_1kib_us: 5.800`, `resync_ms: 1952.756`; retained Aho automaton bytes `5,697,910` (`25k`) / `45,558,985` (`200k`); peak process working set `926,142,464` bytes (~`883 MiB`).

## 4. Residuals, Negative Evidence & Gate Outcome

- **Pass 1 Regression Telemetry (Preserved Honest Record):** Initial screen uncovered a `71.8 ms` metadata-only rebuild latency in `GeneralizedStore` (`build_generation` lacking `entries_epoch` shortcut) and a `20.4 us` `v3` exact-scan latency (`UnicodeWord` lacking ASCII `< 0x80` branch). Both were resolved in Pass 2 (`7.000 us` and `11.500 us`), spending `81.593 s` total against the `900.0 s` budget (`818.407 s` remaining).
- **Gate Matrix:** See [PH03-GATE-MATRIX-V01.json](file:///C:/code%20land/clean-rust/experiments/pharos-ph03-three-eyes-v01/PH03-GATE-MATRIX-V01.json) (`PH03-G00`..`PH03-G11` `PASS`, `PH03-G12` `SCOPED_PASS`).

## 5. Scientist Handoff & Next Promotion Path

- Review `pharos-lexicon` public API surface and [PH03-NATIVE-CONSUMER-GUIDE-V01.md](file:///C:/code%20land/clean-rust/experiments/pharos-ph03-three-eyes-v01/PH03-NATIVE-CONSUMER-GUIDE-V01.md) against downstream Pharos consumer call sites before authorizing any future `rust/` promotion campaign.
- All files stay under `authority_status: proposed` until human adjudication and an authorized custody promotion ceremony occur.
