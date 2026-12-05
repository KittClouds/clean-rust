# ROB-00A · Visibility and Quotient Census — pre-registration (V01)

**Status:** PRE-REGISTRATION ONLY. No execution, no semantic scoring operator, no identity expansion, no runtime constraint evaluator, no new parser, no neural assistance, no capacity extension, no index optimisation, no canonical promotion.
**Authority:** owner GO for preparing this pre-registration. Execution is blocked until scientific review of this file. Numerical thresholds marked `[PROPOSED]` are not fixed until that review.
**Campaign:** GENESIS · Camp III (Search Robustness, Phase I) · ROB-00A. Handoff target: ROB-00B.

---

## 1. Primary research question

Which semantic distinctions can the existing GENESIS observation interface support, which distinctions does it collapse, and which lawful additional observations would resolve those limitations?

This is a diagnostic investigation of semantic robustness. It is not a physical-robustness or performance flight.

## 2. Hypotheses

Each hypothesis is stated so that it can be supported, rejected or parked. The decision each one drives is listed.

- **H1 (collapse).** Existing acquisition observations collapse some materially different semantic cases into the same observation class. *Decides:* whether acquisition-level features need further observation at all.
- **H2 (positional separation).** Existing positional and structural information separates some of those collisions. *Decides:* whether V2 is sufficient for the collisions found under H1.
- **H3 (source-backed separation).** Additional source-backed identity, scope and provenance observations separate further collisions that V2 leaves. *Decides:* whether V4 observations are a candidate mechanism.
- **H4 (underdetermination).** Some apparent discrimination failures remain underdetermined even when the available source contains the information needed to decide them. *Decides:* which failures are not addressable by any observation and must be reported as such, not as mechanism gaps.
- **H5 (fragmentation).** Meaning-preserving transformations sometimes produce unnecessary representational fragmentation, splitting one semantic case across several observation classes. *Decides:* whether an observation mechanism is harming retrieval through over-separation.

## 3. Parent and domain

- **Parent:** W1-H, frozen. No change to its retrieval mathematics.
- **Domain:** the full historical configuration domain, including the entropy arms (E1–E4 and the additive variants). No narrowing of the domain is permitted in this census.
- **Historical references (retained, not a tournament):** O1, O-SEL-1 and W1-E. They are cited for comparison and are not re-run as a competition.
- **Inherited qualifications (must be preserved and reported, see §13):** unresolved W1-H latency; payload, attachment and adaptive-profile gaps; the 32-bit epoch wrap; the separate observation-digest gap; the uninherited `v3_score_hat` and `v3_selected_into` digests.

## 4. Observation ladder

Each level is a strict superset of the one below it. A declared observation representation is one level, with its exact field list fixed in the observation contract (deliverable D1) before any measurement.

| Level | Adds | Notes |
|---|---|---|
| V0 | Lexical accessibility; prepared query representation | Baseline. What the query side can express. |
| V1 | Acquisition features; winner identities; qualities; scores; coverage; rarity | Existing FOB and winner-state outputs. |
| V2 | Structural features; winning positions; field and segment observations | Existing positional and structural information. |
| V3 | Additional indexed occurrences, including nonwinning terms and auxiliary namespaces | Read-only extension of existing postings access. |
| V4 | Source context; explicit identity bindings; headings; scope; legitimate metadata | Source-backed observations. Scoped entity identities are preserved; arbitrary identifiers are not. |
| V5 | Evaluator-only source-sufficiency oracle | **Never a runtime feature.** Kept in a separate evaluator with no path into any V0–V4 representation. |

**Separation rule.** V5 outputs may label cases for analysis. They may not enter any feature vector, equivalence class or retrieval path. This is checked by construction (import boundary) and by a defect control (§9).

## 5. Source audit (before any measurement)

The audit of the W1-H source distinguishes three things, for each observation field:

1. **Stored:** the field is written into an index or workspace structure.
2. **Consumed:** the field is read by a retrieval, scoring, eligibility or delivery step.
3. **Exported:** the field is returned through a public or diagnostic interface.

Each classification must cite a file and line in the W1-H source. A field that is stored but neither consumed nor exported is recorded as *invisible to the census* and is excluded from the observation contract unless a read-only exporter is added as a minimal diagnostic extension (see §12). Audit output is a table; it is produced before any population is scored.

## 6. Populations

