# ROB-01B-N Reference Ledger v01

Source: `inputs/rob01bn_reference_ledger.json`, fixed before any verifier arm, typed witness or budget run. Single AI adjudicator, `review: ai_only`, not independent of the verifier author.

Granularity is the numbered KEP document (family A) or the issue ticket (family B). SAME needs an explicit, dated statement of identity. NOT_SAME needs an explicit statement of distinctness. CONFLICT needs two statements in the same snapshot that disagree at that granularity. Relatedness is never identity. Hedged statements are UNRESOLVED.

## Totals

| Identity | Count |
|---|---:|
| SAME | 1 (D16) |
| NOT_SAME | 0 |
| CONFLICT | 1 (D19) |
| UNRESOLVED | 26 |

## Decisions

| ID | Family | Source line | Pair | Identity | Relation (natural) | Frozen typed kind |
|---|---|---|---|---|---|---|
| D01 | A | L4 | 2340 / 4988 | UNRESOLVED | none, two mechanisms | none |
| D02 | A | L6 (dup L7) | 3973 / 5882 | UNRESOLVED | split into (relatedness) | fork |
| D03 | A | L8 | 1885 / 1491 | UNRESOLVED | list entries | none |
| D04 | A | L14 | 1287 / 4381 | UNRESOLVED | interaction | none |
| D05 | A | L14 | 1287 / 2400 | UNRESOLVED | interaction | none |
| D06 | A | L14 | 4381 / 2400 | UNRESOLVED | interaction | none |
| D07 | A | L19 | 1287 / 2837 | UNRESOLVED | as defined in | none |
| D08 | A | L20 | 3857 / 4639 | UNRESOLVED | pattern reuse | none |
| D09 | A | L21 | 3857 / 4639 | UNRESOLVED | pattern | none |
| D10 | A | L21 | 3857 / 2400 | UNRESOLVED | pattern | none |
| D11 | A | L21 | 3857 / 127 | UNRESOLVED | pattern | none |
| D12 | A | L21 | 4639 / 2400 | UNRESOLVED | pattern | none |
| D13 | A | L21 | 4639 / 127 | UNRESOLVED | pattern | none |
| D14 | A | L21 | 2400 / 127 | UNRESOLVED | pattern | none |
| D15 | A | L22 | 1287 / 3570 | UNRESOLVED | enhances | none |
| **D16** | A | L23 | 6035 / 6090 | **SAME** | merged into this KEP, dated 2026-06-15 | none (merge not in vocabulary) |
| D17 | A | L28 | 1287 / 5554 | UNRESOLVED | depends on | none |
| D18 | A | L29 | 5526 / 5554 | UNRESOLVED | excludes scaling | none |
| **D19** | A | L31 | 4671 / 5832 | **CONFLICT** | merged (2026-03) vs live separate document | none |
| D20 | A | L32 | 4671 / 5832 | UNRESOLVED | will be extended (undated) | none |
| D21 | A | L40 | 3015 / 6089 | UNRESOLVED | adopts; namespace ambiguity (KEP-3015 links a Kubeflow PR) | none |
| D22 | A | L41 | 5547 / 6276 | UNRESOLVED | separate integrations | none |
| D23 | A | L42 | 5004 / 5075 | UNRESOLVED | builds on | none |
| D24 | A | L43 | 5004 / 5075 | UNRESOLVED | already exposed | none |
| D25 | A | L44 | 5004 / 5075 | UNRESOLVED | semantics consistency | none |
| D26 | A | L51 | 4876 / 6011 | UNRESOLVED | table row, different responsibilities | none |
| D27 | A | L24 | 6090 / 6035 | UNRESOLVED | undated standalone history | none |
| D28 | B | SPARK-20527 comment | 20527 / 12467 | UNRESOLVED | hedged duplicate claim | none |

## Notes that shaped the labels

- **D16 (SAME).** Explicit, dated merge. KEP-6090 has no folder in the snapshot, which fits absorption. It is the only natural SAME candidate. The frozen vocabulary has no merge relation, so the typed oracle cannot encode it.
- **D19 (CONFLICT).** The 4671 README says KEP-5832 was merged into KEP-4671 in 2026-03. The 5832 folder in the same snapshot is a live, separate document ("Decouple PodGroup from Workload API") that says it "depends heavily on" KEP-4671. Line 32, in another document, treats both as separate. Recorded as CONFLICT at document granularity.
- **D21 (namespace).** The label KEP-3015 links to a Kubeflow Trainer pull request, while the Kubernetes corpus holds KEP-3015 as prefer-same-node. Identity across namespaces is not judged.
- **D27 (temporal).** The standalone period of KEP-6090 is undated, so it is not used as a NOT_SAME judgment, even though it shows distinctness before the merge.
- **D28 (granularity).** A duplicate ticket is a different ticket, so NOT_SAME would hold at ticket granularity. The comment is hedged, so nothing is judged. Under the identity rule, that is UNRESOLVED.
- **Label conflict outside the panel.** KEP-1287 appears as "(Swap)" in line 19 and as "(In-place Resource Resize)" in line 22 and in its folder name. This is a conflict about one identifier's referent, not an identity judgment on a pair. It is recorded in the findings only.
