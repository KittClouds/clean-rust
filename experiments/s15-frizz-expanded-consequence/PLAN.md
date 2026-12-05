# Expanded-bank fresh consequence acquisition

This is not Phase6C continuation. Parent v03 release/replay and corrected
handoff bind the immutable expanded bank. Portable runtime bootstrap supplies
all training batches, masking hidden canonical teacher fields. No protected
evaluation. No old core-bank caches treated as expanded observations.

## Preparation before model forward

Verify all v03 artifacts, portable TRAIN/DEV joins and target applicability.
Use only public model_inputs as inference inputs. Preserve all current menu
candidates and future operators separately. Tokenize full supplied input_text
exactly once (no duplicate structured serialization), no truncation. Census all
97,800 text views. Tokenizer audit precedes Qwen forward. Long-text extraction
must pass one longest TRAIN text and paired-padding controls before population
cache; observed runtime/memory determines safe microbatch, never semantic cap.
Pin Qwen Base revision dc7cdfe2ee4154fa7e30f5b51ca41bfa40174e68,
BF16 frozen weights. New ABI is contextual final-depth token-span means for
observable world items, candidate/goal and global summaries. It is not the old
E representation; that is historical reference only. Fact-item tokens retain
all complete-slot, schedule, gate, policy, future-action information. No target
certificates, hidden truth, stage labels, roots or family IDs enter features.
TRAIN-only normalization/projection fitting. Atom/output pooling spans are
source-traced from reversible text; unknown spans abort instead of fallback.

## Executable target map

Operator effects: effects_add/remove. Actual next-tick effect labels:
actual_facts_added/removed, including scheduled expiry/activation. State changes
are actual STATE predicate changes, a derived view rather than an extra native
bank field. Goal facts gained/lost: goal_added/removed (single goal fact).
Native progress target is boolean goal_progressing, not a continuous score.
A separate derived score initial remaining_distance minus successor distance
is eligible only when both exact distances exist; label it DERIVED explicitly.
Distance: remaining_distance; costs: remaining_environment_cost and
remaining_policy_cost separately. dead_end refers to environment unreachable
distance; policy null can mean policy-unreachable while environment continues.
Terminal is derived distance==0, not dead-end. optimal is set membership;
selected target only the loader singleton mask. Illegal/no successor is NOT
APPLICABLE; fully observable known empty effect is ZERO_CHANGE; hidden masked
teacher is UNKNOWN/UNAVAILABLE. Null numeric targets never become numeric zero.
WAIT operator is no-op, but actual next-tick scheduled effects can be nonzero.

## Bounded learnability and main program (freeze final fit doses after census)

Baseline A: linear and tiny MLP heads on frozen candidate + global + goal state.
Baseline B: unary candidate-independent 128→64 MLP on same qualified inputs;
no candidate-candidate interaction. C: one cross-attention block, width128,
four heads. Main: two cross-attention blocks with compact FFN256, candidate
query, separately conditioned goal query, typed observable relation embeddings.
All share the same qualified cache and effect output universe derived ONLY
from observable inputs. One predicted add/remove value per query fact with
masked exact-set metrics (no labels fed into query construction).

Separate effect, progress, distance, cost, reachability heads. Distance and cost
each get direct regression and discrete ordinal/classification readouts, not
post-hoc winner selection. Target ranges and bins come from TRAIN census;
DEV ranges 1–3/4–6/longer with support limits preserved. Report each field and
stage, no composite score. Rehearsal curriculum: effects → plus progress →
plus distance/cost → ordering → mixed. Mixed schedule as matched-dose control
if runtime permits. Root losses normalized; family uniform within stage; both
semantic siblings and renderings grouped, no candidate-rich root domination.

Unary utility learns consequence order only after consequence acquisition;
no initial selected-ID training, no pairwise/setwise mechanism. Preserve
legality via deterministic public clause/status composition and public
permission on all downstream paths; UNKNOWN retained, never gold repaired.
Gold selected type restrictions are diagnostic, unrestricted menu primary.

Counterfactual family comparisons join action identities (not array position)
and changed/unchanged teacher fields; no false one-atom assumption. Test effect
changes, progress flips, distance/cost direction and unaffected stability.
No add/remove overlap, static WAIT operator no-op, timed WAIT actual effects
separately. Use seed-family clustered supports and stages/integration separate.

Oracle substitution uses one fixed TRAIN-fit consequence-to-unary-utility
decoder, swapping predicted fields for teacher fields only as diagnostics:
effects; progress; distance/cost; effects+progress; effects+distance/cost; all.
Same legality handling across paths. Selected singleton, optimal membership,
MRR and WAIT-vs-progress retain separate denominators; no empty-optimal hits.
Reverse ablation zeros/corrupts one learned field, with fixed decoder and no
refits, ONLY if operationally useful. Comparison readiness is a response
vector: same-type consequence separability, ordering across unseen families,
WAIT-versus-progress and counterfactual correctness; no aggregate promotion.

Fit repairs may increase TRAIN dose or improve masking/loss balance, versioned
with TRAIN evidence. No unbounded architecture search, no silently overwritten
failed run. Seal only after all requested metrics, hashes and independent
fresh-process replay; preparation/cache qualification is not completed science.
