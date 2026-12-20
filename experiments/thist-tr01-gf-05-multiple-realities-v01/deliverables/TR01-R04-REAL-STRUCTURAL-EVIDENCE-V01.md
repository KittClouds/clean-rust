# R04 · Real recorded relations of this repository

Campaign `thist-tr01-gf-05-multiple-realities-v01` · exploratory research · authority: proposed · qualification: HOLD · review: AI only

Evidence: `results/real.json`, `scripts/export_real.py`, `results/reference-independent.json`. Regenerate with `scripts/build_deliverables.py`.

Exported read-only from commit `531e402452020f811d31ae47cd07e60f34d6436e`: ids and edges only, no names, messages or addresses. These are three recorded relations, not a sample of anything.

| relation | nodes | edges | several parents | reachability pairs | width | dimension | closure B | dense B | sparse B | intervals B | wrong |
|---|---|---|---|---|---|---|---|---|---|---|---|
| commit lineage | 727 | 727 | 1 | 263901 | 1 | dim <= 2 | 66157 | 4362 | 8724 | 11636 | 0 |
| crate path dependency, all | 1699 | 2056 | 531 | 3380 | 1114 | dim >= 3 | 361887 | 3798964 | 22520 | 36356 | 0 |
| crate path dependency, without experiments/ | 247 | 651 | 108 | 1337 | 122 | dim >= 3 | 7657 | 61750 | 4720 | 6156 | 0 |

- Lineage is nearly a chain (one merge): width 1, dimension 2.
- Both dependency graphs have **dimension at least 3**, each with a verified witness. Two-coordinate order embeddings cannot represent them exactly.
- The dependency export could not resolve 1948 path entries with no tracked package at the target, 45 absolute paths and 13 paths outside the repository. The graph is what the tracked manifests support, no more.

## Git object containment

40,498 distinct objects, 47,447 edges, 2,178 objects under several directories (at most 422).
Packed closure would be 205,041,374 bytes; the interval index is 704,836 bytes, built in 10 ms,
0 wrong answers on 10,000 sampled pairs (checked by traversal, not exhaustively).
Path counting gives 90,942 occurrences; with the 653 paths folded because one directory lists the same object twice
this equals the 91,595 tracked entries plus the root (reconciles: True).

This is the campaign's clearest real case of one identity with many occurrences.

## Two relations over the same crates

| population | directory-contains pairs | depends pairs | in both, same direction | in both, opposite direction | union acyclic |
|---|---|---|---|---|---|
| all crates | 441 | 3380 | 10 | 13 | False |
| without experiments/ | 12 | 1337 | 0 | 9 | False |

Both relations are acyclic alone and their union is not. Storing them as one "parent" relation would have manufactured cycles from real data.

## Not done

Research lineage, artifact derivation and computational inheritance from the Library were not used: no admitted, complete edge export was available to this campaign. No relationship was invented to stand in for them.

## Independent check

Plain Python, different algorithms where available: 3000 orders for dimension (0 disagreements),
60 transition matrices against the definition with exact fractions (0 failures), and width, pair counts and cross-relation counts on the real graphs (all agree: True).
It is still the same author and the same session: not an independent review.
