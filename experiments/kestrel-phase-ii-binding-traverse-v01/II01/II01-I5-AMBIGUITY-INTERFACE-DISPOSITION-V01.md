# KESTREL II01 — I5 Ambiguity Interface Disposition

**Date:** 2026-12-03  
**Run:** `II01-I5-DOWNSTREAM-64-ATTEMPT-003`  
**Disposition:** Retain I4 as the identity reference; the tested independent-rank downstream interface is not supported. Continue only with a bounded joint-hypothesis interface question if the expedition remains authorized.

## Scope and integrity

The I5 downstream comparison used the locked continuity panel: 16 roots, 64 documents, eight families, and three repeated seeds (101, 202, 303). Rank 1 reused the committed I4 predictions. The inference worker scored 64 documents per seed, verified candidate-score and pair-logit identity on all 64 per seed, and wrote 178 rank-2-to-4 alternative predictions. It used no encoder forwards, optimizer updates, target labels, threshold changes, or prediction repairs. The target scorer used the accepted R13 v02 scoring functions only after the prediction manifest and scoring contract were committed.

The first inference attempt reached the end of all seed loops and then failed during manifest assembly (`per_seed` name error). Its committed predictions were preserved and the manifest was reconstructed read-only from their hashes and rows. The first scoring attempt stopped before target rows were parsed because the scoring contract omitted the root list. That failed attempt is preserved; scoring contract V02 binds roots to the hash-verified V07 panel lock, with no change to data or scoring rules.

## Parent evidence: I4 and the local atlas

On the full, previously exposed 640-document DEV panel, I4 improved pairwise coreference over I0 by a mean seed-averaged **+0.01089 F1** (5,000-draw root-cluster bootstrap over 160 roots; 95% interval **[+0.00331, +0.01934]**). Directed-relation F1 changed **+0.00309** [ +0.00033, +0.00644 ]. Complete-record F1 changed **−0.000051** [ −0.000106, −0.000015 ]; complete-document exact remained **0** for all seeds. This supports retaining I4's better-partitioning mechanism without claiming downstream completion.

The separate 640-document local ambiguity atlas found that K=4 retained more gold-compatible projected partitions than K=1, but the increase in strict document inclusion was small: 461/494→463/494 (seed 101), 403/488→411/488 (202), and 380/466→383/466 (303). The paired root-bootstrap K4−K1 change was **+0.00811** [ +0.00355, +0.01368 ] across 141 eligible roots. These are exposed-DEV diagnostics; candidate scores are not calibrated probabilities.

## I5 downstream findings

| Seed | Rank-1 complete records (TP/FP/FN; F1) | Rank-1 pairwise coref F1 | Rank-2/3/4 documents | Rank-2/3/4 pairwise coref F1 (matched rank-1 F1 in parentheses) | Exact documents, every rank |
|---|---:|---:|---:|---:|---:|
| 101 | 2/91/118; .0188 | .9176 | 33 / 17 / 17 | .508 (.918) / .682 (.949) / .286 (.949) | 0/64 |
| 202 | 0/95/120; .0000 | .8148 | 29 / 13 / 13 | .492 (.825) / .565 (.800) / .256 (.800) | 0/64 |
| 303 | 0/95/120; .0000 | .8493 | 26 / 15 / 15 | .408 (.886) / .651 (.852) / .194 (.852) | 0/64 |

The matched rank-1 figures in parentheses restrict rank 1 to the same documents where that alternative rank exists. Every lower rank reduced pairwise coreference F1 on each such matched subset. Alternative ranks also increased false-record burden on those subsets. They recovered **no exact record beyond rank 1** in any seed. A gold-informed best-of-ranks-1–4 ceiling selected rank 1 for all 64 documents in seed 101, 62/64 in 202, and 63/64 in 303; it did not improve complete-record TP, F1, or exact-document count. This ceiling is not an executable selector.

