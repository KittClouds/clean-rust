# Horizon 1 reviewer handoff · follow-up to the November 12 decisions

**November 12, 2026 · Chief Kammi**

JEV and Lexi have submitted their prospective designs. R&D-C has public-check evidence for the first E012 cell, and its construction turn is still open at this handoff. The results put two design decisions and one concrete construction repair in front of the reviewer. [Prior reviewer handoff](<C:/code land/clean-rust/docs/horizon-1-reviewer-handoff-20261112.md>)

| Workstream | What came back | Decision now |
|---|---|---|
| R&D-C | Four packets present in one frozen cell. One packet reached the visible tests in a canonical first repeat. Three reference patches failed to apply, and one versioned repair has been reported. Zero formal acceptances verified. | Continue the existing construction authorization. Verify the reported repair, resolve the other two defects, complete both visible-check repeats and submit the Stage 5 binding. |
| JEV | A prospective paired activation-replacement and common-input readout design using existing R3 head pairs. | Review the design for freeze after it fixes decision margins, intervention validity and the execution budget. |
| Lexi / Frozen Fabrique | A controlled multi-precondition applicability task with an executable oracle and separate substrate and interface comparisons. | Decide whether to scope the controlled test, and specify what result would justify continuing if explicit rules already solve it cheaply. |

## R&D-C · The first cell has reached executable validation

The assigned cell is `repo_0 × PC × family_0`, on the frozen Rust Trader snapshot. R&D-C reported **4/4 packets present**. Its full public-check matrix is four tasks × five patches (one reference and four candidates) × two clean repeats, or **40 executions**. The frozen source is a qualified copy, so the checker uses its file manifest to verify clean copies. The team found earlier attempt paths with different candidate ordinal mappings. Older outcomes must be tied to the selected attempt by patch and test hashes before they can count.

| Task ID prefix | Evidence verified at this handoff | Remaining work |
|---|---|---|
| `bea451c3` | Canonical repeat 1 produced five receipts. The reference and three candidates passed the visible test. Candidate ordinal 3 failed it. | Obtain the second clean repeat and compare exact inputs and outcomes. |
| `0853c564` | Five repeat-1 runner failure receipts. Its reference log reports a corrupt patch at line 9. | Preserve the failed attempt, repair the reference in a versioned packet and validate the bound inputs. |
| `e746771b` | Five repeat-1 runner failure receipts. Its reference log reports a corrupt patch at line 8. | Preserve the failed attempt, repair the reference in a versioned packet and validate the bound inputs. |
| `945b9573` | R&D-C reported that the selected reference patch failed `git apply --check` at line 14, then reported a repaired version. Public repeat receipts for the repaired version are pending. | Verify the repaired attempt identity and run the public matrix against it. |

The 15 canonical repeat-1 receipts examined cover three tasks. Five reached the visible test and ten stopped in the runner. These receipts report zero formal acceptances, zero observer contact and no hidden material copied. Visible-check outcomes leave the authoritative valid set pending. Earlier compile-only passes and results from other attempt identities belong to their original records. [Visible-check receipts](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/verification/pc-cell-repo0-pc-family0/public-check-v1/public-check-v2/receipts>), [reference failure log for 0853c564](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/verification/pc-cell-repo0-pc-family0/public-check-v1/public-check-v2/logs/0853c564a8856a6a2aec1abf73c663a0-reference-r1.log>), [reference failure log for e746771b](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/verification/pc-cell-repo0-pc-family0/public-check-v1/public-check-v2/logs/e746771b06dcc6b36232b3bcafd215a6-reference-r1.log>).

The next construction milestone is four packets with matching public receipts from both clean repeats, followed by the metadata needed to bind the independent, blinded Stage 5 label writer. The author role stays separate from hidden-check execution. Stage 5 and the positive-control run remain pending, and E013-D/C model contact remains closed. [Frozen construction specification](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/E012-POSITIVE-CONTROL-BANK-CONSTRUCTION-SPEC-v1.3.md>), [role separation](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/construction-integrity/E012-PC-CONSTRUCTION-INTEGRITY-DISPOSITION-v1.json>).

## JEV · Localize the difference in the compatibility head

JEV proposes **JEV-L1**. The sealed R3 comparison found a median separation difference `D` of −0.07270 and a median HALF/1× ratio of 0.719 among 188 ratio-eligible histories. The localization trigger was accepted. The step-80 moderation result leaves dose selection unsupported. JEV-L1 targets the trainable compatibility head and its interface with shared frozen features. [Sealed R3 report](<C:/code land/clean-rust/docs/jev-v08q-r3-selectivity-v03-result.md>), [R3 independent replay](<D:/codex-runs/jev-information-density-v08q-r3-selectivity-v03/evaluation-v01/analysis-v01/independent-replay-receipt-v01.json>).

The design hash-splits the 192 paired histories into **64 development and 128 held-out histories**, with both branches together. Each split receives 640 fresh neighborhoods in the same four R3 families and templates. Within each family, cross two validated identities per pole and evaluate both flip directions. Each neighborhood supplies anchor and fact views. Component selection uses development data, then freezes the native-unit and development-fitted orthogonal bases, selected masks and matched random controls for held-out testing. The original R3 panel stays outside the new evaluation.

