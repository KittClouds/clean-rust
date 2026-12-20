# Repaired `F6` Matched Admitted-Evidence Replay Report (`k=30, sigma=0.001`)

All comparisons below use strictly admitted IPC audit vectors (`admitted_audit_Vs/Ys` read back from worker state) rather than locally generated unverified arrays.

## 1. Chronological Same-Information Replay (No Future Stage Lookahead, No Prior Mutation)
- **`F2_fixed2_weak` (Online IPC Worker, `720/720` audits admitted, `0` rejected):** NovelComp `100.0%`, Joint4 `100.0%`, loss `0.00001`.
- **`F6_matched_f2_seq` (Chronological Sequential Same-Info):** NovelComp `100.0%`, Joint4 `100.0%`, loss `0.00001`.
- **`F5_governed_cert` (Online IPC Worker, `399/399` audits admitted):** NovelComp `33.3%`, Joint4 `0.0%`, loss `0.66667`, defers `2.00`.
- **`F6_matched_f5_seq` (Chronological Sequential Same-Info on Admitted Stages Only):** NovelComp `66.7%`, Joint4 `0.0%`, loss `0.33335`.

## 2. Retrospective Joint EIV Reference (Non-Online, Admitted Prefix Stages Only)
- **`F6_matched_f2_r9` (Retrospective Joint EIV):** NovelComp `100.0%`, Joint4 `100.0%`, loss `0.00000`.
- **`F6_matched_f5_r9` (Retrospective Joint EIV on Admitted Stages Only):** NovelComp `66.7%`, Joint4 `0.0%`, loss `0.33334`.

Note: Chronological sequential same-info replay matches online worker competence when admission is clean (`F2` seq == `F2` worker and `F5` seq == `F5` worker up to machine SVD equivalence), isolating CA-2R's previous discrepancy to the `20+slot` `ev_aud` authority collision on `B` (`M3`).
