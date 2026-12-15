# FF-KESTREL-00N Phase B-R2 Generator and Renderer Repair Report — R12

**Release:** `FF-KESTREL-00N-PB-R2-TEACHING-20261129-12`  
**Disposition:** R12 structural release and fresh semantic-review sample are complete. Phase B remains partial and unfrozen; Phase C remains blocked.

## R11 defects addressed

R12 preserved all prior release artifacts and introduced policy v9 before fresh blind review. The B1 comma-delimited locative supplement that caused the R11 mention-boundary ambiguity was replaced in the reviewed DEV constructions by an integrated restrictive relative clause. A text-first audit parsed all 480 B1 TRAIN/DEV documents and checked the item/container/place assignments, `inside` as directed, and `beside` as symmetric. The earlier inappropriate directionality assignment was not reproduced.

The B1 role renderer now derives role assignments independently from family identity. This removes the deterministic item/container/place-index coupling found in the R10 panel selector. B3 integrated-name output and B7 supersession evidence were also audited under the R12 renderer and target rules. R12 changes were generated as a separately versioned release; R11 and earlier artifacts remain unchanged.

## Regeneration and structural verification

R12 contains 800 TRAIN counterfactual roots and 160 DEV roots: 960 independent roots, 1,920 latent states, and 3,840 rendered documents. The 1,920 latent states are not independent-world units. The R12 structural audit passed exact UTF-8 offsets, references, counterfactual counts, duplicate/split checks, and the declared identity/text leakage screens. Schema v5 validated all 3,840 target rows. Tokenizer audit passed pinned-tokenizer hashes, offset probes, right-padding/attention checks, and sampled batch/unbatch identity; maximum lengths were 73 TRAIN and 72 DEV tokens, with no truncation. These are structural and tokenizer results, not semantic validation.

The R12 B1 text-first audit passed all 480 B1 documents. B3 integrated-name and B7 repair audits passed their declared scopes. No UltraBERT forward, feature extraction, head training, backbone adaptation, or QUAL generation occurred. The Phase A numerical reference was not modified.

## R12 independent semantic review and adjudication

The fresh panel contains 64 previously unreviewed DEV roots (8 per family), 128 latent states, and 256 documents. It was selected and frozen before reviewer annotation, with no duplicate exact texts against prior reviewed panels. Three reviewers annotated family-complete partitions. Partition A's reviewer had read the full input-only panel under the earlier authorization before the task was narrowed; this is disclosed in the private receipt. B and C used separate, disjoint inputs. The review is agent annotation, not human gold.

All 256 predictions were committed before target comparison. Exact UTF-8 span/reference validation and independent JSON Schema validation passed: 1,408 mentions and 480 semantic records; 32 mentions were unresolved. Raw comparison found differences in 144/256 documents and no raw differences in 112/256. English-first adjudication classified the raw-difference documents as:

| Primary class | Documents | Adjudicated finding |
|---|---:|---|
| Scoring/alignment | 64 | 48 terminal-period-only comparisons covered by the frozen normalizer; 16 additional evidence-boundary alternatives are semantically sufficient but not represented in the target's accepted alternatives. |
| Validator error | 48 | B2 antecedent evidence omits an explicit cue; B3 misses two referential role nominals and incorrectly marks explicit unresolved signer rows quarantined; B7 uses a broader-than-minimal supersession evidence set. |
| Annotation-policy ambiguity | 32 | B8 disagrees whether an artifact container is an object or a place when used in the location role. Policy v9 lacks an explicit type-versus-role rule. |
| Generator defect | 0 | None confirmed in the R12 sample. |
| Renderer defect | 0 | None confirmed in the R12 sample. |
| Schema limitation / genuine linguistic ambiguity | 0 | None confirmed in the R12 sample. |

The 16 explicit unresolved signer cases remain valid partial records under policy v9 and schema v5; they are not quarantined solely for being unresolved. This corrects the partition-A receipt's quarantine interpretation. Synthetic witnesses are in `R12_MINIMAL_DISCREPANCY_WITNESSES_V01.md`. Full document IDs, annotations, and row-level adjudication remain private and are not registered in the open Library.

## Coverage and current repairs

R11 and R12 together reviewed 128/960 roots and 512/3,840 documents (13.33%), all from DEV. No TRAIN row has received separate English-first blind annotation, and the reviewed samples do not establish itemwise semantic validity for the full TRAIN/DEV corpus. The R12 panel supports no claim of complete semantic validation.

R12 policy v9, schema v5, and scoring v7 remain the frozen contract for the R12 review. Prospective policy v10, schema v6, and scoring v8 clarify artifact type versus location role, preserve explicit unresolved participants without false quarantine, and bind the scoring contract to the current policy. They are not retroactive and have not been used for a new blind review or dataset regeneration. R12's B8 type disagreement must be rechecked under that prospective policy before a successor release can be accepted.

## Disposition

R12 is a repaired and structurally verified data release with a bounded independent semantic-review sample. It is not a frozen Phase B teaching environment. The original semantic-validation coverage gate remains open; a future authorized validation must include previously unreviewed TRAIN/DEV roots across all families and adjudicate any new discrepancies before accepted-gold freeze. QUAL is not generated because an independent registered custodian and exact central custody grant are unavailable. Phase C remains blocked. No protected data or model weights were accessed.
