# GR05 AD-DF-04: Family V design and preflight (exposed only)

Status: proposed design, AI-only, no reviewers. Exposed seeds only, no fresh seed, no predictions freeze, no sweep run,
nothing pushed. Family V replaces Family U, whose descendant was redundant once P_9 was known (GR05-AD-DF-04-SWEEP-RETURN.md).

Code: `sidecar/ad4/family_v.py`, `family_v_transfer.py`. Tests: `sidecar/tests/ad4_family_v_tests.py`.

## 1. Construction

Target: `T2 = (U & V) & ((U | W) & X)`. The learned parent `(a&b)&(c&(a|d)) -> b&(a&c)` rewrites it to `V & (U & X)`. That
makes `S = U & X` a single subtree, which is where the new gap must open.

| Piece | Definition |
|---|---|
| U, X | random minimal terms, sizes 3-7, over the same 2-4 atoms |
| V, W | V a minimal term of size 3-5 on 2-3 fresh atoms; W a fresh atom |
| D0 | `S -> S*`, S* the Local8 representative. Fixed by the generator, independent of any learner |
| T3 (primary) | `Z & inst(S)`: S with compound operands on fresh atoms, beside a fresh operand Z, as in `V & S` |
| T3_bare (stricter) | `inst(S)` without Z |
| Decoy | T2 with the second U replaced by an atom permutation of it |

## 2. Inclusion gates

Every gate uses the full normaliser and the law the learner actually acquires.

| Gate | Requirement | Why |
|---|---|---|
| G1 | more than 4 essential atoms | whole-tree Local8 cannot apply |
| G2, G3 | census7 and Local8 each save 0 on T2 | barrier before P |
| G4 | census7 + P shrinks T2 | P is the key |
| **G5** | Local8 improves the result | **the gap Family U lacked** |
| **G6** | census7 + P leaves S unchanged | **D0 is not already derivable; Family U fails this** |
| G7 | census7, Local8 and census7 + P save 0 on T3 and T3_bare; D0 saves > 0 | only a descendant can help |
| G8 | decoy ties the shallow descriptor and is inert | key-tie test for R3 |

Each shape must also have a D0 distinct, up to renaming, from all earlier ones. **Learning success is not a gate.**
Selecting on it would make M4 pass by construction.

## 3. Preflight (60 shapes per seed)

| | Seed 30800 | Seed 30801 |
|---|---|---|
| Accepted / distinct canonical T2 and D0 | 60 / 60 | 60 / 60 |
| Proposals needed (acceptance) | 29,632 (0.20%) | 22,631 (0.27%) |
| Mean size T2 -> after P -> after gap | 23.7 -> 15.3 -> 11.8 | 23.6 -> 15.4 -> 11.9 |
| D0 sound on all worlds | 60 | 60 |
| R2 key fires on T2 / on decoy | 60 / 0 | 60 / 0 |

Outcomes, measured on every accepted shape (learner with census7 + P_9 only, shown T2 once):

| | Seed 30800 | Seed 30801 |
|---|---|---|
| Acquires a sound descendant | 60/60 | 60/60 |
| Acquires anything with P blocked in gaps | 0/60 | 0/60 |
| T3 nodes saved: full / no descendant / no P | 5.88 / 0 / 5.88 | 6.17 / 0 / 6.17 |
| T3_bare helped | 0/60 | 0/60 |
| Distinct learned laws | 38 | 39 |

## 4. Cross-shape transfer

Learn from the first k shapes of seed 30800, then answer the 60 T3 targets of seed 30801. "Novel" means the law that target's
own T2 would teach is not in the library.

| Training shapes | Descendant laws | T3 helped | Novel targets helped | Mean saving on novel |
|---|---|---|---|---|
| 0 | 0 | 0/60 | 0/60 | 0 |
| 5 | 3 | 20/60 | 9/49 | 1.5 |
| 10 | 8 | 49/60 | 27/38 | 4.6 |
| 20 | 13 | 58/60 | 34/36 | 6.0 |
| 60 | 19 | 59/60 | 35/36 | 6.2 |

This is one training order and one seed pair. 15 of the 60 test shapes share a D0 with the training set. A novel target can
still be an instance of a more general law already held; that is the transfer being measured.

## 5. What this says about the sweep design

1. **Same-shape results are nearly guaranteed.** Local8 exposes the gap, the learner lifts the whole residual, and T3 has the
   same context. M4 and M5 on a learner's own shapes would therefore confirm mechanism, not discover anything.
   **The primary endpoint should be held-out shapes**, where the 5-to-20-shape range is informative.
2. **Learned laws are context-bound.** The learner generalises only the whole residual, so it learns `Z & S -> ...`, never
   `S -> ...`. T3_bare is 0/60 everywhere. My first T3 omitted Z and nothing fired; I added Z on seeing that, justified by the
   post-P position of S. T3_bare stays in the protocol so this limit remains visible.
3. **Shapes are not independent.** 60 shapes give 38 laws, and the two seeds share 17. The unit of replication stays the
   history, and results should also be grouped by learned law.
4. **The family is specific to the learned form of P_9.** With the literal `U & (V & X)` the gap is open on 1 of 60 shapes per
   seed. Family V must be regenerated if the learner's parent law changes.

## 6. Proposed sweep (not run, needs a GO)

- 30 histories per sweep, 60 natural background tasks, then P_9. Each history draws its own shapes.
- Training dose 5, 10 or 20 shapes; 20 held-out T3 and 20 T3_bare per history, with no D0 in common with training.
- Arms A-E as built. Primary contrast: A minus C on held-out T3 at dose 10, interval over histories.
- R0-R4: the same T2 shapes and their decoys arrive before P_9. Report savings at episode 51 and after each later Tier-2
  arrival, since in K-control forward learning caught up after one. With many shapes, catching up should take longer; that is
  the real test of replay.
- Natural tasks stay in every arm to detect regressions. Histories where background already taught P_9 are reported
  separately.
- Before any fresh stage: freeze generator, gates and thresholds, and report how many fresh D0s were already exposed.

## 7. Limits

Accepted shapes are about 1 in 400-500 proposals, so this is a constructed stress family; it says nothing about how common
such chasms are. All shapes share one parent and one scaffold. Family C and conditional descendants remain untested.
