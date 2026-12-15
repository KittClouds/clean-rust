# AE-04R "The Geometry of Transfer": scientist handoff

Campaign `alpine-ettin-ae-04r-geometry-of-transfer-v01`. Authority: **proposed**. Qualification: **HOLD**.
Review: single AI agent. Not human-adjudicated, not independently reviewed. No subagents, no swarm.
Predecessor (append-only, untouched): `research:run:alpine-ettin-ae-04-geometry-of-foresight:ae04-20261208t023316z:a001`.

## 1. What ran

| Stage | Result | Where |
|---|---|---|
| R00 adjudication | Predecessor custody 39/39 unchanged; readback 38/38. Coverage: 800 AE-04 instance-budgets, 480 by policy enumeration, all 800 by history-tree recursion. Compiled policies re-executed on 72 instances: 762 optimal decisions, 0 suboptimal. Scale-defect regression detects the defect. | `manifests/PREDECESSOR-SOURCE-VERIFICATION.json`, `INDEPENDENT-REFERENCE-COVERAGE.json`, `SCALE-DEFECT-REGRESSION.json`, `POLICY-REEXECUTION-VERIFICATION.json` |
| R01 transport and economics | Relabelled held-out lookups 240/240 exact per pass. Charged saving (fill included) median 0.585; relabelings-only 0.768. Kill rule (>= 0.20) **not triggered**. Negative controls: 300/300 variant lookups refused. | `manifests/R01-TRANSPORT-KILL.json`, `manifests/SEED-BLOCK-AUDIT.json` |
| W1 to W5 | W3, W4, W5 reproduced. W1 realised by construction inside a declared family. **W2 not reproduced** in the searched family. | `manifests/ANALYTICAL-WITNESSES-AE04R.json` |
| R02 ARO | Value curves insufficient on 3/132 (C0) and 6/132 (C1). Local posterior-state tables exact on 132/132 both. | `manifests/R02-R05-COMPOSITION-BOUNDS-NULL.json` |
| R03 composition | Factored equals joint exact on 132/132 (C0 multiplicative, C1 additive). Frontier-only negative control: regret up to 1/16 (C0), 1/8 (C1). | same |
| R04 Lagrangian bound | Valid on 132/132 instances for every lambda in a 41-point grid. Gap min 0, max 1/8, mean 0.056. | same |
| R05 architectural null | Monolith and separated specimens identical on 132/132 under matched information. No declared asymmetry admitted. | same |
| R09 provenance and continuation | Full restoration identical 15/15. CR1 (pending record lost) identical in log, diverged in charged queries 15/15. CR2 and CR0 diverged 15/15. Refusals: tamper 15/15, signature 15/15, stale 15/15, key mismatch 15/15. | `manifests/R09-PROVENANCE-CONTINUATION.json` |
| Verification | 8/8 injected defects detected; 0 clean false alarms. | `manifests/INDEPENDENT-VERIFICATION-AE04R.json` |

Dispositions: `manifests/GATE-DISPOSITION-AE04R.json`, `manifests/HYPOTHESIS-DISPOSITION-AE04R.json`.
Open obligations: `manifests/AE04-OUTSTANDING-OBLIGATIONS-MATRIX.json`. Lacey packets: `manifests/LACEY-PACKETS-AE04R.json`.

## 2. What did not run

- L5, L6 (metareasoning certificate), L9, L11, G5, G7, H12, H13, H14, H17, H20, H21: **Not executed**.
- The conditional sweep (ECE2, DRD, BINOCULARS, recipient elicitation, Markov-switching retraction, debt frontiers) did not run, because no localised positive asymmetry appeared.
- H18 (continuity with pending feedback from AE-03) is only partly addressed by R09, on a different policy object.
- H22 (AE-05) remains **Not admitted**.
- Notebook links are **blocked**: no authorised write route. Note ids are recorded as provenance only.
- Git commit and push: **not done**.

## 2a. Registration: PENDING

The Library is **not** updated with artifacts. Three run records exist as `planned` with zero artifacts: `ae04r-20261208t035033z` attempts a001 (interrupted, invalid classes), a002 and a003 (pipe timed out after about 16 s during artifact ingestion of 51 files). Nothing has been made "final". Details and the next step are in `manifests/REGISTRATION-READBACK.json`. The local manifest is `REGISTRATION-MANIFEST.json` and the freeze is `manifests/SOURCE-AND-GENERATION-FREEZE.json`.

## 2b. Reconciliation 01: literal W1, W2, C0 and CR arms

The first run did not implement four brief definitions literally. The first-run manifests are unchanged. Only the missing pieces were run. See `manifests/RECONCILIATION-AE04R-01.json`.

| Item | First run | Literal (brief) | Result |
|---|---|---|---|
| Engine | — | Does `ae04.exact` support constructive state transitions? | **No.** It models a fixed latent world with Bayes updates only. Each action can be used once, and the reward is terminal accuracy. Literal W1 and W2 are Implementation blocked there. They now run in a separate minimal exact engine, `ae04r/constructive.py`. |
| W1 | Identification family with the same numbers (coincidence) | A succeeds with probability 1/2 per attempt (permanent, value 1); B is certain (value 0.4); shared budget 2 | **Supported.** Frontiers A 0, 1/2, 3/4 and B 0, 2/5, 2/5. Fixed 9/10, adaptive 19/20, Δ 1/20. Checked by recursion, enumeration of all 13 policies, and the stated policy. |
| W2 | Identification family, not found (Inconclusive) | A needs 2 actions for value 1; B needs 1 action for 0.4; budget 2 | **Supported.** Greedy takes B first and gets 2/5; the optimum is 1. A's frontier (0, 0, 1) is not concave. |
| C0 | Multiplicative objective with one shared budget | Independent components, independent objectives | The first-run "C0" is reclassified as a **C1×C2 hybrid**; its numbers stand under that label. Literal C0 (separate budgets, additive): joint optimum equals the sum of local optima on **264/264**. Coordination overhead about ×38.5 (provisional). C1 and R04 stand. |
| CR arms | "CR0" = budget lost, "CR1" = pending lost, "CR2" = used-action set lost | CR0 reference; CR1 execution state; CR2 execution + developmental state without the pending queue; CR3 full bundle | Remapped: first-run "CR1" is literal CR2; "CR2" and "CR0" are ablations X-AVAIL and X-BUDGET. **Literal CR1 run in new fresh processes:** log identical 15/15, +1 charged query on every episode, rebuilt table identical to the bundle 15/15. CR3 control 15/15. |

