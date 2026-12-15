# FIREFLY XVII · Stage P: Mandatory Audit Admission & Authority Sequence Repair (`sbp-15-ca02-audit-admission-v01`)

**Camp:** VI · Mountain of Computational Continuity  
**Program:** SBP-15 · The Plastic Collective  
**Qualification:** `HOLD`  
**Review:** `ai_only`  
**Parent Attempt (Preserved Immutable):** `research:run:sbp-15-ca02-acquired-geometry-v02:firefly17-ca02r-20261203t1504z:a001` (CA-2R Attempt `a002`)

## Defect Repaired
In CA-2R `a002`, `_run_ipc_policy_chain` stamped `authority_seq = 20 + slot` for `ev_aud` at every stage `i = 1..3`. Because Worker `B` handles both `M1` and `M3`, `M3` audit observations collided with `M1`'s `max_authority_seq["ev_aud"] == 21` and were silently rejected (`OBSOLETE_AUTHORITY_SEQ`) while host-side arrays still ran SVD and issued certificates without binding the worker's shadow fit (`art_e852205b3cbaf1b9` + `art_ed6bb30117badd2a`, review `note_30b292a8350241fe@1`).

## Stage P Contract
1. Strict request->validate->response->admit flow with per-source monotonically increasing `authority_seq`, target/version/slot correlation, unsolicited/budget/wrong-target/stale rejection, and non-noop-only admitted design construction.
2. Worker `shadow_fit` emits actual `coeff_matrix`, `candidate_sha256`, `admitted_evidence_ids`, `evidence_sha256`, and `shadow_version`; `commit_shadow` enforces exact hash and version agreement.
3. Fresh affected integration population (`DEV [12111,12222,12333]`, `EVAL {F1:117101, F2:118202, F3:119303, F4:120404, F5:121505}`, unchanged inherited `ridge=0.0, tsvd=1e-12, F4=10.0`), chronological `F6` same-information matched replay on admitted prefixes only (retrospective `R9` kept separate), paid IPC direct-only reference, and complete two-role cloned forks + donor-off verification.
4. Separate prerequisite Gate P clearance required before any CA-3 EVAL run.
