# Kammi live custody operator triage

Audit date 2026-11-21. The 65 governance matches come from the prior inventory. Python source and Windows task/process metadata were inspected. Credential files and protected evidence were outside the audit.

Windows inspection observed one scheduled Library client, `KammiLibraryMonitor`, and zero governance operator processes. All 65 references can reach the live loopback service directly or through a configured client. Their executable paths, historical context and applicable grants determine whether a future invocation is eligible.

## Disposition

| Source treatment | Files |
| --- | ---: |
| Fixture only | 1 |
| Fixture setup | 1 |
| Historical attempt | 23 |
| Scoped on-demand operator entry point | 36 |
| Versioned actor dispatcher | 4 |

Credential profiles are Actor (5), Master (38), and Master + actor (22). The mixed profiles bind distinct client roles directly or through the delegated registrar. Current execution requires the operation's recorded grants.

| Workflow | Intended credential path |
| --- | --- |
| E4 import, sealing, audit and reconciliation | Protected operator session for master-authenticated status, artifact, seal, lineage, policy and grant calls. |
| E4 scoring and replay | Protected operator for setup and release decisions. Separately provisioned scoped actor for lease, panel open and local execution. The combined historical scripts require separation before reuse. |
| RP02 provisioning or registration | Protected operator session. Reuse only the current operation and bound source identity. Dated registration attempts remain historical. |
| RP02 dispatch | Stage-specific actor credential in the protected execution account. Rebind the actor token path if it lives under shared operations. |
| Local handoff qualification | Disposable fixture identity. Use a separately bound fixture for future qualification. |
| Bank v4 closeout and transfer | The separate experiment sources read the legacy master path. Use protected operator access for custody registration. Keep public report generation as a separate action. |
| Monitor and Rust launcher | Protected SYSTEM identity using the accepted release and credential files in protected custody. |

Bank v4 sources: `C:/code land/clean-rust/experiments/ff-s15-bank-04/tools/handoff.py` and `C:/code land/clean-rust/experiments/ff-s15-bank-04/tools/closeout.py`.

## File inventory