### P1 — historical developmental census
- **Corpora:** R23 and S01 (census). LONGPROSE is used for context and as an observation-cost control, not for the collision census.
- **Use:** descriptive collision and resolution counts on material that the historical record has already used.

### P2 — controlled counterfactual instrument
- **Size:** 48 independent worlds, six semantic families, approximately 192 query variants, 768 judged pairs.
- **Families:** (1) identity, (2) directionality, (3) polarity and scope, (4) modality and time, (5) bound conjunction, (6) query perturbation.
- **Construction:** each world is generated from a template. Each pair carries a gold semantic label assigned at construction, not by a retrieval outcome.

### P3 — natural-source instrument
- **Size:** 24 independent source families spanning software, scientific reports, technical specifications and historical records.
- **Labels:** gold labels are assigned from the source text by a stated protocol before any observation is computed.

### Separation and freeze rules
- Entities, construction templates and source families used for **instrument development** are disjoint from those used in the **frozen developmental audit**. Overlap is a protocol violation and voids the affected population.
- The development split and the audit split are frozen by content hash before any measurement. The manifest (D2) records the hashes.
- **No protected evaluation access.** No population, label or output from a protected set is read at any stage.

## 7. Measurements and definitions

For each declared observation representation R (V0–V4):

- **Observation-equivalence class.** Items with identical observation vectors under R, after excluding arbitrary document IDs and construction identifiers. Scoped entity identities are retained.
- **Conflicting-label collision.** A class containing two or more items with differing gold labels.
- **Empirical classification ceiling.** The fraction of items that are correctly classified by the best label assignment per class. Equivalently, one minus the conflicting-collision mass. `[PROPOSED]` as the headline number per R.
- **Singleton mass and nontrivial collision mass.** Share of items in singleton classes, and share in classes of size ≥2.
- **Incremental collision resolution.** Reduction in conflicting-collision mass when moving from level R to the next level. Reported per step, not only cumulatively.
- **Meaning-preserving and meaning-changing counterfactual behaviour.** For each counterfactual pair: whether R keeps or splits the pair (H5 for preserving pairs; resolution for changing pairs).
- **First failing retrieval boundary.** For each judged pair, the lowest level at which retrieval output flips relative to gold. Reported as a distribution over levels.
- **Source sufficiency and genuine underdetermination.** From the V5 oracle only: whether the source text determines the gold label under the declared scope. A pair is *underdetermined* if the oracle reports neither label is determined.
- **Observation collection cost.** Time and bytes per query for each level. Reported alongside the census. Not used in any verdict unless a hypothesis explicitly concerns cost.

**Missing or uncomputed observations are not zero.** Each cell carries an explicit `NA` where an observation was not computed, and any class or ratio that depends on an `NA` is reported as unavailable, not as a value.

**Semantic compatibility and retrieval relevance are kept separate.** Equivalence and labels are computed from semantic judgements. Retrieval outputs are compared to gold separately. A retrieval result never alters a semantic label.

## 8. Counterfactual ledger

Each counterfactual pair produces one ledger row: pair ID, family, meaning-preserving or meaning-changing flag, gold label, observation class at each level, retrieval flip level, V5 sufficiency status. The ledger is a deliverable (D4) and is append-only.

## 9. Defect controls

Each control is a deliberately broken or adversarial case. The instrument must detect it. A control that is not detected means the instrument is invalid for that family and the family is reported as uncalibrated.

| Control | Designed to break | Required detection |
|---|---|---|
| Role reversal (subject and object swapped) | Identity and directionality | Pair flagged as meaning-changing |
| Namespace collision (same surface form, different namespace) | Scoped identity | Classes split across namespaces |
| Cross-entity conjunction | Bound conjunction | Conjunction not collapsed onto single-entity classes |
| Negation-scope shift | Polarity and scope | Pair flagged as meaning-changing |
| Withheld premise | Source sufficiency | Pair flagged underdetermined by V5 |
| Arbitrary identifier substitution | Exclusion of construction IDs | Classes unchanged (must not split) |
| Irrelevant unique-feature injection | Accidental separation | Class split is detected as non-informative (no gold-label gain) |
| Correspondence destruction | Alignment between query and source | Classification ceiling drops to the designed floor |

The *irrelevant unique-feature injection* control separates genuine information gain from accidental construction shortcuts. A gain is counted only if it survives this control.

## 10. Verification