All three seeds had **0/64 complete documents** at rank 1 and at every retained alternative. Symmetric and reciprocal relation recovery and event recovery were zero on this small panel. Rank alternatives were available for 88/192 seed-document instances at rank 2, 45/192 at rank 3, and 45/192 at rank 4 (178 alternatives total). Availability was concentrated in B2, B3, B5, B7 and B8; there were no alternatives in B4 or B6 on this panel. Seed runs are repeated evaluations, not independent samples.

The 5,000-draw paired root bootstrap of the label-informed ceiling minus rank 1 was zero for complete-record F1 and complete-document exact. Pairwise coreference had mean delta **+0.00915**, interval **[0, +0.02745]**. The degenerate record intervals reflect no recovered exact record in this panel; they are not a population guarantee.

Rank-1 family anatomy is uneven. Pairwise coreference F1 by family for seeds 101/202/303 was: B1 **0/0/0**, B2 **1.000/.667/.667**, B3 **.706/.700/.625**, B4 **0/0/0**, B5 **.833/0/0**, B6 **0/0/0**, B7 **1.000/1.000/1.000**, and B8 **1.000/.889/.941**. The only exact-record true positives in the continuity panel were two B7 records under seed 101; all other family-seed cells had zero. The 64-document panel is small (eight documents per family per seed) and these family figures are descriptive, not independent family qualification.

## Scientific interpretation and route

**Supported:** I4's identity partition intervention is worth retaining: on the full DEV panel it improved coreference and reduced false merges, with a small directed-relation gain.

**Not supported:** Treating each lower-ranked whole-document partition as a standalone downstream execution is not a useful ambiguity interface in this panel. The local gold-compatible alternatives did not translate into additional exact semantic records; pairwise identity consistency degraded, and full-document exactness stayed at zero. This does not show that all joint or uncertainty-preserving interfaces will fail.

**Next smallest decision:** If II01 continues, compare one frozen, label-blind joint-hypothesis representation against the I4 rank-1 reference. It should preserve the local alternatives without independently committing every alternative to a full document partition. First require a source-level interface specification and a non-label leakage/equivalence check; then score a small, predeclared development panel with rank-1 preservation, coreference, relation candidates, false-record burden and complete records as separate outcomes. No new fitting or broader population is authorized by this disposition alone.

The ordered-binding route is not selected yet: relation and record performance remain weak, but I5 does not isolate role binding from identity partitioning and downstream candidate acquisition. No canonical promotion, protected/QUAL contact, backbone change, or production integration is authorized.

## Evidence pointers

- Full-panel I4 comparison: `D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\scores\II01-I4-DOWNSTREAM-COMPARISON-V03.json` — SHA-256 `067d5e360c4a860a3675383931b0ac65593ae80c50547087e94411a57762686c`.
- I5 local ambiguity atlas: `D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\scores\II01-I5-AMBIGUITY-PRESERVATION-ATLAS-V01.json` — SHA-256 `0e91f9a02c26d3b8142c1444a898007cee671fbcf8ab1bd99b33a7af6ea8d687`.
- I5 downstream predictions manifest: `D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\predictions\I5\downstream-64\attempt-003\II01-I5-DOWNSTREAM-MANIFEST.json` — SHA-256 `1f9ac72a57e409dfaee0b37e20de4eed88159bea739401abb588dc4129b05305`.
- I5 downstream score: `D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\scores\II01-I5-DOWNSTREAM-COMPARISON-V02.json` — SHA-256 `2f34729db809b46cea2e19465c14917ce7bfc807b3a9ac023af12247cfde91a5`.
- Frozen scoring contract: `II01-I5-DOWNSTREAM-SCORING-CONTRACT-V02.json`; preserved first scoring failure: `II01-I5-DOWNSTREAM-SCORING-ATTEMPT-R01-FAILED.json`.
- Preserved post-loop inference failure: `II01-I5-DOWNSTREAM-ATTEMPT-R06-PARTIAL-MANIFEST.json`. Inference runner, R06 receipt, all per-seed alternative outputs, contracts and this report are enumerated in `II01-I5-HANDOFF-SHA256-MANIFEST-V01.json`.

The three seed prediction JSONLs and all label-bearing data remain in their existing local custody. No Library write route was exposed in this session; the dry-run registration script is provided separately and no registration is claimed.
