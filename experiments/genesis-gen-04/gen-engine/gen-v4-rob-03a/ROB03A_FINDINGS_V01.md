# ROB-03A Findings v01 (perturbation atlas)

Scope: the native W1-H parent, read-only observation, no engine modification. Instrument v02: 21 worlds, 984 queries (controlled 12 roots, natural 8 roots, one boundary world). All labels are exploratory: relevance on natural roots is single-reviewer AI (ROB-02B B1 grades), and the controlled roots are synthetic by construction. No population-level claim is made.

## 1. Integrity (A2)

- Native source hashes unchanged after the run (`receipts/native_sources_sha256_after_run.txt`).
- Historical golden set: 7,120 checked, 0 mismatches.
- Observation off/on parity: 0 mismatches in 984 queries.
- Fresh versus shared workspace: 0 differences in menu, delivery, scored bits, touched coverage or group count.
- Instrument v01 defect (T03a appended a token) found here and corrected in v02. v01 outputs are kept in `superseded_v01/`.

## 2. Query preparation and refusals (A0, A3)

- Refusal boundary verified on raw tokens: 0 tokens refused (`EmptyQuery`); 33 raw tokens refused (`QueryTooLarge`), including an all-OOV 33-token query; 1, 3, 31, 32 and a duplicate 32-token query accepted. A valid query after refusals gave the same result as in a fresh workspace.
- Prepared groups differ from raw whitespace tokens for three natural queries, through compound-span merging: "deprecating distutils packaging module Python 3.10 3.12", "replacement for distutils.core and distutils.errors modules" and "unbiased pass@k estimator from n samples and c correct". Group counts were smaller than raw counts in each case; the effect appears in 39 family-query instances.

## 3. Equivalence classes (A3, H1)

E0 expectation tested against the original query (full state: menu, delivery, scored bits, touched coverage, group count):

| Family | Controlled identical | Natural identical | Notes |
|---|---|---|---|
| T01a whitespace | 48 / 48 | 28 / 28 | Exact. |
| T02b title case | 48 / 48 | 28 / 28 | Exact. |
| T03a separator commas | 48 / 48 | 28 / 28 | Exact. |
| T02a all caps | 48 / 48 | 0 / 28 | Preparation-level difference, see below. |

Finding (preparation level, not a deterministic defect). Uppercasing a content word makes it a "protected" identifier under `scan_token_spans` (any uppercase letter after the first character, `acq_v01.rs:282`). Protected tokens take a different transport path, so the prepared state changes even though the lowercased tokens are the same. All 28 natural all-caps queries changed state; 12 lost strong witnesses and 3 gained (net mean −0.39 strong delivered). The controlled roots, with lowercase vocabulary, were unaffected in the delivered set. This is the case-sensitive-identifier contrast the directive asked for: ordinary capitalization (T02b) is invariant and all-caps is not. It is recorded as a preparation-level finding. Whether to treat it as intended behaviour is an owner decision; no fix is proposed here.

## 4. Coverage dilution (A4, H3)

Under the parent's VisibleOnly coverage, the observed coverage agrees exactly with the prediction for the literal (controlled) roots:

| Family | Documents checked | Exact within 1e−6 | Max absolute residual |
|---|---|---|---|
| T01a, T02a, T03a | 396 each | 396 | 3e−8 |
| T04a | 312 | 312 | 6e−8 |
| T06a, T07a, T07b | 396 each | 396 | 9e−8 |
| T08a (common irrelevant term) | 1,124 | 1,124 | 7e−8 |
| T08b (rare irrelevant term) | 492 | 492 | 1e−7 |

Reading. OOV additions (T07a, T07b) change nothing: zero dilution, because OOV groups carry zero weight in the parent. An in-vocabulary addition rescales every existing coverage by W/(W + w_add), which is the directive's dilution law with the visible idf weight in place of a uniform weight. The uniform-weight form `C/(1 + A/W)` is not the parent's law. The natural roots do not fit the literal predictor: residuals arise from stem credit (STEM_DEFAULT quality 0.80) that the predictor does not model. Those residuals are not interpreted here. This paragraph is post-hoc (see the preregistration disclosure).

Dilution is therefore not the operative failure mode for this parent. The effect of an added term is the change in competition for the structural depth (section 5), not a change in coverage of the original evidence.

## 5. Boundary residuals (A5, H4, H7)

Strong witnesses delivered by the original query and not delivered by the transformed query, classified by the first boundary they leave:

| Family | Lost (total) | Structural depth K_R | Accessibility (untouched) | Eligibility (touched, not eligible) | Packing |
|---|---|---|---|---|---|
| T03b hyphen join (U) | 106 | 37 | 62 | 7 | 0 |
| T09a typo (E1) | 39 | 20 | 9 | 10 | 0 |
| T08a common addition (E1) | 15 | 15 | 0 | 0 | 0 |
| T02a all caps (E0, preparation) | 17 | 13 | 3 | 0 | 1 |
| T08b rare addition (E1) | 6 | 5 | 0 | 1 | 0 |

