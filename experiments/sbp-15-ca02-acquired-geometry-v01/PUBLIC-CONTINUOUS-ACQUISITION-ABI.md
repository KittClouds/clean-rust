# CA-2 Public Continuous Acquisition ABI

## Wire Boundary & Role Separation

- **Evaluator Host vs Learner Workers (`ca02_worker_abi.py`):** `LearnerWorker` instances (`role='A'` or `role='B'`) hold only their own committed maps, admitted `ObservationWire` bytes, admitted `AcquiredBridgeWire` bytes, and retention probe hashes.
- **OS Process Isolation Verification:** Executed clean `A0 -> B1 -> A2 -> B3` inside a child Python OS process (`pid=26324`, `os_peak_wss=35.40 MiB`) over stdin/stdout JSON lines using base64-encoded canonical JSON envelopes with SHA-256 checksums.
- **Static AST Audit:** `clean_boundary=True` (forbidden imports/tokens hits: `[]`).

## ObservationWire Required Fields

`schema_version`, `msg_type`, `event_id`, `source_id`, `role`, `target_id`, `generation`, `authority_seq`, `kind`, `delivery_time`, `d`, `n`, `x_rows`, `X`, `Y`, `noise_declared_sigma`, `noise_model`, `checksum_sha256`.

## AcquiredBridgeWire Required Fields

`schema_version`, `msg_type`, `bridge_id`, `donor_role`, `donor_id`, `target_id`, `version`, `generation`, `dependency_ids`, `shape`, `coeff_matrix`, `uncertainty_record`, `domain_info`, `checksum_sha256`.

## Stateful Negative & Retention Verification Summary

- Negative checks passed: `True` (17 distinct rejection/fork/donor-off/noop behaviors exercised directly against stateful workers; zero hardcoded booleans).
- Positive functional & IPC chain relF: `M0=3.58e-16`, `M1=1.04e-15`, `M2=2.92e-15`, `M3=5.63e-15`.
- Retention verified on `A` and `B` across all commits and after `donor_off` denial (`max_abs_diff <= 1e-12`).
