# ENZYMOPOEIA (`alkahest-enzymopoeia-a014`) — Clarification & Reconciliation

## 1. Reinterpretation of `ROT(1) ∘ XOR(m) ∘ ROT(2)`
In `alkahest-enzymopoeia-a014`, `ROT(1) ∘ XOR(m) ∘ ROT(2)` was recorded as `3 → 3` ops because naive rotation fusion did not commute across `XOR`.
Using the semidirect-product commutation identity for fixed mask `m`:
$$\mathrm{ROT}(a) \circ \mathrm{XOR}(m) = \mathrm{XOR}(\mathrm{ROT}(a)(m)) \circ \mathrm{ROT}(a)$$
we obtain the exact **`3 → 2` op** normal form:
$$\mathrm{ROT}(1) \circ \mathrm{XOR}(m) \circ \mathrm{ROT}(2) = \mathrm{XOR}(\mathrm{ROT}(1)(m)) \circ \mathrm{ROT}(3) = E(3,\; \mathrm{ROT}(1)(m))$$
This is preserved as an optimization opportunity outside `a014`'s original grammar, not an exactness failure.

## 2. Checksum Reconciliation (`sink = 1` vs `non_dce_sink = 6471412868959536393`)
Both figures come from the **same** `enzymopoeia_a014.exe` execution:
- Console line `evals=2000000000 ... | sink=1` printed the **1-bit parity accumulator `eval_sink`** (`{0, 1}`).
- `NATIVE-GATE-RECEIPT.json` and the R02 Notebook record stored the **64-bit combined accumulator `sink = 6471412868959536393`** (note `6471412868959536393 & 1 == 1`).

## 3. Clarification of `120,000` Composite Synthesis Attempts
The `120,000` native synthesis attempts in `ENZYMOPOEIA-a014` were **parameter instantiations** of the fused-rotation certification check across varied `(v, r1, r2)` tuples, **not** `120,000` distinct procedure topologies.
`NOMOGENESIS-a015` strictly separates distinct syntactic sequences, distinct semantic transformations, parameterized law candidates, and repeated instantiations.