| Source path | Profile | Treatment | Workflow | Observed calls and routes |
| --- | --- | --- | --- | --- |
| `C:/code land/clean-rust/program-infrastructure/governance/audit_e4_extract_custody_v1.py` | Master + actor | Scoped on-demand operator entry point | E4 closeout or custody audit | `create_seal`, `register_file`, `status`, `/v1/leases` |
| `C:/code land/clean-rust/program-infrastructure/governance/audit_e4_parity_custody_v1.py` | Master + actor | Scoped on-demand operator entry point | E4 closeout or custody audit | `create_seal`, `register_file`, `status`, `/v1/leases` |
| `C:/code land/clean-rust/program-infrastructure/governance/build_e4_parity_binding_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `status` |
| `C:/code land/clean-rust/program-infrastructure/governance/close_e4_scoring_authority_receipts_v3.py` | Master | Scoped on-demand operator entry point | E4 closeout or custody audit | `create_seal`, `lineage`, `register_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/close_e4_terminal_custody_v1.py` | Master | Scoped on-demand operator entry point | E4 closeout or custody audit | `create_seal`, `register_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/create_e4_scoring_live_preflight_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `status`, `/v1/panels` |
| `C:/code land/clean-rust/program-infrastructure/governance/execute_e4_scoring_and_replay_v1.py` | Master + actor | Scoped on-demand operator entry point | E4 scoring and replay | `create_seal`, `import_local_file`, `lineage`, `open_panel`, `register_file`, `/v1/grants`, `/v1/leases`, `/v1/local/resolve`, `/v1/local/validate`, `/v1/panels`, `/v1/policies`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/execute_e4_scoring_and_replay_v2.py` | Master + actor | Scoped on-demand operator entry point | E4 scoring and replay | `create_seal`, `import_local_file`, `lineage`, `open_panel`, `register_file`, `/v1/grants`, `/v1/leases`, `/v1/local/resolve`, `/v1/local/validate`, `/v1/panels`, `/v1/policies`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/finish_e4_terminal_custody_v2.py` | Master | Scoped on-demand operator entry point | E4 closeout or custody audit | `create_seal`, `lineage`, `register_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/continue_resolve_registration_after_413_v1.py` | Master + actor | Historical attempt | Dated RP02 replay or registration | `create_seal`, `import_local_file`, `register_file`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/continue_resolve_registration_after_413_v2.py` | Master + actor | Historical attempt | Dated RP02 replay or registration | `create_seal`, `import_local_file`, `register_file`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/continue_resolve_registration_after_413_v3.py` | Master + actor | Historical attempt | Dated RP02 replay or registration | `create_seal`, `import_local_file`, `register_file`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_boundary_v1.py` | Master | Historical attempt | Dated RP02 replay or registration | SDK request helper |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_boundary_v10.py` | Master | Historical attempt | Dated RP02 replay or registration | `import_local_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_boundary_v11.py` | Master | Historical attempt | Dated RP02 replay or registration | `import_local_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_boundary_v2.py` | Master | Historical attempt | Dated RP02 replay or registration | SDK request helper |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_boundary_v3.py` | Master | Historical attempt | Dated RP02 replay or registration | SDK request helper |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_boundary_v4.py` | Master | Historical attempt | Dated RP02 replay or registration | SDK request helper |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_boundary_v5.py` | Master | Historical attempt | Dated RP02 replay or registration | `import_local_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_boundary_v6.py` | Master | Historical attempt | Dated RP02 replay or registration | `import_local_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_boundary_v7.py` | Master | Historical attempt | Dated RP02 replay or registration | `import_local_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_boundary_v8.py` | Master | Historical attempt | Dated RP02 replay or registration | `import_local_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_boundary_v9.py` | Master | Historical attempt | Dated RP02 replay or registration | `import_local_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_build_v1.py` | Master | Historical attempt | Dated RP02 replay or registration | SDK request helper |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_build_v2.py` | Master | Historical attempt | Dated RP02 replay or registration | SDK request helper |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_build_v3.py` | Master | Historical attempt | Dated RP02 replay or registration | `import_local_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_resolve_v2.py` | Master + actor | Historical attempt | Dated RP02 replay or registration | `create_run`, `create_seal`, `import_local_file`, `register_file`, `/v1/actors`, `/v1/grants`, `/v1/policies`, `/v1/resources`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_resolve_v3.py` | Master + actor | Historical attempt | Dated RP02 replay or registration | `create_run`, `create_seal`, `import_local_file`, `register_file`, `/v1/actors`, `/v1/grants`, `/v1/policies`, `/v1/resources`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_test_v7.py` | Master | Historical attempt | Dated RP02 replay or registration | `import_local_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_test_v8.py` | Master | Historical attempt | Dated RP02 replay or registration | `import_local_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/register_test_v9.py` | Master | Historical attempt | Dated RP02 replay or registration | `import_local_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/inbox/20261022/rp02-v11-failure-diagnostics-v1/register_failure_attribution_v1.py` | Master + actor | Historical attempt | Dated RP02 replay or registration | SDK request helper |
| `C:/code land/clean-rust/program-infrastructure/governance/issue_e4_extract_handoff_v1.py` | Master + actor | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `status`, `/v1/grants`, `/v1/leases`, `/v1/local/resolve` |
| `C:/code land/clean-rust/program-infrastructure/governance/issue_e4_parity_handoff_v1.py` | Master + actor | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `status`, `/v1/grants`, `/v1/leases`, `/v1/local/resolve` |
| `C:/code land/clean-rust/program-infrastructure/governance/prepare_e4_cpu_and_replay_boundary_v1.py` | Master + actor | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `/v1/grants`, `/v1/leases`, `/v1/resources` |
| `C:/code land/clean-rust/program-infrastructure/governance/prepare_e4_extract_stage_v1.py` | Master + actor | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `status`, `/v1/grants`, `/v1/policies`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/prepare_e4_parity_stage_v1.py` | Master + actor | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_run`, `create_seal`, `register_file`, `status`, `/v1/actors`, `/v1/grants`, `/v1/policies`, `/v1/resources`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/prepare_e4_scoring_stage_v1.py` | Master + actor | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `status`, `/v1/grants`, `/v1/policies`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/qualify_local_handoff_v1.py` | Master + actor | Fixture setup | Local handoff fixture | `create_run`, `create_seal`, `register_file`, `status`, `/v1/actors`, `/v1/grants`, `/v1/policies`, `/v1/resources`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/reconcile_e4_01_entry_record_v1.py` | Master | Scoped on-demand operator entry point | E4 reconciliation or successor authority | `create_seal`, `lineage`, `register_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/reconcile_e4_scoring_authority_v2.py` | Master + actor | Scoped on-demand operator entry point | E4 reconciliation or successor authority | `create_seal`, `lineage`, `register_file`, `status`, `/v1/grants`, `/v1/panels`, `/v1/policy/check` |
| `C:/code land/clean-rust/program-infrastructure/governance/record_e4_01_contract_handoff_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `/v2/workspaces` |
| `C:/code land/clean-rust/program-infrastructure/governance/record_e4_01_recovery_intake_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `/v2/workspaces` |
| `C:/code land/clean-rust/program-infrastructure/governance/record_e4_01_static_proof_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `/v2/workspaces` |
| `C:/code land/clean-rust/program-infrastructure/governance/refreeze_e4_telemetry_amendment_v1.py` | Master + actor | Scoped on-demand operator entry point | E4 reconciliation or successor authority | `create_seal`, `register_file`, `/v1/grants`, `/v1/policy/check`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/register_e4_adapter_review_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/register_e4_adapter_v02.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `status` |
| `C:/code land/clean-rust/program-infrastructure/governance/register_e4_extract_prepared_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/register_e4_handoff_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/register_e4_inheritance_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `status` |
| `C:/code land/clean-rust/program-infrastructure/governance/register_e4_scoring_prepared_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `status` |
| `C:/code land/clean-rust/program-infrastructure/governance/review_e4_01_candidate_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/review_e4_01_capacity_access_proposal_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `/v2/workspaces` |
| `C:/code land/clean-rust/program-infrastructure/governance/review_e4_01_recovery_preparation_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file`, `/v2/workspaces` |
| `C:/code land/clean-rust/program-infrastructure/governance/review_e4_01_v02_capacity_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `register_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/rp02_build_isolation_v1/enable_hyperv.py` | Master + actor | Scoped on-demand operator entry point | RP02 provisioning | `create_run`, `create_seal`, `register_file`, `status`, `/v1/authorize`, `/v1/grants`, `/v1/policies`, `/v1/policy/check`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/rp02_build_isolation_v1/provisioning_preflight.py` | Master | Scoped on-demand operator entry point | RP02 provisioning | `create_seal`, `lineage`, `register_file`, `status` |
| `C:/code land/clean-rust/program-infrastructure/governance/rp02_projection_engineering_v1/execute_stage.py` | Actor | Versioned actor dispatcher | RP02 operation preparation or execution | `/v1/leases`, `/v1/local/resolve` |
| `C:/code land/clean-rust/program-infrastructure/governance/rp02_projection_engineering_v1/register_stage.py` | Master + actor | Scoped on-demand operator entry point | RP02 operation preparation or execution | `create_run`, `create_seal`, `register_file`, `/v1/actors`, `/v1/attempts`, `/v1/grants`, `/v1/leases`, `/v1/policies`, `/v1/resources`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/rp02_projection_engineering_v1/rp02_local_dispatch_guard_v1.py` | Actor | Versioned actor dispatcher | RP02 scoped dispatch | `urlopen`, `/v1/attempts`, `/v1/leases`, `/v1/local/resolve` |
| `C:/code land/clean-rust/program-infrastructure/governance/rp02_projection_engineering_v2/rp02_local_dispatch_guard_v2.py` | Actor | Versioned actor dispatcher | RP02 scoped dispatch | `urlopen`, `/v1/attempts`, `/v1/leases`, `/v1/local/resolve` |
| `C:/code land/clean-rust/program-infrastructure/governance/rp02_projection_engineering_v3/rp02_local_dispatch_guard_v3.py` | Actor | Versioned actor dispatcher | RP02 scoped dispatch | `urlopen`, `/v1/attempts`, `/v1/leases`, `/v1/local/resolve` |
| `C:/code land/clean-rust/program-infrastructure/governance/rp02_source_preparation_v1/authorize_and_prepare.py` | Master + actor | Scoped on-demand operator entry point | RP02 operation preparation or execution | `create_run`, `create_seal`, `register_file`, `status`, `/v1/grants`, `/v1/policies`, `/v1/resources`, `/v1/seals`, `/v1/specs/bind` |
| `C:/code land/clean-rust/program-infrastructure/governance/seal_e4_01_inheritance_v1.py` | Master | Scoped on-demand operator entry point | E4 intake, review or stage preparation | `create_seal`, `import_local_file`, `lineage`, `register_file` |
| `C:/code land/clean-rust/program-infrastructure/governance/verify_local_handoff_v1.py` | Actor | Fixture only | Local handoff fixture | `/v1/local/validate` |