- **Observation-off versus observation-on parity.** Retrieval outputs (candidate sets, scores, menus, delivered sets, refusals) are identical with the census observation extensions off and on. Any difference fails parity and voids the run.
- **Golden verification.** The existing 7,120-check golden verifier is run unchanged and must pass.
- **Exact observations.** Candidate, score, menu, delivery and refusal identities are compared exactly, not within tolerance.
- **No changes to retrieval mathematics.** The diff against W1-H is limited to read-only diagnostic exporters (§12). Any diff touching scoring, eligibility, expansion, winner rules, structural equations, limits, tie-breaking or menu packing voids the run.

## 11. Decision rules `[PROPOSED — fixed by scientific review]`

A hypothesis is recorded as **supported** only if its criterion holds on P2 and P3 and survives the defect controls. Otherwise it is **rejected** (criterion fails on both populations) or **parked** (criterion fails, or is unresolved, on one population or is confounded by an uncalibrated family).

- **H1 supported** if the conflicting-collision mass at V1 is ≥ `[PROPOSED 10%]` of items on P2 and on P3, and at least one identified collision is not explained by an uncalibrated control.
- **H2 supported** if moving V1→V2 reduces conflicting-collision mass by ≥ `[PROPOSED 25%]` of its V1 value on P2 and P3.
- **H3 supported** if moving V2→V4 reduces the remaining conflicting-collision mass by ≥ `[PROPOSED 25%]` on P3 (the natural-source instrument) and the reduction is not reproduced by the irrelevant-injection control.
- **H4 supported** if the underdetermined share at V5 is ≥ `[PROPOSED 15%]` of the residual conflicting collisions at V4 on P2 and P3. Underdetermined collisions are reported as information limits, not as mechanism failures.
- **H5 supported** if at least `[PROPOSED 10%]` of meaning-preserving pairs are split by a representation that does not split their gold class, on P2 and P3.

All thresholds are placeholders until scientific review fixes them. No threshold may be changed after any measurement.

## 12. Minimal diagnostic extensions

Only read-only extensions to expose existing observations are permitted. Each must be listed in the observation contract with file, line and a statement that it does not alter any value consumed by retrieval. Reuse of FOB and winner-state instrumentation is preferred. No new parser, no identity expansion, no new runtime feature.

## 13. Inherited boundaries (must be reported, not closed)

- W1-H latency: unresolved.
- Payload, attachment and adaptive-profile gaps: inherited, unchanged.
- 32-bit epoch wrap: untested.
- Separate observation-digest gap: inherited; the census does not claim to close it.
- `v3_score_hat` and `v3_selected_into`: not separately digested.

Closing these is not a prerequisite for this census.

## 14. Stop conditions and negative results

- If parity (§10) fails, the run stops and the failure is recorded. No partial results are reported as findings.
- If a defect control is not detected for a family, that family is reported uncalibrated and its hypotheses are parked.
- Negative findings are reported in the findings document with the same weight as positive ones. No result is rescued by changing a threshold, population or label after the fact.

## 15. Out of scope

Semantic scoring operator; identity expansion; runtime constraint evaluator; new parser; neural assistance; capacity extension; index optimisation; any IDX follow-on (banked); canonical promotion; protected evaluation access; deployment.

## 16. Deliverables

- **D1 Observation contract:** exact field list per level, with file and line citations and the consumed/exported audit (§5).
- **D2 Population manifest:** entities, templates and source families per split, with content hashes, and the development/audit disjointness check.
- **D3 Quotient census:** per-level equivalence classes, collision masses, ceilings and resolution steps.
- **D4 Counterfactual ledger:** append-only, one row per pair (§8).
- **D5 Information Deficit Atlas:** ranked map of deficits, each with evidence labels.
- **D6 Hypothesis pruning ledger:** H1–H5 with supported, rejected or parked status and the criterion that decided it.
- **D7 Findings and ROB-00B handoff.**

## 17. Items for scientific review before execution

1. Confirm the `[PROPOSED]` thresholds in §11, or replace them, before any measurement.
2. Confirm the 48 / 192 / 768 and 24-family sizes, and whether the judged-pair count (768) is the right unit for the census.
3. Confirm the V5 oracle protocol: who assigns sufficiency, and how disagreement between oracle assignments is recorded.
4. Confirm that LONGPROSE's role (context and cost control only) is acceptable.
5. Confirm the Library handling: this pre-registration will be registered as a proposed run record before execution; no run is registered until execution is authorised.
