# BANK-08 Stage 08D Result v01

**Disposition:** PASS for an in-memory operational projection smoke only. This is not an independent cohort or generalization result.

## Result

The frozen 08B factory matrix was projected into simple two-exit route choices and evaluated through the public-only exact reference reader:

- Families: 48
- Route decisions: 1,152
- Identifiable and selected: 358/358 correct
- Ambiguous and returned as unknown: 794
- Incorrect selected routes: 0
- Persisted corpus rows: 0

These counts reproduce the 08B information-identifiability structure by construction. The result confirms that public experience can be passed through a route-action interface and that the reader abstains where the exact rule is not identified. It does not test a learned participant, multi-step planning, physical topology, or transfer to a new mechanism.

The first test attempt used a rank-2 family and asserted that at least one query must be identifiable; that assumption was invalid for that fixed sample. The test was corrected to use a declared full-rank fixture. The complete matrix remains unchanged, and the final smoke retains all 48 families without selection by observed system advantage.

## Verification

- `cargo test --locked --offline`: 5 integration tests passed; 0 failed.
- `cargo clippy --locked --offline --all-targets -- -D warnings`: passed.
- `operational_smoke`: passed; `consistent=true`.
- Reader signature accepts `PublicNavigationTask` only; evaluator labels remain in a separate type.

## Bound artifacts (SHA-256)

- `CONTRACT-v01.md`: `6122C51C0A731D1FFF0420D3ACDCD8F0724EEBAB58578781AE12960CDF3468C4`
- `Cargo.toml`: `E35C1265E8D2F8E1547640B3FE48F5F93E0AA37FFE847A37EADB19F422342340`
- `Cargo.lock`: `E2135FD485080DA8AEEE65979A55E82BF40E6E2DFA7E2DB69525D22459DF801E`
- `src/lib.rs`: `40BAB7A87BC997E820B5ED22C6414D7004EB469D4F4B6449489DB5A685DF024E`
- `src/bin/operational_smoke.rs`: `11E1A4520320B24C0DC001897A036203D73E9A7F422007AE966A3B439426C821`
- `tests/operational.rs`: `69DC9F7E825CD9928DDB3AA31AE484E5FD4E3B17FE9386EDA8492DA1955CBE68`
- Test executable `operational-7522fb84f49c413b.exe`: `72B3C8198F4E69BEE4055E080B60F2F11E9579D03108A959C00798F8BE9909D5`

Build target: `D:\phoenix-target-overgraph\bank08-08d` because `G:` is not mounted in this session. Inputs and source remain in the repository on `C:`.
