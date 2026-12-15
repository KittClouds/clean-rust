# LA-02 · Scientist Handoff & Direct Answers to All 14 Commission Questions

**Terminal Disposition:** **`LA02_DISCOURSE_FOUNDATION_COMPLETE__READY_FOR_SCIENTIFIC_REVIEW`** · **Qualification:** `HOLD` (`Authority: proposed`)  
**Negative Controls:** `20/20 PASS` · **Drive D Storage:** `337.12 MiB / 512.0 MiB` (`0` bulk files on Drive C:)

1. **How many genuinely unexposed independent long-document roots were admitted?**  
   **`969` completely unexposed independent roots** (`966` distinct cross-document components) across **2 independent source families** (`902` zero-6-gram-overlap Wikipedia `Re-DocRED` + `67` full-length biomedical PMC `CRAFT v5.0.2`), partitioned into **`DA-ACQ: 491`**, **`DA-CAL: 164`**, **`DA-SELECT: 164`**, and evaluator-only **`DA-FRESH: 150` (`134` Wikipedia + `16` full PMC articles)**.

2. **Which sources provide valid named-entity and identity supervision together?**  
   - **In-ontology `K=4` (`PERSON`/`ORG`/`PLACE`) + `IDENTITY`:** **`Re-DocRED`** (`902` fresh docs; `2,382` typed + `527` `MISC` OOO occs in `DA-FRESH`) and historical **`DA-REG`** (`226 GUM + 100 LitBank`: `15,478` typed + `4,939` OOO occs).
   - **Out-of-ontology biomedical entities (`entity_sup=true, type_sup=false`) + `IDENTITY` + `APPOSITION`:** **`CRAFT v5.0.2`** (`67` fresh docs; `13,346` OOO biomedical entities in `DA-FRESH`).

3. **Which sources provide only partial or relationship-specific supervision?**  
   - **`Re-DocRED`** is **`PARTIALLY_ANNOTATED`** (salient entity-graph mentions only; `TIME`/`NUM` masked out of `M_entity`, zero implied negative authority for unannotated NPs).
   - **`WikiCoref` (`30` docs)** and **`PreCo`** are documented as relationship/coref-only / form-gated in `SOURCE-FEASIBILITY-ATLAS.md` and excluded from primary named-entity admission (`DWIE` excluded on unresolved text rights).

4. **Were the historical GUM and LitBank annotation layers aligned successfully?**  
   **Yes — 100% deterministic alignment.** `227/227` GUM V12.2.0 docs matched 1-to-1 sequentially between `coref/gum/tsv/*.tsv`, `dep/*.conllu`, and `documents.parquet` (`0` quarantined GUM edges); `100/100` LitBank docs matched `coref/brat/*_brat.txt` byte-for-byte SHA-256 (`1` discontinuous relation span quarantined), emitting `{'IDENTITY': 121790, 'BRIDGING': 4843, 'UNMAPPED_DISCOURSE': 1454, 'APPOSITION': 1037, 'CONTAINMENT': 38059, 'COPULAR': 466}` across `326` strict-admitted `DA-REG` docs.

5. **How much original document geometry survived?**  
   `100%` of **`DA-REG` (`326/326`: `GUM + LitBank`)** and **`100%` of `CRAFT v5.0.2` (`67/67`, `16/16` in `DA-FRESH`, mean `102.3` paragraphs / `6,685` tokens)** preserve `ORIGINAL_SOURCE_BYTES` and `original_paragraph_geometry`. All `902` `Re-DocRED` documents explicitly declare `RECONSTRUCTED_TOKEN_BYTES` and `reconstructed_sentence_sequence` (`1` sequence block per doc, zero fabricated paragraph breaks).

6. **What annotation and licensing limitations remain?**  
   - `Re-DocRED`: `MIT` (annotations) + Wikipedia `CC-BY-SA`, `PARTIALLY_ANNOTATED`, minimal nesting (`7` nested spans in `DA-FRESH`), no original `

` paragraph breaks.
   - `CRAFT v5.0.2`: `CC-BY-3.0`, all human concept annotations are biomedical (`PR/CHEBI/NCBITaxon/CL/SO/UBERON/MONDO` -> `ENTITY_OUT_OF_ONTOLOGY`, `type_sup = false`).
   - `GUM V12.2.0` retains `87` `NONCOMMERCIAL_RESEARCH_ONLY` docs inside `DA-REG` (`EXPOSED_REGRESSION_ONLY`).

