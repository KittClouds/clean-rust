# GENESIS V4-07R — Identity transport: targeted mechanism audit (V01)

**Scope:** Step 0 source audit and experimental design only. No implementation, no parameter tuning, no retrieval replay, no engine run, no canonical change, no neural computation, no fresh evaluation access, no G0-T2 access. Labels: **MEASURED** (existing ledger rows), **SOURCE** (read from code), **RECONSTRUCTED** (static emulation of engine logic on these strings; not validated against an engine trace), **UNOBSERVABLE** (not recorded).

Predecessor: V4-07 Step 0 (`V4_07_STEP0_FINDINGS_V01.md`), qualified by `V4_07_STEP0_ADDENDUM_V01.md`.

## 0. Summary and dispositions

The six Q29 pairs (DOC-001, 016, 021, 022, 026, 031) are unreachable in GEN-ACQ v02 for one reason. In the ACQ builder, the query span `V2-01` is merged into a single compound group, and fragment credit is disabled (`COMPOUND_V02`). The query's lexical tokens `v2` and `01` therefore never reach their posting lists. For these six documents, `v2` and `01` are the only query words they share with the query, so they become untouched. The frozen engine has no compound keys at all. It reaches the six through the per-token lexical postings for `v2` and `01`, which it keeps as separate groups.

Dispositions (primary first):

| Disposition | Status | Basis |
|---|---|---|
| `IDENTITY_TRANSPORT_REPAIR_JUSTIFIED` | **Yes, for accessibility only** | The six pairs are lost by the v02 grouping, not by admission or ranking. Restoring fragment access without identity credit repairs the loss and creates no equivalence. |
| `CANDIDATE_INSPECTION_OPPORTUNITY_IDENTIFIED` | **Yes** | Six pairs, two strong (DOC-021, 022). Access would make them eligible for bounded inspection; admission still decides delivery. |
| `EXISTING_CAPABILITY_IDENTIFIED` | **Yes** | The frozen engine already reaches the six through lexical token postings. The index stores token positions (`DensePos`). The `v2` token keeps its letter and digit, so `v2` is distinguishable from a bare decimal `2`. No new index is required for the proposed tier. |
| `IDENTITY_EQUIVALENCE_UNRESOLVED` | **Yes, for global separator equivalence** | `V2.01` is a plausible notation for `V2-01`, but DOC-017 carries `V2.01` with grade 0. Notation alone does not establish identity. |
| `NO_SAFE_REPAIR_IDENTIFIED` | **Not applicable** | A repair that restores access without identity credit is safe by construction (see §4). |

The smallest supported intervention is **T2** (§4): restore fragment access for compound spans as candidate-inspection only, with no coverage credit and no identity credit. It is justified for separate authorization. It is not a discovery channel and needs no new index.

## 1. Step 0 — trace of the regression

### 1.1 Query groups for Q29

Query: `Which crate implements positional BM25F version V2-01 in commit 5954cb86?`

Compound spans (SOURCE, `scan_compound_spans`): one span, `V2-01` (2 segments), at bytes 48 to 53.

| Arm | Group count | Groups for the span `V2-01` | Groups for other tokens |
|---|---:|---|---|
| Frozen Gen (T0) | 11 | Two lexical groups: `v2` (token 6) and `01` (token 7). Alias item `id:v2\|01` on group 6 (`m04_compound_alias_quality = 0.85`). **No compound keys**: `use_compound` is false for frozen arms (SOURCE, direct_runtime.rs:500). | Lexical per token |
| GEN-ACQ v02 (T1) | 10 | One compound group (ordinal 6) with items: surface key `cs:v2-01` (quality 1.00), identity key `cx:v2\|01` (0.95), alias `id:v2\|01` (0.85). **Fragment items disabled** (`fragment_credit = false`, SOURCE, acq_v01.rs:163 and direct_runtime.rs:1193). `v2` and `01` are not separate groups. | Lexical per token |

### 1.2 Document-side keys for the six pairs

| Pair | Surface notation | Compound spans (`-` or `_`) | Alias keys (`id:…`) | Fragment tokens present | Adjacent `v2 01` in token stream | Measured ACQ class |
|---|---|---|---|---|---|---|
| DOC-001 | `V2.01` | none | none | `v2`, `01` | 1 | POSTING_UNREACHABLE (MEASURED) |
| DOC-016 | `V2.01` | none | none | `v2`, `01` | 1 | POSTING_UNREACHABLE (MEASURED) |
| DOC-021 | `V2.01` | none | none | `v2`, `01` | 1 | POSTING_UNREACHABLE (MEASURED, strong) |
| DOC-022 | `V2.01` | none | none | `v2`, `01` | 1 | POSTING_UNREACHABLE (MEASURED, strong) |
| DOC-026 | `V2.01` | none | none | `v2`, `01` | 1 | POSTING_UNREACHABLE (MEASURED) |
| DOC-031 | `V2.01` | none | none | `v2`, `01` | 1 | POSTING_UNREACHABLE (MEASURED) |

