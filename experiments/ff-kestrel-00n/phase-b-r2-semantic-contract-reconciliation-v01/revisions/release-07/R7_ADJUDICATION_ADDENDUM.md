# R7 Fresh Blind Review Addendum

**Release:** `FF-KESTREL-00N-PB-R2-TEACHING-20261129-07`  
**Disposition:** Superseded after post-commit semantic adjudication; retained unchanged as failure evidence.  
**Review panel:** 64 counterfactual roots, 128 latent states, 256 rendered documents.  
**Review type:** Independent agent annotation followed by English-first coordinator adjudication; not human gold adjudication.

This addendum supersedes the pending-review status text in the archived `GENERATOR_RENDERER_REPAIR_REPORT_R2.md`; the source snapshot remains unchanged for provenance.

## Result

Raw target/review differences occurred in 184 of 256 documents; 72 documents had no raw field differences. The document-level classes below are nonexclusive because one source issue can create multiple cascading field differences:

| Adjudicated class | Documents | Finding |
|---|---:|---|
| Generator defect | 32 | B7 current/later bulletin target omitted the relational `from PERSON` modifier required by annotation policy v7. |
| Validator error | 124 | B1 nested relation omission; B2 antecedent evidence omission; B3 appositive identity and demonstrative omissions; B5 event-location omission; B6 event directionality mislabel; B7 nonminimal superseded-claim evidence. |
| Scoring/alignment difference | 48 | Terminal-punctuation-only evidence alternatives in B1 and B5; scoring v6 treats an optional terminal ASCII full stop as equivalent while retaining exact source spans. |
| Policy ambiguity, schema limitation, genuine linguistic ambiguity | 0 identified | No R7 discrepancy required a policy or schema change under the frozen v7/v4 contract. |

The 80 punctuation-only record differences are resolved by scoring v6. The remaining 48 evidence differences were substantive or mixed and were adjudicated as validator errors. Field-level totals cascade and are not independent error counts. B4 and B8 had no discrepancies in this panel.

## Repair and limitations

R8 repairs the B7 generator mechanism by annotating the complete relationally modified bulletin NP while retaining the separately referring source person as a nested mention. R8 also uses a disjoint B1 DEV object vocabulary because exact B1 text combinations had been exhausted in prior blind panels. The R8 panel selection excludes prior document IDs and exact text hashes.

The R7 selected panel contained 32 exact-text repeats from earlier blind panels, all in B1, despite fresh root IDs. This limits the novelty of those repeated text observations. The R7 review nevertheless inspected all 256 submitted documents. No model execution, feature extraction, training, QUAL generation, or protected access occurred.

Minimal reproducible synthetic witnesses for the confirmed generator defect, validator omissions, and scoring/alignment mechanism are in `R7_MINIMAL_DISCREPANCY_WITNESSES.md`; they are not copied from blind-panel text.

The annotation commit, blind packets, selection keys, and private comparison ledgers are deliberately excluded from the open release archive. The archived open-data, policy, code, and structural receipts are byte-preserved and listed in `R7_ARCHIVE_MANIFEST.json`.
