# GR05 AD-DF-04 · exposed calibration return (M1-M16)

Date: 2026-12-16. Authority: owner GO "exposed-only M1-M16 calibration screens, local only". Brief: `grimoire-ad-df-04-chasm-anamnesis-design-20261216` (proposed design, Notebook, not executed as a freeze).

**Status: M1 FAILED (fail-closed).** No chasm sweep was run. No fresh seed was generated. No predictions were frozen. No thresholds were calibrated. Nothing pushed, merged, tagged or promoted. Environment C not touched.

## 0. What ran and what did not

| Metric | Status | Where |
|---|---|---|
| M1 preflight gates (Families U, C; D3 for information) | **FAIL** | `receipts4/m1-preflight-exposed-a001.json` |
| M2 soundness | natural targets only (census7, exp, exp+inference); chasm arms A-E, R0-R4 not run | `receipts4/calib4-exposed-a001.json` |
| M3 unverified control on Family C | blocked (M1) | - |
| M4-M8 causal fork, Tier-3, quota | blocked (M1) | - |
| M9 router recall | run, natural targets | calib4 |
| M10 router wall-clock | run, natural targets; chasm-tail half blocked (M1) | calib4 |
| M11 DIALECTICA vs G1/G2/G3 | run (exact, deterministic) | calib4 |
| M12 VINCULUM vs unguarded corroboration | run (synthetic bookkeeping, not a learner test) | calib4 |
| M13 value-before-key unlock | blocked (M1) | - |
| M14 key-tie separation | run (static construction, 200 planted pairs per variant) | calib4 |
| M15 payoff economics, M16 mirror disposition | blocked (M1; M16 depends on M13-M15) | - |

Seed ledger: `receipts4/seed-ledger-ad4-cal.json`. Block 30000-30999. Seeds: 30261 (M1 generators), 30100 (natural history), 30400 (natural test base; families at 30400 + 10i), 30500 (planted pairs). No overlap with the 50 AD-DF-03 seeds (exposed and fresh ledger) and none in the AD-DF-04 exposed envelope (9400-21700). `fresh_seed_generated: false`.

## 1. M1 preflight: FAIL

Evaluated on the canonical form (`canon4.to_canonical`), 300 renamings per family, pool of 12 names. Deterministic across all renamings.

| Family | n | G1 essential <= ambient | G2 census7 savings = 0 | G3 Local8 savings = 0 | G4 post-P Local8 unlock > 0 | size | census7 savings (mean) | post-P unlock (mean) |
|---|---|---|---|---|---|---|---|---|
| U (T_univ, Tier-2) | 300 | 300 | **0** | 300 | 300 | 25 | **7.0** | 8.0 |
| C (T_cond, Tier-2) | 300 | 300 | **0** | 300 | **0** | 20 | **5.0** | 0.0 |
| D3 (guard core, info only) | 300 | 300 | 300 | 300 | n/a (no P) | 8 | 0.0 | n/a |

Every census7 answer is sound on all worlds (300/300 per family).

**Why G2 fails (the central finding).** Brief section 2.1 says P is "census7-blind" because its LHS has 9 nodes and every proper subtree is minimal. That is not true of this implementation:

- census7 contains `!v0 | !v1 -> !(v0 & v1)` (LHS 5 nodes) and the distributive factoring `(v0 | v1) & (v0 | v2) -> v0 | (v1 & v2)` (LHS 7 nodes). Both are shrinking census laws.
- Applied in sequence, they reproduce P exactly, up to renaming. census7 applied to P's LHS returns `!(u|(v&w))`, which equals P's RHS up to renaming, and is sound on all worlds.
- On T_univ, census7 gives 25 -> 18 nodes, the same as applying P at the root (`mechanism.T_univ.census7_equals_P_result_up_to_renaming: true`). On T_cond it gives 20 -> 15, again equal to the P-result.

So hop 1 of both chasms is already available to the census comparator, and the "pre-P savings = 0" premise fails. Hop 2 (Local8 on the factored AND node, 11 -> 3) still exists for U, which is why G4 passes for U.

