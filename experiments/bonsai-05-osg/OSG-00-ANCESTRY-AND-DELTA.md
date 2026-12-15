# BONSAI-05 · OSG-00 Research Ancestry & Verified Scientific Delta

## 1. Verified Code-Level Audit of `BANK-v4` (`experiments/ff-s15-bank-04/`)

Directly inspected files (read-only): `experiments/ff-s15-bank-04/contract.py` (`BANK_V4_TYPED_EPISODE_V1`) and `experiments/ff-s15-bank-04/engine.py`.

### Implemented Overlap Reused in Design
- **Legality vs. Permission Separation:** `BANK-v4` separates `legal(w, state, a)` (schema binding + preconditions) from `permitted(state, a)` (policy permission clauses). `OSG-00` preserves and extends this distinction by separating evidence/acquisition permission from action-transition authority (`A_t`).
- **Explicit Epistemic Dispositions:** `BANK-v4` distinguishes `ACT`, `ASK`, `WAIT`, and `ABSTAIN` under partial observability. `OSG-00` expands this into `EXECUTE_FIXTURE`, `ACQUIRE`, `ASK`, `ESCALATE`, `ABSTAIN`, `DECLINE_UNAVAILABLE`, `BLOCKED_AUTHORITY`, `BLOCKED_BUDGET`, and `NOOP`.
- **Exact Analytical Shortest-Path Reference & Public/Hidden Firewall:** `BANK-v4` computes exact reverse Dijkstra costs (`distances(..., mode='policy')`) over finite state spaces (`<= 4096` states) while separating public inputs from hidden world state. `OSG-00` adapts this into two distinct analytical references: `O_pub` (public-contract optimal planner) and `O_clair` (clairvoyant hindsight lower bound).

### Verified Scientific Delta Beyond `BANK-v4`
Inspection of `engine.py` confirms that `BANK-v4` operates on flat finite-domain slot tuples `state = (v_0, ..., v_k)` with single-hidden-slot completions (`completions(w, state, hidden)`). `BANK-v4` does **not** implement any of the eight `OSG-00` capabilities:
1. **Evidence Ancestry & Source-Dependence DAG (`G_E`):** Multi-record provenance tracking, transitive derivation roots $R(e)$, declared dependence groups, duplicate replay collapse, and unknown-ancestry rejection.
2. **Four-Valued Time/Scope-Projected Evidential Algebra:** Functional recomputation of Belnap $K_t(p) = (s_t(p), r_t(p))$ from applicable documentary records without closed-world assumptions.
3. **Explicit Justification Maintenance (`G_J`):** Alternative valid derivations per conclusion, preserving conclusions supported by surviving justifications while retracting unsupported ones.
4. **Non-Monotonic Transitive Invalidation:** Propagating source supersession, temporal expiry, and authority revocation across four distinct graph layers without deleting journal history.
5. **Conjunctive/Disjunctive Operational Obligation Hypergraph (`G_O`):** Alternative sufficient AND-requirement sets $G = R_1 \lor \dots \lor R_m$ with shared prerequisites and independent-witness count thresholds.
6. **Multi-Provider Acquisition Planning over Complete Paths:** Avoiding myopic greedy traps and preventing double-counting of shared observations across overlapping obligation paths.
7. **Certified Disposition Receipts:** Machine-readable receipts independently auditable against the world contract and event journal.
8. **BLAKE3 Hash-Chained Canonical Event Journal & Deterministic Replay:** Tamper detection, interrupt/resume parity, and cross-backend canonical digest verification (`Flat` vs. `Graph`).

## 2. Inherited Program Lessons (`Neon`, `Frizz`, `WITNESS`, `JEV`)
- **Neon (`S00`–`S02-D3b-v2`):** Separated discovery from admission, established that candidate visibility $\neq$ semantic truth (`DownstreamBoundaryContract: CANDIDATE_DISCOVERY_ONLY`), demonstrated that single-pair `body_only` observations can be genuinely underdetermined (`12/13` `role_reversal` inversions), and showed in `D3a-v2` that explicit logical consistency (`V2-B`/`V2-D`) dominates uncoupled parallel outputs (`24 -> 0` inconsistencies).
- **Frizz (`s15-frizz-phase6g-selective/SPECIFICATION.md`):** Established strict three-way epistemic legality (`CERTAIN_LEGAL`, `CERTAIN_ILLEGAL`, `UNRESOLVED`) as distinct from action permission or optimality certification.
- **WITNESS / JEV:** Established separation of documentary grounding from governing authority, and explicit cost/utility accounting for every additional observation.
