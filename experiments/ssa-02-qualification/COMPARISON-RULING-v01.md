# SSA-02 qualification comparison ruling v01

Status: RESOLVED UNDER THE ORIGINAL QUALIFICATION PLAN; NO FOUR-ARM EXPANSION.

## Procedure

The qualification plan calls for the selected factored implementation against
the corrected-supervision flat control, on identical cases and inference
settings, with each named arm run once. It does not authorize an expanded
four-arm seed comparison. The development-only selection is R2 against R1;
the qualification remains a two-arm comparison.

The original selection rule prioritizes complete-graph fidelity and considers
acquisition coverage, incorrect current assignments, and false promotions.
The replayed development results do not support a universal winner: R1 has
higher meaning coverage and fewer current-assignment errors/false promotions,
while R2 has higher strict complete-graph fidelity and evidence F1 in both
seeds. The rule's explicit fallback retains R1 only if corrected-data R1
matches or beats R2. R1 does not match R2 on strict graph fidelity, the primary
fidelity outcome (120/207 and 112/207 versus 144/207 and 146/207). The
factorized implementation therefore remains selected for qualification, with
the flat head retained as the registered control. This is a bounded selection,
not a claim that R2 dominates all measured outcomes.

## Frozen seed pair

Select the matched seed-211 pair. Among the two R2 development checkpoints,
R2-seed-211 improves strict graph exactness (146/207 versus 144/207) and
evidence F1 (.8010 versus .7678), while matching seed-101 on its false
promotions and incorrect-current count. Use R1-seed-211 as its same-seed flat
control. No validation result from the independent challenge may change this
choice.

| Arm | Checkpoint | SHA-256 | Bytes |
|---|---|---|---:|
| R1 flat control, seed 211 | `C:/phoenix-target-overgraph/ssa-02-20261011-v01/matched-development-v03/R1-seed-211/HEAD.pt` | `730422e4d58d5ab49914fb8005953a7ab4847b1983f8dc066f289e981fe1ecad` | 3,008,665 |
| R2 selected factored, seed 211 | `C:/phoenix-target-overgraph/ssa-02-20261011-v01/matched-development-v03/R2-seed-211/HEAD.pt` | `4b725733bb915079e9359d855f7c339d2bb42b067df6d53406700507b22dc749` | 3,008,665 |

## Evidence and limits

The ruling binds the original qualification plan
`SSA-02-CHIEF-QUALIFICATION-PLAN-V01` (SHA-256
`16188a211ab8121d136377ba9a329086c68469d50e9ef4fb52171417a6b57dae`), the
original matched-development protocol proposal, the development report v06,
and the independent replay v03 receipt/results. The replay verdict is PASS.

The qualification uses 50 families × 4 cases, with family as the resampling
unit, and exactly two arms: R1-seed-211 and R2-seed-211. It does not use a
fresh-data selection, threshold change, ensemble, retry, or model repair. The
known development limits remain material: conjunction exactness was 0/4 for
both heads, and unresolved-identity links had zero development target support.
Those limits are disclosed in the challenge stratification and final report.

This ruling does not authorize inference. Input contact remains blocked until
the complete inference closure and challenge package are independently frozen
and a separate exact-manifest input-only authorization is issued.
