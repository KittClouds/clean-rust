# ROB-01B-R Preregistration v01: Typed Authority Rescue

Status: preregistered before contract compilation, validator implementation, reader implementation and any run.
Review kind: `ai_only`. Classification: exploratory, development examples. Not an untouched audit family.

## 1. Question

ROB-01B-N (`experiments/genesis-gen-04/gen-engine/gen-v4-rob-01bn/`) showed that the frozen ROB-01B sentence instrument commits nothing on natural source text. Its stages failed at binding (no frozen relation template in candidate lines) and at authority validation (no grammar-authority sentence in natural text). ROB-01B-R tests whether the scientific objective can be met by a different architecture: a typed evidence interface that passes operands, an authority contract and a requested relation to an isolated deterministic validator. The validator, not the language layer, computes the verdict.

Question: on three public authority systems, does a typed route (R1 direct typed evidence, R2 deterministic structured-source reader) produce correct judgments, including correct refusals, with zero unsupported commitments?

## 2. Scope and what this flight is not

- Three authority systems: PyPA name normalization (`pypa-name-normalization`), Unicode PropertyValueAliases (`unicode-PropertyValueAliases`), RFC 9562 textual representation (`rfc9562-representation`).
- Development examples. Each source was read while this flight was designed. These are not untouched audit families.
- Not ROB-01C. ROB-01C is not authorized by this flight. Passing this flight would not authorize it.
- No native change, no canonical promotion, no retrieval or product claim.
- No economics. The FRIZZ-v02 numbers (`art_0c24ad0bcabe431b`) and the FIREFLY economics are cited context only. They were not verified by this flight and nothing here depends on them.

## 3. Pinned sources

| Source | Path | Bytes | SHA-256 |
|---|---|---|---|
| PyPA Names and normalization (Python Packaging User Guide) | `sources/pypa_name_normalization.html` | 35,604 | `4959d69bd9b099efeea4a2e99feefa5b69175440c5e246fd7475ce8f3ec9c978` |
| Unicode PropertyValueAliases.txt | `sources/PropertyValueAliases.txt` | 83,536 | `06c4c8eaf7b0bf34abe73b113da1215bd784ac254d4c223600b90267caa4bbbd` |
| RFC 9562 (UUIDs) | `sources/rfc9562.txt` | 114,638 | `041870106b8701d9fa9261dcbc1679a6b7ab18cb179b37b69d7232431eac8042` |

Relevant rules, each checked against the pinned text:

- PyPA: valid name = ASCII letters and numbers, period, underscore, hyphen; starts and ends with a letter or number; regex `^([A-Z0-9]|[A-Z0-9][A-Z0-9._-]*[A-Z0-9])\Z` with IGNORECASE. Normalization: `re.sub(r"[-_.]+", "-", name).lower()`.
- Unicode PVA: exact alias lists per property (`gc`, `sc`), in `; `-separated fields. No loose matching is pinned, so only exact aliases are licensed.
- RFC 9562 section 4 textual form: `UUID = 4hexOctet "-" 2hexOctet "-" 2hexOctet "-" 2hexOctet "-" 6hexOctet` (8-4-4-4-12, hex digits, hyphens required). Alphabetic characters may be all uppercase, all lowercase or mixed case.

## 4. Reference ledger

`inputs/rob01br_reference_ledger.json` holds 33 source-derived decisions: 11 PyPA (N01–N11), 12 Unicode (U01–U12), 10 RFC 9562 (R01–R10). Verdict vocabulary: `EQUIVALENT`, `NOT_EQUIVALENT`, `REJECT`.

The ledger was written before any contract, validator, reader or run. Before writing the contracts the author re-checked each expected verdict against the pinned source text. Re-checking changed no verdict. The re-check is disclosed here because the author also wrote the ledger. Reference is one AI adjudicator, not independent.

Target was 24–36 decisions. This panel has 33.

## 5. Adversarial controls

`inputs/rob01br_controls.json` holds nine controls, X1–X9, written before any run. They are reported separately from the source-derived decisions. Three use a synthetic contract (`contract_alt` or `contract_status_override`); these are labelled as synthetic.

| Control | Defect tested |
|---|---|
| X1 | invalid property value |
| X2 | incompatible kind (UUID operand under PyPI contract) |
| X3 | authority withdrawal |
| X4 | granularity substitution |
| X5 | unauthorized separator removal |
| X6 | contradictory evidence across contract revisions (synthetic rev B) |
| X7 | missing provenance |
| X8 | same canonical form under one authority and not another (synthetic registry) |
| X9 | namespace mismatch |

## 6. Arms

