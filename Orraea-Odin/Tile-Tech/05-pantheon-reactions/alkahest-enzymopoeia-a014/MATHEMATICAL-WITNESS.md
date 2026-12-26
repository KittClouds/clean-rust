# PANTHEON-ALKAHEST-a014 · ENZYMOPOEIA — Mathematical Witness

1. **Sound applicability composition (`APPLICABILITY-WITNESSES.json`):**
   $$P_E(x) = P_1(x) \land P_2(\tau_1(x))$$
   Verified exhaustively on `n = 6` (`64/64` points, `0` errors) with `P_1(v) = (v ≠ 0)`, `tau_1(v) = v ⊕ 1`, `P_2(u) = (u & 1 == 1)`.
2. **Noncommutativity witness:** For `v0 = 0b000011`, `m = 0b000101`, `n = 6`: `ROT(1)(v0 ⊕ m) ≠ ROT(1)(v0) ⊕ m`.
3. **Algebraic simplification (`ALGEBRAIC-SIMPLIFICATION.csv`):**
   - `XOR(m) ∘ XOR(m) = ID` (`2 → 0` ops, inverse cancellation)
   - `ROT(r1) ∘ ROT(r2) = ROT((r1 + r2) mod n)` (`2 → 1` op, algebraic fusion)
   - `ROT(1) ∘ XOR(m) ∘ ROT(2)` (`3 → 3` ops, noncommuting no-cancel)
4. **ARCHETYPE collision weights (`OFFLINE-OPTIMUM-WITNESSES.json`):**
   - `g1 = x0·x1·x2 ⊕ x0·x1·x3`: min truth-table weight **`2/16`**.
   - `g2 = x0·x1·x2 ⊕ x0·x1·x3 ⊕ x0·x2·x3`: min truth-table weight **`4/16`**.
