# LA-02 · The Discourse Atlas · Frozen Execution Contract

**Campaign:** `linguistic-atlas-la-02-discourse-foundation-v01`  
**Authorization:** `OWNER_GO__DISCOURSE_ATLAS_FOUNDATION__FRESH_LONG_DOCUMENT_ADMISSION`  
**Qualification:** `HOLD` (`Authority: proposed`, exploratory research data foundation)  
**Parent Binding:** `LA-01R-V01.1` (`art_6f605791b6aa02cd`), `art_f38568a28804a76f`  
**Drive D Extension Root:** `D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\`  
**Drive C Workspace:** `C:\code land\clean-rust\experiments\linguistic-atlas-la-02-discourse-foundation-v01\`

## 1. Frozen Resource & Isolation Budgets (Pre-Committed Before Execution)
- **Drive D Disk Ceiling (Extension Total):** `<= 512 MiB` (`536,870,912` bytes) across `sources/`, `documents/`, `observations/`, `relationships/`, `views/`, and `receipts/`. Zero bulk data or corpora written to Drive C:.
- **RAM Ceiling:** `<= 1.5 GiB` per process.
- **Concurrency Ceiling:** `<= 4` worker threads.
- **Immutability:** `LA-00` (`normalized/`, `populations/`) and `LA-01R` (`overlays/`, `consumers/`) are strictly read-only.
- **Prohibitions:** Zero Atlas-Q access; zero designated official test sets (`Re-DocRED test_revised.json`, `DocRED test.json`, `CRAFT craft-ids-test.txt`, `GENTLE`, `WMT`/`CoNLL` held-out tests); zero machine-generated primary NER/identity supervision (`AMALGUM`, `DocRED train_distant.json`); zero unverified news scraping (`DWIE` excluded).

## 2. Admitted Sources & Provenance Pinning
| Source | Family | License / Authority Tier | Pinned Revision | Permitted Role |
|---|---|---|---|---|
| **GUM V12.2.0** (`coref/gum/tsv/` + `dep/`) | Multi-genre discourse | Per-doc (`PERMISSIVE_OPEN` / `CC-BY-SA` / `NC` preserved from `LA-01R`); **`H1`** | `1d999e5a0327ecb83015007774f6a9be23ecbc41` | **`DA-REG` only** (all 226/227 docs EXPOSED) |
| **LitBank v1** (`coref/brat/` + `entities/brat/`) | Literary fiction | `CC-BY-4.0`; **`H1`** | `3e50db0ffc033d7ccbb94f4d88f6b99210328ed8` | **`DA-REG` only** (all 100 docs EXPOSED) |
| **Re-DocRED** (`train_revised.json` + `dev_revised.json` ONLY) | Wikipedia multi-sentence | `MIT License` (annotations) + Wikipedia CC-BY-SA; **`H2`** (`PARTIALLY_ANNOTATED` salience-bounded) | `e0ab3489edfe72c968261bffed5243b6fefddd22` | **Fresh candidate pool** after cross-Atlas root & duplicate firewall |
| **CRAFT v5.0.2** (`train+dev` `67` articles ONLY) | Biomedical full-text PMC OA | `CC-BY-3.0`; **`H1`** (human ontology concepts + `IDENTITY`/`APPOS` coref) | `aa33f367b13eae8d50d2c312d6204e9b90ee43bf` | **Fresh long-doc source family #2** (`ORIGINAL_SOURCE_BYTES`, domain `OOO` entities + `IDENTITY`/`APPOS`/nested) |

## 3. Stages & Exit Gates
- Stages `LA2-0` through `LA2-9` map 1-to-1 to gates `LA2-G0`..`LA2-G13` and negative controls `LA2-NC01`..`LA2-NC20`.
- `DA-FRESH` is frozen by exact root closure and kept strictly evaluator-only (`dv-discourse-v1` operational view strips all gold mentions, native types, identity clusters, and discourse relations, verified by perturbation invariance `LA2-NC16`).
