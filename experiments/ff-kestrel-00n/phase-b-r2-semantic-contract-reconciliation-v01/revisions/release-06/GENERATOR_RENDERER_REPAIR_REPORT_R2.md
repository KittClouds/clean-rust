# FF-KESTREL-00N Phase B-R2 Generator and Renderer Repair Report

**Release:** FF-KESTREL-00N-PB-R2-TEACHING-20261129-06  
**Status:** R6 structural/tokenizer/schema gates pass; fresh independent semantic validation pending. Phase B remains partial and unfrozen. Phase C is blocked.  
**Model contact:** None. No UltraBERT forward pass, feature extraction, head training, or backbone adaptation occurred.

## Scope and units

This report reconciles the R4 and R5B blind-review evidence, records the versioned repairs, and describes the R6 data now awaiting a fresh blind review. It does not treat generated targets as ground truth and does not treat schema or structural checks as semantic validation.

The regenerated allocation is **800 independent TRAIN counterfactual roots** and **160 independent DEV roots** across eight families. Each root has two latent states and four rendered documents. Totals are 960 roots, 1,920 latent states, and 3,840 documents. These are not 1,920 independent worlds.

## R4 discrepancy adjudication

R4 reviewed 64 counterfactual roots, 128 latent states, and 256 documents. The annotator returned 480 semantic records and 1,452 mentions. The English-first adjudication found 176 documents with raw differences and 256 field-discrepancy rows:

| Primary class | Rows | Mechanism |
|---|---:|---|
| Generator defect | 16 | Demonstrative `this` was emitted with unresolved as its mention kind instead of pronoun. |
| Renderer/generator defect | 4 | A possible present-tense event was labeled future without an explicit prospective cue. |
| Annotation-policy ambiguity | 44 | Attribution did not define how to represent an explicit reporting document. |
| Validator error | 192 | Evidence spans included adjacent separator whitespace or unnecessary prior context. |

There were zero exact mention span/type mismatches and zero coreference partition mismatches after symmetric endpoints were compared as unordered pairs. The initial comparator that treated symmetric participant order as meaningful is superseded. The complete ledger and witness register are [R4_DISCREPANCY_ADJUDICATION_LEDGER.jsonl](C:/code%20land/clean-rust/experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/validation/adjudication-local/R4_DISCREPANCY_ADJUDICATION_LEDGER.jsonl) and [R4_SEMANTIC_ADJUDICATION_SUMMARY.json](C:/code%20land/clean-rust/experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/validation/adjudication-local/R4_SEMANTIC_ADJUDICATION_SUMMARY.json). Agent review and coordinator adjudication are not human gold adjudication.

## R5B discrepancy adjudication

R5B reviewed a fresh 64-root panel across all eight families: 128 states, 256 documents, 480 records, 1,444 mentions, and 32 unresolved references. The first R5 output was rejected before comparison because its cluster membership lists were empty. That immutable attempt is retained with SHA-256 `0526778e673c3735e70e01fba958b91f305d46c87e5330706270fe47795eeabb`. R5B changed only `entity_clusters[].mention_ids`, passed the schema/span/reference checks, and was committed at SHA-256 `8843e4397b32347c50c88bae6cc0f531ecfad6ca3d6769d0a2a30c5d2532169b` with receipt SHA-256 `e250b9735f6f4a457e5a303e8d516c5f83bc5ea0cd1cf889dad78a1e95e4fcf8`.

Post-commit comparison found 160 distinct documents with at least one raw field difference. B4, B5, and B6 had no differences in this panel. The raw comparator counted 16 gold-only mentions, 112 identity differences, 64 partition differences, 144 gold-only and 144 blind-only record signatures, 16 attribution differences, and 64 evidence-set differences. These are correlated field-level differences, not independent failures.

The English-first adjudication collapsed them into root causes:

| Class | Document-level cases | Finding |
|---|---:|---|
| Generator defect | 112 | B1 targets used sentence-wide evidence for separate relations; B2/B3 targets omitted explicit `later` scope; B7 superseded-claim evidence omitted the replacement cue. |
| Validator error | 64 | B1 repeated mention used a duplicate span; B7 omitted `later` for a current claim contrasted with a prior bulletin; B8 failed to cluster an explicitly cued alias. Record and partition mismatches downstream of these issues were not double-counted. |
| Annotation-policy ambiguity | 16 | B7 text names a bulletin as the reporting/correction clause subject and a person as its `from` source; R5 policy did not specify precedence. |

The complete document-level ledger, with source line locators, is [R5B_ENGLISH_FIRST_ADJUDICATION_LEDGER.jsonl](C:/code%20land/clean-rust/experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/validation/adjudication-local/R5B_ENGLISH_FIRST_ADJUDICATION_LEDGER.jsonl). Minimal witnesses include B1 repeat/evidence at R5 input lines 110 and 109; B2 temporal scope at line 9; B3 unresolved signer and later scope at line 152; B7 source/evidence at lines 52 and 6; and B8 alias identity at line 76. The input and annotation bodies remain in the local blind-review area.

## R6 repairs

R6 preserves R5 policy/schema/data releases. Policy v6 adds prospective rules for explicit alias identity, repeated mention spans, reporting-source precedence, temporal scope, supersession evidence, and relation-specific evidence. The output schema remains v4 because the repairs require no new fields; scoring is versioned as v5.

The new generator changes only target fields identified by adjudication:

- **B1:** relation-specific minimal evidence spans for coordinated clauses; nested/anaphoric relations cite the antecedent and predicate spans.
- **B2/B3:** `temporal_scope=later` where the English explicitly says “Later”.
- **B7:** the previous/superseded claim cites both the prior proposition and replacement cue; attribution follows the reporting predicate's grammatical subject under policy v6.

The scoped repair audit confirms the rendered English and alignment bytes are identical to release 05, document and record populations are unchanged, and no target fields beyond evidence alternatives, temporal scope, and attribution changed. It records 2,240 field deltas across B1/B2/B3/B7 and no changed targets in B4/B5/B6. See [SEMANTIC_REPAIR_DELTA_R6.json](C:/code%20land/clean-rust/experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/receipts/SEMANTIC_REPAIR_DELTA_R6.json).

The R6 structural audit passed on 3,840 documents and 960 roots with zero structural or split-overlap issues. Schema v4 validated all 3,840 annotations. The tokenizer-only audit passed Unicode offset probes, right-padding/attention-mask checks, and batch/unbatch token-ID identity for its sampled inputs; max lengths were 73 TRAIN and 61 DEV, with no truncation. These are integrity and tokenizer results, not semantic validation.

R6's prospective fresh blind panel contains 64 roots (8 per family), 128 states, and 256 documents. It has zero document-ID overlap with the prior five blind packets. Its pre-contact freeze SHA-256 is `088d19cc1817e8c5f96636acc321a1d4abd20b1b8365737da452a5640d366468`. Independent semantic validation is in progress; no R6 target comparison has been performed.

## Boundaries and unresolved custody

The Phase A numerical reference and model identity remain unchanged. No QUAL data has been generated. The central notebook board rejected the custody request because this research identity lacks `board:write`; therefore no independent registered custodian, exact run/stage/policy grant, expiry, permitted-action list, or QUAL custody receipt is available. The scientific Owner GO does not replace that central grant.

Phase B-R2 cannot be declared complete until the fresh blind review is adjudicated, any remaining semantic defects are resolved, and the authorized independent custody route is established. Phase C remains blocked. The blind packets, keys, reviewer outputs, and private receipts are not Library material.
