# Phase B leakage and shortcut audit

## Measured checks

- Model-facing rows are raw English strings only: 3,200 TRAIN and 640 DEV documents. Generator metadata, semantic IDs, labels, candidate lists, and world seeds are held in separate non-model files.
- Exact duplicate input strings across the 3,840 open documents: **0**.
- Proper-name or alias string overlap between TRAIN and DEV: **0**.
- Construction-ID overlap between TRAIN and DEV: **0**.
- Coarse mention-normalized surface-skeleton overlap between TRAIN and DEV: **0 for each of B1–B8** after the pre-freeze B6 correction. This heuristic is not proof of semantic construction independence.
- B4 subject/object position is balanced by split and rendering: TRAIN has 200 subject-first variant-0 and 200 object-first variant-1 documents; DEV has 40 and 40, respectively. Counterfactual direction reversals retain the assigned rendering.
- Counterfactual siblings and both renderings are colocated within a split and share the same pair identity in the separate control index.
- The pinned Phase A tokenizer JSON was used for a CPU-only token-length audit; no model weights or forward execution were involved. Maximum encoded lengths: TRAIN 64 tokens, DEV 59 tokens, below the 2,048-token Phase A bound.

## Label balance and known shortcut risks

- B6 deliberately rotates four condition classes evenly across pairs. Its aggregate TRAIN event labels are `asserted=150`, `possible=100`, `hypothetical=100`, `uncertain=50`; polarity is `affirmed=200`, `negated=150`, `unknown=50` across 400 rendered documents. DEV has the corresponding 80-document distribution `30/20/20/10` by modality and `40/30/10` by polarity. Therefore uncertainty/unknown remains the minority label (12.5%); scores must be reported by label and family, not only micro-averaged.
- B3 unresolved identity is explicitly expressed in text and matched against a resolved sibling. B7 temporal replacement uses paired first-report/correction statements. These are controlled synthetic cues and may be easier than natural discourse.
- Names and vocabulary are drawn from finite split-specific lists. This prevents exact name leakage but does not establish broad lexical generalization. TRAIN and DEV constructions are disjoint by curated IDs and the audit heuristic; both remain authored synthetic language.
- B8 mixes identity, attribution, polarity, and location within one document, but the current corpus has a narrow set of predicates and event frames. It does not test unrestricted semantic composition.
- The lexical/formatting audit is limited to exact duplicates, split vocabulary/template overlap, one relation-role position balance, token lengths, and per-label counts. No pretrained or learned model was run, and these checks do not establish that every generated label is semantically correct.

## Disposition

Leakage/shortcut audit status: **OPEN TRAIN/DEV STRUCTURAL CHECKS PASS; SEMANTIC GOLD REVIEW HAS UNRESOLVED SAMPLE DISAGREEMENTS; QUAL NOT GENERATED**. The 64-item blind DEV review found at least one comparison difference on all 64 items; this is not an adjudicated claim that generated gold is wrong, but it prevents accepting the gold as validated. Do not treat this as a frozen Phase B qualification corpus until the annotation policy and sample differences are adjudicated, confirmed defects are repaired or quarantined, and custody requirements are satisfied.
