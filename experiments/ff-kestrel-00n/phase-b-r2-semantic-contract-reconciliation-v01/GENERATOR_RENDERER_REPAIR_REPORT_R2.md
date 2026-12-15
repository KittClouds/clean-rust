# FF-KESTREL-00N Phase B-R2 Generator and Renderer Repair Report

**Release:** FF-KESTREL-00N-PB-R2-TEACHING-20261129-07  
**Status:** R7 fresh blind review is complete and exposed a confirmed B7 target-span defect; R7 is superseded. R8 is frozen pre-contact and fresh independent semantic review is in progress. Phase B remains partial and unfrozen. Phase C is blocked.  
**Model contact:** None. No UltraBERT forward pass, feature extraction, head training, or backbone adaptation occurred.

## Scope and units

This report reconciles the R4, R5B, and R6 blind-review evidence, records versioned repairs, and describes the R7 data now awaiting a fresh blind review. It does not treat generated targets as ground truth and does not treat schema or structural checks as semantic validation.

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

## R6 adjudication

R6 used policy v6, schema v4, and a fresh blind panel of 64 independent DEV roots (8 per family), 128 latent states, and 256 documents. The independent reviewer committed annotations before target comparison. A sentence-placement boundary bug in the review utility was corrected using the boundary match end; the corrected validator and immutable commit receipt are retained. The reviewer reported 1,436 mentions, 908 clusters, 480 semantic records, 16 unresolved references, and 160 event records. This is agent review, not human gold adjudication.

The raw comparison found differences in all 256 documents, including 32 gold-only and 16 blind-only mention spans, 112 mention-kind differences, 56 identity differences, 48 coreference partition differences, 68 gold-only and 68 blind-only record signatures, and 396 evidence differences. Of the evidence differences, 348 were only the optional terminal full stop; 48 were substantive or mixed. These field counts cascade and are not independent error counts.

English-first adjudication classified document cases nonexclusively as 64 generator defects, 80 validator errors, 228 scoring/alignment differences, and 4 annotation-policy ambiguities. The confirmed repair branches were B2 cross-sentence pronoun evidence minimality, B3 resolved-sign `Later` scope, B7 minimal supersession evidence, and terminal-period equivalence in scoring. B6 future-event scope remained under-specified and is made explicit prospectively in v7. Full evidence is in [R6_ENGLISH_FIRST_ADJUDICATION_SUMMARY.json](C:/code%20land/clean-rust/experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/validation/adjudication-local/R6_ENGLISH_FIRST_ADJUDICATION_SUMMARY.json), [R6_ENGLISH_FIRST_ADJUDICATION_LEDGER.jsonl](C:/code%20land/clean-rust/experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/validation/adjudication-local/R6_ENGLISH_FIRST_ADJUDICATION_LEDGER.jsonl), and [R6_RAW_COMPARISON_LEDGER.jsonl](C:/code%20land/clean-rust/experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/validation/adjudication-local/R6_RAW_COMPARISON_LEDGER.jsonl).

## R7 repairs and open-data checks

R7 preserves policy/schema structure while versioning annotation policy to v7 and scoring to v6. The policy now records explicit relative-time cues such as `later` even when broad temporal state is separately `future` or `past`. Scoring treats only an optional terminal ASCII full stop as equivalent for evidence comparison; the source bytes and exact span coordinates remain mandatory. The generator repairs B2 antecedent evidence, B3 resolved-sign scope, B6 `later` scope, and the B7 current-bulletin/prior-status supersession cue. The development name pool also replaces two colliding tokens (`Kellan`, `Soren`) with release-specific tokens before freeze; the first R7 structural run failed on this leakage screen and was not accepted.

The R6 and R7 TRAIN text and document identities are byte-identical. A scoped comparison found 700 changed TRAIN documents, limited to expected evidence alternatives and temporal-scope fields: B2 400, B3 200, B6 100. B7's minimal evidence repair is in the separately regenerated DEV constructions and will be evaluated on the fresh blind panel. No other TRAIN annotation fields changed. The archived R6 candidate remains unchanged at [release-06](C:/code%20land/clean-rust/experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-06); its R6 archive manifest is SHA-256 `59d093fe1ecfb7481006473fd505859277a274386b833dff886fcac2442c6470`.

The known B1 rendering and directionality defects were recorded in the original Phase B report. They are not reintroduced by R7: the current B1 surfaces no longer use the old inspection/recording construction, and a text-first audit parsed all 480 B1 TRAIN/DEV documents. It verified the observable item/container/place role mapping, `inside` as directed, and `beside` as symmetric; no malformed B1 surface or inappropriate `beside` direction label was found. This targeted audit supplements but does not replace the independent semantic review.