7. **How many cross-Atlas overlaps were detected?**  
   Screening against all **`175,791` existing Atlas documents** (`2.78M+` 6-grams + `GUM wiki_map.tab`) detected and **excluded `2,299` overlapping Wikipedia candidates** in `Re-DocRED` (`2,248` 6-gram overlaps, `41` sentence containments, `10` `GUM` titles, plus `352` short/sparse filtered), and audited `60/67` `CRAFT` papers for incidental funding/academic 6-gram phrasing with **`0` document/PMID/sentence matches** — leaving **`0` residual cross-Atlas overlap** across all `969` fresh docs.

8. **How much exact repetition, alias diversity and nested recognition is available?**  
   In untouched **`DA-FRESH` (`150` docs)**: **`82.31%` exact entity repetition rate** (`97.33%` of docs; `38.36%` in `Re-DocRED` vs `91.89%` in `CRAFT`), **`60.87%` alias diversity** (`2,347 / 3,856` multi-mention identity clusters; `43.55%` in `Re-DocRED` vs `63.56%` in `CRAFT`), **`8,903` nested occurrences** (`8,896` in `CRAFT`, `7` in `Re-DocRED`), and **`213` contradictory same-surface distinct-identity bindings** across `27` docs. In **`DA-REG` (`326` docs)**: `41.46%` repetition, **`82.47%` alias diversity** (`9,301 / 11,278`), and `26,856` nested occurrences (`10,361` entity-in-entity pairs).

9. **How large and distant are the identity clusters?**  
   `DA-FRESH` holds `5,999` clusters (`3,856` multi-mention; `22,508` `IDENTITY` links): overall median link span **`17` sentences / `4` paragraphs / `360` tokens** (`p90 = 223` sentences / `56` paragraphs / `4,843` tokens, max `10,951` tokens — driven by `CRAFT`'s `489` median / `4,982` p90 tokens, alongside `Re-DocRED`'s `2` sent / `55` token median).

10. **How much potentially useful evidence occurs before versus after target mentions?**  
    In `DA-FRESH`, **`77.37%`** of multi-mention cluster occurrences have an *earlier* witness (`67.32%` `Re-DocRED`, `78.40%` `CRAFT`), **`77.37%`** have a *later* witness, and **`54.74%`** have *both* (`34.63%` `Re-DocRED`, `56.80%` `CRAFT`) — quantifying directly why offline bidirectional `W6` has a `22.6%–32.7%` suffix-only witness reach over strictly causal streaming!

11. **Is the fresh evaluation population adequate for WM-01A?**  
    **Yes, with source-role stratification documented explicitly (`WM01A-READINESS.md`).** `DA-FRESH` (`150` untouched roots: `134` Wikipedia + `16` full PMC articles, `0` cross-Atlas leakage) exceeds the `20–30` root planning target by `5×` and covers entity repetition (`97.3%` docs), alias diversity (`60.9%`), contradictory surface ambiguity (`213` cases), long-range forgetting (`10,951` tokens), apposition (`599`), and nested OOO recognition (`8,896` nested). Its complementary limits (`Re-DocRED` partial typing / medium length; `CRAFT` OOO bio entities) are paired cleanly with `DA-REG` (`GUM + LitBank`) for general-domain multi-paragraph `K=4` regression.

12. **Can the operational consumer access evaluator-only information?**  
    **No (`0` keys, perturbation-invariant SHA-256).** Verified by `LA2-NC15` (`0` forbidden keys across `da_fresh_operational.jsonl`) and `LA2-NC16` (exact SHA-256 `4410a9fc606fb40ef23b026000da18547f84fa3ec2a3b20989fe5365918c5915` under active perturbation of evaluator occurrences & edges).

13. **What acquisition, calibration and evaluation responsibilities are supported?**  
    `DA-ACQ` (`491` roots), `DA-CAL` (`164` roots), `DA-SELECT` (`164` roots, operational + evaluator separated), `DA-FRESH` (`150` roots, strictly evaluator-only), and `DA-REG` (`326` exposed docs, regression/diagnostics only) — supporting Stage `W1–W2` opportunity/oracle auditing, `W3–W8` exact vs associative vs modulation experiments (`Re-DocRED` for `K=4` typing/alias, `CRAFT` for long-gap admission/OOO/nesting/forgetting), and `W9` fresh natural reporting.

14. **What additional data, if any, remains necessary?**  
    None is required to start **`WM-01A` (W0–W2)** cleanly once **`DV VII / DV-EK-01`** establishes the frozen Clock 2 baseline. If a later phase (`WM-01D/E`) needs fresh *non-biomedical* 2,000+ token documents carrying complete in-ontology `K=4` (`PER/ORG/LOC`) + `BRIDGING` edges simultaneously, that would require a targeted fresh corpus beyond `Re-DocRED`/`CRAFT` (e.g., an open-licensed successor to GUM `V13+` once published).
