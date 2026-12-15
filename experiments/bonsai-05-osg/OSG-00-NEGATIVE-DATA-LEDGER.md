# BONSAI-05 · OSG-00 Negative-Data & Boundary Ledger

Preserves every negative, parity, and scope-boundary finding from `OSG-00` as reusable scientific knowledge.

---

### `ND-OSG00-01` — Graph Representation Adds Zero Semantic Capability Over an Equivalent Complete Flat Reference
- **Source:** [OSG-00-STATE-CORRECTNESS-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/OSG-00-STATE-CORRECTNESS-RESULTS.json), [OSG-00-ACQUISITION-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/OSG-00-ACQUISITION-RESULTS.json)
- **Finding:** Holding semantics and acquisition policy constant, `CompleteFlatEngine` (`B1`, `B2`, `B3`) achieved **`288/288 (100.0%)`** exact BLAKE3 canonical state and disposition parity with `IndexedGraphEngine` (`C0`, `C1`, `D`). Semantic safety (`252/288` with `36` unsafe closures on `B0` → `288/288` with `0` unsafe closures on `B1`/`C0`) comes from explicit provenance ancestry, justification maintenance, and authority separation — NOT from graph layout alone. The indexed graph earns its place strictly on execution locality, build/update scaling, and explanation latency.

### `ND-OSG00-02` — Scaling Frontier (`N = 256..4,096`) Measures Localized Updates (`affected = 1.0`), Not Wide-Cascade Invalidations
- **Source:** [OSG-00-RESOURCE-FRONTIER.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/OSG-00-RESOURCE-FRONTIER.json)
- **Finding:** In `scaling.rs`, derived nodes at index `p_idx >= n_roots` selected parents from `[p_idx - 16, p_idx)`, decoupling root sources `0..15` from deep chains at `N >= 256` (`graph_affected_subgraph_mean = 1.0` at `N = 256, 1024, 4096` vs `2.4–2.5` at `N = 64`). Therefore, the measured `70×–825×` update speedups (`23,937 µs` flat vs `29.0 µs` graph at `N = 4,096 dense`) rigorously prove `O(affected)` vs `O(N)` locality for localized updates, while **wide-cascade invalidation** (`25%–50%` affected subgraph at `N = 4,096`) remains an explicitly open scaling regime for `OSG-01`.

### `ND-OSG00-03` — Public-Contract Optimal Planning Cannot Match Clairvoyant Hindsight Under Hidden Provider Unavailability
- **Source:** [OSG-00-ACQUISITION-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/OSG-00-ACQUISITION-RESULTS.json)
- **Finding:** On `W10_AlternativePathsPlusPartialProviders` (`24` eval worlds), exact public-contract AND/OR path planning (`D = B3 = O_pub = 27.88`) incurred **`+5.13` units (`+22.5%`)** above the clairvoyant hindsight lower bound (`O_clair = 22.75`), driving an overall multi-path gap of `+1.71` units (`26.24` vs `24.53`). Any legally constrained executable planner must probe a declared-available cheaper path before observing an `Unavailable` response and replanning.

### `ND-OSG00-04` — Myopic Greedy Recovers Quickly When Trap Entry Cost Is Small and Budgets Are Non-Binding
- **Source:** [OSG-00-ACQUISITION-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/OSG-00-ACQUISITION-RESULTS.json)
- **Finding:** Although `D` beat Greedy `C1` on **`72/72` (`100%`)** multi-path worlds (`72` wins / `0` ties / `0` losses, 95% CI `[-2.35, -2.03]`), the relative cost reduction vs Greedy was **`7.67%`** (`26.24` vs `28.42`), far smaller than vs Fixed (`-75.24%`) or Random (`-72.07%`). Once Greedy pays the `1–3` unit trap probe, the remaining `85–120` unit trap step loses to the `10+10` alternative on step 2. Under generous budgets without irreversible lock-in, myopic greedy traps penalize only the wasted probe cost.

### `ND-OSG00-05` — Real-Brick `Frizz WTNS-008` and `WITNESS` Authority Adapters Remain `NOT_DEMONSTRATED`
- **Source:** [OSG-00-ADAPTER-COMPATIBILITY-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/OSG-00-ADAPTER-COMPATIBILITY-RECEIPT.json)
- **Finding:** Only `NeonDiscoveryAdapter` achieved `VERIFIED_ARCHIVED` against real frozen discovery records and archived Rust boundary structs. Because `WTNS-008` State-3 and `WITNESS` State-4/State-5 archives remain custody-closed, those adapters were tested solely against explicitly labeled synthetic schema fixtures and carry formal status **`NOT_DEMONSTRATED`**. Fixture correctness in `OSG-00` does not establish real-world operational safety or cross-system integration readiness.
