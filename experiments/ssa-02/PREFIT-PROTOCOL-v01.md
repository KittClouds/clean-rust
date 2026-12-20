# SSA-02 matched development protocol proposal

This file is a prospective proposal, not training authorization. Chief semantic
review and exact executable/data binding must precede any model contact.

## Primary comparison

R1: whole-constituent pooled flat structured head, corrected full supervision.
R2: the same head parameters and labels, with separately localized node pooling.
Both emit content, operators, source/knowledge/time coordinates, AND membership,
operator attachments, root choice, evidence, and explicit unresolved outcomes.
The same declared public reference clock is included in both encoded inputs.
Neither gets action labels, operational state, answer-bearing metadata or grammar
recognition to decide which assertion may enter the learned interface.

Both have the same dense 12-node capacity per learned constituent, 16 constituent
boundary capacity, maximum192 tokens including public clock context, one evidence
interval per node and character-offset residuals[-8,+8]. These are readout limits,
not a statement that every graph allowed by the generic ABI is learnable. Targets
outside capacity are refused before fitting; inference overflow remains visible
and counts as missed recoverable meaning where applicable. No cap is relaxed for
the factored arm alone. Generic graph caps remain separately validated.

## Matched conditions

- Pinned frozen LFM2.5-Encoder-230M via verified MLM wrapper `.lfm2` loading.
- CPU fp32/eager, four threads, deterministic algorithms, frozen token cache.
- Seeds101 and211; exactly identical initialization tensors per seed across arms.
- 16 epochs, batch1, identical seeded TRAIN-fit order and total token exposure.
- AdamW lr.001, weight_decay.01, gradient clipping1; no backbone/adapter updates.
- Individually mean-reduced semantic task losses, with task numerators and
  denominators recorded independently. Padding/NOT_APPLICABLE targets are masked.
- Equal contrast exposure/weight.1: content-preserving operator changes and
  operator-preserving content changes, plus polarity and scope contrasts.
  Content cosine margin.25 is fixed prospectively. No fresh qualification tuning.
- Full raw prediction files at the fixed final dose; checks every four epochs
  diagnose adequacy only, not opportunistic stopping or extra training.

Selected executable implementations will be hash-bound with a create-only run
manifest, the accepted graph/scorer/registry dependencies, reviewed development
target manifest, frozen backbone/tokenizer/loading code, runtime versions, and
Chief approval. Failed attempts and receipts are retained, never rehabilitated.

## Analysis and selection

Primary architectural evidence is R2 minus R1 on exactly the same targets and
exposure, reported across both seeds and by family. First report R1 fit and held
validation noncurrent/goal slices separately, then R2's incremental change.
Any comparison to SSA-01 uses a faithful common semantic fragment on newly
authorized inputs, or stays historical context; changed ABI/data means raw prior
scores are not a controlled estimate of a supervision-only effect.

Select by complete-graph fidelity, acquisition coverage, incorrect current
assignments and false promotions, not component labels or conditional precision
alone. Report full evidence/constituent accounting, unresolved/invalid counts,
time/epistemic/source confusions and strict paired changes/invariances. Families,
not dependent paraphrase rows, are the uncertainty/resampling unit.

No adapter is planned. It would require a functioning factored interface and a
specific remaining representation bottleneck, not merely a better training score.
If corrected-data R1 matches/beats R2, retain R1 and report the factorization
hypothesis as unearned. If both fail fresh language, preserve that negative result.

## Qualification and authority

Original 540 cases remain development-only. Chief owns independent authoring,
adjudication and staged custody. Freeze selected producer and scorer before fresh
inputs; commit original raw outputs before references; use only the authorized
integrity replay. SSA-01's closed population and exhausted allowance are not reused.
Oracle/predicted BANK probes are diagnostic conditional proposals, never action
execution or a learned truth certificate. Unknown is not false; goals/history/
reports are not current facts. All historical seals remain unchanged.
