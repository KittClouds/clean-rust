# Horizon 1 reviewer handoff

**November 12, 2026 · Prepared by Chief Kammi from the R&D-C, JEV and Lexi reports**

The three reports lead to three different decisions. R&D-C still needs to deliver the 64-task positive-control bank. JEV has a sealed discrimination result that satisfies the roadmap’s scientific trigger for localization. Frozen Fabrique has a completed E4-0 qualification and a ranked proposal for its next independent capability test. The current dispatch authorizes bank construction within the existing role boundaries and review of existing evidence. New model runs, new panel access and new experiments require their own authority.

| Workstream | Status at handoff | Decision for review |
|---|---|---|
| R&D-C / E013 prerequisite | E012 positive-control bank incomplete. Latest report verifies zero new task packets from this dispatch. | Keep the construction priority. Require concrete packet counts and acceptance receipts before scheduling the control. |
| JEV R3 | Sealed, independently replayed. Discrimination changed and the step-80 moderation test failed. | Review a bounded localization question for a later, separately authorized protocol. |
| Frozen Fabrique / Lexi | E4-0 passed all eight registered endpoints. Evidence-to-action applicability is Lexi’s first-ranked candidate. | Decide whether to scope a small independent test and what comparison would make it informative. |
| Chief / RP02 | Hyper-V host verified and official guest ISO staged. Build VM readiness remains pending. | Keep the infrastructure work on its own authorization path. |

## R&D-C · Finish the positive-control bank

The 64-task bank is the **E012 positive control that precedes E013-D and E013-C**. The frozen assignment covers two Rust repositories, two 32-task cohorts, four task families per repository, four tasks per repository–family–cohort cell, four candidates per task, and 16 predeclared reserves. Construction must preserve the frozen difficulty marginals, candidate order, empty-valid-set allocation and execution-based outcome authority. Rust Trader is the simulated exchange used for one task repository.

R&D-C reported that all 64 core IDs and 16 reserve IDs map to the frozen assignment. Its reconciliation counted **12 core and 2 reserve packets with basic request/reference/four-candidate/visible-check components**. Those component bundles are short of acceptance, and the latest final report verified **zero new packets** from the dispatch. The historical v3 preflight counted **20 compile-only PASS and 60 pending or ambiguous across 80 slots** on September 27. That audit ran no task tests. These counts measure different things and should stay separate. The current stop is at task authoring. R&D-C also identified a missing general packet assembler and a missing end-to-end synthetic dry-run entry point. Neither explains the lack of new authored packets.

The owner’s latest dispatch resumes construction of this prerequisite bank. R&D-C can finish the eligible authoring and run deterministic public checks within existing scope. Stage 5 needs a separately appointed execution-only label writer, blinded to author intent, with access bound to the exact candidate packets and visible and hidden checks. The frozen contract requires matching results across two clean worktrees and labels derived from execution. Once packet inputs are frozen, R&D-C should hand Chief the executor and manifest identities, frozen commands and receipt destination through metadata only. The next reviewer milestone is a concrete bank inventory by frozen cell, independent eligibility and execution receipts, and a complete seal and synthetic replay. Only then can the applicable positive-control run authority be reconciled. E013-D and E013-C remain separate, with their own bank and model-contact prerequisites.

Chief’s live scoped lookup found an E012 workspace provenance pointer and no verified package seal or matching registration for the exact records checked. Workspace `rdc.e012` was at `sha256:c07014c49f1006788fd7c1aa456632b734bd97f9c17b364099abd34559ef90e5`. The local bank remains incomplete and unsealed. This lookup cannot rule out unrelated names or identities.

Evidence: [Frozen construction specification](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/E012-POSITIVE-CONTROL-BANK-CONSTRUCTION-SPEC-v1.3.md>), [reserve rules](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/E012-POSITIVE-CONTROL-RESERVE-POLICY-AMENDMENT-v1.3.1.md>), [historical v3 preflight](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/package/verification/main-packet-preflight-v3.json>), [role separation and integrity disposition](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/construction-integrity/E012-PC-CONSTRUCTION-INTEGRITY-DISPOSITION-v1.json>), [E013 precontact amendment](<C:/rd-c/selective-cognition-action-region-program/experiment-013-trust-signal/E013-PROTOCOL-AMENDMENT-v0.3.4.md>).

## JEV · A discrimination change earns a localization question