All six: the `.` delimiter prevents compound scanning and alias extraction (SOURCE, `extract_compound_canonical_aliases` splits on `.`). The alias list is empty, so no alias credit is possible on either arm. The only query-side overlap is `v2` and `01`. The frozen lexical reachability of the six pairs is **RECONSTRUCTED**: shared tokens `['01','v2']` in each, and no other query word appears in any of them.

### 1.3 What is measured, read and reconstructed

- **MEASURED:** the ACQ class for each of the six pairs (ledger rows absent for the GEN-ACQ-v02 arm). The ACQ class for the other Q29 notation documents: DOC-003, 009, 011, 012, 036 and 047 are reached through other query words (delivered or touched). DOC-137 (the exact `V2-01` fixture) is delivered.
- **SOURCE:** the group construction, the fragment flag, the absence of compound keys in the frozen arm, and the alias sign-offs.
- **RECONSTRUCTED:** token overlap for the six pairs, the frozen lexical reach, and the notation counts in the corpus. The frozen posting set itself is not exported, so the frozen reach of the six is not measured.
- **UNOBSERVABLE:** the frozen engine's per-pair eligibility and admission for the six. Nothing in the existing records gives them.

### 1.4 Why the six are lost

Under v02, a query span that matches a compound is replaced by its compound group. The fragment tokens are dropped. A document that shares only the fragment tokens with the query has no posting reach. The six documents share exactly those tokens and nothing else. So the loss is a **grouping and transport** effect. It is not caused by admission, scoring or the tokenizer.

## 2. Step 1 — information contract

The contract separates five kinds of correspondence. The index support for each is stated.

| Class | Definition | Q29 example in the corpus | Index support (existing) | Credit permitted |
|---|---|---|---|---|
| **Exact surface identity** | Same separator-preserved surface, case-folded | `V2-01` in DOC-137 (`fixture:id_v2_01_hyphen`, grade 3) | `cs:` surface key (ACQ arms only; the frozen arm keeps `-` tokens as lexical plus alias `id:v2\|01`) | Exact identity credit |
| **Legitimately normalized identity** | Same segments, `_` and `-` interchangeable (typed, `cx:`) | None in S01 for `V2_01` (no such form found) | `cx:` identity key (ACQ arms only) | Identity credit at the normalized tier |
| **Plausible notation correspondence** | `V2.01` for `V2-01`: same letter-digit and digit segments, `.` separator | `V2.01` in 13 documents; 12 are relevant to Q29 (grades 1 to 3); **DOC-017 is grade 0** (a hard counterexample) | Tokens `v2`, `01` with adjacency (`DensePos`, positional); **no** compound or alias key | **Inspection only, no identity credit** |
| **Partial identifier correspondence** | A subset of the identifier: `v2` alone or `01` alone | `v2` alone in DOC-034, 075, 079; `v2` in 18 documents and `01` in 19 (token counts, RECONSTRUCTED) | Per-token lexical postings | Lexical fragment accessibility only; no identity credit |
| **Incompatible identity** | Decimal values and different releases | Bare decimal `2.01` in DOC-137 alongside its exact surface; role-swap hard negatives Q15 to Q20 (DOC-112 to 122, grade 0) | Tokens `2` and `01` without the `v` prefix | Excluded from identity credit |

**Can the existing index support the distinction?** Yes, in part, and without a new index for the proposed tier.
- The tokenizer keeps the letter and digit together (`v2`), so `V2.01` (tokens `v2`, `01`, adjacent) is distinguishable from a decimal `2.01` (tokens `2`, `01`, adjacent). This is SOURCE and RECONSTRUCTED.
- Token positions are stored (`DensePos`, field, position, segment; SOURCE, verified in source, not exported). Adjacency of `v2` and `01` can therefore be checked from the index for candidates already touched.
- The plausible-notation class cannot be separated from the exact class on the frozen index, because the frozen arm has no compound key. On the ACQ index, the exact class is available but the notation class is not. This is why the notation class needs a bounded inspection tier and not a key.

## 3. Step 2 — negative controls

Controls are of two kinds: those found in the exposed S01 corpus (existing), and those that must be generated synthetically (not present in the corpus, not executed here).

