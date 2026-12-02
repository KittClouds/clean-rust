# WILD-01/02 originating-lab claims handoff

This is the custodian's scoped evidence summary for the originating WILD lab and its scientific reviewer. The lab should return its interpretation and approved claim boundaries. Custody and documentary review are complete for the recovered exposure history. Protected decision replay has no execution receipt.

## Recorded results and qualifications

| Finding | Scope and evidence |
| --- | --- |
| `PCW_Omega_v2` complete delivery was 175/190 overall (92.1%) and 70/85 on answerable adversarial queries (82.4%). | Final synthetic WILD-02 terminal aggregate at depth 32. Fly reconciled the report and the aggregate denominators. Against the same frozen workload the recorded WILD-01 baseline delivered 5/85 adversarial complete sets. |
| 15 false offers among 270 queries (5.56%) and 15 among 190 issued offers (7.89%). All 15 reported false offers were in `Adv2_CodeFree_Alias_Paraphrase`. | One statistic uses all queries and the other uses issued offers. Case-level independent matching remains pending. |
| The typed graph rejected 70/95 spurious edges and accepted 25/95. | Graph-audit population. It does not establish that the same edge defects caused the 15 false offers. Edge detection, candidate retrieval, witness sufficiency and delivery are separate observations. |
| Removing atomic packing improved adversarial DEV complete delivery from 82.4% to 97.1% (+14.7 pp), with false offers decreasing from 12 to 2. | Leave-one-out ablation using the recorded packing proxy. Its effect is specific to that combined system and dataset. Live packing parity remains untested. |
| Removing alias/concept expansion reduced adversarial DEV complete delivery from 82.4% to 70.6% (−11.8 pp), with recorded false offers decreasing from 12 to 0. | Recorded development trade-off. The proposal that traversal and sufficiency should rely on different edges is an open research question. |
| The learned edge verifier matched the symbolic arm's recorded aggregate delivery and false-offer figures. | The available aggregate table does not establish equal per-query decisions or engineering superiority. |

Terminal summaries were visible before later source edits and subsequent scored runs. The final WILD-02 results are terminal-exposed exploratory evidence. The chronology does not establish the causal influence of specific metrics on specific edits. Historical toolchain evidence identifies Rust 1.96.0 in current cache metadata. Historical compiler and linker identity for the captured executable remain incompletely established.

Source anchors are the [scientific review handoff](SCIENTIFIC-REVIEW-HANDOFF-v01.md), [independent documentary review](FLY-CHIEF-REVIEW-RESULT-v01.md), [artifact-level failure index](WILD-01-02-FAILURE-INDEX-v01.md), and [replay candidate guide](replay-v01/REVIEW.md). The custodian can supply a scoped extract to the independent role when authorized. This summary carries no terminal cases or references. Qualification of a live coordinator, transfer to real Phoenix workspaces, and production performance or cost remain open. Flight 01 retains its own scope.