R3 compares the late **0.5× auxiliary-weight branch (HALF)** with **1×** after a shared training history through step 80. Histories are the analysis unit. Across 192 balanced histories, the anchor contrast shifted toward the designated new candidate while fact-minus-anchor separation fell. The anchor shift is criterion-like on the measured coordinate. A global multiclass criterion mechanism remains untested.

| Frozen test | Result | Gate |
|---|---|---|
| Median role-oriented anchor shift `M_C` | +0.03651, exact interval [+0.02626, +0.05671], positive in 177/192 | Pass |
| Median difference in fact-minus-anchor separation `D` | −0.07270, exact interval [−0.11272, −0.05181], negative in 177/192 | Pass |
| Median log separation ratio `R` | −0.32963, exact interval [−0.35582, −0.29845], 188/192 eligible. Median HALF/1× ratio 0.719. | Pass |
| Step-80 moderation of `D` | β = 0.14940, HC3 95% interval [−0.21740, +0.51620] | Fail |

The measured separation was about 28% lower among ratio-eligible histories. The moderation interval includes zero, leaving no supported step-80 rule for choosing the dose under the registered linear model. The result is bounded to the R3 recipe and fresh neighborhoods from its fixed families and templates. Secondary polarity and family patterns can guide questions, with fixed candidate identity still nested within pole and family.

**Localization trigger satisfied.** The roadmap calls for JEV localization when R3 shows a discrimination change worth localizing in `D` or `R`. Both passed. The next question is which components carry the fact-minus-anchor difference, and whether HALF changes their participation or the readout of an existing difference. Review a prospective design with development and held-out contrasts and candidate realizations crossed within pole and family where needed. The verdict establishes scientific grounds to scope that work. Execution remains separately gated, and the R3 result supplies no supported controller or new dose-selection rule.

The final result root is `sha256:56c5a26764f02ac601e72ec85a784576674d847c342e943880533fcd1ecb3992`. Independent replay covered 192 balanced and 24 bridge histories. Its maximum absolute metric difference was `3.30e−7` against a `3e−6` tolerance. [Sealed result report](<C:/code land/clean-rust/docs/jev-v08q-r3-selectivity-v03-result.md>), [roadmap trigger](<D:/1-story/1-Notes Central/1- Core story/Newest Data/1-clean data/Lore/part 2/World/1-rewrite/!1-notes/! V5 rewite/Frozen Fabrique Program Roadmap Gated Path Forward.md:53>), [final result seal](<D:/codex-runs/jev-information-density-v08q-r3-selectivity-v03/evaluation-v01/analysis-v01/final-result-seal-v01.json>), [independent replay receipt](<D:/codex-runs/jev-information-density-v08q-r3-selectivity-v03/evaluation-v01/analysis-v01/independent-replay-receipt-v01.json>).

## Frozen Fabrique · Close E4-0 and review the next capability

E4-0 is terminal **`PASS_SIMULTANEOUS_FRESH_BUNDLE_QUALIFICATION`**. Use the terminal Ledger receipt for this status. Earlier scoring-pending snapshots predate it. Five frozen observers scored **74,668 primary rows** on the registered fresh seen-template surface. All eight balanced-accuracy and support gates passed. The independent replay recomputed predictions from the feature cache and E3 head bytes and reconstructed 10,000 bootstrap replicates. The table gives the registered simultaneous lower bounds against the 0.90 floor.

| Endpoint | Scored rows | Balanced accuracy | Lower bound |
|---|---:|---:|---:|
| Context identity | 74,668 | 0.998747 | 0.998388 |
| Entity identity | 74,668 | 0.999004 | 0.998680 |
| Relation | 24,576 | 1.000000 | 1.000000 |
| Observed state | 24,576 | 0.999919 | 0.999756 |
| Exact target, in domain | 24,576 | 0.999960 | 0.999841 |
| Exact target, context novel | 24,576 | 0.998906 | 0.998292 |
| Exact target, entity novel | 24,576 | 0.999052 | 0.998504 |
| Exact target, both novel | 940 | 0.997222 | 0.992593 |

These are overlapping endpoint counts on the primary population. Novel context and entity combinations here still use seen templates. Held-out-template and joint truth remain escrowed. Pretrained-versus-lexical source attribution, structural transfer and operational advantage remain open. The opened primary population is historical qualification evidence and is spent for fresh claims or development. E4-01 execution remains closed, with RP02 historical comparison paused.

