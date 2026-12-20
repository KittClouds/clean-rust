# Looking Glass DB · a004

**Disposition:** the engineering gates pass on the pinned Odin build. Evidence is
`proposed / HOLD`; exact oracle parity does not establish scientific or product
qualification.

## What a004 adds

- `semantic_cow_bridge.odin` binds the real Bionic-Quant `Cow_Directory` to
  768D f32 rows, its TQ4 codec, a local Q8 outward-error sidecar, row residual
  norms, and 32D residual-atlas cells. Two-pass modified Gram-Schmidt builds
  the shared basis. Exact mode uses outward cell and Q8 bounds, then fetches
  exact CoW f32 rows for final ranking. The opt-in TQ4 lane is stamped
  `certified = false`.
- `lawvere_pathfinder.odin` supplies directed forward/undo edge costs,
  half-open tick windows, time-dependent shortest paths, conservative grouped
  semantic bounds, and relocation-history replay. The a009 243-to-162 quotient
  counterexample is rejected unless transition, undo-cost, and remaining-window
  classes are preserved.
- `bitemporal_boundary.odin` keeps continuation, viability, and directed cost
  as separate candidate coordinates. Confident untouched candidates settle in
  hot Stage 1; ambiguous or retraction-touched candidates call the verified
  Stage 2A reader and Stage 2B continuation path. Mixed-generation clocks and
  protected disclosures fail closed.

## A4-G1 through A4-G6

All **14/14 tests passed**, with bounds checks enabled, zero reported tracking
allocator leaks, and zero bad frees. The suite includes the seven inherited
a002/a003 tests and seven a004 gates.

| Gate | Result | Measured evidence |
| --- | --- | --- |
| **A4-G1 · Frozen inputs and inherited behavior** | **PASS** | Stage 2 lock `b2750cd360ab3041a5d4f0bbaf64f23a4ec488f782fe23d86e5dcada5e20e470`; 70 dependency entries, including 10 Bionic-Quant files, match before and after. a002 and a003 receipts and sidecars remain unchanged. Continuation compatibility adapter matches the frozen Stage 2B test oracle. |
| **A4-G2 · 768D CoW and residual atlas** | **PASS** | 1,024 structured 768D rows, 32D basis, 32 cells, 128 exact top-10 queries, zero mismatches, zero tested envelope/Q8 interval violations. Structured item skip exceeded 60%. Three Q8 checks cover exact cosines in `[0.995, 1.0]`. TQ4 fast mode reports uncertified. One-row CoW update widens its owning cell without rebuilding; historical envelope restoration passes. |
| **A4-G3 · Real H0-SCALE** | **PASS** | 5,040 spans and 24 judged query vectors per model; exact top-10 parity against exhaustive f32: **0 mismatches** for Gemma and Jina. Gemma: 337/768 groups skipped (**43.88%**); 118,458/120,960 items avoid exact f32 refinement (**97.93%**); 2,502 exact refinements (**2.08%** of 120,550 Q8-scored rows). Jina: 216/768 groups skipped (**28.13%**); 118,902/120,960 items avoid exact f32 refinement (**98.30%**); 2,058 exact refinements (**1.70%** of 120,720 Q8-scored rows). “Avoid exact refinement” includes cell-bound and Q8 row-bound rejections; Q8-scored rows may also be rejected before f32 access. |
| **A4-G4 · Directed Lawvere and vantage replay** | **PASS** | Forward and backward costs remain distinct; half-open expiry is unreachable. The a009 trap returns exact directed costs 5 and 6 rather than 14/unreachable. 33 vantage cuts across edge relocation replay the matching pre/post snapshots. Fused semantic-cell and directed-path top-10 matches exhaustive ranking. |
| **A4-G5 · Stage-1 to Cold-H escalation** | **PASS** | 1,000 observations and 50 retractions: 950 confident untouched candidates settled hot with **0 resolver reads**; 50 retraction-touched and one separate boundary candidate escalated (**51** total). Cold-H setup read 25,648 bytes and checked 7 chunk digests. The warmed candidate pass added **0 disk bytes and 0 digest checks**, with 53,652 verified-cache hits and 0 misses. All 50 retractions reconstituted; Q40 reports 0 warm allocations. Raw mixed-generation clocks were rejected. |
| **A4-G6 · Warm allocation and determinism gates** | **PASS** | 1,000 end-to-end fused semantic, directed-path, and bitemporal calls use caller-owned workspace: 0 warm heap allocations, 0 leaks, 0 bad frees. G: CLI ran twice with byte-identical receipt output; the C: linked smoke run matched. |