Witnesses regained by a transformation most often enter through structural depth (K_R) as well. Acquisition capacity K_A never removed a strong witness: 61 of the 981 accepted queries had at least 150 eligible candidates (maximum 281), so K_A binds in this population, but without a strong loss. The admitted-prefix reconstruction (inventory prefix of min(E, K_A) and then K_R) matched the scored set in 981 of 981 queries, which closes ROB-02B's open item on a measured binding case.

Reading. For meaning-preserving edits, the dominant loss is competition inside the depth-24 structural pool, not loss of accessibility, with two exceptions. A hyphen join (class U) and a typo (E1) remove the original lexical matches, so accessibility is the first failure for a large share of losses.

## 6. Utility and robustness (A6, H2)

Natural roots (28 origin queries, each with its E-class formulations): mean D_max = 1.43 strong witnesses; 20 of 28 families have at least one formulation below the original. Controlled roots: no E-class formulation lowers strong delivery (all 24 families D_max = 0), because the menu (24) exceeds the relevant population of every synthetic root, so delivery saturates and cannot show a loss. The controlled result is therefore non-informative about loss, not evidence of robustness.

Mean change in strong delivered against the original (natural, per family): T01a 0.00, T02b 0.00, T03a 0.00, T04a 0.00, T06a 0.00, T07a 0.00, T07b 0.00; T08a −0.36; T08b −0.04; T09a −0.93; T02a −0.39; T03b (U) −1.25.

Families losing usefulness (natural): typo (T09a) in 7 of the 8 natural roots (all six audit roots and one development pilot); common irrelevant addition (T08a) in 5 of 6 audit roots; all-caps (T02a) in 6 natural roots; hyphen join (T03b, U) in 6 roots.

## 7. Discrimination (H6)

Directional sensitivity was tested on the controlled D-class variants (qualifier substitution and an added constraint). The delivered set did not discriminate: new-need witnesses were delivered together with old-need witnesses, because the menu exceeds the relevant population. The menu ordering did discriminate: new-need witnesses ranked above old-need witnesses (mean menu rank 1.5 against 4.5 for qualifier substitution; 1.0 against 3.0 for the constraint variant). The native ranking is directionally sensitive, but the membership of the delivered set is not. This is post-hoc (see the preregistration disclosure).

## 8. Resource amplification (A7, H5)

Median ratio against the original (touched documents, eligible population E, scored candidates, delivered items):

| Family | Touched | E | Scored | Delivered |
|---|---|---|---|---|
| T08a controlled | 2.27 | 1.00 | 1.00 | 1.00 |
| T08a natural | 1.27 | 1.00 | 1.00 | 1.00 |
| T03b natural (U) | 0.93 | 0.93 | 1.00 | 1.00 |
| T09a natural | 0.99 | 0.97 | 1.00 | 1.00 |
| T02a natural | 0.92 | 0.89 | 1.00 | 1.00 |

Reading. Added common terms increase the touched set (2.27 times on controlled roots) but not the scored or delivered sets, which are bounded by K_R = 24. Posting visits, allocation calls, bytes and latency are unavailable (contract section 4), so no computational-cost claim is made beyond these counts.

## 9. Pruning and recommendation (directive section 22–23)

- No exact computational defect was found. Exact E0 parity holds for whitespace, title case and separators. The all-caps effect follows designed token protection.
- A candidate useful-evidence failure with an identifiable responsibility appears across the directive's three-root threshold: structural-depth competition from in-vocabulary additions and typos, in five and six fresh audit roots respectively. This is an exploratory breadth count, not a qualification.
- Recommendation: a narrow ROB-03C design investigation of the depth competition for in-vocabulary additions is justified. No stabilizing mechanism is authorized or recommended on this evidence. The hyphen-join and all-caps effects stay unresolved (class U, and an owner decision about token protection).
- Pruned: a generic OOV-removal or OOV-suppression stabilizer (OOV additions have zero effect in the parent); a coverage-dilution correction (the dilution law is exact and harmless in the literal setting); any change to token protection (it is intended behaviour).

## 10. Limitations

- Relevance on natural roots is single-reviewer AI grading by a model in the same family as the authoring session, with no adjudication.
- Natural queries are curator-derived.
- The natural corpora are full documents and are dense in relevance.
- The controlled roots are small and synthetic, and saturate the menu.
- T05 (equivalent wording) and latency are not measured.
- The dilution predictor is exact only for literal groups, and the discrimination and robustness measures were defined after the first results.
