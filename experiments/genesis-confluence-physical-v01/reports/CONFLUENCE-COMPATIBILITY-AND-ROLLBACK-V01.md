# CONFLUENCE-COMPATIBILITY-AND-ROLLBACK-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`  
**Flight:** `CF-07 · The Freeze`  
**Date:** `2026-12-06`

---

## 1. Compatibility Matrix

1. **Logical Configuration Equivalence:** All 5 frozen/acquisition configurations (`genesis.w1h.idx-p1.gen/v1`, `gen-acq-v01/v1`, `gen-acq-v01-1/v1`, `gen-acq-v02/v1`, `gen-acq-v02-meta/v1`) produce bit-for-bit identical `f64::to_bits` scores, ordering, menus, and packed outputs across Frozen GENESIS (`genesis-standalone-v01`), `P0 · VELOCITY`, and `P1 · SLIPSTREAM` (`W = 256, 2048, 16384`).
2. **Persistence Format Compatibility:**
   - `GNRF v1` (`GNRF0001`, 156B header, SHA-256 + BLAKE3): byte-identical at small golden and `SCALE100K` (`282,103,911 B`, `d18490bd...`). Retained as known reliable fallback.
   - `GNRF v2` (`GNRF0002`, 40B header + 2×72B directory): byte-identical at golden and `SCALE100K` (`148,063,221 B`, `48a69520...`).
   - `W1-E` snapshots remain unsupported across GNRF v1/v2 and refuse explicitly.
3. **Memory Ascent Schema Compatibility:**
   - Uses existing 5-table schema (`commit_log`, `payload`, `resource`, `revision`, `relation`) unmodified.
   - Populations with `<= 4096` members preserve `memory-ascent-bc1` `POPULATION_FORMAT_ID` (`application/vnd.memory-ascent.population-snapshot.v1+json`) validated by `validate_population`.
   - Populations `> 4096` members use `CONFLUENCE_POPULATION_FORMAT_ID` (`application/vnd.memory-ascent.confluence-population.v1+json`) inside the same 5 tables cleanly without touching `memory-ascent-bc1-02`.

---

## 2. Format & Generation Rollback Procedure

1. **Same-Generation Format Fallback (`GNRF v2 -> GNRF v1`):**
   - Logical `generation_sha256` is format-neutral. Host publishes a new `representation` revision formatted as `GNRF v1` referencing the exact same `population` and `source_heads` via CAS.
2. **Generation Pointer Rollback (`gen(k) -> gen(k-1)`):**
   - Because retirement and replacement never delete historical `revision`/`payload`/`passport` rows, `rollback_active_generation` atomically CAS-switches `active_resource_id` back to a previously verified `generation: RevisionRef`.
   - Rollback checks `inspect_generation`: if any tracked source/population moved, `allow_historical_target = false` refuses rollback unless the host explicitly permits historical serving (`allow_historical_target = true`).
3. **Full Incumbent Fallback (`Confluence -> Frozen GENESIS`):**
   - Because `genesis-standalone-v01` was left completely unmodified and source revisions reside in standard UTF-8 `text/utf-8` Memory Ascent revisions, Memory Ascent can revert cleanly to `Frozen GENESIS` source construction (`Index::from_owned_passages` / `write_artifact`) with zero data migration needed.
