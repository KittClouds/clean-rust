# R11 English-First Adjudication Addendum v1

**Release:** `FF-KESTREL-00N-PB-R2-TEACHING-20261129-11`  
**Disposition:** R11 is not accepted as the final open teaching release. The B1 mention-boundary ambiguity requires a policy clarification and a new frozen rendering before dataset acceptance.  
**Review:** 64 independent counterfactual roots, 128 latent states, 256 DEV documents across all eight families. The reviewer received the policy, schema, and input-only packet; target comparison occurred only after annotation and integrity checks were committed.

## Results

The reviewer produced 256 schema-conforming rows, 1,376 mentions, 480 semantic records, and 16 explicitly unresolved signer references. Exact UTF-8 span, reference, and custom structural checks passed. Independent JSON Schema validation passed all 256 rows. Seven passive-negated dispatch interpretations were corrected during the reviewer's own validation pass. This is agent annotation, not human gold adjudication.

Raw comparison found differences in 120/256 documents and no raw differences in 136/256. The 120-document English-first ledger has zero unclassified rows:

| Primary classification | Documents | Finding |
|---|---:|---|
| Annotation-policy ambiguity | 16 | B1's comma-delimited locative supplement has an unresolved mention-span boundary under policy v8. The semantic relations themselves are supported by the text. |
| Validator error | 104 | B2 alias appositive/evidence minimality; B3 appositive attachment and omitted unresolved candidate mentions; B5 present-tense relations mislabeled past; B7 evidence for a superseded claim is broader than the minimum sufficient set. |
| Generator defect | 0 | The R11 B5 target correctly labels `work as colleagues` and `exchange letters` as current; the blind annotation marks them past. R11's following handover event is separately past. |
| Renderer defect | 0 | No additional renderer defect was established in this panel; B1 is classified as policy ambiguity because v8 did not settle the supplement boundary. |
| Schema limitation | 0 | None identified. |
| Scoring/alignment defect | 0 | None identified in R11. |
| Genuine linguistic ambiguity | 0 | None identified beyond the B1 policy boundary. |

Counts of field-level differences cascade from the same underlying mention, identity, record, temporal, or evidence decision; they are not independent error counts. See `validation/adjudication-local/R11_ENGLISH_FIRST_ADJUDICATION_LEDGER_V02.jsonl` and `R11_ENGLISH_FIRST_ADJUDICATION_SUMMARY_V02.json`. Synthetic minimal witnesses are in `R11_DISCREPANCY_MINIMAL_WITNESSES_V01.md`.

## Required versioned repair

Before a new precontact freeze, policy v9 will explicitly distinguish integrated NP modifiers from comma-delimited supplementary clauses. The B1 DEV renderer will use an integrated relative-clause form so mention scope is unambiguous. The R11 B1 target and text remain preserved; R11 is not silently edited. The remaining R11 discrepancies are adjudicated validator errors, not reasons to rewrite otherwise supported generated targets.

The R11 panel, exact-text set, and reviewer annotations must be excluded from any new blind panel. No training, model forward, feature extraction, QUAL generation, or protected access occurred.

## Coverage limit

R11 reviewed 64/960 independent TRAIN/DEV roots (6.67%) and 256/3,840 rendered documents (6.67%), all sampled from DEV. These are family-level validation observations, not an itemwise census or human gold adjudication. TRAIN has not received separate blind annotation. The structural and tokenizer audits do not close that semantic-coverage limitation. Phase B remains partial and unfrozen pending the versioned repair, fresh semantic review, original acceptance-gate determination, and a central QUAL custody grant. Phase C remains blocked.
