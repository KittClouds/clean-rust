# CA-2R Topology Contract (`ADJACENT_FACTOR` vs `CUMULATIVE_PRODUCT`)

## Two Explicit Immutable Topologies

1. **`ADJACENT_FACTOR` (Primary Repaired Experiment):**
   - Intended product: `P[0] = M[0]`, `P[i] = M[i] @ M[i - 1]` for `i >= 1`.
   - Public observation: `Y[i] = P[i] @ X[i] + E[i]`.
   - Transmitted bridge: standalone independently acquired factor `H_previous = H[i - 1]` (NEVER `Chat[i-1]`).
   - Fitting design: `Z_i = H[i - 1] @ X[i]`, `H[i] = stable_ls(Z_i, Y[i])`.
   - Donor execution check: `H[i - 1]` vs `M[i - 1]` (`||M[i - 1]||_F = sqrt(d)` public norm guarantee holds).

2. **`CUMULATIVE_PRODUCT` (Paired Comparator Topology):**
   - Intended product: `C[0] = M[0]`, `C[i] = M[i] @ C[i - 1]` for `i >= 1`.
   - Public observation: `Y[i] = C[i] @ X[i] + E[i]`.
   - Transmitted bridge: donor-composed cumulative map `Chat[i - 1]` where the donor computes `Chat[i] = H[i] @ Chat[i - 1]` inside its own state from its committed factor `H[i]` and its admitted predecessor `Chat[i - 1]`. Evaluator NEVER assembles donor cumulative bridges.
   - Fitting design: `Z_i = Chat[i - 1] @ X[i]`, `H[i] = stable_ls(Z_i, Y[i])`.
   - Constituent factor identity (`H[i]`) is stored separately from cumulative bridge identity (`Chat[i]`), and cumulative bridge accuracy normalizes by `||C[i]||_F` (not `sqrt(d)`).

## Contract Enforcement

- `topology` is explicitly encoded and SHA-256 checksummed in every `ObservationWire`, `AcquiredBridgeWire`, `LearnerWorker` contract, and output trajectory row.
- `LearnerWorker` rejects any bridge whose `topology` or `expected_predecessor_id` mismatches its declared acquisition contract (`TOPOLOGY_MISMATCH` / `PREDECESSOR_IDENTITY_MISMATCH`).
- At `i = 1`, `C[1] = P[1] = M[1] @ M[0]` and `Chat[0] = H[0]`, so both topologies agree identically within `1e-10`; they diverge structurally for `i >= 2`.
