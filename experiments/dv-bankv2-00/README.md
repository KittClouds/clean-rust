# DV-BANKV2-00 · Discovery Virus Research Bank V2

**Campaign:** `dv-bankv2-00`  
**Drive C Workspace:** `C:\code land\clean-rust\experiments\dv-bankv2-00\`  
**Drive D Bank Store:** `D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00\`  
**Parent Bindings (Immutable / Read-Only):**
- `LA-00..LA-01` (`D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\`)
- `LA-01R` (`D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\overlays\la-01r-v01.1\`)
- `LA-02` (`D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\`)
**Qualification:** `HOLD` | **Authority:** `proposed` exploratory research bank (zero model fitting, zero Atlas-Q contact, zero official test admission)

## 1. Five-Responsibility Bank Architecture

`DV-BANKV2-00` expands the Linguistic Atlas from a sentence/short-doc entity recognition index into a multi-responsibility linguistic relationship bank:

1. **Recognition (`observations`):** Establishes what is present using half-open UTF-8 byte spans, native labels, mention kinds, explicit `dv_disposition`, and per-observation boolean supervision masks.
2. **Coreference (`IDENTITY`, `APPOSITION`, `COPULAR`, `BRIDGING`):** Establishes which observations refer to the same entity, separating omniscient-writer gold identity $I_{\mathrm{gold}}(x_i, x_j)$ from causally observable evidence up to narrative position $t$, $I_{\mathrm{observable},t}(x_i, x_j)$.
3. **Relations (`SEMANTIC_RELATION`, `ART_METADATA_RELATION`, `ART_CONTENT_RELATION`, `SCIENTIFIC_RELATION`, `CONTAINMENT`):** Establishes structural, semantic, art-historical, and technical connections without conflating them with `IDENTITY`.
4. **Discourse (`geometry`):** Tracks paragraph and sentence geometry so long-range retention, competing aliases, and causal disclosure across narrative time are measurable. Rejects artificial sentence concatenation; inherits genuine source-context recovery around permitted developmental roots.
5. **Provenance (`authority_tier`, `root_id`, `component_root_id`, `license`, `coverage_status`):** Establishes why connections should be trusted, quarantines LLM-assisted / restricted / unverified layers away from primary `H1`/`H2` supervision, and enforces cross-Atlas root closure.

## 2. Seven Logical Source-Admission Lanes (Zero Text Duplication)

Implemented as lightweight logical views over the canonical Drive D store (`normalized/`):

| Lane | Responsibility |
|---|---|
| `LA2-T` | Grounded typed recognition (and explicit out-of-ontology separation) |
| `LA2-I` | Referential identity (within-document coreference chains & `I_gold` vs `I_observable,t`) |
| `LA2-J` | Joint typed and identity supervision |
| `LA2-R` | Semantic and structural relationships |
| `LA2-H` | Historical regression (`GUM V12.2.0` + `LitBank v1`, `EXPOSED_REGRESSION_ONLY`) |
| `LA2-X` | Restricted, LLM-assisted, or unresolved authority (`Re²-DocRED`, `NovelCR`, `FLAN2021`, generated NERs, `DWIE`, `WikiCoref`/`PreCo`) |
| `LA2-QX` | Excluded protected benchmark material (`conll-crossner-ner-with-context`, official test splits, `GENTLE`) |

## 3. Resource & Governance Ceilings

- **Drive D Ceiling:** `<= 512 MiB` (`536,870,912` bytes) for `DV-BANKV2-00` new acquisition/materialization without expanding LA-02's budget; zero re-copying of raw archives already pinned in `la-02-discourse-v01/sources/raw/`.
- **Drive C Ceiling:** Zero bulk corpus files on Drive C:.
- **Immutability:** `LA-00`, `LA-01R`, and `LA-02` directories are never modified.
- **No Hidden Teacher in Primary Lanes:** LLM-assisted layers (`Re²-DocRED` SiftingLogic additions, `FiNERweb`, `NuNER`, `Pile-NER`, `Euro-GLiNER-X`) and `ChatGPT`-assisted candidate pipelines (`NovelCR`) are strictly isolated in `LA2-X` and never enter `LA2-T`, `LA2-I`, `LA2-J`, or `LA2-R` primary views.
