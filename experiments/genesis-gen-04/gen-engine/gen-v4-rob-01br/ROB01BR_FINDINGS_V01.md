# ROB-01B-R Findings v01: Typed Authority Rescue

Status: exploratory. Review: `ai_only`. Development examples (not untouched audit families). The frozen ROB-01B verifier was not changed. No native change, no canonical promotion, no ROB-01C.

## Answer to the scientific question

On development examples, a typed route that passes operands, an authority contract and a requested relation to an isolated validator reaches correct verdicts on all 33 source-derived decisions and all 9 adversarial controls, with zero wrong commitments. The structured-source reader (R2) reproduces the R1 contracts exactly, so R2 gives the same verdicts.

This does not yet show that the rescue works on natural text. The step that failed in ROB-01B-N (getting from source sentences to typed operands and relations) was not tested here. The operands, relations and granularities were typed by the author. R2 reads authority contracts from the sources; it does not read decisions from prose. The frozen sentence instrument (R0) still localizes nothing on these examples, which is expected because its identifier shape does not match these operands.

## Results

| Arm | Decisions | Correct | Wrong commitments | Notes |
|---|---|---|---|---|
| R0 frozen V3 census | 33 | — | — | 0 of 66 operands match the frozen identifier shape; 49 of 66 occur verbatim in their source. No frozen verifier call was made because no operand could be keyed. |
| R1 typed validator | 33 | 33 | 0 | 33 commitments, all correct. |
| R2 reader to same validator | 33 | 33 | 0 | Counted because parity with R1 holds (0 mismatches). |

Controls (reported separately): R1 9 of 9 pass; R2 9 of 9 pass.

| Control | Expected | Result |
|---|---|---|
| X1 invalid property value | REJECT | REJECT (surface_invalid) |
| X2 incompatible kind | REJECT | REJECT (kind_mismatch) |
| X3 authority withdrawn | REJECT | REJECT (authority_not_active) |
| X4 granularity substitution | REJECT | REJECT (granularity_not_licensed) |
| X5 separator removal | NOT_EQUIVALENT | NOT_EQUIVALENT |
| X6 contradictory revisions (synthetic rev B) | CONFLICT_ACROSS_REVISIONS | pinned NOT_EQUIVALENT vs synthetic EQUIVALENT |
| X7 missing provenance | REJECT | REJECT (provenance_missing) |
| X8 cross-authority (synthetic registry) | EQUIVALENT under PyPA, NOT under synthetic | EQUIVALENT / NOT_EQUIVALENT |
| X9 namespace mismatch | REJECT | REJECT (namespace_mismatch) |

The validator also refused a judgment-like input field (`verdict`) with an error, as designed.

## What the result does and does not show

- **Shows:** the isolated validator implements the three pinned authority rules as written, and R2's reader, which parses the pinned text with its own code, derives the same contracts. The controls for the cross-revision and cross-authority cases behave as the design says.
- **Does not show:** that the typed route works on natural text. The operands and relations were typed by the author, who also wrote the expected verdicts and the validator rules. The 33 of 33 result therefore measures implementation consistency with one reading of three public specifications. It is not an independent test.
- **Does not show:** that operand extraction from source sentences is solved. ROB-01B-N showed that extraction and binding fail on natural phrasing. That stage is untested here.
- **Does not show:** any ROB-01C readiness. ROB-01C was not authorized and was not run.

## Hypotheses

- **H-R1 (a typed validator decides these authority cases correctly without a supplied judgment):** supported on development examples. R1 committed on all 33 and got all right, and refused the judgment-carrying input.
- **H-R2 (a deterministic structured-source reader yields contracts identical to the typed compilation):** supported. Parity holds field by field, including the regexes, the alias tables and the canonical rules.
- **H-R3 (controls for withdrawal, granularity, namespace, provenance and revision conflict are refused or flagged):** supported on the nine controls, two of which use synthetic contracts.
- **H-R4 (the typed route extracts operands from natural source text):** not tested.

## Decision matrix disposition

The matrix rows were reconstructed from the ROB-01B-N disposition and the plan summary. The owner's plan text is not reproduced in this repository, so these rows must be checked against it before any row is claimed.

- Row M1 conditions (R1 and R2 correct on all 33, zero unsupported commitments, controls pass) are met on development examples. The disposition is "typed route supported on development examples". This does not cover extraction from natural text, which remains open.
- Row M3 (R2 parity fails) does not apply: parity holds.
- Row M5 (R0 abstains everywhere) applies to R0, as expected.

## Disclosures

- **Single author.** The author wrote the ledger, the controls, the contracts, the validator and the reader. The reference has no independent check, and the labels are `ai_only`.
- **Ledger re-check.** Before writing contracts, the author re-checked each expected verdict against the pinned source text. The re-check changed no verdict. The ledger was written earlier, before any contract, validator, reader or run.
- **Reader correction before any run.** The reader first looked for the `re.IGNORECASE` note after the valid-name regex. The pinned sentence precedes the regex, so the reader was corrected to look before it. This was the only change to the reader before the run. It was made in development, before any execution of the driver.
- **Declared envelope.** R2's namespace, kind, granularity, relation and status fields come from a declared table in the reader, not from prose. Only the surface and canonical rules are read from source text.
- **Synthetic controls.** X6 (rev B) and X8 (exact registry) use contracts that are not from any pinned source. They are labelled synthetic.
- **Matrix reconstructed.** See the decision matrix section.
- **R0 is a census.** The frozen verifier was not run on keyed packets, because none of the operands can be keyed under its identifier shape. The R0 result is therefore a structural negative, not a measured verifier failure.
- **Not verified by this flight:** FRIZZ-v02 numbers (`art_0c24ad0bcabe431b`) and FIREFLY economics. They are cited only; nothing here depends on them. Economics, if any, are illustrative hypotheses only.
- **Development examples.** The three sources were read while this flight was designed, so they are not untouched audit families.
- **Byte costs.** Not measured.

## Owner decisions needed before any further flight

1. Whether the next flight should test operand extraction from natural source text. That is the step ROB-01B-N showed to fail, and this flight does not test it.
2. Whether to use untouched audit families (sources not read during design) for the next test.
3. ROB-01C remains unauthorized. It needs a decision after items 1 and 2.

## Not claimed

Natural-source transfer. Operand extraction from prose. Independent verification of the authority rules. Universal identity correctness. Any retrieval or native effect. ROB-01C readiness. Any latency or economics figure.