R7 regenerated **800 TRAIN roots and 160 DEV roots**, totaling 960 independent roots, 1,920 latent states, and 3,840 documents. The roots, states, and renderings are distinct units; the 1,920 states are not 1,920 independent worlds. The structural audit passed exact UTF-8 spans, references, counterfactual counts, duplicate and split checks, and the revised name-token screen. Schema v4 validated all 3,840 records. Tokenizer-only audit passed offset probes, padding/attention-mask checks, and sampled batch/unbatch identity; maximum sequence lengths are 73 TRAIN and 62 DEV with no truncation. No model forward was executed. Receipts: [DATASET_STRUCTURAL_AUDIT_R7.json](C:/code%20land/clean-rust/experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/receipts/DATASET_STRUCTURAL_AUDIT_R7.json), [TOKENIZER_AUDIT_R7.json](C:/code%20land/clean-rust/experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/receipts/TOKENIZER_AUDIT_R7.json), [SCHEMA_VALIDATION_R7.json](C:/code%20land/clean-rust/experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/receipts/SCHEMA_VALIDATION_R7.json), and [SEMANTIC_REPAIR_DELTA_R7.json](C:/code%20land/clean-rust/experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/receipts/SEMANTIC_REPAIR_DELTA_R7.json).

The R7 blind panel contains 64 previously unreviewed DEV roots (8 per family), 128 states, and 256 documents, with siblings kept together. There is no prior root-ID or document-ID overlap. A precontact audit found 32 exact-text repeats against earlier blind panels, all in B1, because that family uses a finite object vocabulary and deterministic template surface; the other seven families have no exact-text repeats in this panel. This is new root validation, not a claim of new B1 wording or construction generalization.

## R7 fresh blind review and supersession

The independent agent committed annotations for all 256 R7 documents (1,432 mentions, 460 semantic records, 16 unresolved mentions). English-first reconciliation found raw differences in 184 documents and no differences in 72. Nonexclusive document counts were 32 generator-defect cases, 124 validator-error cases, and 48 scoring/alignment cases. Counts cascade and do not represent independent examples. Eighty evidence differences were terminal-punctuation-only and are covered by scoring v6; 48 were substantive or mixed. B4 and B8 had no differences. The R7 annotation and comparison outputs are retained in the local blind-review area and excluded from Library registration.

Minimal synthetic witnesses for the confirmed R7 generator defect, validator errors, and punctuation-equivalence mechanism are archived in `revisions/release-07/R7_MINIMAL_DISCREPANCY_WITNESSES.md`; they do not reproduce blind-panel text.

One confirmed generator defect remains: in the two B7 DEV constructions, the target covered only `A later bulletin` or `The current bulletin`, omitting the relational `from PERSON` modifier required by frozen policy v7. This was a genuine generator-target defect, not a policy ambiguity or schema limitation. R7 is therefore superseded, not accepted as semantically validated. No other generator defect, policy ambiguity, schema limitation, or genuine linguistic ambiguity was identified in this panel. The independent review is agent annotation, not human gold adjudication.

## R8 successor prepared before fresh blind contact

R8 preserves policy v7, schema v4, scoring v6, the entire TRAIN corpus, and the model-free boundary. Its target repair annotates the complete B7 outer NP while preserving the nested person mention. A text-first audit passed all 80 B7 DEV documents; all 400 B7 TRAIN documents remain unchanged. An R7/R8 delta audit confirms byte identity for TRAIN text, alignments, and targets; R8 DEV has 160 fresh root IDs, 640 documents, and no R7 root/document ID overlap. The R8 structural, schema, tokenizer, B1 semantic-construction, and delta audits passed.

Because all eligible R1–R7 B1 exact text combinations were exhausted, R8 uses a disjoint B1 DEV object vocabulary while preserving the same item/container/place roles and syntax. The label-blind R8 panel selector excludes both prior document IDs and prior exact text hashes; the frozen 64-root panel has 256 documents, covers all eight families, and reports zero previously reviewed exact texts. R8's pre-contact freeze SHA-256 is `67fb97db2a3f24aa8b9d9ef70bb5ac6522a710b615b6eacfb593000054da5738`. A fresh blind reviewer has been given only policy v7, schema v4, and the input-only panel. No R8 annotations or target comparisons are yet available; no model execution, feature extraction, head training, or QUAL generation occurred.

## Boundaries and unresolved custody

The Phase A numerical reference and model identity remain unchanged. No QUAL data has been generated. The central notebook board rejected the custody request because caller `scientist_1_chatgpt` lacks `board:write`; therefore no independent registered custodian, exact run/stage/policy grant, expiry, permitted-action list, or QUAL custody receipt is available. A shared Notebook search surfaced only the proposed critique note, not a custody grant. The scientific Owner GO does not replace that central grant.

Phase B-R2 remains partial and unfrozen until the R7 independent semantic review is adjudicated, remaining defects are resolved, and the original semantic-validation acceptance gate is met. QUAL remains unavailable until an exact central custody grant exists. Phase C remains blocked. Blind packets, selection keys, reviewer outputs, QUAL, and private receipts are not Library material.
