# PH-05 · Confluence Qualification Report

**Campaign:** `pharos-ph05-confluence-v01` (`PHAROS-PH05-CONFLUENCE-V01`)  
**Disposition:** **`PHAROS_PH05_CONFLUENCE_COMPLETE_SCOPED`** (Proposed Experimental Evidence — Not Production Promoted)  
**Research Anchors:** [`note_4f6e0c16257845e4`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/PH05-FROZEN-CONTRACT-V01.md), `note_4b80857704b04d0d`

---

## 1. Executive Summary

PH-05 implemented and qualified **Pharos Confluence** (`pharos-confluence` crate, `ph05-numerical-worker` companion isolation bridge, and `ph05-screen` benchmark harness) across live isolated **BC1-03** (`04e983a7fe989b36f9fc3117d77bfcbd68e9ce24`), **Pharos Three Eyes + Identity Conservation** (`250` identities in screen / `147` total offline workspace tests passing), **GENESIS LexicalLayer**, **Memory Ascent Graph** (`MaProvider` / `walk`), and **First Breath NativeVectorOrgan** (`blake3 =1.8.2` isolated via synchronous stdio frames with zero edits to any protected repository directory).

Three genuine integration bugs were caught during PH-05 verification and repaired before final receipts:
1. GENESIS lexical hints could leak a permission-denied resource identifier into downstream graph seeding (`circuit_genesis_to_pharos` now enforces `BeforeRead` currentness & access checks before recording hints).
2. `NativeVectorOrgan` `validate_depth` rejected scheduler budget defaults when active generation row count was smaller than `depth` (`active_rows` bounds check added on `NumericalWorkerSession::activate` and clamped cleanly in `circuit_numerical_and_pharos_qualify`).
3. `ConfluenceEnvironment::revalidate_resource_currentness` previously checked `lexicon`/`generation` mutual consistency without re-verifying against pinned environment digests (`pharos_generation_digest`, `pharos_canonical_seal`, `pharos_profile_digest`, and `authority_pins` checks added under `RequireCurrent`).

---

## 2. Scientific Hypotheses & Honest Dispositions (H1–H6)

| Hypothesis | Verdict | Observed Evidence & Scope Caveats |
|---|---|---|
| **H1 · Complementarity** | `SUPPORTED_WITHIN_SCOPE` | Against pre-frozen 5-doc compound bank (`PH05-COMPARATIVE-RESULTS-V01.json`): `ArmD_SelectiveTyped` recovers **1.00 recall (5/5), 1.00 precision** vs `ArmA_Genesis` **0.20 (1/5)**, `ArmA_PharosReverse` **0.40 (2/5)**, and `ArmA_FirstBreath` **0.40 (2/5)**. Verified also across cross-domain narrative + IEEE-802.1Q-2022 Annex C excerpts. |
| **H2 · Computational Conservation** | `SUPPORTED_WITHIN_SCOPE` *(with explicit compound caveat)* | **Strongly supported for selective narrow routing & batching:** direct exact queries bypass GENESIS/Graph/First Breath completely (1 invocation vs 10; **106.3 µs** vs **15.1 ms**); batched 8-ID reverse reduces reads from **504 → 63** (**441 reads & 36,617 B saved**, **7.08× faster**). **Honest null/tie on full all-obligations compound requests:** when every obligation is requested simultaneously, `ArmD_SelectiveTyped` (15.11 ms median, 71 reads), `ArmB_IndependentUnion` (15.41 ms, 71 reads), `ArmC_FixedSequential` (15.08 ms, 71 reads), and `ArmE_EqualInfoUnified` (14.27 ms, 71 reads) all invoke all 6 organ lanes (~7 ms spent in synchronous worker IPC). |
| **H3 · Compositional Capability** | `SUPPORTED_WITHIN_SCOPE` | Any single `Arm A` organ fails to compose alias + structural/approx + multi-hop registered graph + identity-free numerical neighbor witnesses; `Arm D` and `Arm E` satisfy `CompoundComposition` (`1.00` recall, full pairwise `CoordinateRelation` & provenance DAGs; `ArmD_ShamShuffledHints` also preserves `1.00` recall). |
| **H4 · Direct-Path Preservation** | `SUPPORTED_WITHIN_SCOPE` | `RegisteredIdentity` fast path executes in **1** organ invocation (`PharosExact`), `0` GENESIS/Graph/First Breath/Structural/Approx calls, **106.3 µs** warm median vs **55.25 µs** standalone Pharos (+**51.05 µs** envelope check). |
| **H5 · Integrity Conservation** | `SUPPORTED_WITHIN_SCOPE` | All **20/20** Sec 42 controls pass; `independent_oracle` shows **0** disagreements across surface matcher, registered BFS (with honest `Incomplete` boundary truncation), and 36-cell interval geometry; `EphemeralOccurrenceCache` hits (**1** hit, **528 B**) and `invalidate_for_lexical_change()` (**1** invalidation) cleanly recover previously-empty `doc://delayed-empty` while old `env1` refuses stale `RequireCurrent` reads. |
| **H6 · Bounded Resource Composition** | `SUPPORTED_WITHIN_SCOPE` *(independent Win32 processes)* | Full 7-case release screen finishes in **3.608 s / 900.0 s** ceiling (**0.401%**). Peak working set: host **11,632,640 B** + worker **8,196,096 B** = **19,828,736 B (~18.9 MiB)**, inside the **256 MiB** (`268,435,456 B`) reference ceiling (measured across two separate Win32 OS processes independently of standalone `bc1-03-numerical-gateway` Job enforcement). |

---

## 3. Terminal Verification Summary

- **Formatting & Lints:** `cargo fmt --check` = 0; `cargo clippy --all-targets --offline -- -D warnings` = 0 across `pharos-confluence`, `pharos-lexicon`, `dragonfly-nfa`, `dragonfly-lev`, `dragonfly-lev-chrysalis`, `ph05-screen`, and `worker-fb`.
- **Offline Tests:** `147 passed, 0 failed, 0 ignored` across `workspace` (`pharos_lexicon`: 82, `dragonfly_nfa`: 28, `dragonfly_lev`: 22, `dragonfly_lev_chrysalis`: 11, `pharos_confluence`: 4 binaries including 20 Sec 42 controls, Arms A–E, and differential oracle).
- **Consumer Demo:** `ph05_confluence_demo` passed all 14 steps.
- **Protected Diff:** 0 changed files across `rust/`, PH-01..PH-04, `memory-ascent-bc1-02*`, `memory-ascent-bc1-03*`, and `memory-ascent-ii-02d*`.

---

## 4. Handoff Notes for PH-06 / Future Work

1. Unifying `blake3` dependency pinning across `dragonfly-chrysalis` (`=1.8.9`) and `memory-ascent-vector` (`=1.8.2`) under an explicit protected-crate upgrade campaign would allow optional in-process linkage and eliminate the ~7 ms Win32 pipe roundtrip (`C_transfer`).
2. Discovery Virus lane remains cleanly omitted (`DiscoveryVirusLane::Omitted`) until a compatible BC1-03 interface leaves `HOLD`.
3. Selective budget savings on compound multi-organ plans when sub-obligations are already satisfied early (early termination rules under partial satisfaction) can be explored without altering complete-obligation soundness guarantees.
