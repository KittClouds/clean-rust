# NOMOGENESIS (`alkahest-nomogenesis-a015`) — Clarification & Provenance Audit

## 1. Distinct Acquired Laws vs. Parameter Instantiations
- `ACQUIRED-LAWS.json` recorded `laws_acquired = 4` (with symbolic statements in `PARAMETERIZED-LAW-WITNESSES.json`):
  1. `L01_COMM_ROT_XOR`: `ROT(a) ∘ XOR(m) = XOR(ROT(a)(m)) ∘ ROT(a)`
  2. `L02_FUSE_ROT`: `ROT(r) ∘ ROT(s) = ROT((r + s) mod w)`
  3. `L03_CANCEL_XOR`: `XOR(m) ∘ XOR(m) = ID`
  4. `L04_FUSE_XOR`: `XOR(m) ∘ XOR(n) = XOR(m ⊕ n)`
- `CUMULATIVE-DISCOVERY.csv` reported `law_cands = 16,384, proven = 16,384, total_ns = 13,400`.
  These `16,384` tuples are **`64 × 64 × 4` parameter instantiations** of `L01_COMM_ROT_XOR`, **not** `16,384` distinct acquired mathematical laws.
- Provenance note: all 4 symbolic laws were verified within the admitted `G0` semidirect-product grammar and carried explicit symbolic/algebraic certificates. In `AUTOCATALYSIS-a016`, `DISTINCT-LAW-INVENTORY.json` strictly separates syntactic candidates, semantic maps, concrete equivalences, parameter instantiations, and distinct parameterized identities.
