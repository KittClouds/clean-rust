# PANTHEON-ALKAHEST-a015 · NOMOGENESIS — Negative Results & Boundaries

1. **Evaluation at `x = 0` alone collides (`SIGNATURE-COLLISIONS.json`).**
   `E(0, 5)` and `E(1, 5)` both return `5` at `x = 0` yet differ at `x = 1`. Signature equality never authorizes a rewrite.
2. **Sampled agreement enables unsound generalization.**
   `f(x) = x` and `g(x) = x ⊕ (x & 2)` agree on `{0, 1}` but fail at `x = 2`.
3. **Unoriented commutativity loops indefinitely (`CRITICAL-PAIR-LEDGER.csv`).**
   `XOR(m) ∘ XOR(n) ↔ XOR(n) ∘ XOR(m)` is non-terminating without orientation/measure.
4. **Scope boundary.**
   Native `1M+` candidates and `16K+` law tuples operate within `G0` (rotations + constant XOR masks). General affine superoptimization and nonlinear degree-3 normalization remain future work.
