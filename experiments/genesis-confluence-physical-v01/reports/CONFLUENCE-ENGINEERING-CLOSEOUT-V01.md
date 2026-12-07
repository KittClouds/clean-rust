# CONFLUENCE-ENGINEERING-CLOSEOUT-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`  
**Campaign:** `GENESIS · THE CONFLUENCE — Frozen GENESIS · Physical Edition V01`  
**Engineering authority:** Kammi  
**Recommended Terminal Disposition:** **`CONFLUENCE_PHYSICAL_RELEASE_CANDIDATE`** *(ready for Independent Engineering Scientist review and owner decision; not deployed to production)*  
**Date:** `2026-12-06`

---

## Executive Summary

Confluence Physical Edition V01 consolidates GENESIS around the isolated Assayer Return successor inside a clean, self-contained Rust workspace (`C:\code land\clean-rust\experiments\genesis-confluence-physical-v01`) integrated in-process against Memory Ascent's 5-table SQLite substrate (`commit_log`, `payload`, `resource`, `revision`, `relation`). All three progressive technical milestones were completed and empirically verified:
1. **`GENESIS-PHYSICAL-PREVIEW-V01` (CF-02):** Full 12-step vertical slice on `P0 · VELOCITY` + `GNRF v1` over Memory Ascent SQLite DB (`source_index_build_count == 0`).
2. **`GENESIS-PHYSICAL-CANDIDATE-V01` (CF-03/04):** 35,600 golden verification checks (`0` mismatches across `P0` v1/v2 and `P1 · SLIPSTREAM` W=256/2048/16384), plus actual `SCALE100K` `GNRF v1` (`282,103,911 B`) & `GNRF v2` (`148,063,221 B`) regeneration byte-identical to Casting pins, 14/14 targeted `SCALE100K` malformed controls, and exact decoded-state limit measurement (`624,362,538 B` / `595.44 MiB`).
3. **`GENESIS-PHYSICAL-RELEASE-CANDIDATE-V01` (CF-05/06):** All 13 Memory Ascent lifecycle controls (including live OS abort recovery), §15 permission enforcement, and 4 matched host trial workloads (`longprose`, `scale4k`, `scale10k`, `scale100k`) showing 100% score-bit parity with `Frozen GENESIS` (`genesis-standalone-v01`), **1.5×–4.2× faster activation**, **sub-150 µs p99 SQLite `resolve_slice`**, and **1.75× faster 100K query latency under `P1 · SLIPSTREAM W=2048`**.

---

## Answers to the 18 Required Closeout Questions (§29)

1. **What exact common source revision is Physical Edition V01 built on, and how was the Slipstream lineage question handled?**  
   Copied 50/50 byte-identically from `experiments/genesis-foundry-i-b-assayer-return-20261205-v01/workspace` (`CONFLUENCE-PROTECTED-SOURCE-RECEIPT-V01.json`). Per Owner Adjudication §5, `ASSAYER-LINEAGE-RECEIPT-V01.json`'s verified file-level parent correspondence (`9/9` modified parent hashes, `48` Slipstream files, matching `Cargo.lock`) was accepted while preserving the unrecovered `2e32d069...` inventory document and `R-2` historical report edits as append-only discrepancy notes (`CONFLUENCE-SOURCE-INHERITANCE-V01.md`).

2. **Did any protected predecessor workspace, Memory Ascent store, or excluded component change?**  
   No. Cryptographic SHA-256 re-verification of all 13 reference pins (Assayer, Casting `scale100k-v1/v2`, Slipstream manifest, `memory-ascent-bc1-02`, MONOLITH `source-convergence`, `genesis-standalone-v01`) returned **13/13 matched, 0 mismatches**.

3. **What is the frozen native interface (`Build`, `Activate`, `Acquire`, `Resolve`, `Describe`) and three-tier identity contract?**  
   Defined in `CONFLUENCE-NATIVE-CONTRACT-V01.md` and `CONFLUENCE-GENERATION-IDENTITY-CONTRACT-V01.md`, preserving RF0102/RF03-04 APIs while adding `build_with_options`, `encode_compiled_v1_bytes`, `encode_compiled_v2_bytes`, `open_compiled_with_options`, `workspace_for`, `search_authorized`, and `describe`, strictly separating Tier 1 (`generation_sha256`), Tier 2 (`artifact_sha256`), and Tier 3 (ephemeral `ActivatedGeneration`).

