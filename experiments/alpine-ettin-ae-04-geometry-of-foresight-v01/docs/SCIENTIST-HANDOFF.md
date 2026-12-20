# Scientist handoff — AE-04, The Geometry of Foresight
Proposed evidence. Qualification HOLD. One AI agent; not human-adjudicated; not independently reviewed. **This expedition is partial.** Several commissioned stages were not run (listed in Section 4). The answers below say which are answered, and which are not.

## 1. Short answer
Exact foresight helps where observations are noisy, partial or restricted, and greedy one-step rules are provably wrong in constructed cases. Foresight adds nothing where observations are complete and noiseless (position code). Learned mechanisms were not built in this expedition. Compilation of exact belief states is exact but has not been shown to help on unfamiliar targets. AE-05 cooperation is **not admitted**.

## 2. The twenty-two questions
1. **Where does exact greedy information gain fail?** Constructed fixture A3: entropy-greedy takes the single most informative experiment and reaches MAP accuracy 3/8, against 1/2 for the best fixed pair. On random identification worlds, entropy-greedy regret was rare (0–2 of 40 per cell, mean ≤ 0.004).
2. **Where does greedy target-risk acquisition fail?** A2: greedy 3/4 against optimum 1, because two individually worthless experiments are jointly perfect. Random worlds: positive regret in 0–25 of 40 instances per cell (zero in the restricted pool at budget 3), mean 0.007–0.09.
3. **Where does foresight improve a fixed design?** Random noisy, partial and restricted worlds: adaptive exceeds the best fixed sequence in 0–25 of 40 instances per cell, depending on cell and budget (dev and held-out; zero in the restricted pool at budget 3). Zero on the complete noiseless position code.
4. **Where does feedback add value?** A4 witness (gap 1/4). Random atlas cells (above). Not on complete noiseless position code (gap 0 exactly).
5. **When is adaptivity unnecessary?** Complete noiseless observations with the position code (four fixtures, gap 0 exactly). Restricted territory at budget 3 (0 of 40). Note: noiseless random worlds do show gaps, so the condition is structural, not just noiselessness.
6. **Which inexpensive approximations approach optimal planning?** Depth-2 receding horizon: mean regret 0.003–0.016 on atlas cells, zero on 25–38 of 40 per cell. Depth-1: worse. ECE2, DRD and BINOCULARS were **not implemented**, so they are not answered.
7. **Can unnecessary internal computation be certified and avoided?** **Not answered.** No certificate was built. A one-step stopping rule is shown to be unsafe (cost loss up to 1/5).
8. **Can acquisition policies be compiled exactly?** Yes, on reachable belief states: the normalised posterior with available actions and budget. 0 mismatches over 72 instances (`POLICY-EQUIVALENCE-VERIFICATION.json`). Not tested on unfamiliar targets.
9. **Which planning-state distinctions must survive compression?** The normalised posterior, available actions and remaining budget. The recommended action alone is insufficient: the posterior-blind control loses value in 52 of 72 instances.
10. **Can compiled policies acquire unfamiliar functions economically?** **Not executed** (G7).
11. **Does ordinary caching explain the improvement?** Exact belief-state compression is a cache over the DP, so it is not a new mechanism for unseen targets. Whether the economics survive unfamiliar targets is **not answered**.
12. **When do learned mechanisms earn their cost?** No learned mechanism was built here. AE-03's result stands: never in the territories it tested.
13. **Which provenance distinctions are indispensable?** Under the declared model: identity (for replays), dependence groups (for shared latent error) and derivation ancestry (for authority). Content-only deduplication undercounts independent identical captures; identity-only counting overcounts shared error and derived consequences (`EVIDENCE-DEPENDENCE-VERIFICATION.json`).
14. **Can synthetic experience preserve its ancestral authority?** Under the declared model, derived records are excluded from corroboration and retracting the ancestor invalidates them. Whether a learner respects this was **not tested**.
15. **What state is sufficient for retraction and continuation?** Static independent model: per-capture evidence with identity and group metadata is sufficient for exact retraction (checked). Markov-switching retraction: **not answered** (AE-03: likelihood division fails). Continuation with pending feedback: **not re-run** (E5).
16. **Can recipient understanding be acquired economically?** **Not answered.** Elicitation was not measured (F5).
17. **What is the minimum useful recipient representation?** **Not answered for arbitrary decisions.** The F1 witness shows MAP confidence and entropy do not determine the right observation for a pair of recipients; the informative coordinate identity does.
18. **Is there a measurable computational asymmetry between prospective heads?** **Not measured.** None was declared or charged.
19. **Has acquisition debt actually decreased?** **Not measured** (Section 12 not executed).
20. **Which proposed mechanisms were unnecessary?** Recommended-action-only compression (unsafe); naive one-step stopping (unsafe); content-only deduplication (undercounts). Learned acquisition from AE-03 remains unnecessary in the territories tested.
21. **Which mathematical questions require further investigation?** L5 symmetry breaking; L6 admissible certificates for stopping; L9 retraction under switching; L11 debt bounds; whether dependence can be inferred from data rather than declared (L8); the cost-sensitive version of L2.
22. **Is the evidence sufficient to admit AE-05 cooperation?** **No.** See `AE05-COOPERATION-ENTRY-RECOMMENDATION.md`.

