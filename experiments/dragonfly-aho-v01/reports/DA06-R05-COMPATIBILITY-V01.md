# DA-06 Bounded Compatibility Check Against the R05 Phoenix Alex Lineage (V01)

Status: DA-06 bounded check. AI-only engineering review. No Dynamic NER or NLI run is repeated.

## 1. Purpose and lineage

The R05 Phoenix Alex path (`crates/phoenix-alex` in the staged checkout `C:\code land\phoenix-library-shell-integrated-20261203`, HEAD 5d16cb29 at the time of the check) is a distinct lineage from the consumer Alex contract that Dragonfly reproduces (`DRAGONFLY-ALEX-BEHAVIORAL-CONTRACT-V01.md`, whose source is the `rust/phoenix` lineage). The R05 checkout was used by path, read-only, and was not modified.

This report does not claim that Dragonfly is a drop-in replacement for R05 Alex. It records what the two paths do on the same registry and the same text, and which differences are rules rather than defects.

## 2. Inputs and reproduction

| Input | Identity |
|---|---|
| Registry | `entity-registry-v1.json`, 86 entities, sha256 `d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7`. Byte-identical to the R05 data directory copy `C:/phoenix-data/phoenix-library-shell-integrated-20261203-r05/entity-registry-v1.json`. |
| Text | `docs/shortrun.md`, 159,398 bytes, sha256 `46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3`. |
| Harness | `experiments/dragonfly-aho-v01/compat-r05` (standalone workspace; `Cargo.lock` committed with it). |
| Result | `receipts/DA06-R05-COMPAT-RESULT-V01.json` (final run). |

Reproduction: from `experiments/dragonfly-aho-v01/compat-r05`, run `cargo run --release --locked -- <registry-root> <text-file>`, where `<registry-root>` holds the registry file and `<text-file>` is the text. The harness's `Cargo.toml` names the R05 crates by absolute path in the staged checkout. Reproduction on another machine needs that checkout, so the check is bounded to this host.

## 3. Method

- Both paths build from the same 86 entries. The R05 path uses `phoenix_alex::Lexicon::build` and `scan`. The Dragonfly path uses one `bulk_upsert` through the consumer limits, `Generation::build`, and `dragonfly_alex::scan` with `IdMode::Stable`.
- Comparison is restricted to label and alias surfaces that begin with a capital letter and resolve to one entity on each side. That is the rule the R05 probe applies. Dragonfly's exact path has no capital rule, so the same rule is applied to its matches after the scan. Derived surfaces and ambiguous explicit hits are counted, not compared.
- Dragonfly's `entity_ids` strings are parsed back to `u64`. The registry identifiers fit `u64` without loss.
- Every Dragonfly-only span was checked against the R05 lexicon (is the surface present, and what does it resolve to?) and against the R05 hits within 60 bytes (what did R05 report beside it?).

## 4. Results

| Measure | R05 | Dragonfly |
|---|---:|---:|
| Surfaces in the lexicon | 100 | 100 (counts equal; composition differs, not compared) |
| Hits or matches, total | 1,364 | 1,956 |
| Explicit, capitalized, unique (compared) | **1,158** | **604** |
| Ambiguous explicit (not compared) | 135 | 730 |
| Derived or auto-alias (not compared) | 6 | 488 |
| Refused at admission | — | 0 |

Sanity check: the R05 explicit unique count (1,158) matches the count reported by the R05 probe for the same text and registry (1,158).

Comparison of the explicit, capitalized, unique sets:

| Class | Count | Explanation |
|---|---:|---|
| Common | 568 | the same span and the same unique entity on both sides |
| Only R05 | 590 | all 590 spans carry a Dragonfly match with two or more entity identifiers (§5, D3) |
| Only Dragonfly | 36 | all 36 surfaces are present in the R05 lexicon, and all 36 spans break R05's whole-word rules (§5, D1 and D2) |

## 5. Divergence classes

### D1. Whole-word boundaries (only Dragonfly; 36 of 36 spans)

R05 accepts a match only at word boundaries: the preceding canonical byte must be a space or the start, and the following byte must be a space, the end, a sentence dot, or a possessive. Every other continuation is rejected. Dragonfly's exact path has no token-boundary check (contract section 7: "Exact path: no token-boundary check"), so it reports substring occurrences. The 36 Dragonfly-only spans are of this kind. Examples:

| Dragonfly match | Source context | R05 |
|---|---|---|
| `Len` | `Marxist-Leninist` (inside the word) | rejected; surface `len` present |
| `Psycho` | `Psychos` (plural) | rejected |
| `Mask` | `Masked` | rejected |
| `Genius` | `Geniuses` | rejected |
| `Bliss` | `Bliss-addict` (hyphen continuation) | rejected |