4. **Which physical profiles are supported in V01, and why were unsupported combinations omitted or deferred?**  
   Closed registry supports `P0 · VELOCITY` (mandatory default: Scrooge C0 compacted raw dense) and `P1 · SLIPSTREAM` (`W=256, 2048, 16384` opt-in). `P2 · FEATHERWEIGHT` (`A1-P + CT1 / CV3`) was **formally deferred** (§12.3): although isolated `Alchemist A1-P` tests passed (`68/68`), `CT1` requires compile-time `DensePosting` struct changes across kernel loops and Convergence `CV3` degrades SCALE100K latency by +53.4% p50 / +105.7% p99 with unverified `CV-03` rescue.

5. **Does Physical Edition V01 produce bit-for-bit identical logical outcomes across all supported profiles, formats, and the Frozen GENESIS incumbent?**  
   Yes. Verified across 35,600 golden checks (`5 × 7,120`, `mismatches: 0`), `confluence_profiles` tests, `SCALE100K` 4-way digest (`b14f2b8e...`), and all 4 matched host trials against `Frozen GENESIS` (`acc11a5f...`, `a431e153...`, `6c1137a7...`, `47b5f2ce...`).

6. **Is `GNRF v2` qualified on the actual Confluence codebase, and does `GNRF v1` remain intact as a fallback?**  
   Yes. Both `GNRF v1` (`282,103,911 B`, `d18490bd...`) and `GNRF v2` (`148,063,221 B`, `48a69520...`) were regenerated from Confluence V01 at `SCALE100K` byte-identically to Casting pins and reopened without source builds.

7. **What actual host-admission limits, byte thresholds, and malformed-input controls hold in the integrated codebase?**  
   Empirical binary search proved `SCALE100K v2` requires **`624,362,538` bytes (`595.44 MiB`)** cumulative `DecodeBudget` (`512 MiB` rejects cleanly) and `max_records > 1,000,000` (set to `64M` for 100K). `threshold - 1` (`624,362,537 B`) and 14/14 targeted `SCALE100K` malformed/rehashed controls rejected fail-closed (`CONFLUENCE-VESSEL-SCALE100K-RECEIPT-V01.json`).

8. **How does GENESIS integrate into Memory Ascent's five-table store without breaking BC1 identity invariants?**  
   `crates/memory-ascent-adapter` persists source payloads (`text/utf-8`), population snapshots (`POPULATION_FORMAT_ID` for `<= 4096` docs; `CONFLUENCE_POPULATION_FORMAT_ID` for `> 4096`), GNRF v1/v2 representation payloads (`Payload`), `GenerationPassportV1` JSON (`Revision`), `ActivePointerRecord`, and typed `DependsOn`/`Supersedes` `Relation`s strictly inside Memory Ascent's 5 tables, preserving equal-content distinct `resource_id`/`doc_id` non-aliasing.

9. **What happens during concurrent source updates, competing builds, interrupted publications, invalid states, retirement, and rollback?**  
   All 13 lifecycle controls (§14.6) passed (`lifecycle_controls.rs` with `ma-crash-helper` abort test): competing or concurrent stale head updates fail CAS (`StaleReadSet`), SQLite abort before `COMMIT` leaves clean `integrity_check`, source/membership updates classify old generations `STALE` (`RequireCurrent` refuses, `AllowHistorical` serves pinned bytes), corrupt/unlinked generations classify `INVALID`, retirement sets pointer `Retired` without deleting history, and rollback validates target currentness.

10. **How are host source permissions enforced at resolution time and, where required, prior to candidate exposure?**  
    `resolve_source_slice` performs binding + UTF-8 + full BLAKE3 + two-phase `SourcePermissionGate` verification (refusing `PermissionDenied` and mid-flight `PermissionRevoked`). `NativeIndex::search_authorized` / `ActivatedGeneration::acquire_authorized` checks `may_read` prior to exposing candidate `doc_id`/`resource_id`/`score_bits`, tracking `unauthorized_excluded_count` explicitly.

