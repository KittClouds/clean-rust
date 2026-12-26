# BROKEN / SUPERSEDED — v0_bug1_mid_phase_a_crash_skip
- Status: BROKEN (preserved per owner work order)
- Defect: In nov_phase_a_start, Crash_Point.Mid_Phase_A checked hardcoded topological index idx == 5 (.Attention) AFTER 'if a == AUTH_NONE { continue }'. When Stage 3 was active (.Attention sleeping), the Mid_Phase_A crash injector silently skipped and left in_transaction == true, causing subsequent crash tests to fail with 'crash leaves drained' (3 errors in test_nov_zero_warm_alloc_shadow_parity_and_crashes).
- Repair: Trigger Mid_Phase_A on the first active non-Ocelli organ encountered during topological fan-out (active_seen == 1).