Reading of CR1: execution state only. The developmental state (the compiled table) is rebuilt by cold DP and charged. A stricter reading ("no reconstruction allowed") was not run. With this reading, CR1 and CR2 diverge only in charged queries. The table matters for cost, not for the trajectory, in this fixture. The literal CR1 run used a new per-run test key and new bundle files (`receipts/R09-CR1L/`). Their bodies are identical to the first-run bundles.

## 3. Disclosures you need before reading any number

1. **AE-04 populations were touched.** R00 coverage recomputed exact values over AE-04's own dev and held-out seed blocks (5000, 6000). The AE-04R precommitment now classes those as protected. No AE-04R decision was tuned on them. See `contracts/AE04R-SEED-BLOCK-AMENDMENT-01.json`.
2. **The AE-04R population blocks were amended before use.** The precommitted dev (7000) and held-out (8000) blocks overlapped AE-04 seed clusters, with 48/60 and 36/60 seeds in overlap. The amended blocks are 30000 (dev, smoke only) and 40000 (held-out). The component library at 7500 has no overlap and was kept.
3. **The AE-04 early end was my decision.** No usage limit appears in the transcript. See `manifests/EXECUTION-TERMINATION-DISPOSITION.json`.
4. **Some first versions were overwritten.** The first R09 run showed no log divergence for CR1 and was re-run with charged-query accounting. The first W2 and W4 versions were also replaced. Their outcomes are described in the disposition, not preserved as files.
5. **Timings are provisional.** They are wall-clock on a busy host, measured in pure Python with Fractions.

## 4. Scope limits that matter for interpretation

- **R01 is relabelling-only.** The canonical form covers world permutation and action renaming. Outcome-symbol renaming is not canonicalised, so it is refused even though the decision table is unchanged by it. This is a coverage gap, not a result.
- **The R01 saving is an amortisation over four relabelings per base.** Stored policies are walked; they are not re-solved. This shows reuse is cheap for isomorphic copies. It is not a transfer claim.
- **The composition family is one frozen library of 12 four-world components** from uniform binary channels. It is not a held-out structural family. X14 is Not executed.
- **(Superseded by 2b: literal W2 is Supported.)** W2 was not reproduced in the first run. I searched uniform-prior binary families with reliabilities 1, 9/10, 4/5 and 3/4 (5287 and 716 optimal instances). I did not search ternary channels or non-uniform priors. Inconclusive, not falsified.
- **R05 is a null in one comparison.** Separated and monolithic specimens are both exact, so they agree by construction. It rules out a value asymmetry in this setting, not every architectural asymmetry.
- **R09 CR1 divergence is in charged queries, not in the log.** The log of the lost-pending restore is identical, because a deterministic policy re-issues the same action. The divergence is one extra environment query. I chose that definition; say if you want a different one.
- **The per-run test key is not custody.** It was generated per run, passed through the child environment, and never written. Bundles in `receipts/R09/` cannot be re-verified after the run. They are local receipts only and are not registered.

## 5. Twenty questions for you

1. Do you accept the amended seed blocks (30000 and 40000) as the AE-04R populations, given the overlap audit?
2. Do you accept that R00 coverage touched AE-04's dev and held-out blocks, and is any AE-04 conclusion now contaminated?
3. Should the charged saving count the cache fill (the stricter reading I used), or only relabelling-time work? The kill rule did not say.
4. Is a 58 % saving at small scale enough to justify keeping canonical reuse, or must it be measured at larger action pools and budgets first?
5. Should outcome-symbol renaming be added to the canonical form? It is harmless to the decision table and currently refused.
6. Is W2 Inconclusive acceptable, or do you want a wider family (ternary channels, non-uniform priors) before the witness is closed?
7. Should the R05 null be recorded as falsifying architectural separation in general, or only under matched exact information?
8. Is CR1 correctly classed as a divergence in charged queries, given the log is identical?
9. Which relabelling classes count as admissible transport: only world and action permutations, or also outcome symbols?
10. Does the component library need held-out structural families before any composition claim is admitted (X14)?
11. Is the R04 gap (mean 0.056, max 1/8) acceptable for a bound that is used only to certify validity, not optimality?
12. Should the Lagrangian grid be refined near the minimiser before the bound is quoted?
13. Is the verification set (8 defects) sufficient, or should the mutant gates be exercised through the real child processes?
14. Should H18 (AE-03 continuity) be re-executed directly, rather than addressed by the R09 fixture?
15. Do you want acquisition-debt (L11) measured now that the achieved-expenditure ledger exists, or deferred?
16. Should the superseded first runs (R09 v1, W2 v1, W4 v1) be reconstructed for the record?
17. Is a Notebook write route to be provisioned, so the note links can be made?
18. Should registration be treated as complete once readback matches, or should the write receipts be reviewed by a human first?
19. Which of the Not-executed items should be the first priority for the next expedition?
20. Is the AE-05 cooperation gate still closed, given that H22 is Not admitted?
