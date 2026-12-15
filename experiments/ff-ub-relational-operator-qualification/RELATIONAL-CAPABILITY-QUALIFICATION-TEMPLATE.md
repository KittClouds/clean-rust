# Frozen Fabrique Capability Qualification Template

Use this record after a capability campaign has enough sealed evidence for a disposition. It separates what the system demonstrated from what can be retained as an experimental operator and what has earned callable qualification. It is a reporting template, not an experiment plan or automatic promotion rule.

Replace bracketed prompts with evidence-backed statements. Preserve the accepted dossier or release unchanged; create a new version when correcting a record. Do not invent thresholds after examining evaluation results. Mark a dimension NOT ASSESSED when the campaign did not test it; use NOT ESTABLISHED when relevant evidence exists but does not support the claim.

## Record identity

**Record ID:** [stable identifier]<br>
**Capability family:** [task or operation]<br>
**Evidence horizon:** [included experiment IDs and versions]<br>
**Prepared:** [date]<br>
**Record version:** [version]<br>
**Protected evaluation:** [CLOSED / OPENED under named authorization / NOT APPLICABLE]<br>
**Purpose:** [qualification disposition, not model fitting or new evaluation]

## Decision

**Scientific capability:** [DEMONSTRATED BOUNDED / NOT ESTABLISHED / CONTRADICTED]

State the operation in observable terms: [input contract] → [learned decision or output] → [programmed transitions, if any]. Define the tested population, independent statistical unit, and conditions that bound this claim.

**Experimental operator(s) retained:** [versioned artifacts and status]

For each operator, identify its parameters, representation, scaler, runtime, programmed components, error behavior, known operating envelope, and preservation controls. Identify which version remains the canonical research reference.

**Qualified callable machine:** [QUALIFIED / NOT QUALIFIED / NOT ASSESSED]

State the intended caller, input domain, output contract, failure behavior, and authorization scope. If not qualified, name the missing or failed gates. A strong benchmark score alone does not qualify a callable machine.

**Promotion or use authorization:** [explicit status and authority; do not infer from scientific success]

## Capability and system boundary

Describe the assembly so a reader can attribute work correctly.

| Function | Learned component | Programmed component | Evidence or artifact |
|---|---|---|---|
| Input interpretation / feature construction | [ ] | [ ] | [ ] |
| Candidate or action scoring | [ ] | [ ] | [ ] |
| State and memory updates | [ ] | [ ] | [ ] |
| Search, retrieval, or branch enumeration | [ ] | [ ] | [ ] |
| Stopping and abstention | [ ] | [ ] | [ ] |
| Validation and certificate acceptance | [ ] | [ ] | [ ] |

Record interface invariants, including identity/coordinate rules, tokenization, batching and precision, numerical provenance, input ordering, cache identity, and any normalization. State which parts of the task the model never receives.

## Qualification dimensions

Use **SUPPORTED**, **FAILED**, **NOT ESTABLISHED**, or **NOT ASSESSED**. Cite a sealed result for every disposition. Define thresholds prospectively for the intended use domain; this template supplies no default thresholds.

| Dimension | Status | Evidence, population, and independent unit | Boundary or unmet condition |
|---|---|---|---|
| Core operation demonstrated | [ ] | [ ] | [ ] |
| Transfer to held-out inputs, roles, or identifiers | [ ] | [ ] | [ ] |
| Full execution reliability, including later steps and STOP | [ ] | [ ] | [ ] |
| Historical and known-control preservation | [ ] | [ ] | [ ] |
| Structural or grammar generalization | [ ] | [ ] | [ ] |
| Representation/substrate attribution | [ ] | [ ] | [ ] |
| Comparison with exact or cheaper alternatives | [ ] | [ ] | [ ] |
| Runtime, memory, and deployment fit | [ ] | [ ] | [ ] |
| Rejection of invalid actions and certificate handling | [ ] | [ ] | [ ] |
| Replay, provenance, and release integrity | [ ] | [ ] | [ ] |
| Authorization for the proposed caller/use | [ ] | [ ] | [ ] |

Separate local decision accuracy from end-to-end completion. Report false actions, false stops, later-step errors, rejected certificates, and invalid accepted certificates separately. State whether any relevant baseline was evaluated on the same inputs and budget.

## Evidence ledger

One row per sealed release or explicitly identified historical control. Distinguish fresh evaluation from regression evidence, inspected witnesses, training-derived data, and protected evaluation. Do not combine correlated views into an inflated independent sample count.

| Experiment / release | Claim tested | Population and independent unit | Main result and failures | Role: fresh / regression / diagnostic | Report | Manifest | Replay |
|---|---|---|---|---|---|---|---|
| [ID/version] | [ ] | [ ] | [ ] | [ ] | [link] | [link] | [link] |

For each release, record its manifest status, replay status, model/head/scaler/tokenizer identities, protected-evaluation status, and any versioned corrections. Preserve failed attempts and distinguish engineering fixes from changes to scientific inputs, predictions, labels, or metrics.

## Results that must remain visible

**Strongest supported result:** [bounded claim and evidence]

**Most consequential failure or regression:** [observed failure, frequency, conditions, and whether repeated packets are independent]

**Historical preservation:** [baseline, test set, denominator, errors, and disposition]

**Runtime and resource cost:** [cold/warm workload, latency distribution, encoder work, memory, precision, numerical drift, decision changes]

**Exact or cheaper baseline:** [result under matched conditions; state if not tested]

**Rejected actions and accepted outputs:** [what the executor rejected, what certificates were accepted, independent validation method]

**Protected-data custody:** [what remained closed, any authorization, prediction-commit ordering]

## Claim boundaries

List conclusions that the evidence does **not** establish. Consider: unseen grammar, unrestricted entity binding, document-level reasoning, arbitrary graph size or depth, general planning, a unique internal mechanism, substrate causation, superiority to a symbolic baseline, production reliability, and zero risk. Keep only applicable items and explain the boundary precisely.

**Known operating envelope:** [grammar, identifier range, graph/task constraints, menu size, model/runtime, caller assumptions]

**Out-of-envelope behavior:** [known failures, unknown regions, and rejection behavior]

## Disposition and next decision

| Disposition | Decision | Basis |
|---|---|---|
| Capability archive | [RETAIN / DO NOT CLAIM] | [ ] |
| Canonical research reference | [artifact/version] | [ ] |
| Experimental descendant(s) | [artifact/version and restrictions] | [ ] |
| Callable qualification | [QUALIFIED / NOT QUALIFIED / NOT ASSESSED] | [ ] |
| Backbone adaptation | [NOT JUSTIFIED / SEPARATELY JUSTIFIED / NOT ASSESSED] | [ ] |
| Next experiment | [NONE AUTOMATICALLY AUTHORIZED / named authorized protocol] | [ ] |

If further work is proposed, state the unresolved question, why existing evidence cannot answer it, the smallest useful intervention, the prospective population and acceptance criteria, and the required authorization. Do not make an experimental proposal sound like approval to contact evaluation data or deploy a model.

**Final disposition:** [one short paragraph that states the capability claim, operator status, callable status, and principal limitation]

## Source structure

This template adapts the disposition structure of [FF-UB-REL-QUAL-01](<C:/code land/clean-rust/experiments/ff-ub-relational-operator-qualification/RELATIONAL-OPERATOR-QUALIFICATION-DOSSIER.md>). It is a separate reusable form; completing it does not amend that accepted record.