Consumer obligation: a consumer that needs whole-word matches must filter Dragonfly's exact-path output by the boundary rule. This is recorded for the production contract. It is a documented rule of the consumer Alex contract, not a defect of the kernel.

### D2. Typographic folding into joiners (only Dragonfly; part of the 36)

R05 folds typographic quotes and dashes to apostrophe or hyphen, and both count as joiners. A quote or dash therefore sits inside the word and blocks a boundary on that side. Examples: `‘Welcome to New Rome’` (left curly quote folds to an apostrophe, so the left boundary fails); `Blower—”` and `Len—Len—` (em dash folds to a hyphen). Each of these spans is also in the 36 of D1. The four spans are separately identified: `Welcome to New Rome` at 391 and `Blower` at 53,876, `Len` at 69,672 and `Len` at 69,678. R05 rejects each one.

### D3. Authority and ambiguity (590 R05-only spans)

R05 orders surfaces by source authority: label, then alias, then derived. A surface resolves to `Unique` when one entity holds the best authority, and to `Ambiguous` only among entities at equal authority. Dragonfly's exact path reports every entity in the phrase-key bucket (contract, deduplication rule: "the bucket carries every entry registered under the key"), regardless of source rank.

Every one of the 590 R05-only spans is a Dragonfly match carrying two or more entity identifiers on the same span. Examples:

- `Quicksave` (character label) and `Quicksave attire` (its derived form `quicksave`). R05 resolves to the label entity. Dragonfly reports two identifiers.
- `Ryan` (character label). Two other entities contribute the derived form `ryan`. R05 resolves to the label entity. Dragonfly reports three identifiers.

This is the largest class. It concerns how identity is resolved, not whether a span is found. A consumer that needs R05 unique semantics must apply the authority ordering to Dragonfly's bucket members.

### D4. Admission

R05 admits surfaces of up to six identity tokens and 512 bytes. Dragonfly's Alex profile admits up to four meaningful tokens and 256 bytes. Dragonfly refused no surface at admission in this registry. R05 refusals were not counted, so the check does not show whether the longer R05 limits admit surfaces that Dragonfly would refuse. The difference matters for any registry with longer labels or more tokens.

### D5. Stop words (no difference found)

The R05 `STOP_WORDS` list and Dragonfly's `LEGACY_STOP_WORDS` list are identical in content and order (honorifics, articles, scaffolding words). The lists are not a source of divergence in this check.

### D6. Capital rule (R05 scan-time rule; Dragonfly applies none in the exact path)

R05 applies `needs_capital` to proper-name kinds (character, NPC, location, faction, network, creature) at scan time, so that lower-case uses of a name in running prose do not bind an entity. Dragonfly's exact path has no capital rule. The comparison applies the rule to both sides after the scan. A consumer that needs the rule must apply it on the Dragonfly side.

### D7. Derived-surface rules (not compared)

The derived-form rules differ in detail. For characters, R05 keeps a last name of three or more bytes, a first-last form for three or more tokens without a first-differs-from-last guard, and a first name of three or more bytes. Dragonfly keeps a last name of three or more bytes, a first-last form only when the first and last tokens differ, and a first name of four or more bytes. Faction and organization rules also differ. Derived surfaces were counted and excluded from the comparison.

### D8. Identifier type

R05 uses `u64` entity identifiers. Dragonfly uses string entity identifiers (the decimal form of the same `u64` here), stable `u32` surface identifiers, and a pattern identifier derived by FNV-1a. A consumer must map between them. The check parsed the string identifiers back to `u64` and found no loss for this registry.

## 6. Conclusions

1. The R05 Phoenix Alex lineage and the consumer Alex contract that Dragonfly reproduces are distinct. They differ in boundary rules, typographic folding, authority ordering, admission limits, derived-surface rules and identifier type. The stop-word lists are identical.
2. On this registry and text, Dragonfly reports a match on the same span as each of the 1,158 R05 explicit unique hits. For 568 of them the unique identifier agrees. For the other 590, Dragonfly reports two or more identifiers on that span. Those 590 are resolution differences, not missed spans.
3. Dragonfly reports 36 spans R05 would reject for whole-word reasons. A consumer that wants R05 behaviour must apply the boundary, capital and authority rules after the scan.
4. There is no drop-in replacement claim. Adopting Dragonfly in place of R05 Alex requires those consumer-side filters, and the derived-surface rules must be reviewed. R05 itself is unchanged.
5. This is a bounded check on one registry and one text. It is not a statement about the full R05 corpus or about other registries.

## 7. Residual

| ID | Residual | Owner decision needed |
|---|---|---|
| R-DA06-R05-01 | Consumer-side filters (word boundary, capital rule, authority ordering) must be specified before any R05-compatible adoption | yes: whether an R05-compatible consumer adapter is wanted |
