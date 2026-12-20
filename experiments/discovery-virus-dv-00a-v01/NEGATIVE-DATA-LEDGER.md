# DV-00A negative-data ledger (V02 Verification & Closeout)

Campaign: `discovery-virus-dv-00a-v01`. Status: exploratory, proposed evidence only. No canonical or authority promotion.

## 1. Independent Expected-Byte-Span Controls (`OC01–OC10`)

Receipt: `artifacts/receipts/INDEPENDENT-OFFSET-CONTROLS.json` (executed by `dv00a offset-controls` and unit test `offset_controls::tests::independent_offset_controls_all_pass`). Expected spans are computed directly from verbatim UTF-8 string literals via `str::find` and literal byte slices — completely independent of `canonicalize`, `tokenize`, and `fixtures::Builder`.
- **Result:** **10/10 PASS** (`A0`, `A1`, and `A1_COMBINED` match every expected UTF-8 byte span, with valid char boundaries and zero cross-scan OOV state leakage).

## 2. Paired Positive/Negative Controls (`NC1–NC3`, V02)

Receipt: `artifacts/receipts/NEGATIVE-CONTROL-RECEIPT.json`.

| Kind | Documents | Positive Control (A0 / A1) | A0 Negative | A1 Negative (`P16`/`P64`/`P256`) | Expectation | Result |
|---|---:|---|---:|---|---|---|
| `NC1_embedded_surfaces` | 86 (+12 A1 pairs) | **86** / **16, 20, 22** | 0 | 0 / 0 / 0 | Matched unglued pairs activate (>0); glued `xq...zz` emits 0 | **PASS** |
| `NC2_lowercase_proper_names` | 67 (+4 A1 slot docs) | **67** / **6, 8, 8** | 0 | 0 / 0 / 0 | A0 capitalized positive >0 & lowercase 0; A1 lowercase slot positive >0 | **PASS** |
| `NC3_out_of_vocabulary` | 2 (+4 A1 OOV-slot docs) | **0** / **6, 8, 8** | 0 | 0 / 0 / 0 | A1 OOV-slot positive >0 (`Vocab` overlay); missing-anchor OOV 0 | **PASS** |

- **NC1:** 12 paired patterns per inventory balanced across `rare`, `concentrated`, and `common` groups every activated (`> 0`) before gluing, then yielded `0` when glued.
- **NC2:** Capitalized surfaces emitted `67` A0 hits (`0` lowercase), while placing lowercase surfaces into active A1 pattern slots emitted `6 / 8 / 8` A1 candidates, confirming A1 does not gate on capitalization.
- **NC3:** Verified-OOV tokens (`qzvx`, `wkpjr`, `mrtyl`, `xyloz`) emitted `6 / 8 / 8` A1 candidates when placed inside active pattern slots (`A0 = 0`), while missing-anchor OOV sentences emitted `0` for both arms.

## 3. Planned 12 Failure-Mode Families (`FM01–FM12`)

| Family | Status in DV-00A.0/.1 | Accounting / Evidence |
|---|---|---|
| `FM01_novel_names` | `OUT_OF_SCOPE` | Requires corpus-native discovery/typing (`A2–A4`); slot grammar exercised structurally in `F05`/`F07`. |
| `FM02_polysemy` | `OUT_OF_SCOPE` | Requires contextual sense induction (`A2–A5`). |
| `FM03_homonyms_ambiguous_aliases` | `EXERCISED_PARTIAL` | Equal-authority ambiguity exercised in `F08`, `OC10`, and `A0` Shortrun (`136` ambiguous hits). |
| `FM04_mixed_domain` | `OUT_OF_SCOPE` | Requires cross-domain contextual signatures (`A3–A5`). |
| `FM05_case_variation` | `EXERCISED` | Exercised in `F07`, `OC08`, and `NC2`. |
| `FM06_boundaries_and_offsets` | `EXERCISED` | Exercised in `F01–F04`, `OC01–OC05`, and `NC1`. |
| `FM07_singleton_entities` | `OUT_OF_SCOPE` | Requires statistical/contextual singleton abstention (`A2–A5`). |
| `FM08_ordinary_slot_fillers` | `EXERCISED_PARTIAL` | Slot-filler capture exercised in `F10–F12`; nonentity discrimination deferred to `A2–A5`. |
| `FM09_wrong_seed` | `OUT_OF_SCOPE` | Requires provenance-tracked seed invalidation/retraction (`DV-00B/00C`). |
| `FM10_duplicate_and_cycles` | `OUT_OF_SCOPE` | Evidence DAG cycle/duplicate dedup deferred to `DV-00C`; duplicate entries exercised in `F08`. |
| `FM11_context_shift` | `OUT_OF_SCOPE` | Requires contextual prototype drift handling (`A3–A5`). |
| `FM12_revision_and_order` | `EXERCISED_PARTIAL` | Deterministic scan-order invariance exercised in `F09`; mutable-ledger revision/retraction deferred to `DV-00C`. |

## 4. Preserved Superseded & Failed Runs (Never Overwritten)

1. `artifacts/superseded/receipts-prior-2026-12-05-0605/`: 12 early receipts predating `alex.rs`, `harness.rs`, and `refmatch.rs` fixes.
2. `artifacts/smoke/a1-p64.jsonl`: Early smoke timing (`p50 = 6.0 ms`, `p95 = 7.3 ms`, `60–91%` CPU load); non-evidence.
3. `artifacts/superseded/receipts-pre-authoritative-2026-12-05/`: Pre-authoritative receipt bundle preserved before 18:17 regeneration.
4. `artifacts/superseded/receipts-prior-2026-12-05-1817/`: **First reported run** (`A1_SLOT_ONLY P64 p50 = 5.17 ms`, `p95 = 6.88 ms`, `43–83%` startup CPU load).
5. `artifacts/superseded/receipts-prior-2026-12-05-1828/`: **V01 closeout run** (`A1_SLOT_ONLY P64 p50 = 4.41 ms`, `p95 = 5.44 ms`, `27.8–48.3%` before/after CPU load; registered as `dv-00a-v01-final:a001`).

## 5. V02 Authoritative Closeout Run (`2026-12-05 18:52`, frozen exe `8c78035e...`)

- **G0:** PASS (`27/27` tests, `clippy -D warnings` clean, `fmt --check` clean, `10/10` `OC01–OC10`, `0` R05 hit-by-hit mismatches, `0` matcher-parity mismatches, `3/3` paired `NC1–NC3`).
- **G1 (`PROVISIONAL_PARTIAL_ISOLATION`):** `A1_SLOT_ONLY P64` `p50 = 4.32 ms`, `p95 = 5.11 ms`; `A1_COMBINED P64` `p50 = 5.52 ms`, `p95 = 6.54 ms`. Continuous `GetSystemTimes` across 30 child windows recorded `28.47–75.00%` CPU (`36.81%` median); host remained shared with desktop daemons, so the run is preserved honestly as `PROVISIONAL_PARTIAL_ISOLATION`.