The E4-0 terminal Ledger seal is `sha256:1bd7909765c045ddf2a2e33c527aefb2db403ee79f59e2b85f0e26f5e055f9dc`. [Terminal disposition and endpoint metrics](<C:/code land/clean-rust/program-infrastructure/governance/inbox/20261019/e4-0-terminal-execution-v2/E4-0-TERMINAL-DISPOSITION-v1.json>), [terminal Ledger receipt](<C:/code land/clean-rust/program-infrastructure/governance/inbox/20261019/e4-0-terminal-execution-v2/LEDGER-TERMINAL-RECEIPT.json>), [scorer receipt](<D:/codex-runs/fas-frozen-observer-bundle-engineering-v01/e4-0-scoring-output-v01/score/terminal-receipt-v01.json>), [independent replay](<D:/codex-runs/fas-frozen-observer-bundle-engineering-v01/e4-0-replay-output-v01/replay/receipt-v01.json>), [inheritance and partition ruling](<C:/code land/clean-rust/program-infrastructure/governance/inbox/20261019/e4-01-inheritance-ruling-v1/INHERITANCE-AND-PARTITION-RULING-v1.json>).

Lexi ranked the next operations by the scientific question, output interface and acquisition cost.

| Rank | Operation | Reason to test |
|---|---|---|
| 1 | Evidence-to-action applicability | A compact support / contradict / insufficient-evidence output directly tests the cost of expressing a useful decision. The controlled subset admits a rule comparator. Expected cost is low to moderate. |
| 2 | Structured field extraction with abstention | Typed output is simple and cheap to acquire. Strong lexical baselines are likely and would make the result easy to interpret. |
| 3 | Evidence-conditioned choice among conflicting statements | Probes composition and conflict resolution. Larger inputs and harder independent adjudication raise acquisition cost. |

For rank 1, Lexi proposes a fresh oracle-first set of short evidence/action pairs with meaning-preserving rewrites, role reversals, contradictions and insufficient evidence. Hold out entire construction families. Compare the frozen-feature readout with a lexical matcher and a small task-trained baseline on matched splits, with an exact rule comparator where the grammar permits one. Add a generated-answer comparator if measuring the Output-Interface Tax directly, and predeclare the quality, abstention and invocation cost measurements. A successful comparison would support a bounded interface or source advantage on the declared task. The causal claim that a transformer learned a behavior *because of* its output interface would still need a separate intervention.

Review whether this candidate is sufficiently distinct from the relational archive and which matched comparison could change the decision. The originating lab and Chief would then need a prospective trigger, fresh population and budget contract, and separately scoped construction, model, resource and exposure authority as applicable. This proposal uses no RP02 history or spent E4-0 labels. [Relational qualification dossier](<C:/code land/clean-rust/experiments/ff-ub-relational-operator-qualification/RELATIONAL-OPERATOR-QUALIFICATION-DOSSIER.md>).

## Review order and custody

1. Keep R&D-C on producing accepted packets. Ask for the next count by frozen cell and the exact stage at which the packets are waiting. Appoint the independent label writer when there is an exact packet to bind.
2. Accept or challenge JEV’s localization-trigger reading from the frozen `D` and `R` gates. If accepted, decide whether to commission a bounded prospective design. The step-80 result supports neither a controller nor state-dependent dose selection.
3. Accept, revise or defer Lexi’s first-ranked candidate. Require a clear comparison and cost measurement before any population or protocol freeze. Gate A’s template-transfer and attribution objectives remain unresolved on their own terms.
4. Keep Chief’s RP02 work separate. The elevated inspection confirmed a running Hyper-V host with no VMs at that check. The official x64 ISO is verified and staged. The VM, build principal and enforcement evidence remain prerequisites for separate staging and build grants. [Host inspection](<C:/code land/clean-rust/program-infrastructure/governance/inbox/20261112/rp02-hyperv-inspection-v1/INSPECTION.json>), [ISO custody](<C:/code land/clean-rust/program-infrastructure/governance/inbox/20261112/rp02-windows-iso-staging-v1/ISO-STAGING.json>).

The source reports are the latest completed dispatch turns in **Kinetic Kammi E012** (`01a1cf7e-4fea-7140-987c-5de9c7bfeb28`), **JEV** (`01a1cf7e-8df1-7350-b521-710d1cccbb5b`) and **Lexi** (`01a1cf7e-8ec4-7151-b3bb-968fa677e5dc`). This handoff cross-checks them against receipts and public protocol records. It contains aggregate results and artifact pointers. The originating labs retain scientific ownership, and Chief owns custody and stage authority.
