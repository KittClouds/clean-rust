# LA-02 -> WM-01A Readiness Handshake (`dv-discourse-v1`)

- **Foundation Status:** `LA02_DISCOURSE_FOUNDATION_COMPLETE__READY_FOR_SCIENTIFIC_REVIEW` (`Qualification: HOLD`).
- **What `LA-02` Delivers to `WM-01A` (`Stages W0–W2`):**
  1. Untouched **`DA-FRESH` (`150` independent roots)**: `134` Wikipedia `Re-DocRED` docs (`K=4` typing + `vertexSet` coref + Wikidata relations) + `16` full-length `CRAFT` PMC papers (mean `6,685` tok, original paragraphs, `IDENTITY`/`APPOSITION`/nesting, domain `OOO` entities).
  2. Matching **`DA-ACQ` (`491`) / `DA-CAL` (`164`) / `DA-SELECT` (`164`)** splits with `0` root, `0` doc, `0` component leakage and dual source-family balance in every split.
  3. **`DA-REG` (`326` exposed docs: `226 GUM + 100 LitBank`)** with newly aligned `coref`, `appos`, `cop`, and `bridge:*` layers for non-fresh regression & `K=4` nested boundary diagnostics (`977` partial / `549` expanded residual analysis).
- **Mandatory `WM-01A` Consumer Safeguards Inherited:** Keep `DA-FRESH` strictly evaluator-only (`dv-discourse-v1/evaluator_only/`), keep `DA-REG` separate from fresh claims, never infer negatives from unannotated `Re-DocRED` spans (`PARTIALLY_ANNOTATED`), and wait for `DV VII / DV-EK-01` to freeze `W0` before running `WM-01A` execution.
