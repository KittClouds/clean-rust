# CHIASMA BCI-01 · Contract Specification V01

**Status:** Frozen preparation contract; native implementation has not begun. Scientific qualification remains HOLD.

## Semantic model

An admitted finite model contains a world set `X`, a verdict function `g`, and total deterministic operations `a`. Each operation has a successor `T_a` and modeled receipt `R_a`. A feasible cell `H` advances as:

`P_(a,r)(H) = { T_a(x) | x in H and R_a(x) = r }`.

The exact reference retains `H` as a finite set. The Explicit Eye candidate may use a compiled state encoding `q(H)` only after an independent checker establishes both readout parity and transition parity for every declared cell and transition.

## Preservation levels

1. **Sound enclosure:** no feasible world is excluded.
2. **Present verdict:** the required current verdict is exact.
3. **Continuation language:** every admitted future operation/receipt word has the same feasibility and verdict result.

An enclosure or present-answer representation cannot be labeled an autonomous continuing observer without the third property or an independently checked continuation congruence.

## Output and error states

- `ESTABLISHED`: required verdict follows from admitted information.
- `UNKNOWN`: the contract's possible-output set is not a singleton.
- `INVALID`: a well-formed modeled receipt leaves an empty cell.
- `UNSUPPORTED`: no admitted body covers the requested contract.
- `NEEDS_ACQUISITION`: a certified missing distinction can be discharged by a lawful observation.
- `REJECTED`: malformed input or invalid proof; state remains unchanged.
- `RESOURCE_LIMIT`: execution stopped at an admitted resource gate.

Malformed or unauthorized receipts are not modeled contradictions. The empty cell is not a rank-zero symbolic point.

## Body boundaries

- **Explicit Eye:** exact finite worlds, total deterministic operations, modeled receipts, complete output-set readout, empty cells, noninjective transitions, continuation quotient, compatible-cover negative control, Ocular Hull, seams and acquisition obstruction witnesses.
- **Symbolic Eye:** optional exact GF(3) affine cosets; affine maps; scalar linear pre-state receipts; linear readouts; explicit empty state. No nonlinear or disconnected set may be silently accepted as one affine coset.
- **Geometric Eye:** optional bounded rational 2D polyhedral components/unions; exact support and Farkas proofs; single-step affine receipt pullback, including singular maps. No floating-point fallback or arbitrary indefinite transport claim.

## Proof and identity binding

A compiled body and proof packet bind model/revision, canonical task, operation/receipt semantics, available observation menu, initialization, representation/certificate type, source generation/dependencies, arithmetic model and checked limits. A content hash establishes local identity only; it does not authenticate external authority.

The checker is separate from candidate generation. It validates every finite readout/transition, symbolic matrix identity, geometric primal/dual/Farkas witness, component coverage, corruption control, and persistence binding before admission.

## Execution boundary

Runtime receives only the declared problem, lawful initialization readouts, verified body, and modeled receipt sequence. It never receives hidden worlds or the exact evaluator's expected answer. Exact-reference fallback must be labeled and counted. Production receipts, real information, model training, CUDA, integration and later BCI responsibilities are out of scope.
