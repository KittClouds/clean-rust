# `ABYSS-a002` — Baseline Fairness & Control Disclosure

*Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only_self_audit`*

## 1. Matched Information & Resource Accounting (`AB2-03` · 7 Controls)

All 7 controls ran on identical hostile input (`16` units, critical subset `{2, 7, 13}`, `e = 1` cliff `{0, +1}` on unit `2`, `e = 254` cliff `{-1, 0}` on unit `7`, required `d_min = 4`), billed under the pre-committed exchange rates in `AB2-HOLDOUT-LOCK.json` (`round_r = 10`, `w_touch = 1`, `n_fwd = 20`, `c_cpu / 100 = 1`):

| Control | Knows Cliffs? | Knows Critical `{2,7,13}`? | Role |
| --- | :---: | :---: | --- |
| `1_Direct_Individual` | Yes | Yes | Zero-synthesis baseline (`12r / 12wt / 0 cliff`) |
| `2_Fixed_Naive_624` | **No** | **No** | **Negative control only** (`[6,2,4]_3 × 2` -> `2` cliff hits; NOT the strongest engineer rival!) |
| `3_Constraint_Aware_Eng` | Yes | Yes | Conventional constraint-aware engineer (disjoint `1`-hot repeat blocks, `0` cliff hits) |
| `4_Adaptive_Conv_Sel` | Yes | Yes | Greedy conventional block selection (`8r / 12wt / 0 cliff`) |
| `5_Seeker_No_Jester` | Yes | Yes | Exact backtracking cliff-safe synthesizer (`5r / 12wt / 493 synth_ops`) |
| `6_Seeker_With_Court` | Yes | Yes | Adds Jester warm-seed cache + Sentinel verification (`5r / 12wt / 153 synth_ops`) |
| `7_Bounded_Offline_Opt` | Yes | Yes | Offline min-round / min-`W_touch` lower bound (`5r / 12wt / 0 synth_ops`) |

### Crucial Caveats (Honest Disclosure)

1. **`2_Fixed_Naive_624` is intentionally a negative control** illustrating the cost of ignoring exponent cliffs and critical-unit scoping; fair superiority of `Seeker` must be judged against `1_Direct_Individual`, `3_Constraint_Aware_Eng`, and `4_Adaptive_Conv_Sel`.
2. **`AB2-03` Court (`6_Seeker_With_Court`) model:** The Court's reduced `synth_ops` (`153` vs `493`) models a warm-seed hit + Sentinel verification step with `+30` CPU overhead rather than a full end-to-end multi-process Court IPC round-trip.
3. **`H10` (`HC-Direct-Crossover`) synthetic cost model:** `H10` applies the exact declared linear exchange rates to modeled synthesis amortization (`420`) and round growth (`5 + N/8`) to show the `FL-08` crossover at `N = 32` — below `N = 32`, direct individual interrogation wins on total cost.
4. **Evidence Firewall:** `development` (`220000`), `exploratory challenge` (`550000`), and `sealed qualification` (`910000`) seeds are separated in `AB2-HOLDOUT-LOCK.json`. Historical inventory (`AB2-00`) was run read-only skipping `691` blocked/sealed entries.
5. **Synthetic Substitute Disclosure (`AB2-05` / `AB2-06`):** Although real `LFM3` (`24` files) and `R-GCN` (`1` file) checkpoints exist on disk, `AB2-05`/`AB2-06` executed zero-float synthetic BF16 substitutes inside Odin rather than parsing `.pt` pickle or `3.46 GB` `.safetensors`.
