# GENESIS Track II AI-Exploratory Execution Contract V01

**Status:** Development contract; prospective execution not admitted  
**Applies to:** Track II only  
**Amendments:** `GENESIS_TRACK_II_AI_EXPLORATORY_AMENDMENT_V01.md` and V02  
**Classification:** AI-adjudicated exploratory evidence, not human-validated ground truth

## 1. Scope and precedence

This contract operationalizes the prospective Track II AI amendment. It changes no Track I procedure, contender, input, weighting, estimand, guard, resource limit, or historical artifact. It does not authorize prospective construction, annotation, contender execution, outcome access, or GEN-05 scoring.

Track II remains the separately analyzed, fresh 60-slot natural-prose evaluation: six families of ten; frozen 24-depth pool; nominal 24-item, 32,768-byte, 1,500-token packet budgets; all six contender sources plus `independent_dense` and `source_discovery`; and the original disjointness and inclusion requirements. The source pool and question packet must be frozen before any outcome is disclosed.

## 2. Role and data-flow contract

Four distinct authenticated agent instances are required: constructor, annotator A, annotator B, and adjudicator. No external human reviewer is required.

1. The constructor builds the question set, source packet, candidate pool, and source-to-opaque-ID map. The constructor does not annotate or adjudicate.
2. After construction and pool hashes are sealed, annotator A and B receive separate task packets with the same query and candidate content, opaque IDs, and independently randomized candidate order. They receive no source/arm names, ranks, competing annotator output, outcome metrics, forecast body, or derived forecast target.
3. Each annotator labels every candidate independently. A missing/refused/malformed annotation remains explicit; it is never inferred from the other annotation.
4. After both annotation receipts are sealed, the adjudicator receives only disagreement records and the minimum query/candidate content needed to decide them. The adjudicator receives no arm/source mapping, rank, system outcome, forecast, or constructor answer key. It may return `UNRESOLVED`, `REFUSED`, or `MALFORMED` without a forced label.
5. The evaluation runner joins adjudicated labels to the frozen source map only after all annotation and adjudication receipts are sealed.

The executable records distinct task contexts and receipt hashes but cannot itself prove that the surrounding service enforced isolation. The present recruitment evidence establishes task-level role separation only, not OS-enforced isolation, cross-account isolation, or persistent identity. A custodian must inspect and bind the actual execution boundary. If a role can read another role's private output or any prohibited outcome data, do not send it prospective material.

## 3. Frozen inputs and provenance

Before constructing Track II, freeze and hash: construction prompt/instructions, annotation rubric, annotation prompt, adjudication prompt, randomization contract, output schema, model/provider/runtime identifiers and sampling settings. Do not train, fine-tune, adapt, or change any prompt/model after prospective labels are seen.

The packet records the exact input-packet SHA-256 for each of the three annotation roles, separate prompt and rubric hashes, source-pool identities, opaque IDs, source versions, role identities, model/runtime strings, and the role-isolation and adjudication receipt hashes. The two annotator input packets must be content-equivalent except for independently randomized order and opaque presentation details. The adjudicator packet is limited to disagreements.

Each annotation and adjudication stores its raw response unchanged with a SHA-256, status, structured label when valid, confidence if emitted, and free-text uncertainty. Preserve agreement and disagreement, both original annotations, adjudication output, timestamps, prompts, inputs, model/runtime identity, transfer receipts, and malformed, refused, unjudged, and unresolved cases. Never overwrite the original annotation with the adjudicator's output.

## 4. Annotation and scoring semantics

The existing facets remain: relevance grade, insufficient-evidence status, ambiguity, attachment requirement, temporal validity, and supporting UTF-8 byte spans. The AI adapter rejects invalid labels, out-of-range confidence, invalid span boundaries, raw-response hash mismatch, missing disagreement records, duplicate identities, and the legacy human-only packet schema.

Use equal annotator labels as the agreed label. Where annotations differ or either annotation is not labeled, only a separate `RESOLVED` adjudication may supply an adjudicated label. All other cases remain unresolved/unjudged. Report agreement, Cohen's kappa, and span IoU as AI-agent diagnostics only; they are not ground-truth validation and do not gate or erase observations.

Report adjudicated exploratory ranking summaries together with annotator-A-only and annotator-B-only sensitivity, disagreement/refusal/malformed/unjudged counts, unresolved counts, and pessimistic/optimistic nDCG bounds for unjudged candidates. Label every Track II result and conclusion `AI-adjudicated exploratory`. Track II never enters Track I estimands. The candidate executable must always report `adjudication_is_human_validated=false` and `inferential_classifications_emitted=false`.

## 5. Gate boundary and artifacts

Development-only synthetic tests may verify schemas, exact frozen contender identities, unchanged Track I synthetic behavior, the legacy Track I case shape, weighted H1/H2 implementation, role/hash fail-closed behavior, disagreements, refusals, malformed/unjudged annotations, unresolved adjudication, and suppression of confirmatory classifications. Synthetic fixtures are plumbing tests only.

Prospective construction starts only after the independent custodian has accepted the exact flight, authenticated role identities and actual access boundaries are recorded, private destinations are bound, the applicable exact-hash Gate 1 grant is recorded, and the updated executable/protocol/source/preflight hashes are sealed. The AI-only execution lock and grant bind the role-isolation receipt by hash; the runner verifies that file before reading Track I/II prospective bytes and verifies that the Track II packet names the same receipt hash. Evaluation execution and GEN-05 remain under their separate release boundary. Forecast bodies remain isolated from constructors and annotators.

The implementation candidate is `descriptive-v02-ai-track2`; it is separate from and must not overwrite the frozen `descriptive-v02` executable/source. Any change to Track I behavior, weighting, sources, or estimands requires a new amendment and independent review rather than being treated as an AI annotation implementation detail.
