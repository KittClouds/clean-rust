# BANK-08 08B Procedural Factory — Result v01

**Disposition:** `PASS_FACTORY_SMOKE`; factory invariants and independent exact oracle comparison pass. No learner result or qualification claim.

**Run identity:** `bank08-08b-factory-smoke-v01-attempt-02`  
**Date:** 2026-12-02  
**Source root:** `C:\code land\clean-rust\experiments\ff-s15-bank-08\08B`  
**Build target:** `D:\phoenix-target-overgraph\bank08-08b`  
**Rows written:** 0 (all families were constructed and checked in memory).

## Smoke outcome

- 48 deterministic families: 3 declared seed domains × 4 support-rank values × 2 support counts × 2 coordinate conventions.
- Dimension 8; target ranks 2, 4, 6, and 8; support counts 8 and 16; 24 unique query inputs per family.
- 1,152 generated queries cross-checked between the 08A elimination solver and a separately implemented exhaustive coefficient enumerator: **1,152/1,152 matched**.
- Across this fixed smoke only: 358 queries were identifiable and 794 ambiguous under the exact support constraints.
- Every realized rank matched its requested rank; query inputs were unique and absent from the support-input set.
- The coordinate-permutation control preserved support labels, query labels, compatible-rule counts, and each matched query's posterior output counts.
- Split seed domains were disjoint in the smoke matrix. This is a deterministic construction check, not evidence of held-out generalization.

## Verification and retained failure

- `cargo test --locked --offline`: **3 passed, 0 failed**.
- `cargo clippy --all-targets -- -D warnings`: passed on the final source.
- `cargo run --bin factory_smoke`: returned the counts above and `corpus_rows_written=0`.
- The first Clippy attempt failed on an invalid `Copy` derive for an error enum containing a non-`Copy` field. The derive was removed; the failed attempt is recorded here and the final tests/Clippy were rerun successfully.
- The factory uses only deterministic seed streams and exact algebra. It does not inspect contender behavior, train a model, or choose families based on outcome.

## Bound identities

SHA-256 values are lowercase-normalized for presentation.

| Artifact | SHA-256 |
|---|---|
| `CONTRACT-v01.md` | `6ec84827a90619697f879571541ff14ce130bfebe8e38366144ec15c441a2b53` |
| `Cargo.toml` | `78ba943ea22b74b782618141c7d598a9c0251bc0c3552cfda68a8713810ce072` |
| `Cargo.lock` | `e35ecf802f596055f94371862fc6818468fcdcaefcea30a03933377afd4f851` |
| `src/lib.rs` | `0ee40923a7e6e4c3833a28a4394a3867555c5cdcb92dfb5195f826482947afff` |
| `src/bin/factory_smoke.rs` | `a73fadb2a34d7fb66b8002bfcc3dd7540a42d4b9118c0339d1973d88bf345344` |
| `tests/factory.rs` | `5be33521fa64d06a1f4490bb4b1a5a53f02f8bc43eacb364704121c2268ab17a` |
| `factory_smoke.exe` | `de3e990a561e158097427013309b01712253ef39605e8b937609e907d480c45c` |
| `factory` test executable | `88965895235460cf7e96f6984e79142f96e814f28c64ef6bd882861139ed0b67` |

## Next stage gate

08C may implement causal intervention *contracts and controls* using opaque mechanism-state handles. It must not assume every architecture exposes internal state or supports snapshot exchange. Unsupported interventions are recorded as unavailable, not scored as mechanism failures. No participant mechanism is enrolled by this result.
