# KESTREL IA02–IA04 Scientist Handoff

**Campaign:** `kestrel-phase-i-perception-slope-v01`  
**Status:** authorized developmental comparison completed; no qualification or promotion.  
**Substrate:** UltraBERT frozen at `f821af159246ab4ac84669d42533281366bc55ab`.

## What the evidence says

IA01's tested partial-overlap sampling recipe did not improve exact typed-span F1: uniform averaged 0.5650, overlap 0.5531, paired change −0.0119 (root-cluster 95% interval −0.0175 to −0.0067). IA02 recovered the key mechanism evidence: all 360 gold spans were enumerated in its 64-document anatomy panel; exact-boundary type accuracy was 337/360; local rank-1 was 340/360, while full-menu top-10 coverage was 275/360 for the max-margin score. Saved IA01 candidate logits were unavailable, limiting attribution of the many final-output misses.

IA03 then compared three-seed frozen-feature heads on 640 DEV documents. P1 weighted marginal existence did not beat P0 on mean exact typed F1 (0.5618 versus 0.5650). P2 factorized existence/type raised existence AP (0.6566 versus 0.6313) and local boundary rank, but mean exact typed F1 stayed 0.5643. Coreference B³ was strong but seed-variable. Directed relation F1 remained 0.0512, symmetric and reciprocal F1 were zero, event F1 0.0066, and complete-record F1 0.0024; no strict counterfactual roots completed. P0 exactly reproduced all three historical prediction locks. No random-weight or from-scratch substrate attribution was performed.

IA04 selected Route A and trained a 17,345-parameter candidate verifier for 600 updates under each of three P2-matched seeds (1,800 updates total). It used the existing final-layer cache, with zero encoder forwards or backbone updates. Compared with same-seed P2, candidate AP and top-10 coverage improved in all seeds; native exact typed mention F1 rose from 0.5643 to 0.6053 mean, and directed relation F1 from 0.0512 to 0.0843. These are promising developmental effects on a previously inspected DEV panel. Coreference pairwise results were mixed; complete-record F1 remained only 0.0057, symmetric/reciprocal relation F1 remained zero, and strict four-variant root exactness remained 0/160 per seed. Unresolved participants were recovered in only 1/40 cases for one seed and 0/40 for the other two.

## Mechanisms and tradeoffs

The V1 operator uses the frozen P2 256D span representation, its existence/type scores, width, and label-blind same-start/same-end score contrasts. It improves full-menu candidate ranking and native mention extraction, but costs more per inference: 358.6–420.9 seconds for 640 DEV documents in the measured runs, with p95 per-document times of roughly 1.7–2.1 seconds. Peak measured CUDA allocation was about 58 MB; host peak RAM was not instrumented. The added verifier fit itself took about 25 seconds total, plus about 414 seconds of cached-feature precomputation. No gold-upstream measurement was included in the frozen IA04 V2 protocol, so the native results cannot yet distinguish missing mentions from downstream decoder weakness.

Retain P0 as the historical continuity baseline, P2 for its existence/coreference tradeoff, and IA04 V1 as the strongest current mention/candidate-development alternative. P1 remains a useful negative comparison. None is a qualified callable semantic extractor. No advantage over a cheap exact parser or matched random/from-scratch substrate is established; new-grammar transfer remains untested.

## Preservation, limitations and next decision

All failures and tooling corrections are preserved, including the IA04 V01 parameter-count abort and two pre-DEV inference smoke/loading failures. The corrected V02 contract and V03 inference passed synthetic checks before DEV contact; all three predictions were committed before scoring. Comparison V02 corrects baseline score-file hashes. Comparison V03 additionally corrects the stale panel description from 360 to 3,620 gold mentions per 640-document seed evaluation, matching every seed record; neither correction changes metrics, labels, or prediction locks. This pass did not independently compare the earlier 363-entry manifest against a trusted prior copy or replay checkpoints. All outputs remain developmental; the protected and QUAL populations stayed closed. Library registration is pending because this session has no authorized Worker write route.

The smallest next scientific decision is to run a separately frozen native-versus-gold-upstream diagnostic for matched P2 and IA04 V1 on the authorized DEV panel. If gold-upstream performance is strong, target the perception-to-downstream interface; if it remains weak, target relation/event representation or decoding. Do not infer from the present native scores alone. Keep any follow-up developmental and preserve the original prediction locks. The 500-update remainder is intentionally unspent until that localization justifies a specific training intervention.

Integrity scope: `IA02-IA04-SHA256-MANIFEST-V04.json` records newly calculated hashes for workspace and IA03/IA04 run files. This was not an independent comparison of every entry against a trusted prior copy, and checkpoints were not replayed.

Key records: `IA02/IA02-DEVELOPMENT-REPORT.md`; `IA03/IA03-PERCEPTION-CAPABILITY-ATLAS.md`; `IA03/IA03-PIPELINE-REINTEGRATION-REPORT.md`; `IA04/IA04-CAPABILITY-PRESERVATION-REPORT.md`; `IA04/IA04-REPRESENTATION-ACCESSIBILITY-REPORT.md`; `IA04/IA04-CANDIDATE-SELECTION-ATLAS-V02.json`; `IA04/IA04-RESULTS-AND-COMPARISON-V03.json`; `IA04/IA04-PANEL-METADATA-CORRECTION-V01.md`. Comparison V02 corrects baseline score-file hashes; V03 corrects panel-count metadata only. Metrics and predictions are unchanged.
