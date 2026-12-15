# AE-04 execution contract — The Geometry of Foresight

Campaign: `alpine-ettin-ae-04-geometry-of-foresight-v01`
Authorization: `OWNER_GO__ALPINE_ETTIN__GEOMETRY_OF_FORESIGHT__ACQUISITION_POLICY_COMPILATION`
Qualification: HOLD. Authority: proposed. Execution: single AI agent, no subagents, no swarm.
Notebook provenance: note_388a888afd9445a4 (proposal), note_3b8faab4432548d3 (GO refinement), note_b6739569cabd485f (research refinement), note_8a74235a040443f4 (plan), note_c2b90ce242e24054 (AE-03 review), note_72c9768ecdfd4538 (five levels and acquisition debt), note_adc5cdc611dc4664 (WhiteMatter; not admitted).

## 1. Predecessors (admitted, read-only)
- `research:run:alpine-ettin-ae-02r-reconciliation:ae02r-20261208t003640z:a001`
- `research:run:alpine-ettin-ae-03-geometry-of-experience:ae03-20261208t003653z:a001`
- AE-03 and AE-02R trees and `D:\Kinetic-Kammi\Research-Banks\AE-03`, `AE-02R` are not modified. Their hashes are recorded in `manifests/PREDECESSOR-ADMISSION-RECEIPT.json`.
- Historical limitations carried forward (not re-litigated): learned experiment selection did not earn its cost (AE-03 G5); learned developmental specimens failed the developmental-twin gate (AE-03 G7); AE-02R program-prior, correlated and repeated-evidence limits.

## 2. Workstreams and dependency order
Ordered so that every later claim rests on verified instruments.

| Stage | Content | Output |
|---|---|---|
| S0 | Preflight, contracts, precommitment, predecessor admission | `contracts/`, `manifests/PREDECESSOR-ADMISSION-RECEIPT.json` |
| S1 | Exact sequential planner (A1) and independent exhaustive policy-tree enumerator | `ae04/planner.py`, `verifier/enumerator.py` |
| S2 | Mandatory analytical witnesses A2–A6, E2, F1 (exact rational arithmetic, independent recomputation) | `runs/run_witnesses.py`, `manifests/ANALYTICAL-WITNESS-VERIFICATION.json` |
| S3 | Foresight atlas: F0–F9 specimens on exact small worlds; feedback and myopia gaps reported separately | `docs/FORESIGHT-AND-FEEDBACK-ATLAS.md`, `docs/GREEDY-REGRET-REPORT.md`, `manifests/PLANNING-POLICY-COMPARISON.json` |
| S4 | Metareasoning certificates (C1 bounds) and stopping specimens | `docs/COMPUTATIONAL-METAREASONING-REPORT.md`, `manifests/PLANNING-STOPPING-CERTIFICATES.json` |
| S5 | Acquisition-policy compilation (D1–D3) with exact equivalence checks | `docs/ACQUISITION-POLICY-COMPILATION-REPORT.md`, `manifests/POLICY-EQUIVALENCE-VERIFICATION.json` |
| S6 | Provenance geometry (E1–E3) and retraction (E4) | `docs/PROVENANCE-GEOMETRY-ATLAS.md`, `manifests/EVIDENCE-DEPENDENCE-VERIFICATION.json` |
| S7 | Recipient observatory (F2–F5) | `docs/RECIPIENT-ELICITATION-ATLAS.md` |
| S8 | Acquisition debt accounting (Section 12 of the commission) | `docs/ACQUISITION-DEBT-FRONTIER.md` |
| S9 | Independent verification with injected defects, freeze, Library registration, readback | `manifests/INDEPENDENT-VERIFICATION-RECEIPT.json`, `manifests/REGISTRATION-READBACK.json` |
| S10 | Scientist handoff and AE-05 recommendation | `docs/SCIENTIST-HANDOFF.md`, `docs/AE05-COOPERATION-ENTRY-RECOMMENDATION.md` |

If a stage cannot be completed within the resource envelope, its disposition is recorded as `Resource blocked` or `Not executed`, with the reason, and the later stages are not presented as if the missing stage had passed.

## 3. Mathematical contracts
- **Planner (A1).** Finite-horizon minimal expected cost with cost-sensitive stopping, exactly as in the commission: `V_0 = R`, `V_h(s) = min{R(s), min_a [c(a) + E_y V_{h-1}(s,a,y)]}`. Fixed-budget accuracy and risk-plus-cost stopping are separate contracts and are never mixed in one objective. Unit observation costs and terminal error probabilities are never combined without a declared valuation.
- **Reference.** An exhaustive policy-tree enumerator, written separately from the planner, verifies the planner on every small world used. Required numerical agreement: absolute difference ≤ 1e-9.
- **Exact rational check.** Analytical witnesses use `fractions.Fraction`. Entropies are computed in floating point and reported to 1e-9.
- **Estimands are separated.** `Delta_feedback = J_fixed* − J_adaptive*` and `Delta_myopia = J_greedy − J_adaptive*` are reported separately. A positive myopia gap is not read as a feedback gap.
- **Gross and net.** Gross acquisition improvement and net improvement after internal computation charges are both reported.
- **Joint confidence.** Coordinate-wise confidence is never reported as whole-function confidence. The `0.95^12 = 0.540360…` witness is kept as a counterexample.
- **Greedy is not described as optimal.** Heuristic fixed designs are not called globally optimal unless an exact search has been run to completion.

## 4. Implementation rules
- Each substantive repair is one bounded patch per identified implementation seam. Each principal mechanism gets at most two rescue variants. Every failed attempt is retained as a run, with its own identity.
- Failures are typed: `implementation defect`, `resource exhaustion`, `insufficient evidence`, `scientific falsification`. Only the last is a scientific result about the mechanism.
- No result is overwritten. New runs get new identifiers.
- Analytical fixtures are verification instruments and are not counted as generalization evidence.

## 5. Resource envelope (ceilings, not targets)
Wall 8 h (verification and registration reserved 20 %); GPU 4 h cumulative; +12 GiB incremental host committed memory; 8 GiB GPU memory; +20 GiB disk. Host preflight at start: ~31.9 GB physical RAM installed, ~6.2 GB free at preflight; RTX 3080 12 GB with ~4 GB in use by other processes at preflight; C: 122 GB free and D: 301 GB free. Unrelated processes (kammi daemons, Link gateways) are not terminated.

## 6. Prohibitions carried from the owner's commission
- No subagents; no agent swarm.
- No generation, materialization, access or release of AE02-CONFIRM or any protected entropy.
- No AE-03 or AE-04 protected confirmation population is materialized.
- No self-issued custodian authority; no autonomous qualification promotion; no production integration.
- Deferred: ET0–ET6, Architect/Learner reciprocal loop, autonomous architectural self-modification, irreversible consolidation, persistent knowledge promotion, Discovery Virus or Grimoire runtime integration, WhiteMatter integration, protected corpus evaluation, production deployment.
- Git: nothing is committed or pushed.
- The Kammi read-only Phoenix route is not written to. Registration uses the local V03 CLI only, metadata-only, proposed authority, qualification HOLD.
- The Notebook SQLite is opened read-only only. The `secrets` directory under KammiLinkV01 is not opened.