**Existing (corpus-derived, S01):**
1. `V2.01` in DOC-017 (grade 0): plausible notation, wrong relevance. A hard negative for notation credit.
2. Bare decimal `2.01` in DOC-137: decimal value sharing the exact surface document. Must not gain identity from the decimal.
3. `v2` without `01` (DOC-034, 075, 079): partial-match controls.
4. Role-swap hard negatives Q15 to Q20 (DOC-112 to 122, grade 0): the preserved role-swap controls from S01.
5. The exact `V2-01` surface in DOC-137 (grade 3): must remain delivered through the exact tier. Regression control.

**Synthetic (to be generated for the isolated arms, not executed):**
- Adjacent identifiers: `V2.02`, `V2.10`, `V2-011`, `V2.1`.
- Incompatible releases: `V2.01a`, `V2.01-beta`, `V2.01rc1`.
- Separator variants of the target: `V2_01`, `V2 01`, `v2.01`.
- Version numbers: `v2.0.1`, `2.0.1`.
- Decimal values: `2.01`, `20.1`, `0.201`.
- Partial compound matches: `V2` alone, `01` alone, `V201`.

## 4. Step 3 — proposed isolated arms

| Arm | Transport | Admission credit | Inspection | Purpose |
|---|---|---|---|---|
| **T0** | Frozen Gen: per-token lexical, alias `id:` (`-`, `_`, camelCase) | Unchanged | Unchanged | Reference |
| **T1** | GEN-ACQ v02: compound group, fragments disabled | Unchanged | Unchanged | Measured regression (reference) |
| **T2** | T1, plus fragment access for compound spans **as inspection candidates only** | Exact keys only (`cs`, `cx`, alias); fragments contribute no coverage | Fragment-touched candidates enter structural evaluation | **Smallest supported intervention** |
| **T3** | T2, plus a typed notation tier for `v`-prefixed letter-digit identifiers with `.` or `-` (typed, not global) | Exact keys only; notation tier never credits identity | As T2, with notation candidates ranked for inspection | Tests plausible correspondence against DOC-017 |

**Why T2 is the smallest justified intervention.** It restores the one access that v02 removed. It adds no equivalence: fragment-touched candidates enter inspection but receive no identity or coverage credit. The frozen engine already reaches the six through the same postings, so the change is to a grouping rule, not a new index.

**Measurements, kept separate:**
1. **Accessibility:** touched status of each relevant pair under T0 to T3.
2. **Admission:** eligibility and admitted status under unchanged gates.
3. **Structural evaluation:** inspection candidates, depth and cost.
4. **Final delivery:** menu and packed output.

**Gates before any positive claim.** On the negative controls in §3: no identity credit to the synthetic adjacent, incompatible or partial forms; the decimal in DOC-137 earns nothing; DOC-017 earns no notation credit; DOC-137 remains delivered; the role-swap controls are unchanged. The frozen T0 identity route must be byte-identical where the grouping does not change.

**Boundary.** T2 and T3 are proposals. Nothing here authorizes implementation or a run.

## 5. Parked successor direction (owner note, not designed here)

The owner's note proposes V4-02G to separate four mechanisms that historical flights changed together:

| Mechanism | Research question |
|---|---|
| Denominator | Which query groups constitute the observable obligation set? |
| Weighting | Should corpus rarity determine each group's importance? |
| Eligibility | Does a candidate deserve structural inspection? |
| Pre-structural ranking | How much computation should a candidate receive? |

The note recalls the coverage form `C_vis = Σ_g w_g m_g / Σ_{g∈V_q} w_g` and the score `S_pre = L·C_vis²`. These were **not** verified against source in this audit and must be checked in the V4-02G design. The owner's constraints apply: sparse witnesses, common but structurally important terms, fixed candidate budgets, and no threshold sweep on the exposed S01 population. V4-02G has not been designed and is not authorized here.

## 6. Limits

- The frozen posting set and the frozen per-pair eligibility are not recorded. The frozen reach of the six is reconstructed from token overlap.
- The corpus contains no synthetic adjacent, release, version or separator controls, so those are design-only.
- Relevance grades come from the exposed S01 qrels. Notation correspondence correlates with relevance here (12 of 13), but the qrels cannot be used as a deployable rule.
- The analysis of the admission formula is owner-stated and not verified against source.

## 7. Files

- `gen-v4-07r/V4_07R_IDENTITY_TRACE.py` (read-only trace; emulation of the tokenizer, compound scan and alias extraction)
- `gen-v4-07r/V4_07R_IDENTITY_TRACE_V01.json` (query groups for both arms, six-pair keys, identifier variants in S01)
- `gen-v4-07r/V4_07R_IDENTITY_TRANSPORT_FINDINGS_V01.md` (this file)
