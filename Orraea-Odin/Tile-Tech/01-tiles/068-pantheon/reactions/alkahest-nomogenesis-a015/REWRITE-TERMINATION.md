# PANTHEON-ALKAHEST-a015 · NOMOGENESIS — Rewrite Termination & Confluence

- **Terminating normalizer (`G0`):** Orienting `ROT(a) ∘ XOR(m) → XOR(ROT(a)(m)) ∘ ROT(a)`, `ROT(r) ∘ ROT(s) → ROT((r+s) mod w)`, and `XOR(m) ∘ XOR(n) → XOR(m ⊕ n)` strictly reduces either `(count of ROT-before-XOR inversions)` or `(sequence length)` — terminating and confluent in `G0`.
- **Cyclic rewrite counterexample (`CRITICAL-PAIR-LEDGER.csv`):** Unoriented commutativity `XOR(m) ∘ XOR(n) ↔ XOR(n) ∘ XOR(m)` is joinable but **non-terminating**.
- Therefore, general rewrite orientation requires a well-founded measure and explicit bounded fallback.
