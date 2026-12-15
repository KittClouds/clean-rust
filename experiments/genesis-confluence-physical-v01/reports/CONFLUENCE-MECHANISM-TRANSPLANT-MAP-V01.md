# CONFLUENCE-MECHANISM-TRANSPLANT-MAP-V01

**Directive:** `GENESIS-CONFLUENCE-PHYSICAL-V01`
**Flight:** `CF-00 · The Inheritance`
**Date:** `2026-12-06`

---

## 1. Purpose

Maps every mechanism inherited from Assayer Return, Refinery, Slipstream, MONOLITH, and Memory Ascent to its architectural role, target layer, qualification requirement, or explicit deferral in Confluence Physical Edition V01.

## 2. Mechanism Transplant Table

| Mechanism / Lineage | Provenance Source | Target Role in Confluence V01 | Status | Key Constraints & Separation Rules |
|---|---|---|---|---|
| **Frozen scoring & exact math** (`f64::to_bits`, W1-H, O1, IDX-P1, `GenEngine`) | `assayer/workspace/crates/genesis-core/src/kernel/*` | `genesis-core` core retrieval kernel (unchanged semantics across all profiles) | **Adopted (Mandatory Core)** | Preserve all supported configurations (`GEN`, `GEN-ACQ-v01`, `GEN-ACQ-v01.1-posthoc`, `GEN-ACQ-v02`, `GEN-ACQ-v02+META`); zero semantic drift. |
| **Scrooge C0 exact-capacity compaction** | `assayer/workspace/crates/genesis-core/src/native.rs` (`compact_exact_capacities`, feature-cleanly enabled) | Part of `P0 · VELOCITY` default representation build/restore | **Adopted (`P0 · VELOCITY`)** | Separate from binary wire framing; reduces post-build slack cleanly in normal builds without diagnostic counters. |
| **Raw dense execution + reusable `NativeWorkspace`** | `assayer/workspace/crates/genesis-core/src/native.rs`, `kernel/direct_runtime.rs` | `P0 · VELOCITY` mandatory default execution engine | **Adopted (`P0 · VELOCITY`)** | Caller-owned workspace, zero allocation across warm queries on pre-sized capacity. |
| **Slipstream window-local execution** | `assayer/workspace/crates/genesis-core/src/kernel/pipeline.rs`, `direct_runtime.rs` (`slipstream` feature) | `P1 · SLIPSTREAM` first optional profile | **Adopted (`P1 · SLIPSTREAM`, opt-in)** | Closed qualified window widths `[256, 2048, 16384]`; strict preflight refusal for unsupported modes/V3/competitive/pool>window. Dense C0 remains untouched default. |
| **GNRF v1 portable owned snapshot** | `assayer/workspace/crates/genesis-core/src/compiled_format.rs` | Reliable baseline persistence & known fallback | **Adopted (Baseline Fallback)** | Preserves whole-artifact SHA-256 + length-before-alloc (`open_compiled_bytes`). Supported configurations only. |
| **GNRF v2 portable section format** | `assayer/workspace/crates/genesis-core/src/compiled_format/v2.rs`, `native.rs` | Compact persistence format (`open_compiled_v2_bytes`, `write_compiled_v2`) | **Candidate Qualification in CF-04** | Must satisfy `CompiledAdmissionLimits`, exact metadata/state record cross-checks, and SCALE100K regeneration + targeted controls on actual successor code. |
| **Alchemist A1-P (Channel-global palette + bit codes)** | `assayer/.../impact_codec.rs` & `source-convergence/src/impact_codec.rs` | Component of `P2 · FEATHERWEIGHT` | **Conditional / Evaluation in CF-03** | Note latency penalty on SCALE100K (p50 +30.5% isolated; +53.4% combined in CV3). Promote only if cleanly selectable & beneficial; otherwise scope/defer cleanly. |
| **Cartographer CT1 (Elias-Fano document IDs) + CV3 composition** | `source-convergence/src/doc_id_ef.rs` | Component of `P2 · FEATHERWEIGHT` | **Conditional / Evaluation in CF-03** | Port from `source-convergence` only if coarse runtime selection preserves zero-regression in `P0`/`P1` and economics warrant; otherwise document deferral clearly (§12.3). |
| **Memory Ascent 5-table SQLite persistence** | `experiments/memory-ascent-bc1-02-20261204` (`schema.rs`, `store.rs`, `types.rs`) | Authoritative host persistence (`commit_log`, `payload`, `resource`, `revision`, `relation`) | **Adopted (Host Substrate)** | Accessed directly in-process via native Rust `memory-ascent-adapter` crate; never via BC1-03 stdio gateway for bulk index artifacts. |
| **Generation Passport & Validity State Machine** | `memory-ascent-bc1-02` (`generation.rs`) + `ii-02b` (`persistence.rs`) | Native GENESIS Generation Passport (`CURRENT`, `STALE`, `UNAVAILABLE`, `INVALID`) + CAS head pins | **Adopted (Host Lifecycle)** | Exact generation/population/source head pinning; explicit `AllowHistorical` vs `RequireCurrent`; retire without deleting. |
| **Native Contract & Host Permissions** | `native.rs` (`GenerationSpec`, `SourcePermissionGate`, `SourceRevisionProvider`, `CompiledQuery`, `SearchBudget`) | Evolves cleanly around `Build`, `Activate`, `Acquire`, `Resolve`, `Describe` + closed `PhysicalProfileId` | **Adopted (Core Seam)** | Two-phase permission check on resolution + candidate metadata filtering when required by confidentiality policy; zero silent leakage. |

## 3. Explicitly Deferred Mechanisms (§25)

The following mechanisms are out of scope for `GENESIS-CONFLUENCE-PHYSICAL-V01` and are NOT bundled:
- Chrysalis (mutable dict / arena), The Lexicon (FST), Dynamic Aho-Corasick
- Alex II, Discovery Virus, Living Image / direct mmap serving engine
- Full bounded staging / adaptive profile routing / full ATLAS 1M persistence
- Distributed execution, privileged hardware PMU counters, Neural Armor, Global Arena
- Scientific Camps V–VII, production GC / power-loss hardening
