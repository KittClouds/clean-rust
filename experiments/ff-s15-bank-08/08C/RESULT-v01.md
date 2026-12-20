# BANK-08 Stage 08C Result v01

**Disposition:** PASS for paired-intervention contract checks only. No participant or learning mechanism was run.

## Verification

- `cargo test --locked --offline`: 5 integration tests passed; 0 failed.
- `cargo clippy --locked --offline --all-targets -- -D warnings`: passed.
- `cargo fmt --check`: passed after formatting.
- A first compile caught a missing reset helper; the versioned source was repaired before the passing run. The initial compile failure is retained here rather than erased.

The tests accept matched freeze/update, reset, restore, exchange, and exact exposure reversal; reject probe and update-mode confounds, mixed interventions, invalid restore identity, self-exchange, and non-reversed exposure; and keep unsupported adapter operations distinguishable from measured failure.

## Interpretation limits

This stage validates requested contrast structure, not execution. Digests are bindings, not authentication; a future adapter must provide independent operation receipts. `UNSUPPORTED` means the adapter lacks a declared capability and is not a negative scientific outcome. No model state is inspected or changed.

## Bound artifacts (SHA-256)

- `CONTRACT-v01.md`: `BE0514782C5E3C2FD5E50B851EFDF3462F465333C9AC73D1A258E009D57234AF`
- `Cargo.toml`: `6CF48638CEA25C839DFDD1F9BE89234E88FC2E8AFAAC82515631365CBC716A76`
- `Cargo.lock`: `E3919D30143CE79D1DF3B24CE555F7B43FFCA7D88ED4D5F7E3943901C6BF4CDA`
- `src/lib.rs`: `83EFAF4DD54E1D282599EF8CEFCE7EF13893A3CFA8316465A3F2AF49D6740CB0`
- `tests/pairing.rs`: `358F443A0A4352A8BABEEC1E598BEAF143D12683AACFB961948B29C971753BD9`
- Superseded pre-tightening test executable `pairing-36ff6dbad596f903.exe`: `1D5CA49067D4ED9493753FEF8C237CC422252B6CEB7FD844965A16EFF23C6055`
- Final test executable `pairing-36ff6dbad596f903.exe`: `C8188329F69E851239613607483225E4AC650A4B0F02050CA5CC1D39E4C58D44`

The final validator also requires the update mode to precede exposure and represents an absent exchange digest explicitly rather than reserving an all-zero digest.

Build target: `D:\phoenix-target-overgraph\bank08-08c` because `G:` is not mounted in this session. Source and test inputs remain in the repository on `C:`.
