# GRIMOIRE · GEMATRIA | AD-DF-03: What does experience add to a strong solver?

Draft for owner review (as received, 2026-12-15). Proposed local development design and freeze only. No fresh evaluation has been
authorized by this document. Preserve K0, prior receipts and Environment C. No promotion, terminal claim, dispatch or integration.

## Decision carried from AD-DF-02
The return report, sections 4-7 (results commit 56950343), supports history-sensitive reuse of verified simplifications on planted
families. The frozen improvement over the 41-law census was zero. With the deeper improver the exploratory increases were 1.6 and
2.2 percentage points on two histories, zero on two others. At 10 and 12 atoms the screen tested transferred libraries. The census
reduced mean size by 3.74 and 3.91 nodes, versus 3.25 and 3.39 for the experience library. No minimum-rate labels were established
there. A global table hitting its memory cap leaves the census standing.

Primary question. Holding the starting census and the available computation fixed, do actual earlier problems teach verified
simplifications that reduce later, previously unseen expressions more than spending the same budget without those experiences?

## A small exact comparator
Confirm that the actual objective is unit tree size over independent four-valued atoms with unary NOT and binary AND/OR, no constants
or name restrictions. If depth means height or cost is flattened, derive the correct bound before freezing. For b binary nodes and u
unary nodes a tree has b+1 leaves and 2b+1+u nodes. A result of size at most d can depend on at most floor((d+1)/2) distinct atoms.
Thus an exact size-6 lookup needs tables through three atoms, size 8 through four, size 9 through five. A size-12 target has at most
six written atoms even in a 12-name vocabulary.

Take the union of atoms whose positive or negative input bit can change either output bit under any assignment. Call this essential
set S. If a representative mentions other atoms, substitute any one member of S for all of them. Independence gives the same function
at unchanged tree size. In this grammar S cannot be empty because the all-neither and all-both assignments propagate different
values. The minimum over the ambient vocabulary therefore equals the minimum over S. Joint evidence restrictions, typed name
constraints, constants, provenance observables and structural counting objectives need separate treatment.

Implement a participant-side lookup using local signatures over the written atoms of each queried subtree. Drop inessential
coordinates by exact cofactor comparison, rename S in a deterministic order, look up the smallest representative through the bound,
then reverse the renaming and verify. Too many essential atoms proves a bounded miss. A miss says nothing about larger
simplifications. Charge projection, proof, cache, build, lookup and reconstruction. Compare global and local lookup on tractable
cases, with a common tie rule or separate tie sensitivity. Preserve every tied form if the acquisition objective needs it. For
universal-law certification retain the established independent checker. Guard checks must preserve joint realizability of the bound
terms.

Standalone control AD-DF-03-support-control.py enumerated 44,914 distinct denotations of minimum size at most 10 over five atoms.
The bounded minimum cost or miss agreed with a global semantic table in every case at bounds 6 and 8 (860 and 6,580 hits). The script
tests cost and membership using shared truth operations. It does not test the lab implementation, representative choice, resource
advantage or learning. Run with Python 3.10+ using python3 AD-DF-03-support-control.py.

## Development screen and proposed freeze
1. Reproduce a four-atom case. Confirm size semantics, equivalence, coverage, tie handling and the earlier 41-law baseline. Validate
   the local comparator and the independent evaluator. Keep evaluator-only information out of every participant, including
   scheduling.
2. Cross ambient vocabulary (4 as calibration, 10 and 12 as proposed primary populations) with actual written and essential support.
   Include a paired injective renaming of identical trees as a negative control. It should preserve equivalent size outcomes up to
   declared tie effects. Vary real structure separately. Include unseen compositions, misleading near misses and an independently
   specified unplanted family. Keep naturally sampled and deliberately census-resistant targets separate. Report exact,
   renaming-equivalent and semantic overlap. Never condition the main denominator on a census failure.
3. Before a long run, profile exposed prefixes 30, 60 and 120. Write atomic snapshots at these points and subsequently at 240 and
   480. Persist gap IDs, raw and residual terms, parent rewrite IDs, counterexamples, candidate counts, match and guard costs,
   cumulative CPU, elapsed time, peak process RSS and random state. Exercise interrupt/resume against uninterrupted replay. Fix
   numeric time and memory limits and a feasible primary horizon before freeze. Retain a capped run as censored. Never replace it
   for a better outcome.
4. Compare the same starting census alone, census plus residual experience with a local size-8 improver, the same local improver
   spent directly at inference, and census plus equal-budget offline discovery without the actual history. Give offline discovery
   the same proposal and verification machinery with independent synthetic inputs. Include whole-pair lifting, raw-pair learning and
   no-census experience as diagnostics. Separate guarded rules with their full invocation expense. Use a common normalizer,
   scheduling budget and verification contract. Cap and charge setup, learning and execution over the declared deployment horizon.
   Show both equal-budget quality and full lifecycle cost at matched quality.
5. Test causality during acquisition. Replay identical histories from identical initial states with prior learned rewrites enabled
   or disabled only when constructing later gaps. Allow use of the final libraries in both at evaluation. Match proposal/check
   budgets, retain raw inputs, track which later laws are rediscovered, and compare their incremental utility over the starting
   census. Pair this with final-library deletion and restore. Deletion alone measures reliance. Report whether a dependency is
   necessary for a particular derivation, for rediscovery under the budget, or only for execution.
6. Freeze task generators, controls, independent history count, horizons, evaluator and coverage rules, arm order, cost ceilings,
   effect threshold, uncertainty procedure and decision criteria before fresh seeds. Use exposed history-level variance to choose
   replication and publish that choice. Keep test tasks sealed and learning off during evaluation. Preserve a separate development
   log for changes after exposure.

## Scoring and return
For each predeclared comparator B, compute paired mean size(B output) minus size(experience output) on all assigned targets.
Positive favors experience. Use the unchanged input on abstention or budget exhaustion and report coverage separately. Any
inequivalent answer fails soundness for that arm. Treat evaluator failures as unresolved and report bounds. Use independent histories
as the replication unit, paired across arms. Report gains, regressions, ties, distributions by family and support, worst history,
and history-level uncertainty. Claim an advantage only if it clears the frozen practical margin against both the census and
strongest matched non-experience method. Separate statistical uncertainty from the resource verdict. Report exact minimality only
where independently established. If most cases are at ceiling, disclose it.

Return before fresh execution with the contract, source and manifest hashes, prediction ledger, control results, exposure record,
budget and projected runtime. Preserve ANAMNESIS data for a later equal-budget replay test. Keep folded scoring out of the
principal comparison.

---
Owner-side recommendation accompanying the brief: five investigations (genuine semantic scaling; experience versus enumeration at
equal budgets; second-generation acquisition with earlier knowledge disabled during learning; developmental longevity through 240
and 480 episodes with resumable checkpoints; lifecycle economics covering discovery, verification, retention and application).
Retrospective recruitment (ANAMNESIS) stays separate.
