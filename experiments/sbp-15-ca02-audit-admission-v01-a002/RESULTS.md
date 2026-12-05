# Stage P-a002 Results · Evidence-State Reconciliation & Governance-Matched Replay (`sbp-15-ca02-audit-admission-v01`)

- **Campaign / Attempt:** `sbp-15-ca02-audit-admission-v01` / `a002` (`Qualification: HOLD`, `Review: ai_only`)
- **Preserved Parent Attempt (`failed`):** `research:run:sbp-15-ca02-audit-admission-v01:firefly17-stagep-20261203t2120z:a001`
- **Amended Gate P Verdict:** `PASS` (`failed_checks=[]`)
- **Fresh EVAL Population:** `{'F1': 137101, 'F2': 138202, 'F3': 139303, 'F4': 140404, 'F5': 141505}` (`120` paired chains x `6` worlds = `4,320` primary chains; DEV `[12111, 12222, 12333]`; `ca02r` RNG compatibility namespace explicit & unchanged).
- **Unchanged Settings:** `ridge=0.0`, `tsvd=1e-12`, `F4_thresh=10.0`, `F5_cert_thresh=0.1`.

## Evidence-State Reconciliation (4,320 Primary Chains)
- **Chains Reconciled:** `4320/4320`, `worker_host_disagreements=0`, `unexplained_unused_admitted=0`, `total_rejected=0`.
- **`INT_k30_s0.001` `F5_governed_cert`:** `total_admitted=390`, `total_committed_evidence=150`, `total_deferred_evidence=240`, `unused=0` (`admitted == committed + deferred`, `0` un-entered).

## Replay Outcomes (`INT_k30_s0.001`, Coefficient-Level & Decision-Level)
- **`F2_fixed2_weak` vs `F6-G` Governance-Matched:** NovelComp `100.0%` vs `100.0%`, Joint4 `100.0%` vs `100.0%`, loss `0.00001` vs `0.00001`.
- **`F5_governed_cert` vs `F6-G` Governance-Matched:** NovelComp `33.3%` vs `33.3%`, Joint4 `0.0%` vs `0.0%`, loss `0.66668` vs `0.66668`.
- **`F6-U` Ungoverned Same-Info Counterfactual (Unconstrained SVD without `eps <= 0.10` defer):** NovelComp `66.7%`, loss `0.33335` — diverges from governed `F5` (`33.3%`) because admitted `M2` evidence succeeds under ordinary SVD even when rejected by the conservative `eps <= 0.10` certificate.
- **Coefficient-Level Verification Across `240` Replay Chains:** `max_coeff_rel_diff=0.000e+00`, `max_eps_diff=0.000e+00`, `decision_mismatches=0`.

## Additional Cells, Direct-Only & Forks
- **`INT_k100_s0.001` `F2_fixed2_weak`:** `720/720` admitted, NovelComp `100.0%`, Joint4 `100.0%`, loss `0.00002`.
- **Paid IPC Direct-Only (`d=4`):** `k=30` `100.0%` (loss `0.000004`); `k=100` `100.0%` (loss `0.000004`).
- **Two-Role Forks & Donor-Off:** `clone=720/720`, `donor_off=720/720`, `retention=720/720`.
- **Resources & Diff:** `69.87s` EVAL wall (`a001+a002` cumulative recorded separately), tree peak `105.309 MiB`, drift `0`, `diff_sha256=8957dea552081b3290d888bdf5c20cab50e2684343e8f235f06a829300780eee`.
