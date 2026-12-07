# CONFLUENCE-PHYSICAL-PROFILE-MATRIX-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`  
**Flight:** `CF-03 · The Physical Profiles`  
**Date:** `2026-12-06`

---

## 1. Qualified Supported Profile Matrix (Closed Registry)

Confluence Physical Edition V01 exposes physical selection through a closed `PhysicalProfileId` enum without Cartesian combinatorics or per-posting dynamic dispatch:

| Profile ID | Display Name | Representation | Execution Engine | Format Compatibility | Status |
|---|---|---|---|---|---|
| `P0Velocity` (`"p0.velocity/v1"`) | **`P0 · VELOCITY`** | Scrooge C0 exact-capacity compacted raw postings, raw impacts, IDX-P1 span positions | Dense resident `NativeWorkspace` (reusable W1-H / O1) | `GNRF v1`, `GNRF v2` | **Qualified Default** |
| `P1SlipstreamW256` (`"p1.slipstream.w256/v1"`) | **`P1 · SLIPSTREAM` (W=256)** | Scrooge C0 compacted raw dense | Slipstream window-local scratch (`window_docs = 256`) | `GNRF v1`, `GNRF v2` | **Qualified Opt-In** |
| `P1SlipstreamW2048` (`"p1.slipstream.w2048/v1"`) | **`P1 · SLIPSTREAM` (W=2048)** | Scrooge C0 compacted raw dense | Slipstream window-local scratch (`window_docs = 2048`) | `GNRF v1`, `GNRF v2` | **Qualified Opt-In** |
| `P1SlipstreamW16384` (`"p1.slipstream.w16384/v1"`) | **`P1 · SLIPSTREAM` (W=16384)** | Scrooge C0 compacted raw dense | Slipstream window-local scratch (`window_docs = 16384`) | `GNRF v1`, `GNRF v2` | **Qualified Opt-In** |
| `P2 · FEATHERWEIGHT` | **`P2 · FEATHERWEIGHT`** (`A1-P + CT1 / CV3`) | Compacted bit-packed impacts + Elias-Fano doc IDs | Dense traversal | Not wired into default binary | **Deferred / Scope-Limited for V01** |

---

## 2. Verification Evidence Executed in Confluence Workspace

1. **Frozen 7,120-check Golden Suite (`genesis-refinery-golden.exe verify`, release build, all 5 logical configurations `GEN`, `GEN-ACQ-v01`, `GEN-ACQ-v01.1`, `GEN-ACQ-v02`, `GEN-ACQ-v02+META`):**
   - `P0 · VELOCITY` over `GNRF v1`: **7,120 checked, 0 mismatches**
   - `P0 · VELOCITY` over `GNRF v2`: **7,120 checked, 0 mismatches**
   - `P1 · SLIPSTREAM` (`W=256`) over `GNRF v2`: **7,120 checked, 0 mismatches**
   - `P1 · SLIPSTREAM` (`W=2048`) over `GNRF v2`: **7,120 checked, 0 mismatches**
   - `P1 · SLIPSTREAM` (`W=16384`) over `GNRF v2`: **7,120 checked, 0 mismatches**
   - **Total across matrix:** 35,600 checks, 0 mismatches (`0`).
2. **Profile Matrix & Refusal Integration Suite (`tests/confluence_profiles.rs`):**
   - Confirmed exact `f64::to_bits` scores and hit ordering match across uncompacted build, Scrooge C0 compacted build, GNRF v1 reopen, GNRF v2 reopen, `P0`, and `P1` (`W=256`, `2048`, `16384`).
   - Confirmed Scrooge C0 compaction (`compact_exact_capacities`) preserves **byte-identical** GNRF v1 and GNRF v2 output digests while eliminating allocation capacity slack.
   - Confirmed fail-closed refusals for unknown profile strings, `P1_SLIPSTREAM` with `candidate_limit > window_docs` (`SlipstreamPoolExceedsConfiguredCap` / `SlipstreamPoolExceedsWindow`) with clean subsequent workspace reuse, V3 entropy on `IDX-P1` (`EntropyArmUnsupported`), and `W1-E` snapshot persistence refusal.
3. **Isolated `Alchemist A1-P` Check & `P2 · FEATHERWEIGHT` Decision (§12.3):**
   - Verified `cargo test -p genesis-core --features refinery_a1p --lib` passed (`68 passed; 0 failed`), establishing clean `A1-P` bit-palette compilation in isolation.
   - Inspected `camp-iv-monolith-convergence-20261205/source-convergence/src/{direct_runtime.rs, doc_id_ef.rs, impact_codec.rs}` and `CV-SCIENTIFIC-CLOSEOUT-V01.md` (`art_2d500ee1a93f0f4b`):
     - Combined `CV3` (`A1-P + CT1`) changes `DensePosting` layout via compile-time `#[cfg(feature = "ct1_ef")]` across kernel indexing and serialization (`refinery_snapshot.rs`), adds +24.33 MB construction-peak interaction, and degrades SCALE100K latency by **+53.4% at p50 (`8.169 ms` vs `5.326 ms`) and +105.7% at p99 (`27.830 ms` vs `13.533 ms`)** with its `CV-03` bounded-pair rescue uncompiled/unverified.
     - Per §12.3 ("If `FEATHERWEIGHT` has unresolved format coupling or unfavorable economics, defer or scope-limit it explicitly rather than delaying `GENESIS-PHYSICAL-PREVIEW-V01` or `GENESIS-PHYSICAL-CANDIDATE-V01`"), `P2 · FEATHERWEIGHT` is **formally deferred** from Confluence Physical Edition V01 release scope.
