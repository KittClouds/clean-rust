# ROB-01B Preregistration v01: Correspondence Verification Frontier

Status: frozen before the audit measurement. Freeze hashes are in `receipts/ROB01B-FREEZE-RECORD.json`.
Development amendments (§11) were made on the development split before the freeze. Two calibration printouts
during development showed audit-split decisions as well as dev decisions (disclosed in §11). Post-freeze work is
exploratory unless stated.

## 1. Question

Given identifier correspondence that is already plausible from ROB-01A-style candidate discovery, which additional
lawful source observations are needed before a supported identity judgment (same, not-same, or conflict) can be
made, and what does the verifier do when they are missing?

Candidate discovery, identifier correspondence, semantic identity and retrieval relevance are separate responsibilities.
Relevance labels are recorded and reported separately and never enter verification. No verifier output modifies native scoring.

## 2. Parent and inheritance

- Experimental parent: W1-H / IDX-R0. No native engine change was made in this flight (see §9, H8).
- Historical reuse: the ROB-01A notation population (99 NOTATION observations on the audit split: 48 same, 35 distinct,
  16 unresolved; the dev split reproduces the same 99 with the same composition, 198 in total)
  is used for developmental diagnosis only (`analysis/rob01b_historical.py`, `raw/rob01b/historical_notation.json`).
- Historical references cited in the directive (`art_40c6a7e4a3d28e4a`, `art_d16a2cda0d1a3295`, `art_df54b7e56591d946`,
  `art_f16dd756754c9323`, `art_ec399dcb892b1ae5`, `art_66e2ef99278fb616`) were not re-read in this flight. They are
  recorded as references, not as verified inputs.

## 3. Hypotheses (operational)

- H1 Surface insufficiency: P (surface shortcut) produces unsupported SAME commitments on the historical and fresh populations.
- H2 Scoped separation: V1 (grammar and scope) resolves notation, case, leading-zero, revision, and namespace cases.
- H3 Explicit binding: V2 (explicit relation vocabulary) resolves alias, rename, denial and mirror cases that V1 cannot.
- H4 Evidence fidelity: V2 and V3 make no unsupported commitments on hypothetical, quoted, withdrawn, family, and lineage strata.
- H5 Conflict preservation: V3 reports CONFLICT on genuine opposing evidence and does not report it on scope or time apparent conflicts.
- H6 Minimum sufficiency: some committed decisions are reproduced by a strict subset of observation features (ablation).
- H7 Economy: committed correct judgments are obtained within the medium budget (2 source regions, 1,024 bytes).
- H8 Native isolation: verification is offline; no engine artifact is modified and no native output changes.

H8 is a correctness gate. A failed H8 would withhold all other conclusions.

## 4. Stage A: evidence and representation audit

Documented in `ROB01B_WITNESS_CONTRACT_V01.md` §2. Summary: the ROB-01A engine exposed dictionary, postings and positional
fields with namespace always 0 and no native revision metadata. The fresh instrument therefore makes scope observable
only through source-visible metadata tags `(ns=...)` in sentences, and revision observable only through explicit
`-R<n>` suffixes. No generator-assigned namespace or entity assignment is read by any verifier.

## 5. Instrument

- 72 controlled roots: 12 strata x 6 roots. Roots k=0..2 are development; k=3..5 are audit (36 + 36).
- Entity prefixes, namespaces, family names and topic vocabulary are drawn from disjoint pools per partition.
- Decisions: 149 development, 151 audit (300 total).
- Strata: F1 notation (grammar-authorised), F2 namespace, F3 compact boundary, F4 case/zero/revision, F5 alias and rename,
  F6 family, F7 succession and lineage, F8 explicit affirmation and denial, F9 hypothetical/conditional/quoted,
  F10 temporal validity, F11 genuine and apparent conflicts, F12 operand binding and hidden-premise twins.
- Relevance (strong, contextual, irrelevant, unjudged) is assigned per decision and is independent of correspondence.
- Query types: exact (`Summarise X.`), comparison (`Compare X with Y.`), family (`List the ... family members of X.`),
  time-conditioned (`... as of YEAR.`).
- Construction difference between partitions (declared before audit measurement): audit roots use two relation phrasings
  outside the frozen vocabulary, "is listed as an alias of" (F5) and "is recorded as the same as" (F8). The verifier
  is not extended for them. Expected outcome: out-of-vocabulary sentences yield UNRESOLVED with reason
  `unsupported_syntax`. This tests vocabulary brittleness, not extraction breadth.
- Shortfall: the natural-source panel (12–18 public technical source families, with source bytes and exact spans)
  was **not constructed** in this flight. Natural-source transfer is not claimed. See §10.

## 6. Reference judgments (evaluator-only)

Per decision: identity (`SAME`, `NOT_SAME`, `CONFLICT`, `UNRESOLVED`), relation (`none`, `family`, `succession`, `fork`,
`implements`, `derived`, `version`), relevance, required source sentences, note. Judgments are generated with the
instrument by construction from the stratum rules. They are AI-authored, single-author, and not independently reviewed by a
human. This is recorded as `review: ai_only`. The labels file is never read by a verifier (`rob01b_verify.py` does not import it).

## 7. Verifier arms and budgets

