# PUBLIC INFORMATION CONTRACT — `sbp-10r-elastic-collective-v01`

Every controller (`fixed`, `fixed_plus_inquiry`, `optimized_static_hybrid`, `simple_local_adaptive`, `global_ccor`, `streaming_global`, `efo_candidate`, `sham`) operates under the **exact same runtime ABI**: `PublicCollObs`.

## 1. Exposed Public Fields Only
- `tick`: integer logical step `t`
- `event_id`: strictly monotone unique event identifier
- `op_type`: `"READ" | "WRITE_PRIVATE" | "WRITE_COMMON"`
- `role_id`: target role in `{0..K-1}` (in Stage E: `0=content`, `1=identity`, `2=authority`, `3=protected_anchor`, mapped across `K=8` computational groups `0..7`)
- `group_id`: target computational group `0..K-1`
- `entity_hint`: `None` if unresolved ambiguity, else local key hint
- `version_gen`: public monotone version counter
- `public_vec`: bounded observable activity/contention vector
- `public_payload`: public candidate payload value
- `authority_claim`: `{"sig_ok": bool, "scope_ok": bool, "checksum_ok": bool, "local_epoch": int}`
- `public_telemetry`: noisy/delayed public observables ONLY (`obs_density_g`, `queue_depth_g`, `fault_alarm_g`, `ambig_flag`, `conflict_pairs_obs`)
- `deadline_tick`: integer deadline bound
- `probe_budget_ok`: boolean availability of paid `PROBE_EVIDENCE` inquiry (`cost = 0.05 * op_mult`)

## 2. Forbidden Latent Fields (Zero Access, Audited via ABI Probes)
Blocked by `__slots__` and checked at start of every stage:
- `true_regime_label`
- `true_future_dwell`
- `true_support_mask`
- `true_latent_cause`
- `global_authority_state`
- `future_disturbances`
- `oracle_recovery_state`
- `oracle_clean_vec`
- `evaluator_target`
- `hidden_fault_mask`
- `true_common_state`
- `protected_readout_oracle`
- `true_unseen_revoke`
- `true_dependency_oracle`

## 3. Symmetric Inquiry, Scheduling & Recovery Rule
- All primary comparators that claim adaptive capability share the **exact same calibrated inquiry threshold rule, EDF deadline scheduler, and local parity/CRC recovery routine** unless explicitly ablated (`no_inquiry`, `no_sched`, `no_recovery`) or compared as no-inquiry baselines (`fixed_base`). Thus any organizational advantage cannot arise from smuggling a better probe, scheduler, or recovery handler into only one policy.
- Public noisy telemetry has explicitly declared conditional error/delay distributions; true dwell times, unseen global revocations, and future phase switches remain strictly hidden from all non-oracle policies.
