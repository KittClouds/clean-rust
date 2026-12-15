# LA-02 · Source Feasibility & Licensing Atlas

**Receipts:** `SOURCE-LICENSE-LEDGER.json`, `ANNOTATION-AUTHORITY-LEDGER.json`, `PARENT-EXPOSURE-RECONCILIATION.json`

## 1. Admitted Sources (`4` Total: `2` Historical Regression Extensions + `2` Fresh Long-Doc Families)
| Source | Role | Pinned Revision | License | Authority Tier | Coverage Scope | Admitted Docs |
|---|---|---|---|---|---|---:|
| **GUM V12.2.0** | `DA-REG` Historical Extension | `1d999e5a0327ecb83015007774f6a9be23ecbc41` | Per-doc (`CC-BY-4.0` / `CC-BY-SA-4.0` / `NC`) | `H1` | `COMPLETE_WITHIN_DECLARED_SCOPE` (`coref`, `appos`, `bridge`, `ana`, `cata`) | `226` |
| **LitBank v1** | `DA-REG` Historical Extension | `3e50db0ffc033d7ccbb94f4d88f6b99210328ed8` | `CC-BY-4.0` | `H1` | `COMPLETE_WITHIN_DECLARED_SCOPE` (`coref_chain`, `cop`, `appos`) | `100` |
| **Re-DocRED** (`train_revised` + `dev_revised` ONLY) | Fresh Family 1 · Wikipedia | `e0ab3489edfe72c968261bffed5243b6fefddd22` | `MIT` (annotations) + `CC-BY-SA` (Wikipedia) | `H2` | `PARTIALLY_ANNOTATED` (`PER/ORG/LOC` mapped `K=4`; `MISC` OOO; `TIME/NUM` masked) | `902` |
| **CRAFT v5.0.2** (`train+dev` ONLY) | Fresh Family 2 · Biomedical PMC OA | `aa33f367b13eae8d50d2c312d6204e9b90ee43bf` | `CC-BY-3.0` | `H1` | `COMPLETE_WITHIN_DECLARED_SCOPE` (`PR/CHEBI/NCBITaxon/CL/SO/UBERON/MONDO` as `OOO`, `IDENTITY`, `APPOS`, nested `NP`) | `67` |

## 2. Investigated & Excluded / Quarantined Candidates
- **DWIE:** **REJECTED** (`UNRESOLVED_UNDERLYING_TEXT_RIGHTS`). Annotations exist in repo, but article texts require scraping live Deutsche Welle pages (`src/dwie_download.py`); excluded per Sections 2.2 & 8.
- **PreCo:** **REJECTED_FOR_PRIMARY** (`NON_COMMERCIAL_FORM_GATED` + `COREF_ONLY`, zero named-entity typing supervision).
- **WikiCoref (`L16-1021`):** **QUARANTINED_SUPPLEMENTAL** — coreference is human-annotated across 30 Wikipedia articles, but CoNLL column-10 NER tags (`PERSON`/`GPE`/`LOC`/`NORP`) were populated by Stanford CoreNLP rather than human NE curators, and mirror lacks explicit redistribution license.
- **GENTLE:** **EXCLUDED** (explicitly removed even from `gum/coref/gum/tsv/` staging; reserved OOD challenge corpus).
- **AMALGUM & DocRED `train_distant.json`:** **EXCLUDED** (machine-generated / distant-supervision labels prohibited from primary).
- **Designated Official Test Splits (`LA2-NC14`):** Strictly excluded `CRAFT craft-ids-test.txt` (`30` articles), `Re-DocRED test_revised.json` (`500` docs), and `DocRED test.json.gz`.
