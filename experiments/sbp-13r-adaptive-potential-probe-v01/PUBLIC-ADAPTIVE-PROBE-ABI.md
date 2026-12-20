# PUBLIC ADAPTIVE PROBE ABI (`FIREFLY XV-R · SBP-13R`)

## Learner Visible Interface
- Centered model: `f(x) = a * x0 + v^T [phi(W z + b) - phi(b)]`, `a = 1`, `d_z = 8`, `width = 16`, `float64`.
- Fixed anchor: `x0 = 1, z = 0` (`f == 1.0` when parameters are finite). All ordinary learning uses `x0 = 0`.
- Public batch / observation inputs: `(z, y)` bounded to `||z||_2 <= 2*sqrt(8)` identically across DEV and EVAL.
- Retained public support buffers (all charged to learner `16,384 B` persist / `32,768 B` peak):
  - `Stage R3/R4`: last `8` aging-task public `(z, y)` observations (`R4` validation & utility selection).
  - `Stage R5`: final `32` public `A`-support observations + last `8` active-task observations.

## Forbidden Hidden Access
Learners and interventions must NEVER access:
- Teacher coefficients (`W_t, v_t, b_t`) or normalization bank/scale (`Z_norm`, `scale`).
- Unseen held-out evaluation queries (`64` novel/old, `128` `A`) or their labels.
- Future aging teachers, future novel tasks, or hidden random streams of other arms.
