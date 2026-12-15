# ROB-01B-N Natural-Source Transfer Preregistration v01

Status: frozen before any verifier run in this flight. Amendments after this point are recorded as amendments, not silent edits.

## 1. Question

Given naturally occurring identifier-correspondence evidence, can the frozen ROB-01B validator reach a grounded identity judgment, and which responsibility fails when it cannot: acquisition (A), localization (L), binding (B) or validation (V)?

## 2. Frozen mechanism

Unchanged, by SHA-256:

- `gen-engine/gen-v4-rob-01b/analysis/rob01b_verify.py`, sha256 `b1368a41a086fdb7b93952c493a9a7b1832d020db78b9a62899e40f949c3a149`. This matches the Library record `research:artifact:sha256:...` registered for ROB-01B (readback recorded in `receipts/LIBRARY-READBACK-ROB01B-A001.json`).

Frozen content: relation vocabulary (`REL_PATTERNS`), grammar authorization (`SPEC_EXACT`, `SEP_RE`, `grammar()`), scope and time checks, modality exclusion, evidence accumulation and conflict preservation, truncation withholding, and read planning. No vocabulary, pattern or rule is added or changed for this flight.

## 3. Source families and candidate rule

Family A: Kubernetes enhancements corpus (`kubernetes/enhancements`, commit `7f857a9c6d3eb0b168712b58306700fc469158b2`, shallow clone, 689 README files). Rule frozen before adjudication: every line of `keps/**/README.md` with at least two distinct identifiers of the frozen grammar class (`ID_RE`). The rule does not filter by verifier relation phrasing. The grammar class precondition is disclosed: the natural object of this flight is an identifier the verifier can tokenize.

Family B: Apache JIRA SPARK-20527 (REST record, `sources/spark_20527_source.json`). One hedged comment sentence naming SPARK-12467.

Exclusions, applied by rule before adjudication, recorded in the source manifest: lines with only one distinct KEP number; lines whose only repeated identifier is an anchor or link duplicate of one identifier; lines with only non-KEP identifier classes (for example `SHA-256`, `AES-256`, `abc-123`). The exclusions were applied after viewing the candidate list, which is disclosed in the integrity receipt.

Shortfall declared: the target was 18 independent families and 72 to 108 decisions. This flight reached 2 families with decisions and 28 decisions. Families attempted without grammar-class identifiers: ISO/IEC and ECMA standards pages, PEP 503, semver.org, Debian DEP-5 and DEP-14 pages, UAX #29 (census in the source manifest). The census shows the frozen grammar class rarely occurs in those documents.

## 4. Reference judgments

Frozen in `inputs/rob01bn_reference_ledger.json` before any verifier arm or typed witness was run. Identity granularity is declared per decision: KEP document for family A, issue ticket for family B. SAME, NOT_SAME, CONFLICT and UNRESOLVED follow the identity rule in the ledger. Relatedness is never identity. Hedged statements are UNRESOLVED. Single AI adjudicator, `review: ai_only`, not independent of the verifier author.

## 5. Packets (fixed menus)

For each decision, a root is built from the source document. Its passages are the document lines that contain either identifier, in document order, one sentence per line, with the candidate line marked by `cand_sid`. Non-candidate passages carry no spec title, so no grammar authority can be read from natural text. The verifier's own lookup index and read plan are used unchanged. Family B uses the sentences of its JIRA description and comments that contain either identifier.

Packets contain verbatim source lines only. No sentence is paraphrased, and no `(ns=...)` tag or other synthetic markup is added.

Scope and time are left `None` for every decision. Natural statements carry no `From YYYY to YYYY` or `Since YYYY` prefix, and a query time is not supplied, because none is grounded in the source.

## 6. Arms and budgets

Arms: U, P (diagnostic), V1, V2, V3 unchanged, with the frozen budgets low (256 bytes, 1 region), medium (1,024 bytes, 2 regions), high (4,096 bytes, 4 regions). Truncation withholds commitments, as in ROB-01B.

Oracle arms, evaluator-only:
- R (region oracle): supplies the candidate passage as the first region in the read plan. This matches the frozen read plan for the candidate line, so it is a check, not an intervention.
- B (operand-binding oracle): supplies the annotated operand addresses. The frozen parser already locates both operands in every family-A and family-B candidate sentence, so B is expected to equal R. This is reported as an observation.
- T (typed-witness oracle): supplies typed relation evidence only for relations that exist in the frozen vocabulary. The typed sentence is rendered in the frozen template and appended as a passage, with provenance traced back to the source sentence. Typed witnesses carry relation kind and polarity only. They carry no identity label. A relation that is not in the frozen vocabulary (for example merged, depends on, enhances, adopts) cannot be encoded, and no encoding is invented.

Typed mapping, declared before the run:

| Source relation | Typed kind | Polarity |
|---|---|---|
| split into | fork | none |
| merged into | not encodable (no frozen kind) | none |
| depends on, enhances, adopts, excludes, builds on, references | not encodable | none |
| is an alias of, was renamed to, is the same as, is identical to | same | pos (only if explicitly stated; none in the panel) |
| is distinct from, is not the same as | neg | neg (only if explicitly stated; none in the panel) |

Full-packet diagnostic: all packet passages are read without budget. This separates insufficient access (A) from insufficient interpretation.

Charged costs: bytes of each read passage, regions read, lookups. Typed witness passages are charged as bytes. Evaluator-supplied evidence is not treated as free. Physical runtime is not measured.

## 7. Supplementary adversarial instrument (separate from transfer)

Eight synthetic contrast packets, constructed in the frozen vocabulary and reported separately: unrecognized positive alias phrasing; unrecognized denial phrasing; correct relationship with wrong operands; same identifier at different granularity; unread opposing evidence; temporal reversal; scope substitution; identical public observations with different latent identity. Each out-of-vocabulary control is nonredundant. The controls are not part of the transfer panel and do not change the transfer statistics.

## 8. Measurements

For each arm and budget: commitments by state; correct, false SAME, unsupported SAME, false NOT_SAME, false CONFLICT; missed resolvable SAME, NOT_SAME and CONFLICT; correct abstention; reasons histogram; bytes, regions and lookups read. Reported per family.

Also reported: `Y_raw` and `Y_typed` = correct committed judgments divided by N (all 28 decisions), and `G = Y_typed - Y_raw`, with each recovered and displaced judgment preserved individually. No confidence interval is claimed at this sample size.

Known natural conflict, reported as a finding and not as a decision: the label of KEP-1287 differs across documents (`(Swap)` in cand_line 19, `(In-place Resource Resize)` in cand_line 22 and in its folder name).

## 9. Advancement gate

A correspondence class is eligible for ROB-01C only if all of these hold, as set in the owner's ROB-01B-N plan:

- zero observed false or unsupported SAME within the class;
- correct supported identity judgments across at least three independent natural-source roots;
- grounded operands, provenance and applicable scope;
- a credible bounded source-access route;
- passing relevant defect controls.

Predeclared candidate classes: (i) explicit alias or same correspondence; (ii) grammar-authorized correspondence; (iii) explicit denial. Classes are fixed here and are not carved out after results.

Decision matrix: as in the owner's plan, section 11. Results are mapped to rows after the run.

## 10. Disclosures

- Adjudicator is the same AI agent that authored the verifier and the ROB-01B instrument. Independence is absent. Disagreement with a second reviewer is not measured.
- Candidate-rule exclusions were applied after viewing the candidate list.
- Family A is one publisher and one process. It counts as one independent family, not several.
- The panel has one SAME candidate (D16) and one CONFLICT candidate (D19). Per-class statistics at this size are descriptive only.
