# BANK-08 Stage 08A Contract v01 — Exact Developmental Algebra

**Status:** frozen for the initial reference-kernel implementation. Developmental instrument only.

## Scientific claim

With a uniform prior over noiseless linear Boolean rules `f_c(x) = c · x mod 2`, support observations constrain the latent coefficient vector `c` by a system of linear equations over GF(2). If the support matrix has rank `r` in dimension `d`, exactly `2^(d-r)` rules remain compatible. A query is identifiable exactly when its input lies in the support row span. Otherwise its two outputs are equally represented among the compatible rules.

For queries sampled uniformly from all `2^d` inputs, including zero, optimal expected accuracy is:

```text
0.5 + 0.5 * 2^(r-d)
```

The evaluator must report information rank separately from support count. Equal numbers of experiences can imply different attainable accuracy.

## Reference world

The canonical 08A fixture uses `d=8`, `m=16` support experiences, and rank `r=4`. Thus 16 latent rules remain compatible and the exact attainable expected accuracy is `0.53125` (53.125%) for a uniform query population including zero.

The fixture also contains a public-twin pair. The two latent rules differ by a nullspace vector `z`: every support input has `x · z = 0`, while the declared probe query has `q · z = 1`. Therefore the worlds have identical public support histories but opposite truth on that probe. This is an identifiability counterexample, not a model failure.

An acquisition witness appends an allowed example and records the before/after rank, compatible-rule counts, and query prediction set. Revealing the twin-discriminating query must make that query identifiable while leaving other null directions unresolved where appropriate.

## Information boundary

- Public input: dimension, support input/output pairs, and query input.
- Evaluator-only: latent rule coefficient(s), twin relation, and exact compatible-rule set/counts.
- Reference output: compatible output counts, identifiability, and exact acquisition witness.
- No latent coefficient, seed, row identifier, or evaluator witness is part of the public input surface.

The stage kernel uses a shared public history for a twin pair rather than duplicating public records with accidental differences. A future data format must hash/compare its actual serialized public surfaces.

## Scope and limits

- Dimensions are `1..=63` for the `u64` bit-vector representation.
- Exact hypothesis enumeration is a test oracle only for small dimensions; production counts use GF(2) elimination.
- Uniform coefficient and query priors are explicit assumptions, not universal learning assumptions.
- This algebra does not specify an update architecture, optimizer, state representation, or learning algorithm.
- No corpus scale, natural-language interpretation, noise model, or operational domain is qualified here.

## Acceptance checks

1. Rank-based compatible-rule count equals exhaustive enumeration on small systems.
2. Rank-4-of-8 fixture yields 16 compatible rules and 53.125% exact attainable accuracy.
3. Twin public histories are identical, support outputs agree, and the probe truth differs.
4. Before acquisition the probe has a 50/50 posterior; after its support observation it is determined.
5. Inconsistent or out-of-range systems fail closed.
6. Tests remain deterministic and do not read BANK-01–07 corpora or protected evaluation artifacts.