- U: unresolved baseline.
- P: surface match after separator and case normalisation (diagnostic only; never native credit).
- V1: grammar- and scope-aware verification. Reads the candidate passage and the identifier-specification passage.
- V2: V1 plus the declared relation vocabulary (§8). Time-blind. Conflicts resolved by source order.
- V3: V2 plus temporal validity, scope, modality, and evidence accumulation with conflict preservation.

Cost model. A source region is one passage. Reading a region costs its full byte length. Locating passages that mention an
identifier is a lookup (counted in `lookups`). Budgets (frozen):

| Budget | Bytes | Regions |
|---|---:|---:|
| low | 256 | 1 |
| medium | 1,024 | 2 |
| high | 4,096 | 4 |

Truncation policy (frozen): if a planned region is not read within budget, no SAME, NOT_SAME or CONFLICT judgment is returned
(reason `budget_exhausted`). Evidence used in a commitment must be from read regions.

Advancement gate (frozen): for ROB-01C eligibility on the audit split, the mechanism must produce a useful correct
supported-identity yield across independent audit roots (correct commitments over the full population, reported per stratum)
with zero observed unsupported same-identity commitments under the declared bounded contract. This is an experimental gate,
not a claim of universal correctness.

## 8. Declared relation vocabulary (frozen)

Same: `X is the same as Y`, `X is identical to Y`, `X is an alias of Y`, `X was renamed to Y`, `X is mirrored as Y`.
Negative: `X is not the same as Y`, `X is not an alias of Y`, `X is distinct from Y`, `X is not Y`.
Relation-only (no identity evidence): `X and Y belong to the <family> family`, `X succeeded Y`, `X is a fork of Y`,
`X implements Y`, `X was derived from Y`.
Modality exclusion: sentences containing `If`, `Suppose`, `would`, `might`, `rejected`, `withdrawn` or a quotation mark.
Temporal cues: `From YYYY to YYYY,` and `Since YYYY,` (V3 only).
Scope tags: `(ns=...)` metadata at the start of a sentence; an unscoped statement applies to any scope, a scoped statement
applies only to a query whose scope is in its tag set.

## 9. Grammar rules (specification passage, frozen)

Always present: `Identifiers are unique within a namespace.` (UNIQ). Exact canonical identity within a compatible scope is grammatical SAME.
Present by root variant: `Entities with different prefixes or numbers are distinct.` (DISJ, F1/F3/F4), `Identifiers in the <P> series accept '-' or '.'...` (SEP, F1 even roots),
`Identifiers are case-insensitive.` (CASE, F4 even roots), `Leading zeros are significant.` (ZERO, F4 even roots), `A suffix -R<n> denotes a separate revision.` (REV, F4 roots).
Absence of an authorisation yields UNRESOLVED with the matching reason. Absence never yields NOT_SAME by itself.

## 10. Metrics, reporting and what is not claimed

Reported per arm, budget and partition: commitments; correct SAME; unsupported SAME (commit SAME, truth not SAME);
false NOT_SAME; false and missed CONFLICT; relation correctness; resolved precision; coverage; correct yield over the population;
SAME recall; unresolved reasons; per-stratum results; oracle decomposition (V3 medium and high); ablation (single deletion
and inclusion-minimal sets, high budget); 22 defect controls.

Not claimed: natural-source transfer (panel not built); universal identity correctness; latency; anything about native retrieval.
Fresh-family claims are limited to this synthetic instrument.

## 11. Development amendments (made before the audit freeze)

| ID | Found on development | Amendment | Effect |
|---|---|---|---|
| D1 | Operand localisation took the first key match, so a notation variant in the same sentence (`JOV-508 and JOV.508 belong to...`) was tested as the canonical form (6 family cases, V1 false SAME). | Candidate operand matched by its exact string first, then by key. | Removes the false SAME. |
| D2 | Region counted per sentence made the specification passage unreadable at medium budget (V1 abstained on grammar cases). | Region = passage; reading costs full passage bytes; mention lookup is charged separately. | Medium budget can read cand + one further region. |
| D3 | Low budget returned SAME where the reference was CONFLICT (the second statement unread). | Truncation policy: no commitment when any planned region is unread. | Removes unsupported commitments on truncated reads (defect 21). |
| L1 | Two F2 mirror decisions were labelled UNRESOLVED although the mirror sentence applies to that scope. | Reference label corrected (SAME where the mirror applies). Rule applies to both partitions. | Label fix only. |
| C1 | Audit construction: out-of-vocabulary phrasings in F5 and F8 (§5). | Declared before audit measurement. | Brittleness test. |

Disclosure. During development two calibration printouts were run over both partitions and so included audit-split
decisions. Those printouts showed (a) the F6 localisation case (D1), (b) the F11 low-budget truncation case (D3), and
(c) the F2 label case (L1). The fixes are general mechanisms, not audit-specific tuning, but the audit split is not a
clean holdout for D1–D3 and L1. The audit measurement itself is run after the freeze.

## 12. Protected access and boundaries

No protected evaluation access. No canonical modification. No candidate discovery redesign. No identity credit to any native
route. No neural or learned verifier. No general parser. No permanent identity index. ROB-01C not executed.
