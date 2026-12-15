# GEN-V4-SCALE-S1a: ordinal reconstruction shadow (findings)

**Status:** S1a complete for its declared scope. Shadow equivalence established on the populations below. No authoritative compact representation was implemented or qualified.

**Parent:** `research:run:genesis-v4-scale-s0:state-anatomy:20261201T161351Z`.
**Trees:** `gen-engine-scale-s1a/` is a byte-identical copy of the FOB cap-32 reference (identity `c5d05f36…`, 27 files) plus the shadow code. Its diff is listed in §7.

## 1. Result

`ORDINAL_SHADOW_EQUIVALENCE_ESTABLISHED`

- 21 dataset-arm pairs: 7 populations × 3 arms (A0 V3-A depth 10, A1 V3-AB depth 24, A2 exhaustive). 2,808 query executions with the shadow enabled.
- **696,761,811 slot comparisons, 0 mismatches.** Each slot compares score bits, quality bits, winner kind and document frequency, for every touched document and every active group, at every checkpoint.
- **0 authoritative output differences.** Candidate identities and score bits, menu, and packed ids are identical with the shadow enabled and disabled, for every query.
- **Sensitivity control:** a deliberately faulty shadow (ordinal `k` instead of `k+1`) produces 253,204 slot mismatches over all 59 R23 queries, first detected at group completion. The authoritative outputs are unchanged under the fault. The check can fail, and the shadow is isolated from retrieval.

Populations: R23 titled (60 queries), S01 (40), LONGPROSE-DEV-V01 (36, developmental only), SCALE 10K rare, moderate, mixed and ubiquitous (200 each, 8 groups).

## 2. What is verified and how

**Independence.** The shadow state is `(score, ordinal)` per slot, plus a copy of the ordered group descriptor taken at accumulation. Transitions are computed from posting events and the descriptor only (`DenseScratch::s1_step`). The shadow never reads the authoritative winner arrays to decide a transition and never reconstructs an ordinal from a final kind.

**Checkpoints (executions, all 2,805 non-refused shadow queries):** group completion (24,750), accumulation completion, structural scoring, acquisition completion, menu selection, packing (which contains V3 delivery), and the diagnostic hook. Workspace reuse is covered by the persistent workspaces, with first-touch reset checked at every group.

**Transition counts (R23, identical across A0–A2 because acquisition is shared):** initial assignments 36,172; replacements 179; rejected competitors 4,448; equal-impact rejections 0; literal-first rejections 0 on R23. These agree exactly with S0 (`W = 36,351 = 36,172 + 179`).

**Rule-level controls (15 cases, all pass).** Each replays an ordered event list through the shadow and through an independent restatement of the historical rule. Cases: equal-impact first-seen, same kind with different quality, ten replacements, maximum ten expansions, zero impact, signed zero, negative impact, unmatched group, empty group beside a matched group, literal-first guard on and off, subnormal candidates, infinite then NaN candidates, additive fail-closed, and mixed additive/max fail-closed.

**Engine-level controls.** Compound identifiers under the fragment-credit profile (`gen_acq_v01`) trigger the additive fail-closed path on 2 of 5 queries, with 0 authoritative differences. A literal-first stem policy records 1 literal-first rejection in the engine. The alternating supported/fallback lifecycle on one persistent workspace gives 4 supported and 2 fallback queries, with 0 authoritative differences.

## 3. Limits of the evidence

- **Equal-impact ties never occur naturally** in any corpus tested (zero on every population). Their correctness rests on the rule-level controls and on the historical strict-`>` rule, not on engine-level observation.
- **Additive groups never occur in the historical corpora.** Fallback has not been exercised by any historical population; it was exercised only by the engine-level compound control and the rule-level cases.
- **Exceptional values:** NaN and infinite candidates are handled by the same comparison rule as the authoritative path and are checked bit-exactly in one rule-level case. Subnormal candidates are checked at rule level only. Non-finite inputs are *not* claimed as a supported-domain guarantee beyond these cases.
- **Diagnostic extraction:** the diagnostic checkpoint verifies the state that extraction reads. The extraction accessors themselves were not separately instrumented.
- **Observation capacity exhaustion:** there is no bounded observation buffer in the shadow (counters and one first-mismatch record only), so the exhaustion control is not applicable. Isolation is shown by the sensitivity control and by on/off parity on every population.

## 4. Allocation (allocation-only, not performance)

At 100,000 documents, G = 32, requested live bytes under a counting allocator:

| Quantity | Bytes |
|---|---:|
| Historical scratch | 54,721,256 |
| Historical winner payload (16 B/slot) | 51,200,000 |
| Compact ordinal payload alone (5 B/slot) | 16,000,000 |
| Projected compact scratch (historical − winners + compact) | 19,521,256 (matches the directive projection exactly) |
| Authoritative plus shadow (combined, as built here) | 70,721,256 |

The combined figure is the footprint of this diagnostic build. It must not be read as the footprint of an authoritative compact engine. Peak requested bytes equal the requested bytes in these constructions. Allocator-resident bytes and RSS were not measured.

## 5. Dispositions (S1a)

| Disposition | Value |
|---|---|
| `ORDINAL_SHADOW_EQUIVALENCE_ESTABLISHED` | yes, on the declared populations |
| `ORDINAL_SHADOW_MISMATCH` | no (0 mismatches) |
| `ORDINAL_FALLBACK_VERIFIED` | yes, for the genuine additive configurations exercised; unexercised on historical corpora |
| `ORDINAL_FALLBACK_UNRESOLVED` | partly: fallback is not exercised on any historical population |
| `DESCRIPTOR_LIFETIME_VERIFIED` | yes, through the seven checkpoint stages listed in §2 |
| `DESCRIPTOR_LIFETIME_UNRESOLVED` | no |
| `COMPACT_ALLOCATION_CHARACTERIZED` | yes (allocation-only) |
| `OBSERVATION_ISOLATION_VERIFIED` | yes (sensitivity control and on/off parity) |

**Qualification status:** the ordinal representation is `NOT TESTED` as an authoritative retrieval implementation. A passing shadow establishes shadow equivalence only.

**Exploration status:** `Mechanism characterized` for the reconstruction lemma on non-additive max groups.

## 6. Scientific caution

The shadow establishes that the historical winner state is an exact function of `(score, ordinal, descriptor)` on every slot this experiment touched. It does not establish that the compact representation accelerates anything, that the descriptor is cheap to maintain, or that fallback is rare on a real workload. The additive path, the mixed-group path and the exceptional-value domain remain the leading open items.

## 7. Trees, diagnostics and identity

- `gen-engine-scale-s1a/`: FOB cap-32 reference plus shadow code in `direct_runtime.rs` and `pipeline.rs`, plus bins `s1a_shadow` and `s1a_alloc`. Historical retrieval code paths are untouched when the shadow is off; each hook is guarded by `s1_mode`.
- The rule-level controls are appended to `direct_runtime.rs` as `s1_rule_controls()`.
- Raw outputs are in `raw/s1a_*.json`. Reproduce with `scripts/s1a_build_artifacts.py`.
