# KESTREL II01 — Identity and Decision Reconciliation

**Date:** 2026-12-03  
**Status:** Requested diagnostic handoff complete  
**Disposition:** No II02 intervention selected. Evidence is developmental and the DEV panel has been repeatedly exposed.

## Scope

This reconciliation answers the outstanding identity, oracle, partition, candidate-work, record-identity, and local-versus-global questions from the existing locked IA04/II01 predictions and already scored R13 DEV labels. It performed no model execution, training, encoder forward, prediction repair, or new population preparation. The three seeds are repeated evaluations over the same 640 documents (160 roots, eight families), not independent samples.

## N0 versus N1: identity opportunity on actual IA04 mentions

N0 is the locked IA04-V2 mention inventory and native partition. N1 keeps that exact occurrence inventory, aligns only unique exact UTF-8 byte spans, and substitutes gold identity only for occurrences resolved by both native and gold annotations. Missed and extra mentions and unresolved identity remain outside this eligible identity comparison. N1 is an oracle upper bound by construction, not a callable policy.

| Seed | Native mentions | Exact-span aligned | Eligible resolved occurrences | N0 pairwise TP / false merges / false splits; F1 | N0 exact partitions on eligible docs | N1 eligible-pair F1 |
|---|---:|---:|---:|---:|---:|---:|
| 101 | 2,227 | 1,853 | 1,803 | 349 / 19 / 33; .931 | 550/584 | 1.000 |
| 202 | 2,219 | 1,771 | 1,720 | 285 / 24 / 107; .813 | 494/590 | 1.000 |
| 303 | 2,177 | 1,780 | 1,729 | 277 / 16 / 87; .843 | 507/593 | 1.000 |

The root-cluster bootstrap of N1−N0 pairwise F1 was **+.1382** (95% percentile interval **[+.1079, +.1705]**, 5,000 resamples, 160 roots; seed effects averaged inside each draw). This establishes substantial identity repair opportunity on the already detected, aligned, resolved subset. It does not address the roughly half of gold mentions missing from the native inventory, and N1's perfect score is tautological for the eligible subset.

## G0 versus G1: identity under correct perception

G0 is IA05 D2 (gold mention boundaries and types, learned identity). G1 is D3 (the same gold mention/type input with gold resolved identity partition; unresolved handling remains separate). These are gold-upstream diagnostics, not native extraction credit.

| Seed | Pairwise identity F1 G0→G1 | Directed relation F1 G0→G1 | Exact records TP / FP / FN G0→G1 | Exact documents G0→G1 |
|---|---:|---:|---:|---:|
| 101 | .784→1.000 | .314→.709 | 59/1,147/1,141 → 88/852/1,112 | 20→21 / 640 |
| 202 | .608→1.000 | .266→.638 | 111/4,323/1,089 → 190/822/1,010 | 54→57 / 640 |
| 303 | .714→1.000 | .281→.667 | 139/2,932/1,061 → 214/966/986 | 57→59 / 640 |

Correcting identity under gold perception materially improves directed-relation and complete-record recovery, but does not complete the task: G1 still emits 822–966 false complete records per seed, and exact-document recovery remains 21–59/640. Identity is a real bottleneck, not the only one.

## I4: false merges, splits, tuples, and record changes

| Seed | False-merge pairs I0→I4 | False-split pairs I0→I4 | Pairwise coreference F1 I0→I4 | Tuple candidates I0→I4 | False complete records I0→I4 |
|---|---:|---:|---:|---:|---:|
| 101 | 19→9 | 33→35 | .9307→.9404 | 5,537→5,687 | 832→840 |
| 202 | 24→15 | 107→100 | .8131→.8355 | 7,533→7,542 | 913→937 |
| 303 | 16→10 | 87→91 | .8432→.8439 | 6,275→6,468 | 994→1,021 |

