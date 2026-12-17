# Attempt ledger · thist-tr01-gf-04-geometry-of-order-v01

Recorded from the working session. Superseded readings are kept, not overwritten.

| # | attempt | outcome | action |
|---|---|---|---|
| 1 | build of `relation.rs` with a placeholder helper for reflexivity | compile failure | helper removed |
| 2 | first cone reference run: a source comment named the wrong nudge direction as leaving the cone | comment wrong, numbers right | comment corrected |
| 3 | FP64 application tolerance 1e-12 on boundary fixtures | worse than no tolerance | kept as a negative control |
| 4 | distance-first order measured with FP64 coordinates | wrong on deep trees | 400-digit rebuild added; FP64 entries marked |
| 5 | sector variant of the cone-arc layout without a window clamp | arcs of different branches could nest | clamp added |
| 6 | first transport study without a rotation control | origin-stabiliser question untested | rotation and large translation added |
| 7 | first stabiliser rule stamped the origin as moved for every pair | marked every observation stale | rule restricted to pairs whose endpoints share a motion |
| 8 | closure audit on a near-complete accepted relation (H0-SCALE, DocumentContainment) | too large to walk | audit threshold added and reported as not audited (before the lock) |
| 9 | search for the scientist archive | not found | reconstructions, labelled as such |
| 10 | first full reproduction (a002) | every step ran; comparison failed on three files, no numeric difference | stale `construction-atlas.json` (predated an audit field) kept in `results/superseded/` and regenerated from locked sources; input paths normalised; rerun as a003 |

## Change lock
`manifests/EVALUATION-LOCK.json` holds the source hashes frozen before the fresh fixtures first ran. Added after the
lock, without changing any locked source: `native/tests/controls.rs`, `scripts/reproduce.py`,
`scripts/build_deliverables.py`, `scripts/preserve_gf04.py`, `scripts/register_gf04.py`, `scripts/wb.py`.
Locked sources changed since the lock, as checked by the reproduction run: none.
