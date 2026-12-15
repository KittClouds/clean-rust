# GR-01 · A4 development evaluation and mechanism controls (2026-12-08)

**Development only.** These numbers are not evidence for H1 to H6. One agent wrote the bank, the generator, the gold and the tests.

Reproduce, from the campaign directory:

```text
python -I scripts/gen.py 20261208 runs/dev-a4-001/data
cd grimoire-construction
cargo test --release
cargo run --release --example evaluate -- ../runs/dev-a4-001/data ../GR01-CONSTRUCTION-REGISTRY.json
cd ..
python -I scripts/defect_inject.py <scratch dir> <out.json>
```

## Development evaluation (`runs/dev-a4-001/result.json`)

Exact means equal outcome and equal set of (act, canonical program). 211 cases.

| Method | known | unseen entities | role reversal | novel combination | ambiguous or incomplete | unknown or unsupported | R1 | probe |
|---|---|---|---|---|---|---|---|---|
| construction (21) | 34/34 | 32/32 | 12/12 | 60/60 | 21/21 | 32/32 | 14/14 | **0/6** |
| B0 lookup (34 entries) | 34/34 | 0/32 | 0/12 | 0/60 | 0/21 | 16/32 | 3/14 | 0/6 |
| B1 positional (4 rules) | 12/34 | 12/32 | 12/12 | 0/60 | 0/21 | 8/32 | 7/14 | 0/6 |
| no role maps | 30/34 | 28/32 | 12/12 | 43/60 | 18/21 | 32/32 | 14/14 | 0/6 |
| depth 1 | 0/34 | 0/32 | 0/12 | 0/60 | 2/21 | 8/32 | 3/14 | 0/6 |
| composition family removed | 26/34 | 24/32 | 12/12 | 15/60 | 19/21 | 32/32 | 14/14 | 0/6 |
| first reading only | 34/34 | 32/32 | 12/12 | 60/60 | 10/21 | 32/32 | 12/14 | 6/6 |
| no guards | 34/34 | 32/32 | 12/12 | 60/60 | 21/21 | 32/32 | 14/14 | 0/6 |

B1 emitted a program on 24 unknown or unsupported cases; the construction transducer on none.

Readings that limit the table:

- **Role reversal does not separate the method from B1**: the reversal cases are all active sentences.
- **Depth 1 is degenerate.** Every act needs a subordinate match. "Composition family removed" was added as a more informative variant and is not in the A0 contract.
- **No-guards changes no score.** K0 validation still rejects ill-typed programs, and this bank has no role-type case. D02 exercises the guard.
- "First reading only" scores 6/6 on the probe by accident of order.
- The three scope-ambiguity cases are one sentence. Unique sentences are limited by the small vocabulary.

## Finding: the probe fails

`Alice does not own Key and owns Box .` has one English reading, `(¬own Key) ∧ own Box`. The bank returns `AMBIGUOUS`, adding `¬(own Key ∧ own Box)`. Constructions constrain a verb's form only on the predicate slot, so `vp.neg` accepts a coordination containing a finite verb. Nothing was changed. A fix would add a form feature to `Property`, which amends the A0 calculus.

## Defect injection (`runs/dev-a4-001/defects.json`)

Control passes; D01 to D10 each compile and fail at least one development test.

Two earlier attempts are kept:

1. `defects-attempt1-INVALID-shared-build-cache.json`: copies shared a build directory and kept file times, so stale binaries ran. All its results are void.
2. `defects-attempt2-D07-inert.json`: the first D07 mutation could not change behaviour, because every act ends in punctuation. It was replaced by skipping unrecognised words.

D09 is detected only by the source check. The transducer's signature has no store to write to.

## Not done, needed before the A5 freeze

- Per-role, binding and scope accuracy; stage timings and memory.
- Mechanical check that novel-combination derivation trees are absent from development.
- A larger vocabulary, to reach 1000 unique terminal cases.
- Terminal scorer with the acceptance criteria.
