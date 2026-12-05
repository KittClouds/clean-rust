# REPRODUCTION · The Casting release

Attempt `genesis-foundry-i-casting-20261205-v01`. These steps reproduce the released evidence on a Windows x86-64 machine with a Rust toolchain and Python 3.13. Commands are PowerShell. Use an empty output directory for every step that writes artifacts.

## 1. Check the release files

Compare the SHA-256 of each file with `RELEASE-MANIFEST-V01.json`:

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath "release\LOCKED-DEPENDENCIES\Cargo.lock"
```

The lock file should report `1ea7a9a6bf99ea8ed23b00995b3667ede9cf479716303be09a1a68179125f146`.

## 2. Build the golden verification executable from the release copy

```powershell
cd release\VERSIONED-SOURCE\workspace
$env:CARGO_TARGET_DIR = "C:\path\to\an-empty-target-directory"
cargo build --locked --offline --release -p genesis-core --features refinery_diagnostics,slipstream --bin genesis-refinery-golden
```

The attempt's own reproduction finished in about 1 minute 47 seconds with a fresh target directory. A reused target can make cargo skip the rebuild. Use a fresh target to make the build meaningful.

## 3. Run the compiled-reopen golden check through GNRF v2

```powershell
& "$env:CARGO_TARGET_DIR\release\genesis-refinery-golden.exe" verify "C:\path\to\an-empty-output-directory" --compiled-format v2
```

Expected JSON: `"compiled_format":2`, `"checked":7120`, `"mismatches":0`. The command writes the retained artifacts into the output directory. The five resulting artifacts should match the SHA-256 values in `RELEASE-MANIFEST-V01.json`, under the `receipts/golden/v2-dense` entries of the attempt.

## 4. Independently verify the S01 pair

```powershell
python -I release\VERIFICATION-TOOLS\scripts\verify_casting_representation.py release\REPRESENTATIVE-ARTIFACTS\s01-v1.gnr release\REPRESENTATIVE-ARTIFACTS\s01-v2.gnrf --out C:\path\to\s01-verify.json --expected-v1-sha256 be1083743f7dc6024b04112c90352e42cd6b041a15984885b6b05500a0624eaf
```

Expected: the canonical metadata and canonical state are equal, and the logical generation identity is equal. Omit `--skip-controls` to run the negative controls.

## 5. Run the malformed-artifact controls on the v2 artifact

```powershell
python -I release\VERIFICATION-TOOLS\scripts\casting_malformed_controls_v02.py release\REPRESENTATIVE-ARTIFACTS\s01-v2.gnrf C:\path\to\s01-malformed.json
```

Expected: 9 of 9 controls pass.

## 6. What this reproduction does not cover

- The SCALE100K independent verification. The full validation timed out at 901 s, and the comparison-only mode was not a complete validation (`reports/CASTING-INDEPENDENT-VERIFIER-RECEIPTS-V01.md`). Do not expect a SCALE100K full-validation result from these steps.
- The 1M population, which was not run.
- Platforms other than Windows x86-64.
- The parallel-execution stability of the new v2 test. The native suite passes serially; one parallel run failed (R-02).