**Why G4 fails for C.** D_cond is conditional (IS_DERIVED = 1, 240/256 valid). The sound Local8 correctly gives 0 savings on its LHS. So with a sound improver, post-P Local8 cannot unlock D_cond. The brief's hop 2 for C needs the guarded-law machinery, which this implementation does not have. This is a design gap, not a bug.

Not changed: I did not alter the families to pass the gates. Doing so would be post-hoc tuning of the chasm design.

Consequence under the brief's fail-closed rule: no chasm sweep (M4-M8, M13, M15, M16, the chasm-tail half of M10) was started.

## 2. Chasm identities (exact truth tables)

- P: identity on all 64 inputs (4^3). Size 9 -> 6.
- D_univ: identity on all 64 inputs. Size 11 -> 3 (`(A&(B|C)) & (B&(A|C)) -> A&B`).
- D_3: 56/64 valid. D_cond (4 atoms): 240/256 valid. Both match the brief.
- T_univ size 25; T_cond size 20; T_test (E1, E2, E3) size 23 (instantiation; not swept).

## 3. M2 soundness (natural targets only)

360 natural test targets (`make_tests(30400, 40)`, families rand4/neutral/repeat/abs/dist/dem). 240-step natural history, 48 learned laws (41 census, 7 experience).

| Arm | sound | unsound | mean size |
|---|---|---|---|
| census7 | 360 | **0** | 5.633 |
| exp (verified AU) | 360 | **0** | 5.625 |
| exp + inference (Local8 rounds) | 360 | **0** | 5.536 |

M2 on chasm targets and M3 (unverified AU unsound on Family C) are blocked. Verified AU on natural targets shows no unsoundness, and the experience gain on natural tests is negligible (0.008 nodes).

## 4. M9 / M10 router (natural targets only)

Router: 64-bit requirements per rule (size thresholds and connective-count thresholds, thermometer-coded) and a root-kind shard. A rule is a candidate iff its required bits are a subset of the node's available bits. Not the brief's 8-byte OR shard with transposed 64x64 bit-plane; that design is not implemented.

- **M9 recall: 781 / 781 (100.0%)** against the always-on scan over 360 targets and all subterms.
- **Normal forms identical** across always-on, router, and indexed `normalize2`: `routed_equals_always_on_equals_normalize2: true`.
- **M10 kill rule not triggered:** routed is faster than always-on.

Billed wall-clock (median of 5 repeats, same code and seeds):

| Strategy | median s (receipt run) | matches2 calls | median s (earlier identical run) |
|---|---|---|---|
| always-on scan | 0.0827 | 18,716 | 0.0734 |
| router (two-stage) | 0.0378 | 3,899 | 0.0280 |
| indexed normalize2 (reference) | 0.0426 | 6,669 | 0.0397 |

Interpretation: routing beats always-on by about 2.2-2.6x. Against the root-indexed reference the gain is 1.1-1.4x, within run-to-run noise. The router makes about 42% fewer matcher calls than the indexed reference. With only 48 laws, the root index is already cheap, so this is not evidence of economic rent at scale. The signature pass alone is 0.0127 s, computed top-down; that is an upper bound, since the router computes signatures bottom-up.

M10's chasm-tail clause (routed beats census7 + Local8 + generic offline on chasm tails) is blocked.

## 5. M11 DIALECTICA joint probes vs G1/G2/G3

**D_3** (3 atoms, 56 valid, 8 invalid):

| Probe | Invalid worlds detected | Valid worlds rejected |
|---|---|---|
| Single-atom probes (G1 style) | 0 / 8 | - |
| Pairwise projections (G3) | 0 / 8 | - |
| Largest valid-only rectangle | covers 32 / 56 valid | - |
| DIALECTICA exact minimum cover | **8 / 8** with **5** rectangles | 0 |

The minimum cover of 5 rectangles matches the brief (G2 CEGIS exact 5-rectangle cover).

**D_cond** (4 atoms, 240 valid, 16 invalid): every 2-atom and 3-atom projection detects 0 / 16. The 4-literal joint probes (one per invalid assignment) detect **16 / 16** with 0 valid rejected. This is the brief's pattern. The guard here is the 16 exact literal probes, not a cover search over 4 atoms.