I4 reduced false merges in all seeds; false splits improved in seed 202 and increased slightly in 101 and 303. Predicate evaluations were 66,444→68,244, 90,396→90,504, and 75,300→77,616. Uncapped positive record candidates increased 838→846, 920→944, and 999→1,026; record-cap drops were zero. The measured I4 partition changes therefore increased tuple work by about 0.1–3.1%, not by a large combinatorial jump.

The accepted exact-record scorer found **zero newly correct and zero lost gold record IDs** under I4: complete-record TP remained 6, 7, and 5. False complete-record predictions increased by 8, 24, and 27. At the less demanding relation-base level, I4 added four directed matches in seed 202 and lost none: gold `r0001` in B8 document `0a129a7c1dd0c13c63fe` (`inside`, velvet chart in reed basket); `r0001` in B8 document `2af61813e44d2e6198e6` (same predicate/roles); `r0001` in B2 document `8b2e32d245f7c7bfa3e9` (`carry`, Demetrius Huxley Ingram / “he” as agent, iron seal as theme); and `r0001` in B8 document `c86ed8ffa4410bd0f3b5` (`inside`, wool packet in clay jar). They did not become exact complete records. Seed 101 added four B7 `operational` state-claim base instances across documents `0637d7c106e18dcc69f3` and `7831369fba79fb8598be`; each document has duplicate `r0000`/`r0001` claims with identical base signatures, so individual attribution within each pair is ambiguous. Seed 303 added no relation-base record. No relation-base matches were lost.

## Local versus global hypothesis coverage

The I5 K=4 menu increased gold-compatible local-component inclusion relative to K=1, while strict whole-document projected-partition inclusion moved only modestly:

| Seed | Local K1→K4 | Global documents K1→K4 |
|---|---:|---:|
| 101 | 317/325→325/325 | 461/494→463/494 |
| 202 | 261/282→281/282 | 403/488→411/488 |
| 303 | 253/264→263/264 | 380/466→383/466 |

The root-bootstrap global K4−K1 gain was +.00811 [+.00355, +.01368] over 141 eligible roots. On the continuity-panel downstream test, independently executing lower-ranked whole-document alternatives reduced pairwise coreference on every matched subset and recovered no additional exact record. Local alternatives therefore contain useful pieces, but this tested interface does not assemble them into a robust global decision.

## Decision boundary

The measurements now support three separate conclusions: (1) identity mistakes are recoverable on the native mention subset and matter under correct perception; (2) I4 improves pairwise identity, reduces merges, and exposes a small number of additional relation-base matches; (3) none of these identity gains produced a newly exact semantic record under the accepted complete-record scorer, while false-record burden rose modestly. N1 and G1 are diagnostic oracles. I5's whole-document alternative execution is not supported by its tested outcomes.

These results do **not** select a training intervention or II02 branch by themselves. II01's evidence remains developmental, and the primary residuals span identity coverage, record acquisition, attributes/evidence, and downstream decision consistency. A next branch should be chosen only after the science lead weighs these measured deltas against the II01 charter's route criteria. No training, promotion, protected/QUAL access, or production use is authorized here.

## Evidence and integrity

- N0/N1 and exact complete-record ID comparison: `II01-N0-N1-I4-RECORD-IDENTITY-DIAGNOSTIC-V01.json` (hash manifest records the SHA-256).
- Relation-base record transitions: `II01-I4-RELATION-RECORD-TRANSITIONS-V01.json` (hash manifest records the SHA-256).
- IA05 G0/G1 source scores: `D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\runs\IA05\scoring\D1-D3\IA05-D1-D3-SCORES.json`.
- Full-panel I4 metrics and tuple workload: `D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\scores\II01-I4-DOWNSTREAM-COMPARISON-V03.json`.
- I5 local/global atlas: `D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\scores\II01-I5-AMBIGUITY-PRESERVATION-ATLAS-V01.json`.
- I5 downstream comparison: `D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01\scores\II01-I5-DOWNSTREAM-COMPARISON-V02.json`.

All comparisons use previously exposed DEV. No protected or QUAL population was accessed. The current Library connector is read-only in this session; artifact registration is pending through the approved Worker route, with local hashes preserved.