| Held-out observation | Interpretation at the tested interface |
|---|---|
| Reciprocal activation replacement moves discrimination toward the donor and outperforms matched random replacements | Selected activations carry information relevant to the branch difference. |
| Selective replacements have little effect and the two downstream readouts retain the difference on a common representation | Evidence favors a downstream readout contribution. |
| Both comparisons contribute, or their effects depend on donor and recipient | Report contributions and possible interaction. |
| Intact discrimination fails to transfer, effects match controls, or results depend strongly on basis or candidate identity | Keep localization unresolved and report the observed boundary. |

Review before freeze. Specify the exact intervention and common-representation readout operations, a restoration margin, denominator eligibility and a paired whole-history interval. Check alignment and activation-distance diagnostics so implausible hybrids have a declared interpretation limit. Report additive effects for all histories and normalized effects only where the denominator qualifies. JEV proposes ceilings of **192 checkpoint pairs, 1,280 neighborhoods, 2,560 state encodings and 6,881,280 head-vector evaluations**. Reconcile the last ceiling against the split-specific execution matrix, downstream readout comparisons and controls, then estimate device time, storage and memory. Stop for invalid identities, overlap, parity failures or an ill-defined shared interface. The deliverable remains a design. Training, probing, feature extraction and evaluation exposure require separate authority.

## Lexi · Test conjunction and missing evidence over action preconditions

Lexi proposes an oracle-first task with several heterogeneous action preconditions. The controlled rules yield **APPLICABLE** when every condition is supported, **BLOCKED** when any required condition is contradicted, and **UNKNOWN** when there is no contradiction and at least one condition is unestablished. BLOCKED takes precedence over UNKNOWN. The first version excludes conflicting statements about the same condition. The operation is a conjunctive judgment about the evidence for one action. The closed relational archive established local premise selection and programmed sequential execution. [Relational qualification dossier](<C:/code land/clean-rust/experiments/ff-ub-relational-operator-qualification/RELATIONAL-OPERATOR-QUALIFICATION-DOSSIER.md>).

Use matched contrasts that change one required condition at a time. Include role reversals, counterevidence, missing conditions, irrelevant evidence and combinations of these cases. Hold out whole construction families with their paraphrase and role variants. Report paired family-level performance, per-class recall, false-APPLICABLE rate, BLOCKED/UNKNOWN confusion and selective coverage if the design offers abstention. Bind acquisition cost, interface size and cold and warm invocation costs to the same evaluation contract.

| Claim under review | Decisive comparison |
|---|---|
| A frozen-feature readout offers useful performance against cheaper alternatives | Compare it with a strong lexical matcher and a small task-trained reference on matched splits and budgets. Run an exact rule comparator on its supported grammar, using the same public rules and evidence. |
| The compact interface exposes the behavior more cheaply | Compare compact readout and generated answer on the same frozen backbone, at a declared comparable quality and with matched information. Measure latency, memory, output tokens and acquisition costs. |

Lexi recommends scoping the candidate. Before a freeze, choose the smallest family split that supports the decision, set the held-out improvement and false-APPLICABLE thresholds and define the rule evaluator’s supported region. If explicit rules solve that region cheaply, a neural readout may remain scientifically interesting while the engineering case there stays closed. Performance over the named cheaper alternatives would support a bounded comparative claim. Isolating the contribution of pretraining itself would require a matched source control. Neither comparison measures why the backbone learned the computation. Population generation, fitting and panel access remain separately gated.

## Reviewer decisions and program boundaries

1. **R&D-C.** Keep the first-cell milestone. Ask for the repaired attempt identities and two matched public repeats per packet, then review the exact independent Stage 5 assignment.
2. **JEV.** Decide whether to request a freeze-ready JEV-L1 contract with fixed decision criteria and an itemized budget. Execution is a later decision.
3. **Lexi.** Decide whether the first controlled comparison can change a scientific or engineering decision, then ask for a minimal population, comparator budgets and explicit go/no-go thresholds.

E4-0 remains complete in its registered seen-template region. Gate A still requires template transfer and attribution evidence, and E4-01 execution remains closed. Chief’s RP02 build-isolation work stays on its separate infrastructure track. [E4-0 terminal Ledger receipt](<C:/code land/clean-rust/program-infrastructure/governance/inbox/20261019/e4-0-terminal-execution-v2/LEDGER-TERMINAL-RECEIPT.json>), [inheritance and partition ruling](<C:/code land/clean-rust/program-infrastructure/governance/inbox/20261019/e4-01-inheritance-ruling-v1/INHERITANCE-AND-PARTITION-RULING-v1.json>).

Source turns are **Kinetic Kammi E012** (`01a1d190-336f-7d40-8fcb-d61739557a15`, progress and public receipts), **JEV** (`01a1d190-3687-7e21-b6a6-848970a80683`, final) and **Lexi** (`01a1d190-3731-7661-a1ef-e66721fd960e`, final). The design changes requested above are reviewer checks, separate from the agents’ findings and proposals.
