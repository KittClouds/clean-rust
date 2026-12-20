# SSA-CB-01 v03 owner-review refinements

**Status:** prospective addendum; not activation, training authorization, or
evaluation authorization. The v03 proposal remains byte-preserved.

This addendum records the two requested pre-freeze refinements. It does not
change the primary effect threshold, family-breadth threshold, seeds, training
dose, adaptation package, resource limits, or promotion boundary.

## Evaluation-name independence

The 24 primary construction-family clusters must use individually unique
evaluation entity names across families. A name pair is reused across the
eight worlds within its own family as planned, but neither individual name may
appear in another family. The same no-cross-family-name-reuse rule applies
across evaluation strata. Chief must verify name identity after normalization,
not only surface spelling.

If the independently authored population cannot meet this condition, it must
not silently proceed under the family-only bootstrap. Chief must instead
prospectively register a dependence-aware analysis for the actual crossed
family/name design before any model fitting or prediction commitment.

## Exact 64-token contract

For the exact frozen tokenizer, model prefix, and input assembly used by the
resource benchmark, every final TRAIN and evaluation rendering must tokenize
to at most 64 tokens. Truncation is disabled. A row over the cap is a freeze
failure; it may not be clipped, dropped, shortened, or silently rewritten.

TRAIN preparation records the full token-length histogram, minimum, maximum,
row count, tokenizer/model hashes, and `silent_truncation=false`. Chief's
separate evaluation-freeze audit records the same for every evaluation
stratum. The fit worker reads TRAIN only; evaluation token auditing belongs to
the independent custodian and does not provide evaluation text to the worker.

Any tokenizer, prefix, model, precision, sequence-cap, or padding change
invalidates the resource estimate and requires a new training-only benchmark
and prospective review.

## Freeze gate

The evaluation freeze must bind the normalized name registry, construction
family taxonomy, world/name assignment, references, token audit, scorer,
analysis code, and all manifest hashes before fitting. Prediction outputs for
both arms and both seeds must be fully committed and hash-verified before the
scorer opens reference targets. No inference, training, or evaluation was
performed while preparing this addendum.