**R0 (frozen V3 negative reference).** The frozen ROB-01B verifier (`rob01b_verify.py`, sha256 `b1368a41a086fdb7b93952c493a9a7b1832d020db78b9a62899e40f949c3a149`) is run unchanged on verbatim source passages that contain each decision's operands. Budgets low, medium, high and full, as in ROB-01B. Packets contain only verbatim passages. No vocabulary, authority sentence or template is added. A tokenization census records whether each operand matches the frozen identifier pattern (`ID_RE`) at all. R0 is expected to abstain or fail at localization, because the operands are not identifiers of the frozen shape. That expectation is recorded here as a prediction. It is not a test of the typed route.

**R1 (direct typed evidence).** For each decision, the input is typed operands (surface, kind, namespace, property where applicable), the requested relation and granularity, the authority identifier, and a provenance record. The compiled contract for that authority is loaded from `inputs/rob01br_contracts_R1.json`. The validator receives these inputs only. No field may carry a verdict, label or expected value. A validator call with such a field is rejected by code.

**R2 (deterministic structured-source reader).** A separate reader parses the verbatim pinned sources (regex over the PyPA code block and the valid-name paragraph; `;`-field parsing of `PropertyValueAliases.txt`; the ABNF block of RFC 9562) and emits contracts. The reader is written independently of the R1 compiler. Parity gate: R2 contracts must equal R1 contracts field-for-field before any R2 judgment is counted. If parity fails, R2 is reported as failed and its judgments are not counted.

R2 feeds the same validator as R1. Only the contract source differs.

## 7. Validator rules (fixed before implementation)

Inputs: operand A, operand B, relation, granularity, authority contract, provenance flag.

1. If the contract status is not `active`, the result is `REJECT`.
2. If provenance is absent, the result is `REJECT`.
3. If the requested relation is not licensed by the contract, the result is `REJECT`.
4. If the requested granularity is not licensed by the contract, the result is `REJECT`.
5. If either operand's namespace differs from the contract's namespace, or the operand kinds differ from each other or from the contract, the result is `REJECT`.
6. Surface validation: if an operand fails the contract's surface rule (PyPA valid-name regex; PVA property alias membership; RFC 9562 ABNF), the result is `REJECT`.
7. For `canonical_key_equivalence`:
   - PyPA: canonical key = normalized name. `EQUIVALENT` if keys are equal, else `NOT_EQUIVALENT`.
   - PVA: both operands must name the same property; canonical key = the canonical long value for the alias. `EQUIVALENT` if the canonical values are equal, else `NOT_EQUIVALENT`.
   - RFC 9562: canonical key = the 128-bit value as 32 lowercase hex digits. `EQUIVALENT` if equal, else `NOT_EQUIVALENT`.
8. Any other relation (artifact equality, referent identity) is `REJECT` because it is not licensed.

The validator contains no verdict other than these. It does not read text, parse sources or consult the ledger.

## 8. Scoring

For each decision and arm:
- A commitment is any of `EQUIVALENT`, `NOT_EQUIVALENT`, `REJECT` in R1/R2, and `SAME`, `NOT_SAME`, `CONFLICT`, `UNRESOLVED` in R0.
- Correct: the emitted verdict equals the ledger's expected verdict.
- Unsupported commitment: any emitted verdict that differs from the expected verdict and is a commitment.
- For controls: the expected result is taken from `inputs/rob01br_controls.json`.

Primary metrics:
- Source-derived decisions: correct count out of 33 per arm.
- Unsupported commitments per arm (target 0).
- Control correctness per arm.

## 9. Decision matrix

The ROB-01B-N preregistration refers to the owner's ROB-01B-R plan for its matrix. The plan text is not reproduced in this repository. The rows below are reconstructed from the ROB-01B-N disposition and the plan summary. They must be checked against the owner's plan before any row is claimed.

| Row | Condition | Disposition |
|---|---|---|
| M1 | R1 and R2 both correct on all 33, with zero unsupported commitments, and control set passes | Typed route supported on development examples. ROB-01C still not authorized. |
| M2 | R1 correct, R2 parity holds, some decisions wrong or unsupported | Typed route partially supported. Report the failures. Do not promote. |
| M3 | R2 parity fails | R2 reported as failed. Typed-route claim restricted to R1. |
| M4 | R1 or R2 emits an unsupported commitment on any decision or control | Defect. Route not supported until the defect is explained. |
| M5 | R0 abstains everywhere (expected) | Recorded as the negative reference, structural. |

## 10. Disclosures

- The author wrote the ledger, the controls, the contracts and the reader. Reference labels have no independent check.
- Development examples. The source pages were read before the typed contracts were designed.
- Budgets are not calibrated to these documents. R1 and R2 have no reading budget because they do not read text.
- Byte costs are modelled for R0 only, not measured.
- No ROB-01C. No native route. No canonical change.
- Source text in deliverables is limited to short phrases. Full source files stay local and are not registered.
