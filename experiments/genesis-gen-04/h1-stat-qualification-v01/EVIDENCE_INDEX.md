# GEN-04 H1 qualification v01 — evidence index

This package records an isolated synthetic-only qualification. `FREEZE_RECEIPT.json` binds the pre-run procedure, criteria, source, dependency lock, SEBB reference source, and release binary. `RUN_RECEIPT.json` binds the completed run and raw output hashes.

## Decision and amendment

- [REPORT.md](REPORT.md) — methods, primary results, qualification gates, limitations, and disposition.
- [CONSOLIDATED_AMENDMENT_PROPOSAL.md](CONSOLIDATED_AMENDMENT_PROPOSAL.md) — proposed descriptive H1/H2 amendment for dual-scientist review; not adopted.

## Frozen experiment

- [PREREGISTRATION.md](PREREGISTRATION.md) — candidate, target weights, synthetic families, acceptance criteria, and containment.
- [FREEZE_RECEIPT.json](FREEZE_RECEIPT.json) — frozen SHA-256 identities and pre-run checks.
- [RUN_RECEIPT.json](RUN_RECEIPT.json) — execution provenance, final output identities, and containment checks.
- [Cargo.toml](Cargo.toml) / [Cargo.lock](Cargo.lock) — isolated executable package and pinned dependencies.
- `src/main.rs`, `src/dgp.rs`, `src/inference.rs`, `src/runner.rs` — candidate, synthetic generators, metrics, and execution code. The SEBB comparator is linked to `../h2-power-v02/src/math.rs` and was not modified.

## Raw results

- [results.csv](results/qualification/results.csv) — 1,440 method-by-fixture rows with counts, rates, Wilson intervals, coverage, equivalence, width, mean estimate, SE/df, and degenerate fallback counts.
- [results.json](results/qualification/results.json) — machine-readable raw summary with the same 1,440 rows.
- `results/smoke/results.csv` and `results/smoke/results.json` — development-only 100-replication smoke output; not qualification evidence.

## Identity notes

- Qualification raw CSV SHA-256: `EAE8B046DE5AB84FC7E920D110421B8813437AD985F52D72EC1C13BA966254A`.
- Qualification raw JSON SHA-256: `328BE1FA392A9D22C01DC749102F17DC74F3D9E9D63E85D467F40889BB14E633`.
- Release executable SHA-256: `3FB94047B278AB554CD8337B197D0BFAC06829291214230C83D3401CF66AB50C`.
- Report SHA-256: `110DDF46551FA1ABC6F6F863A7A2336BEFF2F6DCB63A251341AEC8F1F83A74E3`.
- Amendment proposal SHA-256: `93901EB0ED307A98E5DB8AB1D054C9B56D2C10468261161EBBA3D7DB7ABE97AB`.
- Run receipt SHA-256: `AEF402EF8A34726E2412A5977C1A06CDE14E71CC3495926C22A0BD58ACBB6B93`.
- The current canonical V02.1 executable was hash-checked against its lock and matched. No GEN-05 forecast body was opened or changed.
