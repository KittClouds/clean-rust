# Factorized Reader Architecture

## Frozen input contract

Each candidate pair uses the exact cached V03 feature tensor `[candidate, 5, 4096]`: two operand-span vectors and pre/mid/post context vectors. The OOF training features retain the original five family-held-out R4 folds and their fold-only normalization. No backbone extraction, menu regeneration, or R4 fit occurred.

## Reader roster

- **E0 — factorized independent:** role-specific operand evidence scores each ordered direction. Their log-sum-exp selects the unordered pair; the two independent direction scores provide the conditional orientation. No learned joint interaction.
- **E1 — factorized relational:** E0 evidence plus a symmetric joint-pair MLP for pair selection; a two-logit unconstrained orientation head.
- **E2 — antisymmetric relational:** E1 pair-selection path; orientation margin is the independent role-score difference plus `g(a,b,x) - g(b,a,x)`, with direction logits `[A,-A]`. Reversal is exactly antisymmetric under candidate exchange.
- **E3 — family-coherent:** E2 plus fixed-weight 0.10 Jensen–Shannon consistency loss for source-construction mappings among legal TRAIN siblings and only candidate outcomes present in both menus.

## Matched training

All arms use the same 552 TRAIN rows from 192 families, two registered seeds, five-fold OOF features, 512 updates, AdamW (`lr=3e-4`, `weight_decay=0.01`), gradient norm cap 1.0, and identical 32-row family batches within each seed. Each batch includes seven complete four-row families and four unresolved singleton rows. The unresolved mix averages the original 2:1 NO_OBSERVATION:REPEATED_ID composition over each three-update cycle. Role-deletion cases remain CONFIRM-only.

Trainable parameters: E0 163,931; E1 164,990; E2/E3 164,973. Maximum difference is 0.64%, inside the 5% contract.

E3 accumulated 10,752 mapped family edges per seed and 53,352 / 53,700 mapped class cells. Final consistency losses were 0.00070 / 0.00036. E3 changed no hard prediction versus E2 on either opened evaluation split.

## Interpretation boundary

The decomposition is a tested reader interface, not a demonstrated portable computational organ. The result is about cached frozen-feature binding on synthetic V04 development cases. It does not qualify real language or grant operational authority.