## 3. Lacey packets
`manifests/LACEY-COUNTEREXAMPLE-PACKET-MANIFEST.json` lists L1–L11 with status. Executed: L1, L2, L3, L4, L6 (witness only), L7, L8 (declared model), L10 (F1 witness). Not executed: L5, L6 (certificate), L9, L11.

## 4. Not executed (be explicit)
- Metareasoning certificates and specimens M0–M8 (G5).
- Novel-target compilation, lifecycle accounting (D4, D5, G7).
- Approximate planners from the literature (ECE2, DRD, BINOCULARS).
- Recipient specimens and elicitation economics (F2–F5; the economic half of G10).
- Acquisition debt (Section 12).
- Adaptive continuity re-run (E5) and Markov-switching retraction (E4 regime).
- Fresh independent populations beyond the seed blocks (all AE-04 populations are generator-family replicates of AE-03).

## 5. Reproduce (from this directory, `PYTHONDONTWRITEBYTECODE=1`)
```
python runs/run_witnesses.py
python runs/run_zero_value.py
python runs/run_foresight_atlas.py
python runs/run_approximate_planning.py
python runs/run_compilation.py
python runs/run_provenance.py
python runs/make_manifests.py
python verifier/verify_ae04.py
```

## 6. Working organs (status honest)
| Organ | Where | Status |
|---|---|---|
| Exact finite-world engine (posteriors, DP, greedy rules) | `ae04/exact.py` | Verified against the enumerator on witnesses and spot-checks |
| Cost-sensitive stopping (Bellman recursion and myopic rule) | `ae04/cost.py` | Verified by the independent cost evaluator on the A2 witness |
| Explicit policy enumerator (independent reference) | `verifier/enumerator.py` | Reference; slow beyond ~10⁵ policies |
| Belief-state compiled table | `runs/run_compilation.py` | Exact on reachable states, 72 instances |
| Provenance accounting (identity, dependence, authority) | `runs/run_provenance.py` | Exact under the declared model |
| Receding-horizon planners (depth 1, depth 2) | `runs/run_approximate_planning.py` | Corrected run; superseded run kept |

## 7. Files
Contracts: `contracts/`. Witnesses: `manifests/ANALYTICAL-WITNESS-VERIFICATION.json`. Atlas: `manifests/PLANNING-POLICY-COMPARISON.json`, `docs/FORESIGHT-AND-FEEDBACK-ATLAS.md`. Zero-value and stopping: `manifests/ZERO-VALUE-AND-STOP-WITNESS.json`. Compilation: `docs/ACQUISITION-POLICY-COMPILATION-REPORT.md`. Provenance: `docs/PROVENANCE-GEOMETRY-ATLAS.md`. Dispositions: `manifests/GATE-DISPOSITION.json`, `manifests/HYPOTHESIS-DISPOSITION.json`. Failures: `docs/NEGATIVE-DATA-LEDGER.md`. Verification: `manifests/INDEPENDENT-VERIFICATION-RECEIPT.json`.
