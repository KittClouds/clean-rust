# CONFLUENCE-NEGATIVE-AND-RESIDUAL-LEDGER-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`  
**Flight:** `CF-07 · The Freeze`  
**Date:** `2026-12-06`

---

## 1. Inherited Discrepancies & Residuals (Preserved Explicitly)

| ID | Origin | Description & Disposition in Confluence V01 |
|---|---|---|
| `R-LIN-INV` | Assayer / Casting / Slipstream | Missing original Slipstream delta-inventory doc (`2e32d0699072e00930258047aacd514726de807d749169ee42fbdc9e67cb4f6b`). Formally adjudicated in §5 using verified file-level hash correspondence (`ASSAYER-LINEAGE-RECEIPT-V01.json`); missing doc preserved as unrecovered discrepancy note. |
| `R-2` | Assayer / Casting | Two historical Casting reports updated post-manifest (`CASTING-ADMISSION-AND-INTEGRITY-CONTRACT-V01.md`, `CASTING-MALFORMED-ARTIFACT-CONTROLS-V01.md`); preserved in append-only lineage ledger without altering protected Casting artifacts. |
| `R-MORPH` | Assayer `CR-04A` | Morph lexical channel (`m04_morph_quality`) is empty across all 5 supported logical configurations (`morph == 0`) because no constructor assigns it; documented as unreachable. |
| `R-LINT-98` | Polish / Slipstream / Assayer | Pre-existing clippy/lint baseline warnings (`98` historical / `30` Assayer) not treated as blocking; zero compiler errors in default or release builds. |

---

## 2. Newly Resolved Assayer Open Items

- **`R-SCALE-REGEN` (RESOLVED):** Confluence V01 regenerated `SCALE100K` (`seed-102`, SHA-256 `76e1c56f...`) in both `GNRF v1` (`282,103,911 B`, SHA-256 `d18490bd...`) and `GNRF v2` (`148,063,221 B`, SHA-256 `48a69520...`) byte-identical to Casting pins (`CONFLUENCE-VESSEL-SCALE100K-RECEIPT-V01.json`).
- **`R-4` SCALE100K Controls (RESOLVED):** 14/14 targeted malformed, truncated, identity-mismatched, record-count-mismatched, and rehashed header/section controls executed and rejected fail-closed directly on `SCALE100K v2`.
- **`R-16` / `G3` 512 MiB Threshold (RESOLVED & DOCUMENTED):** Binary search measured `SCALE100K v2`'s exact cumulative `DecodeBudget` threshold at **`624,362,538` bytes (`595.44 MiB`)**; **`512 MiB` rejects `SCALE100K v2`**.

---

## 3. Confluence V01 Open Residuals & Scope Boundaries

| ID | Item | Observed Impact & Scope Statement |
|---|---|---|
| `CF-R1` | **`P2 · FEATHERWEIGHT` Deferred** | `Alchemist A1-P` + `Cartographer CT1` (`CV3`) requires compile-time `DensePosting` struct edits across kernel indexing and loses +53.4% p50 / +105.7% p99 latency on SCALE100K with uncompiled rescue `CV-03`. Deferred from V01 release per §12.3. |
| `CF-R2` | **`BC1-02` `MAX_MAPPINGS = 4096`** | Protected parent `memory-ascent-bc1-02` `validate_population` rejects `> 4096` members. Adapter preserves `POPULATION_FORMAT_ID` for `<= 4096` and uses `CONFLUENCE_POPULATION_FORMAT_ID` within the same 5 tables for `> 4096` corpora (`10K`, `100K`). |
| `CF-R3` | **100K Transient Private Memory Peak & SQLite Write Latency** | Opening owned `146 MB` GNRF v2 hits `~665 MiB` private bytes after cold activation (`~1.25 GiB` during `G1+G2` coexistence) vs Frozen's `~222 MiB` private commit; 100K row-by-row SQLite `ingest` + `publish_cas` takes `~30.2 s` total. Offline indexing/replacement recommended for 100K scale; host requires `>= 750 MiB` (`>= 1.4 GiB` rolling) headroom. |
| `CF-R4` | **OS Page-Cache & Windows x86-64 Envelope** | Benchmarks measured on single Windows 11/10 x86-64 workstation without OS reboot cold-cache drops or Linux verification. |
| `CF-R5` | **Explicitly Deferred Mechanisms (§25)** | Chrysalis mutable dict, FST/Lexicon, Dynamic Aho-Corasick, Living Image mmap serving engine, adaptive routing, ATLAS 1M persistence, distributed execution, privileged PMU counters, production GC/power-loss qualification, Camps V–VII. |
