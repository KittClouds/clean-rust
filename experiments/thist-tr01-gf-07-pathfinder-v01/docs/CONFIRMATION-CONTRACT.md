# GF07 · confirmation contract (frozen before the confirmation run)

Written 2026-12-13, before any confirmation output exists. The SHA-256 of this file is recorded in
`receipts/CONFIRMATION-FREEZE.json` together with the git blob ids of the code that will run. After the
freeze nothing in `native/src`, `native-fb/src` or this file changes before the confirmation completes. If
a criterion fails, it is reported as failed. There is no rerun with other seeds and no edited criterion.

## Fresh seeds

Development used seeds 20261214 (search, scopes, persistence, typed), 31 (First Breath quick), 777/778
(quick) and 5 (persistence quick). Confirmation uses seeds never run before:

| run | binary | seed | set |
|---|---|---|---|
| C-search | `p_search` | 91827364 | confirm (random anchors, 8 queries; GF02 16) |
| C-fb | `p_fb` | 55443322 | confirm (24 queries per population) |
| C-scope | `p_scope` | 66778899 | 8 queries |
| C-persist | `p_persist` | 13572468 | confirm (12 readers, 120 edits, 40 motion steps) |
| C-typed | `p_typed` | 24681357 | the typed tasks are re-drawn; the 28 development queries are deterministic and are reported, not confirmed |
| C-tests | `cargo test --release` in `native/` | fixed seeds in tests | all tests |

## Frozen planner constant

`planner(cap)` with cap = **0.25** (arm `planner25`; chosen on the development set, `results/s2/planner-dev.json`, by the rule
below and written here before the freeze; selection output `results/s2/planner-selection.json`: median regret 0.984, max 2.38, max over relaxed 2.09 on the development cells). Rule: among caps {0.02, 0.05, 0.10, 0.25}, take the cap with the
lowest median over (population, scale) cells of planner ms / min(relaxed ms, ball ms). Ties go to the
smaller cap.

## Criteria

- **K1 exactness.** Every exact arm (every `p_search` arm; `p_fb` relaxed, ball, ball_inc,
  fb_frontier*, fb_ta*; `p_scope` scoped_relaxed, ball_inc, adaptive50, fb_frontier128, fb_regions128)
  equals the exhaustive (or scan) ranking bit-for-bit on every query. Every reported floor is at most the
  true floor. Required: 0 mismatches and 0 floor violations.
- **K2 First Breath bound.** 0 interval violations over all audited rows. FOX live-payload scores
  bit-identical on all compared rows.
- **K3 persistence.** Engines stateless, immune and frontier: 0 wrong reads and 0 floor violations in every
  lifecycle cell. Motion reuse: 0 wrong and 0 floor violations. Broken controls are caught: frontier_stale
  has more than 0 wrong reads in at least half the non-remote cells, and immune_latest has more than 0 wrong
  reads in at least one cadence-0.2 cell. The stale-outsider sequence gives frontier correct, stale wrong.
- **K4 planner regret.** Over the C-search cells, the median of planner ms / min(relaxed ms, ball ms) is at
  most 1.25, and the maximum of planner ms / relaxed ms is at most 2.0.
- **K5 frontier economy.** In lifecycle cells with regime local or mixed at e = 0.05, the frontier engine's
  lifecycle time is no greater than the immune engine's in at least 75 % of cells.
- **K6 typed search.** A* and Dijkstra agree on the typed distance in all tasks. A* settles no more product
  states than Dijkstra in total for every automaton. The similarity beam (τ = 0.3) misses more than 50 % of
  the planted bridge targets for every automaton.
- **K7 tests.** All `native` tests pass.

Exploratory results not under this contract: per-arm timings other than K4/K5, the phase diagram, scope
timings, the real informational tasks (development queries only), and crowding.
