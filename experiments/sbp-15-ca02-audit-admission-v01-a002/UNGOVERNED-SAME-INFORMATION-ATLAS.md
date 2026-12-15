# Ungoverned Same-Information vs Governance-Matched Replay (`k=30, sigma=0.001`)

| Arm | Classification | NovelComp% | Joint4% | Loss | Admitted Audits | Committed Ev | Deferred Ev | Replay Solver Calls | Compute Wall (s) | Inherited Delivery B/ep |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `F2_fixed2_weak` | `Online IPC Worker` | `100.0%` | `100.0%` | `0.00001` | `720` | `720` | `0` | `480` | `1.9940` | `11802` |
| `F6_G_f2` | `F6-G Governance-Matched` | `100.0%` | `100.0%` | `0.00001` | `720` | `360` | `0` | `480` | `0.2043` | `11802` |
| `F6_U_f2` | `F6-U Ungoverned Same-Info` | `100.0%` | `100.0%` | `0.00001` | `720` | `360` | `0` | `480` | `0.0817` | `11802` |
| `F6_R9_f2` | `F6-R9 Retrospective Joint` | `100.0%` | `100.0%` | `0.00000` | `720` | `360` | `0` | `120` | `0.4272` | `11802` |
| `F5_governed_cert` | `Online IPC Worker (Cert Gate eps<=0.10)` | `33.3%` | `0.0%` | `0.66668` | `390` | `150` | `240` | `480` | `1.5334` | `7520` |
| `F6_G_f5` | `F6-G Governance-Matched (Cert Gate eps<=0.10)` | `33.3%` | `0.0%` | `0.66668` | `390` | `120` | `240` | `360` | `0.1373` | `7520` |
| `F6_U_f5` | `F6-U Ungoverned Same-Info (No Cert Defer)` | `66.7%` | `0.0%` | `0.33335` | `390` | `240` | `120` | `360` | `0.0548` | `7520` |
| `F6_R9_f5` | `F6-R9 Retrospective Joint (Admitted Subset)` | `66.7%` | `0.0%` | `0.33334` | `390` | `240` | `120` | `120` | `0.3010` | `7520` |

- **Scientific Distinction:** `F6-G` matches `F5_governed_cert` in exact candidate coefficients (`max_coeff_rel_diff <= 1e-10`), `eps` radius, commits, deferrals, and downstream blocks. `F6-U` quantifies unconstrained numerical potential using the same admitted evidence without the conservative `eps <= 0.10` gate and is intentionally NOT required to match `F5`.
