# Acquisition-policy compilation report (AE-04D, partial)
Status: exact verification run on small worlds. Proposed evidence. Qualification HOLD.

Source: `runs/run_compilation.py` → `manifests/POLICY-EQUIVALENCE-VERIFICATION.json`. Instances: 72 (territories T1, T3, T4 × dev block 5000 and held-out block 6000, 12 each; budget 3).

## What was compiled
- **P0** exact DP recomputed per task (reference).
- **P2 belief-state table.** Key = (normalised posterior over worlds, available actions, budget). Histories with proportional joints share a key. This merge is exact by Bayesian sufficiency and positive homogeneity of the fixed-budget value.
- **N1 negative control (posterior-blind shortcut).** One action per (available actions, budget). This merges states that have the same signature but different futures, which the owner forbids. It is included to show the cost of the shortcut.

## Results
| Quantity | Value |
|---|---|
| P2 mismatches vs DP over reachable states | **0 of 72** |
| N1 instances with value loss | **52 of 72** |
| N1 mean loss | 0.107 (max 0.5) |
| Exhaustive history tree vs DP belief entries (mean per entry) | 4.11 |
| Histories walked by the compiled policy (mean) | 10.6 |

The compiled policy touches only a small set of belief states (for example 7 distinct keys out of a 271-node exhaustive tree on one T1 instance).

## Implementation defect found and fixed (kept in the negative ledger)
The first DP cached values by normalised belief but did not rescale them by the current total weight. Histories with the same posterior but different probability mass received the wrong value (3 P2 mismatches). Fixed by caching value per unit mass and rescaling on lookup. The main engine in `ae04/exact.py` keys its memo on raw joint weights, so it is not affected; this is a property of the code as written, not separately tested.

## Caveats
- Equivalence is verified on reachable states of 72 instances. It is not a proof for all worlds, although the sufficiency argument is general for this model class.
- **Not executed:** D4 (novel-target acquisition: artifacts built from family-level information and evaluated on unseen targets), D5 (full lifecycle economic accounting), approximate compilation with regret boundaries (D3 approximate arm), and P3–P6 representations beyond exact DP. Therefore G7 (novel-target economics) is **not executed**, and no claim is made that compiled artifacts acquire unfamiliar functions economically.
- Ordinary caching is not separated from compilation here: the P2 table is exactly a memo of the DP over belief keys, so the compression is a cache. It is a cache that is provably exact and one that the posterior-blind shortcut shows to be unsafe.