## Frozen dependency custody and build

The Stage 2 consumer lock is
`Orraea-Odin/mnemosyne-bc01/custody/STAGE2-FROZEN-LOCK-V01.json`, SHA-256
`b2750cd360ab3041a5d4f0bbaf64f23a4ec488f782fe23d86e5dcada5e20e470`.
The dependency-source baseline is SHA-256
`577541219d2f35fcb0335a2f36e375d40cc6d5572cfe24981ea3bfe3e224e740`.
The two earlier a002/a003 receipt files retain their pinned hashes.

`compat/mnemosyne-continuation.odin` remains because frozen Stage 2B does not
export the requested Rat128 selective-replay and Q40 prefix-reconstitution
procedures. `compat/hmm_interval.consumer-compat.odin` is a package-local,
compiler-compatibility copy used only by the target overlay; its frozen source
is pinned and unchanged. The G: overlay also excludes unrelated imported
fiber-space and dependency test-only sources that do not participate in this
consumer build. No sibling or frozen files were edited.

The a004 run compiled to `G:\looking-glass-db-a004-target` and smoke-tested
from `C:\looking-glass-db-a004-test`; its pinned inputs were checked before
and after that run. The current `build.ps1` belongs to a005 and writes its
separate receipt under `G:\looking-glass-db-a005-target`.

The deterministic receipt is
`G:\looking-glass-db-a004-target\LOOKING-GLASS-DB-A004-RECEIPT.json`.
Its hash is produced by the build and readback-verified against the adjacent
`.sha256` sidecar.

## Scope limits

The real H0-SCALE gate proves exact ranking parity with the exhaustive f32
oracle on this frozen DEV query set; it does not demonstrate judged-relevance
improvement over flat cosine. Skip rates vary by model and are reported as
measured. The Cold-H candidate workload is a pinned 1,000-observation fixture,
not a production corpus soak. The multi-facet graph and timing economy are not
qualified here. Scientific qualification remains **HOLD**.

## a005 · Slice 2 query engine

**Disposition:** engineering gates pass; evidence is `proposed / HOLD`.
This version composes the prior frozen a002–a004 consumers with a deterministic
symbolic gate, algebraic recursive readout, and CBWA-backed operational-rent
bridge. It does not promote scientific qualification or production use.

### Added modules

- `symbolic_conformal_gate.odin` provides separate support/opposition CSR
  channels, visible-edge filtering by causal cut and half-open validity tick,
  bounded one-to-two-hop traversal, and the declared finite-sample calibration
  plus Gear-1 bypass.
- `algebraic_rdr_readout.odin` implements the depth-balanced softmax readout,
  MMR pivot selection, continuation and Gram-Schmidt recovery, compensated
  summation, and deterministic Belnap ordering.
- `operational_rent_bridge.odin` routes shortcut proposals through CBWA's
  untrusted Servois intake and records acquisition, verification, use, savings,
  probe, and readmission costs in integer work units. Repeated-node and
  registry-cycle proposals are rejected before shortcut admission.
- `a005_runtime.odin` wires Gear 1, exact CoW semantic retrieval, directed
  Lawvere path search, caller-owned RDR scratch, symbolic opposition, and
  Belnap labels through one query entry point. A certified high-completeness
  Gear-1 return exits before semantic/path/RDR work.
- `a005_test.odin` adds six A5 gate tests. The inherited 14 tests remain
  unchanged; the suite passes **20/20** with bounds checks enabled.

