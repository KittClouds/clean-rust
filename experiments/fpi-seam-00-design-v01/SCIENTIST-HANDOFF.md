# Scientist Handoff — `FPI-SEAM-00` (`FPI-SEAM-00-DESIGN-V01`)

- **Authorization / Qualification:** `ARCHITECTURE_DESIGN_ONLY` · `execution_authorized: false` · `Qualification: HOLD` · `0` new neural fits · `0` execution runs dispatched
- **Governing Basis:** Synthesizes `FPI` (`0B.2B-I` through `III-C`), `FIREFLY III–XVI` (`note_29449c070fe84da8`), `Claudia` anatomy, and `BANK` exact finite-field boundaries.

## 1. Core Architectural Proposals Delivered (`10 / 10` Design Files)

1. **Clean Execution–Development ABI ([EXECUTION-DEVELOPMENT-ABI-SPECIFICATION.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/EXECUTION-DEVELOPMENT-ABI-SPECIFICATION.md)):** Decouples state `S = (e, d, meta)` under pure read-only `Q(e, x)` and typed lawful event update `(e^+, d^+) = U(e, d, xi)` (explicit `operand_x`, optional `feedback_y`, `authority`, `context_id`, `event_seq_id`, `frame_meta`, and frozen `source_pred_p`). `WITHHELD`/`UNTRUSTED` feedback enforces strict zero-change idempotence.
2. **Canonical Information Boundaries ([CANONICAL-STATE-AND-INFORMATION-BOUNDARIES.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/CANONICAL-STATE-AND-INFORMATION-BOUNDARIES.md)):** Distinguishes `E1` host row-coords (`40 B`), `E2/E3` factorized `conv3` contrasts/marginals (`40–60 B`), `E4` unconstrained `243`-rule joint posterior (`972 B`), and `E5` exact `GF(3)` RREF incumbent (`30 B`). Preserves verified `I-S` Witnesses A (`w_0+w_1 == 0`) & B (`w_0+b == 0`) showing factorized `E2/E3` incur `1.0986` nat loss vs `0.0` exact joint.
3. **Three Separated Organ Families ([ARCHITECTURAL-CANDIDATE-COMPARISON.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/ARCHITECTURAL-CANDIDATE-COMPARISON.md)):**
   - `SEAM-A`: Separated `(e, d)` (`d_dim in {0, 4, 8, 16, 32}`) with host-conditioned learner `U_H`.
   - `SEAM-B`: Canonical `(e, d)` with shared deterministic `U_shared` decoupled from host frame adapters `(w' = B^T w, b' = b + w^T t)`.
   - `SEAM-C`: Joint/constraint-aware execution state contrasted against non-neural exact `GF(3)` RREF (`30 B`) without rebranding symbolic elimination as neural learning.
4. **Independent Budgets & Complete Cost Model ([RESOURCE-AND-PRESERVATION-CONTRACT.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/RESOURCE-AND-PRESERVATION-CONTRACT.md)):** Enforces independent `||e|| <= C_e` and `||d|| <= C_d` (eliminating `III-DYN` global clip scaling `r^+ = s[(1-\lambda)Ap + A\delta p] + c`) paired with explicit determined-prediction guards, while refusing to extrapolate `III-C`'s `104 B` dormant coefficients into unmeasured active organ claims.
5. **Comparator Matrix & `SEAM-01..05` Staged Proposal ([PROSPECTIVE-EXPERIMENTAL-ROSTER.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/PROSPECTIVE-EXPERIMENTAL-ROSTER.md), [FPI-SEAM-01-ACQUISITION-PILOT-DESIGN.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/FPI-SEAM-01-ACQUISITION-PILOT-DESIGN.md)):** Separates `SEAM-03` (`U_shared` portability) and `C09` (`Donor_Runtime_Capsule`) from strict `SEAM-04` (independently trained `U_R != U_D` cross-seed convergence).

## 2. Optional Housekeeping Disclosure (`III-C` Ledger Format)
Per `note_c882ac24d1e14710`, `III-C`'s `RESOURCE-LEDGER.jsonl` lacked a Kammi Library `linked_artifact_id` because `.jsonl` is excluded from the text-indexing allowlist (historical `III-C` files remain untouched). All future `FPI-SEAM-01` runs will emit an indexed `RESOURCE-LEDGER.json` summary alongside `.jsonl`. Also optionally available under separate approval: independent `C-PCA_k16` codec verification (`k4` was verified at `0.0` diff in Gate 19).

## 3. All `10 / 10` Design Deliverables
- [FPI-SEAM-ARCHITECTURAL-CHARTER.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/FPI-SEAM-ARCHITECTURAL-CHARTER.md)
- [FPI-ACQUISITION-AND-PORTABILITY-INHERITANCE.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/FPI-ACQUISITION-AND-PORTABILITY-INHERITANCE.md)
- [EXECUTION-DEVELOPMENT-ABI-SPECIFICATION.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/EXECUTION-DEVELOPMENT-ABI-SPECIFICATION.md)
- [CANONICAL-STATE-AND-INFORMATION-BOUNDARIES.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/CANONICAL-STATE-AND-INFORMATION-BOUNDARIES.md)
- [ADAPTIVE-CONTINUITY-MATHEMATICAL-CONTRACT.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/ADAPTIVE-CONTINUITY-MATHEMATICAL-CONTRACT.md)
- [ARCHITECTURAL-CANDIDATE-COMPARISON.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/ARCHITECTURAL-CANDIDATE-COMPARISON.md)
- [RESOURCE-AND-PRESERVATION-CONTRACT.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/RESOURCE-AND-PRESERVATION-CONTRACT.md)
- [PROSPECTIVE-EXPERIMENTAL-ROSTER.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/PROSPECTIVE-EXPERIMENTAL-ROSTER.md)
- [FPI-SEAM-01-ACQUISITION-PILOT-DESIGN.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/FPI-SEAM-01-ACQUISITION-PILOT-DESIGN.md)
- [SCIENTIST-HANDOFF.md](file:///c:/code%20land/clean-rust/experiments/fpi-seam-00-design-v01/SCIENTIST-HANDOFF.md)
