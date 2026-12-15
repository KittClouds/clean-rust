# Annotation-Contract Atlas (Phase D2)

**Principle (`Section 3.2`):** Preserve source-native annotation distinctions rather than flattening incompatible ontologies into one training table.

## 1. Entity Definition Matrix

| Corpus | `named_entity` | `common_nominal` | `pronominal_mention` | `technical_identifier` | `semantic_concept` | Nested Spans | Coverage Scope |
|---|---|---|---|---|---|---|---|
| **Few-NERD** | Yes (`8` coarse, `66` fine) | Excluded | Excluded | Conditional (`product-software`) | Excluded | No | `COMPLETE_WITHIN_DECLARED_SCOPE` (named only) |
| **GUM V12.2.0** | Yes (`10` etypes + Wiki/PROPN) | Yes (full NP) | Yes (`PRON`) | Conditional (`object`/`abstract`) | Yes (`abstract`, `event`, `time`) | Yes | `COMPLETE_WITHIN_DECLARED_SCOPE` (all referring NPs) |
| **WNUT 2017** | Yes (`6` types) | Excluded | Excluded | Conditional (`product`) | Excluded | No | `COMPLETE_WITHIN_DECLARED_SCOPE` (emerging named only) |
| **LitBank** | Yes (`6` ACE types) | Yes (ACE common NPs) | Excluded in `entities/` (in `coref/` only) | No | Excluded | Yes | `COMPLETE_WITHIN_DECLARED_SCOPE` (6 ACE categories) |
| **CrossNER** | Yes (`5` domain schemas) | Excluded | Excluded | Yes (`algorithm`, `programlang`, `chemicalcompound`, `enzyme`, `protein`) | Yes (`task`, `field`, `theory`, `discipline`, `metrics`) | No | `COMPLETE_WITHIN_DECLARED_SCOPE` (domain schemas) |
| **MultiCoNER V2 EN** | Yes (`33` fine types) | Excluded | Excluded | Conditional (`Software`, `MedicalProcedure`) | Partial (`Symptom`, `Disease`) | No | `COMPLETE_WITHIN_DECLARED_SCOPE` (33 fine types) |

## 2. Boundary Policy Comparison

- **Determiners (`the`, `a`, `an`):**
  - *Included* in **GUM** and **LitBank** for referring noun phrases (`the boy`, `the Lord Chancellor`, `the streets`).
  - *Excluded* in **Few-NERD**, **WNUT 2017**, **CrossNER**, and **MultiCoNER V2**, except when lexically integral to a creative work/title (`The Seven Year Itch`, `the grand budapest hotel`).
- **Possessives (`'s`):**
  - *Excluded* as standalone suffix tokens in **Few-NERD**, **WNUT 2017**, **CrossNER**.
  - *Nested* in **GUM** and **LitBank** (`[the cook]` nested inside `[the cook 's sister]`).
  - *Integral* in creative titles in **MultiCoNER V2** (`billy rose 's jumbo`).
- **Honorifics & Titles:**
  - Included in **GUM** and **LitBank** when part of referring NP (`the Lord High Chancellor`); generally excluded in **Few-NERD** except royal/clerical titles in some Wikipedia forms (`tongzhi emperor` in MultiCoNER).
- **Hyphenated & Punctuated Expressions:**
  - Preserved natively via MWT alignment in **GUM** (`Bailey-Ross`, `Eye-Tracking`) and verbatim brat character spans in **LitBank**; reconstructed space-separated in token-only corpora (`space_join_v1`).
- **Nested vs. Discontinuous Spans:**
  - **GUM** and **LitBank** preserve full recursive containment nesting (`parent_observation_ids`). Zero discontinuous entity spans occur in any of the 6 admitted corpora (`discontinuous = 0`).

## 3. Contract Conflict Implications for Learners

1. `"the boy"` is a positive `PER` (`common_nominal`) in LitBank and `person` (`common_nominal`) in GUM, yet `O` (`UNANNOTATED`) in Few-NERD, WNUT 2017, CrossNER, and MultiCoNER V2.
2. `"2015"` and `"April"` are `time` in GUM, `O` in Few-NERD (`numerical/time excluded`).
3. `"COVID-19"` or `"hepatitis"` are `Disease` (`ENTITY_OUT_OF_ONTOLOGY`) in MultiCoNER V2 and `other-disease` in Few-NERD, absent from WNUT 2017/LitBank, and `abstract` in GUM.
4. Therefore, **unannotated spans in named-only corpora must never be labeled `NON_ENTITY`**.