### A5-G1 through A5-G6

| Gate | Result | Measured evidence |
| --- | --- | --- |
| **A5-G1 · Custody and regression** | **PASS** | Stage 2 lock plus all 68 manifest-pinned files and all 70 dependency-source baseline entries were checked before and after. A002, A003, and A004 receipts and sidecars remained unchanged. The inherited 14 tests and six new gates passed. |
| **A5-G2 · Split calibration and bypass** | **PASS** | Deterministic fixture: 100 calibration and 100 evaluation queries; joint evaluation recall **100/100**; Gear-1 bypass **30/100** at threshold 1.0. On bypass, Gear-2 scans, RDR expansions, and Cold-H reads were each **0**. This is a synthetic engineering panel, not an exchangeability or real-corpus guarantee. |
| **A5-G3 · RDR and four-valued polarity** | **PASS** | 64 queries over a 256-span fixture, with the RDR candidate union capped at 200. Root-only Recall@5 was **50/64**; RDR Recall@5 was **64/64**. The poisoned subset was **14/64** (21.875%): RDR recovered **14/14**. Explicit polarity controls had **0** opposition false boosts and **16/16** contested labels correct. These fixture results do not establish transfer beyond the constructed vectors and graph. |
| **A5-G4 · #SAT, quarantine, and disclosure** | **PASS** | CBWA count and exact-interval outputs matched the brute-force oracle on **64/64** queries across multi-witness, unique-assignment parity, direct contradiction, and pigeonhole/XOR cases. Scoped quarantine, protected-secret blocking, and mixed-generation refusal each passed. |
| **A5-G5 · Operational-rent regime shift** | **PASS** | 500 deterministic work-stream observations. Stationary/shifted net cash flow: **15,500 / 13,624** work units; total cash flow and summed lifetime ledgers both **29,052** (diff **0**). The run recorded **2 evictions**, **1 readmission**, **4/4** cyclic proposals rejected, **0** truth mismatches, and **0** stale active laws. Work units count executed fixture scans, probes, and lookups; they are not elapsed-time or production-cost measurements. |
| **A5-G6 · Warm query allocation and determinism** | **PASS** | **1,000/1,000** caller-buffered cycles completed through Gear 1, exact semantic and directed path search, RDR/Belnap, a warmed Cold-H read, and CBWA rent observation. RDR performed **3,000** state expansions. Tracking allocator: **0** warm allocations, **0** leaks, **0** bad frees. CLI replay ran twice on G: and once from the C: linked copy; all output bytes matched. |

The #SAT solver is exercised in its own A5-G4 gate. The A5-G6 query shape
contains no Boolean clause payload, so it does not invoke the allocating
general-purpose solver on each warm iteration. Callers that supply constraints
must account for that solver's separate work and scratch behavior.

### a005 build and evidence

Run `build.ps1` with the pinned compiler at
`C:\Tools\Odin\dev-2026-12\odin.exe`. It builds under
`G:\looking-glass-db-a005-target`, performs the C: linked smoke run from
`C:\looking-glass-db-a005-test`, compares deterministic CLI bytes, repeats
the pre/post custody checks, and writes a timestamp-free receipt plus SHA-256
sidecar. The receipt records exact source artifact hashes and keeps
`authority = proposed` and `scientific_qualification = HOLD`.

Static hygiene scans the package's Odin sources for forbidden mapping or
retrieval implementation references and external process-spawn calls; it also
checks that no temporary Python scripts remain. The target-only overlay adapts
imported frozen dependency source for the pinned compiler; dependency source
files were not modified.

### Scope limits

The a005 gates are deterministic engineering fixtures. The 256-span RDR panel
uses a constructed 200-candidate subset; the rent work stream measures explicit
fixture operations; and the conformal panel does not independently establish
exchangeability. The real H0-SCALE results remain those of a004: exact top-10
parity against exhaustive f32 on the pinned 24-query-per-model DEV panel, not a
judged-relevance advantage claim. No protected evaluation, scientific
qualification, canonical promotion, or production integration is authorized.
