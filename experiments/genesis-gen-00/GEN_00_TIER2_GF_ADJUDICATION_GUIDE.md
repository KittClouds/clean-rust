# GEN-00 · Tier 2 (`G-F`) Parallel Blinded Human Adjudication Preparation Guide

**Status:** `PENDING_BLINDED_HUMAN_ADJUDICATION`  
**Scope (`C8`):** Preparation of the `GEN-00` diagnostic natural-prose packet (`6` families × `10` queries = `60` queries) strictly separate from later prospective natural-prose qualification (`PROSPECTIVE_QUAL_FROZEN`). Zero fabricated human judgments and zero lexical proxy labels.

---

## 1. Document Selection & Contamination Boundaries
1. **Allowed External Pool:** Fresh open technical specifications, public RFCs/standards, scientific protocol notes, or public software documentation sourced **outside**:
   - `clean-rust` / Phoenix codebase and internal docs
   - `fob01-p4`, `fob01-operational`, `H1-QUAL-v04` (`72`-query packet)
   - `BEIR` (`beir_val`, `beir_held_out`), `WITNESS` (`ff-wtns-*`), `FF-UB-*`, `128-JEV`, `Custody V02`
2. **Prospective Qualification Isolation:** Reserve a separate fresh set of external documents (`N >= 6` distinct families) unopened and unviewed for future post-`GEN-00` `PROSPECTIVE_QUAL_FROZEN`. Never mix `GEN-00` Tier 2 diagnostic documents with future qualification documents.

---

## 2. Stratified 6-Family Composition (`60` Queries)
| Family Slot | Axis Focus | Queries | Adjudication Target |
| :--- | :--- | :---: | :--- |
| `gf_fam_01_lex_surface` | `G1` natural paraphrase & compound/acronym | `10` | Minimal witness spans (`0/1/2` grade) |
| `gf_fam_02_relational` | `G2` subject/object role & negation scope | `10` | Structural polarity + minimal witness spans |
| `gf_fam_03_multi_hop` | `G3` cross-section natural composition | `10` | Complete alternative witness sets $\mathcal{A}(q)$ |
| `gf_fam_04_homograph` | `G4` cross-domain natural ambiguity | `10` | Sense-disambiguated spans + domain foils |
| `gf_fam_05_noisy_long` | `G5` dense multi-section realistic manual | `10` | Feasible witness set under `1,500`-tok budget |
| `gf_fam_06_temporal_insuff` | `G6` + `A2` real revision history & insufficient cases | `10` | Active vs superseded spans + `outcome_insufficient` flag |

---

## 3. Blinded Two-Annotator Workflow
1. Freeze candidate retrieval menus across arms (`QPS_V201_NAKED`, `BM25F_FULL`, `BM25_SINGLE_FIELD`) into anonymized pooled judgment candidates (`pool_item_hash`, stripped of arm name and rank!).
2. **Annotator A** and **Annotator B** independently fill `annotator_a_spans`, `annotator_b_spans`, `grade_0_1_2`, `outcome_insufficient`, and `ambiguous_flag` in `results/tier2_gf_adjudication_pack_v02.json`.
3. Compute inter-annotator agreement (`Cohen's kappa` on relevance & insufficiency; `span_iou` on character/byte spans). Target: $\kappa \ge 0.70$, mean span IoU $\ge 0.75$.
4. Third adjudicator resolves ties into `adjudicator_final_spans`; unjudged gaps (if any remain at scoring time) MUST report pessimistic (`unjudged = 0`) and optimistic (`unjudged = 2`) bounds per `GEN_00_ACCEPTANCE_AND_STATISTICAL_PLAN.md` §3.4.
