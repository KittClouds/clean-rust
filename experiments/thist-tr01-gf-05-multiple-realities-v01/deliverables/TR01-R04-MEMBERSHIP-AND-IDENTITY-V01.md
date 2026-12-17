# R04-A · One identity, several realities

Campaign `thist-tr01-gf-05-multiple-realities-v01` · exploratory research · authority: proposed · qualification: HOLD · review: AI only

Evidence: `results/r04a.json`, `tests/controls.rs` c19-c21. Regenerate with `scripts/build_deliverables.py`.

## What the historical forest does

Source: the `lorentz_tree` module at `aeb190211a56f5e214672e559cd3f679ba56d631`, compiled unchanged under `native/src/legacy/`.

| observed behaviour | value |
|---|---|
| second parent for one identity inside one tree | duplicate membership: tree=a, node=x |
| membership of one identity in a second tree | True |
| occurrences of an identity per tree | 1 |
| moving a point is seen by every tree that holds the identity | True |
| writing the public node map can create a cycle | cycle rejected: tree=a, node=x, parent=x |

The forest already separates trees. It cannot give one identity two parents in one reality, two positions in two realities, or two occurrences in one.

## The atlas built here (`native/src/membership.rs`)

Separate objects: identity (a number), semantic anchor (shared, never copied), reality (relation contract, frame, structural revision, metric revision), occurrence, declared non-membership, coordinate, and the transitions that claim frames are equivalent.

| required behaviour | result |
|---|---|
| membership states for six identities | member x1, member x1, member x2, explicit non-member, inapplicable, unknown |
| one identity with two occurrences, one of them with two parents | True |
| relocation leaves the structure untouched | True |
| a commit leaves other realities untouched | True |
| an earlier reader keeps its generation | True |
| failed validation publishes nothing | True |
| stale transaction | stale transaction |
| retiring an occurrence that has successors | occurrence still has successors |
| retired numbers are reused | False |

Absence has four different meanings here and they are never merged: unknown, explicit non-member, inapplicable, and member whose coordinate was not acquired.
A change of relation contract advances the structural revision, so observations made under the old meaning are stale.
A commit that leaves the transitions path-dependent is refused (control c21).

## Cost and its limit

| occurrences | membership payload bytes | bytes if each membership copied a 1024-d f32 anchor | relocation commit µs | structural commit µs |
|---|---|---|---|---|
| 1000 | 36244 | 4096000 | 1.0 | 184.6 |
| 10000 | 360244 | 40960000 | 1.2 | 1886.5 |
| 100000 | 3600244 | 409600000 | 4.8 | 22389.3 |

Coordinates are copied one chunk of 1024 at a time. **A structural edit still copies the whole reality's structure**, so its cost grows with size.
A persistent adjacency structure would be the next repair; it was not built.
