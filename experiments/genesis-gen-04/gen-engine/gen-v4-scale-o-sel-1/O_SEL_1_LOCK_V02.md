# GENESIS · O-SEL-1 lock (V02, as executed)

**Authority:** OWNER:GO (pasted directive V02, "Exact Bounded Acquisition Selection & Lazy Full Inventory").
**Parent run:** `research:run:genesis-v4-scale-s1c:decomposition:20261201T200215Z`.
**Scientific lock referenced by the directive:** `note_6082d0b1d231450b`.
**Dual-scientist concurrence:** stated as COMPLETE in the directive. This flight did not verify it. Scientist dispositions for S0, S1a, S1b and S1c are recorded as accepted in the directive, not as separate artifacts.

## Locked parameters

| Item | Value |
|---|---|
| Primary branch | `V3Admission::Continuous` (A0 to A4) |
| Secondary branch | `V3Admission::Tiered` (V3-0 and V3-B profiles) |
| Prefix | `P = min(E, K_A)`; not `K_A + depth` |
| Selection | `select_nth_unstable_by(P-1)` then sort of `[..P]`; `P = E` keeps the full sort |
| Lazy inventory | complete tuples retained in `elig_cands`; `v3_inventory_into` sorts a copy on request |
| Populations | R23 titled, S01, LONGPROSE-DEV (developmental), SCALE 10K rare, moderate, mixed, ubiquitous, SCALE 100K mixed (preflight) |
| Repeats | 3 process repeats per build, rotated build and arm order, 5 sweeps each |
| Thresholds | S1c REPLICATE_VARIABILITY: moderate 10.5%, mixed 3.6%, ubiquitous 6.0%, rare 21.6%; 100K mixed has no locked threshold (contemporaneous SEL0 spread used, disclosed before comparison) |
| Improvement rule | reduction of the median repeat p50 exceeds the threshold, and direction holds in at least 2 of 3 repeats, with all correctness gates passing |

## Scope exclusions (not executed)

No authoritative O1, O2, min-df fold, singleton specialization, GAM change, W1 to W3 workspace change, acquisition pruning, windowing, block index, compression, capacity 128, neural computation, Phase II, production integration, or automatic promotion. The original `gate4/`, G0-T2, sealed populations and credential material were not accessed. Canonical GEN source was not modified.

## Identity

Canonical identity verified per file before and after the experiment (25 of 25). The aggregate `d206894787...` was not reproduced; see `O_SEL_1_CANONICAL_IDENTITY_V01.json`.

## Status

Proposed research authority only. Metadata-only registration. Stop for Scientist 1 and Scientist 2 review. Not for canonical integration.
