# TurboQuant Refinery R01 EQ1 V04: Corrected Reconciliation Report (v01)

**Supersedes:** the generated text in `evidence/TQ-EQ1-V04-RECONCILIATION-REPORT.md`, which is preserved unchanged. The generated file contains unexpanded PowerShell placeholders in its outcome and count lines. See `CORRECTION-NOTE-v01.md`.
**Run:** `tq-r01-eq1-v04-clean-reconciliation` (campaign `turboquant-refinery-r01-eq1`).
**Engineering outcome:** `ENGINEERING_RUN_COMPLETE`. Of the 21 planned protected commands, 18 have PASS receipts: the 15 measurement and verification commands, plus `finalize-v04`, `reports-v04` and `library-manifest-v04`. `library-register-v04` has a FAIL receipt (manifest status rejected; command ID consumed). `library-readback-v04` and `library-readback-audit-v04` were not run through the protected wrapper. Registration was performed by direct CLI call as described in `CORRECTION-NOTE-v01.md`.
**Scientific disposition:** `INCONCLUSIVE` (recommended; AI-only, proposed). See `TQ-EQ1-V04-SCIENTIFIC-CLOSEOUT.corrected-v01.md`.
**Evidence class:** developmental, proposed. Scientific promotion: false. Production and integration authority: none.

## Custody

- Freeze A: `freeze-a-v04.json` (manifest sha256 `a0fb9387…`); receipt `freeze-a-v04-receipt.json` (sha256 `800fc6f5…`).
- Freeze B: `freeze-b-v04.json`; archived executables bound to Freeze A.
- Source reconciliation at finalization: PASS. 3,105 bound inputs; missing, changed and added all empty.

## Verification

- Correctness: PASS. Fixtures 336/336, numeric boundary 48/48, invalid-input 6/6, zero failures.
- Output parity: PASS. 342 timing pairs, 42 allocation pairs, 12 lifecycle pairs; zero failures.
- Coverage: timing 684/684; allocation 84/84; lifecycle 24/24; phase records 20/20; process-memory observations 8/8.
- Release command receipts: 15 passed, 0 failed. The inherited debug allocation-test stack-overflow residual was not retested.

## Economic measurements (V04, from `execution-finalizer-v04.json`)

- Timing: 50 cells. Median cell ratio direct/baseline 0.9292 (−7.08%). 40 cells faster, 10 slower. Aggregate change −6.03% (32.80 s baseline, 30.82 s direct).
- Allocation: 14 cells. Median requested-allocation reduction 48.86%; median peak-live-increment reduction 48.67%. Retained output unchanged at cell median level (two individual baseline calls differ; see the closeout).
- Process memory: coarse sampled observations only. No RSS or private-bytes reduction claim.

## Integrity limits

- V04 was not pooled with V03. V03 remains complete historical evidence with a non-promotable disposition.
- V04 release tests do not retest the inherited intermittent debug stack-overflow behavior.
- The latency sign reversal between V03 (+3.34%) and V04 (−7.08%) is not explained by this evidence.

This report does not authorize EQ1B, product integration, deployment, or production use.