M11 passes on its deterministic content.

## 6. M12 VINCULUM vs unguarded corroboration (bookkeeping control)

A synthetic provenance DAG: one unguarded bad parent B with five syntactic children (IS_DERIVED = 1), and three independent IS_DERIVED = 0 laws. This tests bookkeeping, not a learner. No Narcissus arm exists in the learner.

| Measure | Value | Brief |
|---|---|---|
| Unguarded corroboration before / after | 1 -> 6 | 1 -> 6 |
| VINCULUM independent evidential roots | 1 | 1 |
| Children retracted on one counterexample | 5 / 5 | 5 / 5 |
| Collateral loss to IS_DERIVED = 0 laws | 0 | 0 |

Passes as bookkeeping. It says nothing about learned laws.

## 7. M14 key-tie construction (static, 200 planted pairs per variant)

T_match = NOT(X | V) | NOT(X | W), X = d&(e&g), V = a&(b|c), W = b&(a|c). Size 25, depth 5 (edges), connective counts 5 OR / 6 AND / 2 NOT, 6 atoms each used twice.

| Variant | P unlocks match | P unlocks decoy | R3 tie | R2 false wake | R2 separation | R4 separation after reread |
|---|---|---|---|---|---|---|
| struct: X2 = e&(d&g) (same shape and atom multiset) | 1.00 | 0.00 | **1.00** | 0.00 | 1.00 | 1.00 |
| alt: X2 = d&(e&h) (brief alternative) | 1.00 | 0.00 | **0.00** | 0.00 | 1.00 | 1.00 |

R4 billed reread on tie: 50 nodes (25 + 25).

Two points for review:

1. **The brief's alternative decoy does not tie on the descriptor.** X2 = d&(e&h) changes the leaf-multiplicity histogram (g and h appear once each), so R3 separates it (tie 0%). The brief's own list has the structural alternative e&(d&g), which ties 100%. The receipt uses both. The brief's claim "preserving shallow descriptor identically" holds only for the structural variant.
2. **Connective counts.** The brief says {3 OR, 6 AND, 2 NOT}. T_match has 5 OR nodes: the root OR, two X|. OR nodes, and the inner (b|c) and (a|c). The descriptor ties regardless, because both trees share the same counts.

R2 (gap-coded motif key) and R4 (reread) separate 100% with 0 false wake-ups in this construction. R3 ties 100% only for the structural decoy. R0 and R1 were not run; no learner-level R0-R4 comparison exists.

## 8. What was not built or run

- Chasm arms A-E, the Hybrid_RareQuota, the value-before-key stream (Episodes 1-40 Tier-2, 50 P, 51-100 Tier-3), and the R0-R4 arms as sweep arms: not built, and blocked by M1 anyway.
- The guarded-law machinery needed for D_cond (IS_DERIVED = 1 with a live 5-rectangle guard and RETRACTED cascade) is not in the learner. M11 tests the guard as a static construction only.
- The brief's 64-bit bit-plane router is not implemented (see section 4).

## 9. Items for scientific review

1. **P is not census7-blind (brief section 2.1).** census7 reproduces P as a composition of two census laws. This invalidates G2 for both Tier-2 families and the "pre-P savings = 0" premise for hop 1.
2. **Family C needs guarded learning to reach hop 2.** Under a sound improver, post-P unlock is 0. Family C cannot be tested as a sound chasm without the guard mechanism.
3. **The T_test instantiation (size 23 -> 9)** was not swept, and its census7 claim (saves 0) is unverified under the same finding as item 1.
4. The brief's decoy alternative and connective counts (section 7) need correcting.

## 10. Reproduce

```powershell
python -B sidecar/ad4/m1_preflight.py receipts4/m1-preflight-exposed-a001.json 300
python -B sidecar/ad4/calib4.py receipts4/calib4-exposed-a001.json
```

Both scripts are deterministic on the fixed seeds. Timings in section 4 vary by about 30% between runs on this machine.
