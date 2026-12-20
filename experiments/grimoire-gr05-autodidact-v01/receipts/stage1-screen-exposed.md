# GR05 Stage 1: screen of exposed microcensuses

Source: the regenerated results in `stage0/` (reproduced at Stage 0). Every case below is exposed development data. None of it is held-out evidence, and none of it may be quoted as a generalization result.

## Priority 1: symbolic representation and scalable equivalence

Reduced BDD stress family: an AND of `m` disjoint OR pairs, with both truth planes. Two variable orders.

| pairs m | variables | reachable nodes, paired order | reachable nodes, separated order | truth-table assignments |
|---|---|---|---|---|
| 2 | 4 | 8 | 12 | 256 |
| 4 | 8 | 16 | 60 | 65,536 |
| 6 | 12 | 24 | 252 | 16,777,216 |
| 8 | 16 | 32 | 1,020 | 4.3e9 |
| 10 | 20 | 40 | 4,092 | 1.1e12 |
| 12 | 24 | 48 | 16,380 | 2.8e14 |

Reading: the paired order grows linearly and the separated order grows about fourfold per pair. The order is chosen by the control's author. Nothing in the packet selects the order from public structure, so this is evidence that order matters, not that a usable heuristic exists. The plan requires the heuristic to use public AST and dependency structure only, and that is not implemented.

Canonicity sanity check: 2283 terms collapse to 196 semantic classes under both orders, and the BDD node count equals the class count in both cases. This confirms the canonical form on the exposed universe only.

## Priority 2: conditional law acquisition (guards)

22 distinct equality domains arise from 400 false universal pairs in the 3-variable classical universe. The control uses rectangular guards over nonempty per-variable state subsets.

- Exact single-rectangle guard for any domain: **0 of 22**. Mean largest-guard coverage: **0.633**.
- Counterexample-guided search: mean 11.5 counterexamples per pair, maximum 19.
- Greedy exact cover: mean **4.04 rectangles**. A disjunction of rectangles is therefore needed in this family, which a single rectangle cannot express.

Limit: the guard grammar is the control's own (G1 only). G2 disjunctions and G3 joint relational guards are not screened.

## Priority 3: self-acquired-law-guided abstraction

Designed fixture: 48 training pairs built from the distributivity family, 96 held-out forms from the same family, 48 negative forms from a different mechanism.

| Arm | Training pairs with a pattern | Held-out covered | Negative covered |
|---|---|---|---|
| raw | 0 | 0 | 0 |
| freeze_gen1 | 0 | 0 | 0 |
| learned_gen2 | 48 | 96 | 0 |
| supplied_factor_only | 48 | 96 | 0 |
| ablate_factor | 0 | 0 | 0 |
| reset | 0 | 0 | 0 |
| restore_gen2 | 48 | 96 | 0 |

Epistemic flags:
1. **The fixture was built to contain the mechanism.** The control's own comment says it is "NOT evidence of generalization to arbitrary task distributions". Held-out forms share the family.
2. **`supplied_factor_only` is not supplied.** The control selects those two rules from its own learned generation-2 output (`factoring = [... r2 ...]`). It is a possession diagnostic over a self-learned subset. Its agreement with `learned_gen2` is by construction.
3. **`reset` equals `raw` by definition** (an empty rule set). The assertion `out['raw']==out['reset']` is therefore not an independent test.
4. The ablation (`ablate_factor`) and restore arms are real within the fixture: removing the factoring rules removes the pattern, and restoring them restores it.

## Priority 4: enriched semantic environments

Two-bit state, 36 ordered action pairs (per-bit set-0, set-1, toggle):

- Final-state commutation: **24 of 36** pairs commute.
- Full-trace commutation: **6 of 36**.

So final-state equality overstates commutation by a factor of four on this family. This is the designed twin the plan asks for. It is a single toy world, not an enriched-interface experiment.

Provenance: 9 cases with the same Boolean support. Five have different multiplicity in N[a,b], so Boolean support equality is not derivation equality. Designed check, not an experiment.

## Priority 5: causal examination

Within the fixture above only: removing the self-acquired factoring rules (`ablate_factor`) removes the pattern; restoring them (`restore_gen2`) recovers it exactly. This is the causal contrast on the fixture. It does not test whether the law improves later discovery under matched budgets, which is Stage 2 work.

## Not screened

- Matched-budget flat expanded search (C1), exact memoization with extraction (C2) and the full C0–C5 comparator set.
- Developmental episodes, score-before-acquisition, chronological histories (Stage 2 and E).
- Guard grammars G2 and G3; the representation heuristic from public structure.
- Native K0 execution of any arm.

## Status

Stage 1 is a screen of exposed controls only. No predictions are frozen. No fresh population has been generated. The next gate needs new sidecar code for the comparators and the developmental loop, so the freeze has not been reached.
