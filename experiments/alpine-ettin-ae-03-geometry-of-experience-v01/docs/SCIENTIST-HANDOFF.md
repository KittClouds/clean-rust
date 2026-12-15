# Scientist handoff — AE-03, The Geometry of Experience
2026-12-07. Proposed evidence. Qualification HOLD. One AI agent; not human-adjudicated, not independently reviewed.

## Short answer
Yes, with conditions. A learner that picks its own experiments needs 26–53 % fewer observations than one given random lawful inputs. Against a good fixed design the gain is 23–49 % when observations are noisy, partial, restricted or only partly relevant, and **zero** when they are exact and complete. The working method is exact scoring. Learned selection did not earn its cost.

## The sixteen questions
1. **Competing meanings without incoherent functions?** Yes, with a joint posterior over whole functions. Per-coordinate argmax gives incoherent answers in up to 80 % of permutation cases.
2. **Execute without unique identification?** Yes. When all surviving functions agree on the query; e.g. 25 % answered after one observation against 6 % identified, all correct.
3. **Which experience resolves consequential uncertainty?** Expected query-error selection: 1.00 observation where whole-function entropy takes 1.97.
4. **How much saved?** 26–53 % against random; 0–49 % against a fixed design.
5. **When does exact beat learned?** Held-out arity (the learned proposal uses 43–50 % more observations), query-specific goals, and every large action space tested.
6. **When does learned earn its cost?** Never, here.
7. **Does equivariant acquisition transfer across arity?** Evidence scoring transfers (0.985–1.01 of exact at n = 2–12). The acquisition proposal transfers poorly.
8. **Which families need more than SourceMap?** Value transforms, content conditionals, call-order or hidden state.
9. **Can trust arise from experience?** Source reliability can: the bad source is ranked correctly in 92 % of cases after 4 observations, 100 % after 16, by exact joint inference. The first learned "trust" result was a schedule shortcut.
10. **Redundancy, corroboration, corruption, change?** Redundancy: exactly, noise-free. Replay vs corroboration: only with provenance. Corruption vs change: not from one observation; only by what follows, under a stated change model.
11. **Which developmental information is necessary?** Evidence weight (a belief, not a point), capture identity, a change model, the pending queue. For retraction, the history.
12. **FIREFLY-inspired acquisition without extra spend?** The exact redundancy certificate removes 94 % of purchases at no loss when noise-free. Under noise, savings cost accuracy. No evidence that anything FIREFLY-specific is needed.
13. **What survives cold restoration?** Everything, with the complete authenticated bundle (0 mismatches, all delays). Less than complete loses pending outcomes or learning behaviour while final accuracy hides it.
14. **Unnecessary mechanisms?** Learned proposal, learned recruitment gate, learned reliability controller (a two-strike rule matches it), GRU, guarded nonlinear host.
15. **New mathematics for Lacey?** Below.
16. **Enough for Architect/Learner cooperation?** No. See `AE04-SCIENTIFIC-RECOMMENDATION.md`.

## Problems for Lacey
Packets: `manifests/LACEY-COUNTEREXAMPLE-PACKET-MANIFEST.json`.
1. **Factorisation boundary.** Which constraints on a function family keep the posterior a product over outputs, and how bad can per-coordinate decoding be when they do not?
2. **Symmetry breaking.** A deterministic permutation-equivariant map of a symmetric posterior cannot propose a discriminating input. What is the smallest source of asymmetry that restores optimality?
3. **Relaxed information gain.** Relaxing a discrete input to a mixture overstates information (entropy of a mixture ≥ mean entropy). Characterise when a differentiable surrogate keeps the maximiser.
4. **Replay indistinguishability.** What minimal provenance makes the number of independent measurements identifiable?
5. **Preservation–adaptation.** Is there an optimality result for "forget after k consecutive surprises" against constant hazard when corruption and change have different persistence?
6. **Retraction under switching.** Smallest sufficient statistic for exact deletion of one observation from a Markov-switching filter.
7. **When is a fixed design optimal?** The position code is optimal for exact SourceMap observations. State the conditions under which adaptivity has zero value.

## Where things are
| Commissioned item | File |
|---|---|
| execution, information-authority, statistical contracts | `contracts/` |
| uncertainty atlas, query-specific denotation | `docs/FUNCTIONAL-UNCERTAINTY-ATLAS.md` |
| joint hypothesis verification | `manifests/JOINT-HYPOTHESIS-VERIFICATION.json` |
| acquisition atlas, experimental utility | `docs/ACTIVE-EXPERIENCE-ACQUISITION-ATLAS.md` |
| policy comparison | `manifests/ACQUISITION-POLICY-COMPARISON.json` |
| expressiveness, arity transfer | `docs/FUNCTIONAL-EXPRESSIVENESS-AND-ARITY.md` |
| equivariance | `manifests/EQUIVARIANCE-VERIFICATION.json` |
| developmental atlas, twins, frontier | `docs/ACQUIRED-DEVELOPMENTAL-STATE-ATLAS.md` |
| FIREFLY, recruitment economics, recipient sensitivity | `docs/FIREFLY-INHERITANCE-AND-ECONOMICS.md` |
| continuity, pending feedback | `docs/ADAPTIVE-CONTINUITY-AND-PENDING-FEEDBACK.md` |
| restoration receipts | `manifests/COLD-RESTORATION-RECEIPTS.json` |
| expenditure, dispositions, verification, freeze, registration | `manifests/` |
| negatives | `docs/NEGATIVE-DATA-LEDGER.md` |
| populations | `manifests/POPULATION-AND-EXCLUSION-MANIFEST.json` |

## Reproduce
From this directory, with `PYTHONDONTWRITEBYTECODE=1`:
```
python runs/run_a_exact.py
python runs/run_a_learned.py
python runs/run_b_acquisition.py
python runs/run_b_t4_repair.py        (from runs/ on the path)
python runs/run_c_noisy_inadequacy.py
python runs/run_d_developmental.py
python runs/run_d_stress.py
python runs/run_d_baseline.py
python runs/run_e_economics.py
python runs/run_f_continuity.py
python runs/run_f_gru.py
python verifier/verify_ae03.py
```

## Organs that work and can be reused
`ae03/core.py` (exact joint and factorised posteriors, epistemic states) · `ae03/acquire.py` (exact EIG, task risk, coordinate ascent) · `ae03/models.py::EdgeScorer` (arity-independent evidence scorer) · the capture-deduplicated filter in `ae03/develop.py` · the authenticated complete bundle in `runs/run_f_continuity.py`.
