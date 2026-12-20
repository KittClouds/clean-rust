# GEN-04 H2 Power Engineering v02 — evidence index

Package root: `C:\code land\clean-rust\experiments\genesis-gen-04\h2-power-v02\`.
Generated outputs are immutable qualification receipts; do not rerun over these
paths. All SHA-256 values were checked after the final test pass.

## Review documents

| Artifact | SHA-256 |
|---|---|
| `REPORT.md` | `89B2C4DE2F56D3567B0CFCA9C19FB529B4F856C887669D546383FCECE555B49A` |
| `MATH_REVIEW.md` | `211E2458A3AED9CDCF88ACA7838ED6A44A1895A81AF69BBC480E88946FE23EDB` |
| `PREREGISTRATION.md` | `FB67DB0C0720D5547D90EDB3D19EFD9526BEC45689A6A13AC7EFBE3AB792D182` |
| `FREEZE_RECEIPT.md` | `2ECE801C43FB55C028DD999364D8A5F89D851AEECC481B65CFEA2BC694AB948B` |
| `EQUIVALENCE_BOUNDARY_SUPPLEMENT_FREEZE.md` | `19C6E6E421EB9CB159659722571DF3B900BC8DB6E63B7B35842B4C5EA9649F6E` |

## Frozen implementation and execution artifacts

| Artifact | Bytes | SHA-256 |
|---|---:|---|
| `Cargo.toml` | 189 | `9CCB82F8353B4EA374B20F4CCA7EF3A8FF48B9CF0C2FC8D1679D675ADDA6792C` |
| `Cargo.lock` | 162 | `5A1F43F87A210DBDF000405ECA2790D4FC61492EBD26639D8D9E314A4DFAE370` |
| `src/main.rs` | 653 | `C1E39860292BA0429F512E14E1F084E6411EF8678E9A0C7E3B70A478D8BC57B8` |
| `src/math.rs` | 11,527 | `5B181A9B41865B4F73330631791512C457BA7186AD54CF9B7F4E0F60C656F75E` |
| `src/dgp.rs` | 12,026 | `CC4993973F59ECAA4BBB3BC9D979F0495A635385A13A76BB6E913370B2F5816E` |
| `src/run.rs` | 9,442 | `0CF585222E0584D2138B5CE40774BCE35A4410C2FF8E6F5EBB8122D005D9B506` |
| `src/bin/eq_boundary_supplement.rs` | 4,677 | `A964517F743AF356C7474A921F297886E472A0AD8D430F956CE28BF1DC9A7F80` |
| Main release executable (`D:\phoenix-target-overgraph\gen04-h2-power-v02\release\gen04-h2-power-v02.exe`) | 266,240 | `D9ED25B381630C107FFAC24E712E9D1E847EDFD4E56A48D107D5D6AEF29EE4C0` |
| Supplement release executable (`D:\phoenix-target-overgraph\gen04-h2-power-v02\release\eq_boundary_supplement.exe`) | 212,992 | `0AAC84FF582C48D9FB7CE8997108675201B168B33AB5BAB94C7DD657E4E7A2A1` |

## Run outputs

| Artifact | Bytes | SHA-256 | Content |
|---|---:|---|---|
| `results/development/qualification.csv` | 3,267 | `69186D68C4126811EE68B7BAD1583E915DAB524E2ECDD0C48DA850E03844A2C8` | Development smoke only |
| `results/development-repeat/qualification.csv` | 3,267 | `69186D68C4126811EE68B7BAD1583E915DAB524E2ECDD0C48DA850E03844A2C8` | Byte-identical smoke repeat |
| `results/qualification/qualification.csv` | 118,704 | `411839E47E9F20C09220B2DEBDCA0F72887176F80FFD2ADDF46CE9642978D872` | 420 rows; 2,000 repetitions per fixture |
| `results/qualification/qualification.json` | 336,119 | `28F0846ED74A5249E10407CF263197A77DCE9ADAE72C0AF2CDEE92C82AEA7FBA` | 420 rows; synthetic-only; `prospective_consumed=false`; 75.850406 s |
| `results/equivalence-boundary/equivalence_boundary.csv` | 14,001 | `BD214BF328AF27B60561CD64D2B26B6F95303CDE7FC30A13F0F315B4AE2A0D28` | 90 targeted boundary rows; 2,000 repetitions each |
| `results/equivalence-boundary/equivalence_boundary.json` | 37,599 | `54858F4AF30346E956699A60C781AB2B12678DC7204E9CEB761F2386B3CFDC7A` | 90 rows; schema `gen04_h2_equivalence_boundary_supplement/v1` |

The supplement CSV digest is `BD214BF328AF27B60561CD64D2B26B6F95303CDE7FC30A13F0F315B4AE2A0D28`.

## Preserved earlier records and canonical identities

- Earlier Branch B results remain at
  `../h2-feasibility-v01/QUALIFICATION_RECONCILIATION.md` and its referenced
  JSON receipts; this package did not overwrite or reinterpret them.
- Canonical V02.1 `stats_lock.rs` SHA-256:
  `17D0FA92048487C50078C8509605C5B8ECD115AE7D60CC442949B81D66FA626F`.
- Preserved V02.2 `stats_lock_v02_2.rs` SHA-256:
  `C7803E78E0541FEF5D1B67EBACC18D25A024FB711EBE55E1E4E8A67722865848`.
- Both identities matched after the synthetic runs. No forecast file body was
  opened or consumed.

## Verification record

- Main candidate tests before freeze: 11 passed, 0 failed.
- Supplement-focused shared DGP/math tests before the supplement run: 9 passed,
  0 failed.
- Final `cargo test --manifest-path Cargo.toml`: main binary 11/11 and
  supplement binary 9/9 passed (20 test executions; shared module tests run in
  each binary).
- Both output JSON files parse; main has 420 rows and records
  `synthetic_only=true`, `prospective_consumed=false`; supplement has 90 rows.
- Development smoke CSVs are byte-identical.
- Runtime costs and numerical limitations are summarized in `REPORT.md`.

No production or promotion state changed. This package is for dual-scientist
review and subsequent Owner decision only.
