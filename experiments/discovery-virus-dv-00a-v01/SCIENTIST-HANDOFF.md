# DV-00A.0 → DV-00A.1 · Scientist Handoff (V02 Verification & Closeout)

**Campaign:** `discovery-virus-dv-00a-v01`  
**Disposition:** `DV00A_V02_VERIFIED_CLOSEOUT__PROVISIONAL_PARTIAL_ISOLATION__READY_FOR_SCIENTIST_REVIEW`  
**Contract:** `DV00A-EXECUTION-CONTRACT-V02.md` (prospective V02 freeze)  
**Authority:** Proposed exploratory research only — no canonical promotion, no production integration, `A2–A6` not started  
**For:** Scientist 1 & Scientist 2 review  

## 1. Executive Summary & Reconciliation with `note_da33e61d74414be5`

Every verification seam flagged in the interim scientific review (`note_da33e61d74414be5`) and the closeout commission has been audited, repaired in V02, and verified without erasing or redefining prior runs:

1. **Timed computation verified (`A1_SLOT_ONLY` vs. `A1_COMBINED`):** Inspection of V01 `src/harness.rs` confirmed that V01 `Arm::A1` timed **`A1_SLOT_ONLY`** (`Vocab::fork` + tokenization + CSR variable-slot matching + dedup) without `A0` or output reconciliation. V02 preserves `A1` (`A1_SLOT_ONLY`) with its original designation and prior measurements (`5.17 / 6.88 ms` at `18:17`; `4.41 / 5.44 ms` at `18:28`; `4.32 / 5.11 ms` in V02), and adds **`A1_COMBINED`** (`A0` lexical scan + `A1` tokenization/slot matching + `reconcile_spans` sharing one `canonicalize` pass), which measures **`p50 = 5.52 ms`**, **`p95 = 6.54 ms`** on `P64` Shortrun.
2. **G0 strengthened to full non-circular verification:**
   - **Independent literal byte-span controls (`OC01–OC10`, `INDEPENDENT-OFFSET-CONTROLS.json`):** `10/10` pass via `str::find` and literal UTF-8 slice assertions independent of `canonicalize`/`tokenize`. `OC05` exposed and fixed a real V01 dead-code bug in `token::sentence_ranges` where blank-line paragraph breaks failed to split sentences.
   - **Exact R05 hit-by-hit diff (`R05-ALEX-BEHAVIORAL-DIFF.json`):** `tools/r05-verifier` verified **0 hit-by-hit mismatches** across all `1,364` Shortrun hits and `174` fixture hits (`72` docs) against the compiled `r05_reference` crate (`phoenix-alex`).
   - **Paired positive/negative controls (`NC1–NC3`, `NEGATIVE-CONTROL-RECEIPT.json`):** `NC1` tests 12 balanced patterns across `rare`/`concentrated`/`common` groups (all `>0` unglued, `0` glued); `NC2` confirms `A0` proper-name gate (`67` cap → `0` lower) while verifying `A1` admits lowercase slot surfaces (`6/8/8`); `NC3` confirms `A1` admits OOV slot tokens (`6/8/8`, `A0=0`) via scan-local `Vocab::fork()` while missing-anchor OOV emits `0`.
3. **Sentence geometry reconciled (`2,204` vs. `2,361`, `SENTENCE-GEOMETRY-RECONCILIATION.json`):** After fixing the blank-line bug (`1,728` → `2,204`), the remaining `-157` net delta vs. R05 comes from `645` curly-quote dialogue terminations (`.”`/`!”`/`?”`) not split by DV-00A's ASCII-quote check, offset by `483` blank-line/heading splits and `5` abbreviation/ellipsis splits. Downstream impact on `A1 P64` is `0.38%` (`1,843` vs. `1,836` candidates). Sentence policy was not altered to chase `2,361`.
4. **Prospective V02 freeze & continuous CPU telemetry:** `DV00A-EXECUTION-CONTRACT-V02.md` and `SOURCE-FREEZE.json` pin `rustc 1.96.0`, empty `[dependencies]`, `Cargo.toml`, `Cargo.lock`, all `20` `src/` files (`2666f97f...`), `dv00a.exe` (`8c78035e...`), `P16`/`P64`/`P256` inventories, and fixture corpus. Continuous `GetSystemTimes` telemetry across all `30` child windows recorded `28.47–75.00%` CPU (`36.81%` median) due to active host desktop processes; timing is therefore preserved honestly as **`PROVISIONAL_PARTIAL_ISOLATION`**.
5. **Authored fixtures vs. scientific evaluation distinguished:** The `72` authored engineering fixtures (`186` gold spans, `F01–F12`) test mechanical contracts only; the `3,840`-doc scientific evaluation population and `FM01–FM12` contextual/generational controls remain marked `OUT_OF_SCOPE` / `NOT_RUN`.

## 2. Deliverable & Receipt Index

- **Root reports (`experiments/discovery-virus-dv-00a-v01/`):** `RESEARCH-CHARTER.md`, `DV00A-EXECUTION-CONTRACT-V01.md` (retrospective note), `DV00A-EXECUTION-CONTRACT-V02.md` (prospective V02 freeze), `TOKENIZATION-ECONOMICS.md`, `CANDIDATE-ACCESSIBILITY-ATLAS.md`, `ANCHOR-ECONOMICS-ATLAS.md`, `NATIVE-SCAN-FLOOR-REPORT.md`, `NEGATIVE-DATA-LEDGER.md`, `SCIENTIST-HANDOFF.md`.
- **Authoritative receipts (`artifacts/receipts/`):** `SOURCE-FREEZE.json`, `REFERENCE-INTEGRITY-RECEIPT.json`, `R05-ALEX-BEHAVIORAL-DIFF.json`, `SENTENCE-GEOMETRY-RECONCILIATION.json`, `INDEPENDENT-OFFSET-CONTROLS.json`, `POPULATION-MANIFEST.json`, `SUPERVISION-LEDGER.json`, `MATCHER-PARITY-RECEIPT.json`, `EXACT-SPAN-SCORE.json`, `NEGATIVE-CONTROL-RECEIPT.json`, `bench-summary.json`, `RESOURCE-FRONTIER.json`, `INDEPENDENT-REPLAY-RECEIPT.json`, `TOKENIZATION-TELEMETRY.json`, `ANCHOR-ATLAS.json`, and `raw/*.jsonl`.
- **Preserved prior attempts (`artifacts/superseded/`):** `receipts-prior-2026-12-05-0605/`, `receipts-pre-authoritative-2026-12-05/`, `receipts-prior-2026-12-05-1817/` (`5.17 / 6.88 ms`), `receipts-prior-2026-12-05-1828/` (`4.41 / 5.44 ms`), and `artifacts/smoke/a1-p64.jsonl`.

## 3. Open Seams & Terminal Boundary

- Host desktop background load (`36.81%` median CPU) prevented true quiet-machine isolation; rerun `dv00a bench` on a dedicated idle host if non-provisional isolation is required.
- `A2–A6` contextual learning, nonentity discrimination, statistical calibration, generational propagation, and identity resolution were **not** started.
