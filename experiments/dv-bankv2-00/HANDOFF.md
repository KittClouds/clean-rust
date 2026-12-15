# DV-BANKV2-00 · Discovery Virus Research Bank V2 Handoff

**Campaign:** `dv-bankv2-00`  
**Drive C Workspace:** `C:\code land\clean-rust\experiments\dv-bankv2-00\` (`155,595` bytes, `0` bulk corpus files)  
**Drive D Store:** `D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00\` (`158,055,011` bytes = `150.73 MiB` / `512.0 MiB` ceiling)  
**Qualification:** `HOLD` | **Authority:** `proposed` exploratory research bank  
**Negative Controls:** `9 / 9` `ALL_CONTROLS_PASS` ([NEGATIVE-CONTROL-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/dv-bankv2-00/receipts/NEGATIVE-CONTROL-RECEIPT.json))

## 1. Materialized Canonical Bank & Partitions

Screened against all `175,791` `LA-00` documents (`3,005,868` 6-grams + `GUM wiki_map.tab`) and bound immutably to `LA-02` `DA-REG` (`GUM V12.2.0` + `LitBank v1`) without mutating `LA-00`, `LA-01R`, or `LA-02`:

- **Total Normalized Corpus (`normalized/*.parquet`, zstd):** `2,277` documents (`2,276` active + `1` `DA-REG-EXCLUDED` GUM doc), `304,859` UTF-8 observations (`0` slice errors), `458,853` typed relationships (`0` broken endpoints), `2,277` geometry records.
- **Root-Closed Partitioning (`0` cross-partition root or component overlaps):**
  - `DA-ACQ`: `891` docs (`871` components) — `459` Re-DocRED, `256` UNER_English-EWT, `107` FantasyCoref, `52` SciER (`LA2-X`), `17` CRAFT v5
  - `DA-CAL`: `335` docs (`307` components) — `152` Re-DocRED, `111` UNER_English-EWT, `32` FantasyCoref, `20` CRAFT v5, `20` SciER (`LA2-X`)
  - `DA-SELECT`: `283` docs (`280` components) — `158` Re-DocRED, `77` UNER_English-EWT, `32` FantasyCoref, `8` CRAFT v5, `8` SciER (`LA2-X`)
  - `DA-FRESH`: `441` docs (`433` components) — `256` UNER_English-EWT, `133` Re-DocRED, `22` CRAFT v5, `20` FantasyCoref, `10` SciER (`LA2-X`)
  - `DA-REG`: `326` docs (`326` components) — `226` GUM V12.2.0, `100` LitBank v1 (`EXPOSED_REGRESSION_ONLY`)

## 2. Seven Logical Source-Admission Lanes (Zero Text Duplication)

| Lane | Responsibility | Docs | Obs | Rels | Key Notes |
|---|---|---:|---:|---:|---|
| `LA2-T` | Grounded typed recognition | `1,438` | `73,493` | `0` | `19,100` `ENTITY_TYPED` (`Re-DocRED` + `UNER_English-EWT`) + `54,393` `ENTITY_OUT_OF_ONTOLOGY` (`CRAFT` + `Re-DocRED MISC`) |
| `LA2-I` | Referential identity | `1,160` | `135,686` | `196,446` | `109,088` `STANDARD_LOCAL` + `87,358` `OMNISCIENT_WRITER_GOLD` (`FantasyCoref`: `17,335` prefix-lexical / `70,023` non-lexical audit) |
| `LA2-J` | Joint typed & identity supervision | `901` | `15,656` | `9,817` | `Re-DocRED` cleared `H2` joint `K=4` + `IDENTITY` |
| `LA2-R` | Semantic & structural relationships | `1,156` | `0` | `79,933` | `52,154` `CONTAINMENT` (`D1`), `24,873` `SEMANTIC_RELATION` (`H2`), `2,906` `APPOSITION` (`H1`) |
| `LA2-H` | Historical regression | `326` | `94,157` | `167,649` | `GUM V12.2.0` (`226`) + `LitBank v1` (`100`), `EXPOSED_REGRESSION_ONLY` |
| `LA2-X` | Restricted / LLM / unresolved | `921` | `20,275` | `16,922` | `7,056` `Re²-DocRED` `M1_LLM_ASSISTED` added edges (root-linked to `Re-DocRED`) + `90` `SciER` papers (`20,275` `Dataset`/`Method`/`Task` obs, `9,866` relations; paper rights pending) + zero-download quarantine registries (`NovelCR`, `FLAN2021`, `FiNERweb`/`NuNER`/`Pile-NER`/`Euro-GLiNER-X`, `DWIE`, `WikiCoref`/`PreCo`) |
| `LA2-QX` | Excluded protected benchmarks | `0` | `0` | `0` | Zero materialized rows; excludes `conll-crossner-ner-with-context` (inheriting `GENUINE_SOURCE_CONTEXT_RECOVERY_POLICY`) + all official test splits |

- **Future Cross-Document Bank (`future_cross_doc_bank.json`):** `uCDCR` & `MCECR` preserved out-of-scope for Clock 0 (`DV-WM-01`), deferred to future `GENESIS` / `Memory Ascent` cross-document bank.
- **UNER / CorefUD 1.4 English Intersection Audit ([UNER-COREFUD-INTERSECTION-AUDIT.json](file:///C:/code%20land/clean-rust/experiments/dv-bankv2-00/receipts/UNER-COREFUD-INTERSECTION-AUDIT.json)):** Verified `0` English overlap between `UNER` (`EWT`, `PUD`) and `CorefUD 1.4` English (`GUM`, `LitBank`, `FantasyCoref`, `ParCorFull`).
- **FRAME Curated (`Zenodo 21981061`, Priority #1):** Automated CLI fetch from `zenodo.org` timed out behind Cloudflare in this environment (`PENDING_MANUAL_DROP`). The pure-stdlib UIMA XMI / CAS ingestor and UTF-16 surrogate-pair → UTF-8 byte converter ([frame_xmi_ingestor.py](file:///C:/code%20land/clean-rust/experiments/dv-bankv2-00/scripts/frame_xmi_ingestor.py)) passed its non-BMP self-test (`U+1D11E` 4-byte UTF-8 / 2-unit UTF-16). Place the curated `~4 MB` `data.zip` (NO images, NO restricted `18724632`) into `D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00\sources\manual_drop\frame_curated_21981061\` and re-run Stages 02–04 to ingest FRAME cleanly.