11. **Does the adapter avoid duplicate full-source text persistence and repeated whole-artifact hashing per query?**  
    Yes. Verified in `preview_vertical_slice`: GNRF v1/v2 payloads contain no duplicated raw source UTF-8 strings, and whole-artifact SHA-256 verification executes once during `activate_generation`, zero times per query.

12. **What are the measured cold and warm latencies for construction, persistence, activation, acquisition, resolution, replacement, and coexistence?**  
    Recorded in `CONFLUENCE-HOST-ECONOMICS-ATLAS-V01.md`: e.g., on `longprose`, cold SQLite activation `11.26 ms` (vs Frozen `41.92 ms`), warm `9.98 ms`, `P0` acquire `0.129/0.359/0.431 ms`, SQLite `resolve_slice` `41.7/73.9/90.2 µs`; on `scale100k`, cold SQLite activation `3.22 s` (vs Frozen `4.91 s`), `P1_SLIPSTREAM_W2048` acquire `3.41/5.36/5.64 ms` (vs Frozen `5.96/8.81/9.40 ms`), SQLite `resolve_slice` `82.8/139.7/190.4 µs`.

13. **What is the measured memory envelope (`M_organ`, `M_workspace`, peak construction/activation, coexistence) against Frozen GENESIS?**  
    `SCALE100K` compacted `organ_heap_anatomy` retains `138.39 MiB` data in `139.00 MiB` capacity (`0.44%` slack). Cold SQLite activation process private bytes reached `665 MiB` (transient decode buffers ~595 MiB before compaction + SQLite cache) vs Frozen `209 MiB`, and `G1+G2` coexistence reached `1,248 MiB` private bytes.

14. **Under what workloads and host resource constraints does Physical Edition V01 outperform or trail Frozen GENESIS?**  
    Outperforms across **all 4 workloads** on activation latency (`1.4×–4.2×` faster) and outperforms at `100K` query tail under `P1_SLIPSTREAM_W2048` (`1.75×` faster p50, `1.67×` p99). Trails Frozen GENESIS on compact persistent byte count for short 64-token synthetic docs (`GNRF v2` `146 MB` pre-indexed vs `GENIDX01` `44 MB` source bundle) and on transient heap commit during owned 100K activation (`665 MiB` vs `209 MiB`).

15. **Are there any silent fallbacks, diagnostic contaminants, unmeasured assumptions, or non-deterministic paths remaining?**  
    No silent fallbacks across formats, profiles, stale heads, or permission denials. Diagnostic features (`refinery_diagnostics`) are excluded from default builds (`source_index_build_count()` returns 0 cleanly when diagnostics are off). Note `CONFLUENCE-HOST-ECONOMICS-ATLAS-V01.md` explicitly avoids unmeasured 5 GiB process-group or reboot cold-cache claims.

16. **Which regressions, residual gaps, or deferred capabilities remain outside V01 scope?**  
    `P2 · FEATHERWEIGHT`, `BC1-02`'s hard `4096` `validate_population` cap (handled cleanly via `CONFLUENCE_POPULATION_FORMAT_ID` without altering `bc1-02`), owned transient commit on 100K, single-workstation Windows x86-64 scope, plus deferred §25 features (`CF-R1..CF-R5`).

17. **What are the exact build/test/reproduction commands and release artifacts?**  
    Captured in `scripts/Verify-ConfluenceRelease.ps1` and `release/CONFLUENCE-RELEASE-MANIFEST-V01.json`: `cargo test --workspace --jobs 4`, `cargo test -p memory-ascent-adapter --features test-fault-injection --jobs 4`, `genesis-refinery-golden.exe verify ...`, `vessel_qualify.exe`, and `host-trial` comparators.

18. **What terminal disposition is honestly supported, and what owner/reviewer action comes next?**  
    **`CONFLUENCE_PHYSICAL_RELEASE_CANDIDATE`** — ready for **Independent Engineering Scientist** review and **Owner go/no-go decision** on optional staging inside Memory Ascent (with explicit owner awareness of the `~750 MiB` single / `~1.4 GiB` rolling RAM headroom requirement at 100K scale and deferral of `P2 · FEATHERWEIGHT`).
