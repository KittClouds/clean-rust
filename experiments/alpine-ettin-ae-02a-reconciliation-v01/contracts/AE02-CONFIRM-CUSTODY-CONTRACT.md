# AE-02 Confirmation Population Custody Contract

## 1. Status of Historical AE-01 Confirmation Population
- `D:\Kinetic-Kammi\Research-Banks\AE-01\populations\confirm_custody\ae_confirm.jsonl` (`1,200` episodes, `sha256=8df5dc8bdc28f6c74e8c1904d4ace5401251fc57b01768e423a8731ac1a39e70`) has already been evaluated once against frozen AE-01 specimens (`CONFIRMATION-EVALUATION-RAW.json`).
- **Binding Rule:** As of `AE-02A`, `AE-01 ae_confirm.jsonl` is permanently classified as **`EXPOSED_REGRESSION_EVIDENCE`**. It is mirrored only by cryptographic reference in `D:\Kinetic-Kammi\Research-Banks\AE-02\regression_exposed\AE01-EXPOSED-REGRESSION-LOCK.json` and may never be used to claim unseen confirmation in `AE-02`.

## 2. Why AE-01 Path Checks Were Insufficient
- In `AE-01`, `ae_confirm.jsonl` was materialized on disk before training/selection in a normal user-writable folder (`populations\confirm_custody\`), protected only by substring filename checks inside training helpers (`assert_non_confirm_path`). That did not establish independent pre-freeze custody isolation.

## 3. Independently Enforced `AE-02` Confirmation Isolation (`ae02_custody_gate`)
To close `AE-02A`, `D:\Kinetic-Kammi\Research-Banks\AE-02\confirm_custody\` operates under **Pre-Freeze Non-Existence + Standalone Rust Verifier Custody Gate (`ae02_custody_gate.exe`)**:
1. **Pre-Freeze Non-Existence:** During `AE-02` model design, training, and hyperparameter/architecture selection, `D:\Kinetic-Kammi\Research-Banks\AE-02\confirm_custody\` MUST contain **zero** `.jsonl` confirmation episode files (`CUSTODY-VAULT-POLICY.json` only, read-only attribute enforced). Any pre-freeze `.jsonl`/`.parquet`/`.json` episode payload placed inside `confirm_custody\` triggers immediate `CUSTODY_VIOLATION_PREFREEZE_LEAK` failure in `ae02_custody_gate audit-pre-freeze`.
2. **External Entropy Separation:** Future `AE-02-CONFIRM` generation requires a separate verifier-only runtime entropy seed (`AE02_CONFIRM_VERIFIER_SEED` or external verifier custody secret) NOT derived from `AE-01` or `AE-02` training/dev seeds.
3. **Fail-Closed Multi-Lock Unlock:** `ae02_custody_gate check-confirm-unlock` refuses to unlock confirmation generation/evaluation unless ALL hold simultaneously:
   - Valid `AE02-STATISTICAL-PRECOMMITMENT.json` exists with non-empty planned comparisons and `bootstrap_resamples >= 2000`.
   - Valid `AE02-SPECIMEN-FREEZE-MANIFEST.json` exists where every listed frozen artifact/checkpoint exists on disk and matches its recorded `sha256` byte-for-byte.
   - `OPEN-EXCLUSION-MANIFEST.json` locks SHA-256 + vocab/verb/skeleton exclusion sets across ALL open AE-02 splits AND AE-01 `EXPOSED_REGRESSION_EVIDENCE`.
   - Verifier-supplied `AE02_CONFIRM_VERIFIER_SEED` (`>= 16` chars, non-empty) and `--confirm-pass-nonce` are provided for single-pass evaluation.
   - After one-shot execution, `CONFIRM-PASS-LOCKED.json` is written atomically and read-only; subsequent unlock calls fail-closed unless an explicit new Owner GO version is commissioned.
