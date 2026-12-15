# GR-03 TERMINAL Run Summary

- **Seed:** `3076621941808961764`
- **P2 subset seed:** `1911280263988124225`
- **Disposition:** `QUALIFIED`

## Population & Audit

- Trials: 256 (`S`: 112, `D`: 144)
- Held-out families present (7): F05, F07, F08, F09, F11, F12, F14
- Status audit mismatches: `0` | Held-out people in acquisition: `0`

## Conformance

- Eligible identified exact: `152/152`
- Structural eligible rate: `74/74` (100.0%)
- Joint S eligible qualified: `26/26` (100.0%) | Joint D eligible qualified: `26/26` (100.0%)
- Forced singletons: `0` | Unauthorized pubs: `0` | World digest violations: `0` | Replaced interpretations: `0`
- Exhaustive reference parity (S): `0/112` mismatches (`PASS`)

## Principal Findings (1-8)

1. **Coverage (eligible):** all `152/152` (100.0%, 95% CI [0.976, 1.000]); dev families `119/119`; unseen families `33/33` (100.0%, 95% CI [0.894, 1.000])
2. **Observation efficiency:** mean first-singleton obs `2.33` (max `10` vs ceil(log4 32)=`3`); mean semantic obs `5.53`; applicability obs `45`
3. **Underdetermination:** observed `52` (expected `52`); P2 direct underdetermined `13`/16 -> P2 composed identified `14`/16
4. **Out-of-space:** identified `8/16`, false publications `8/16` (95% CI [0.247, 0.753])
5. **Applicability generalization:** qualification `160/160`; later near-miss false matches `0/640` (95% CI [0.000, 0.006])
6. **Compositional transfer:** conditional `1368/1440` (95.0%, 95% CI [0.937, 0.961]); end-to-end eligible `1368/1368` (100.0%)
7. **Registry interference:** cumulative base `159/160`, ID collisions `1` (full bank checked `160`, collisions `0`)
8. **Resource cost:** synthesis p50/p95 `1.68/9.24 ms`; restriction `0.74/10.89 ms`; K0 `0.16/2.81 ms`; application `129.3/404.0 us`

## Condition Replays (Joint)

| Condition | Eligible exact | Published | Underdetermined | Unsupported | Transfer (applicable) | Transfer (all) |
|---|---|---|---|---|---|---|
| P1 | 56/56 | 56 | 2 | 6 | 112/112 | 112/492 |
| P2-direct | 2/2 | 2 | 13 | 1 | 4/4 | 4/116 |
| P2-composed | 14/14 | 14 | 1 | 1 | 112/112 | 112/116 |

## Baselines & Ablations

| ID | Eligible exact | Published | Forced singletons | OOS pub | Near-miss false | Transfer |
|---|---|---|---|---|---|---|
| B0 | 0/112 | 0 | 0 | 0 | 0/0 | 0/2143 |
| B1 | 60/152 | 65 | 1 | 4 | 0/260 | 549/1413 |
| B2 | 57/152 | 71 | 8 | 6 | 0/284 | 558/1494 |
| B3 | 152/152 | 185 | 52 | 8 | 0/740 | 1512/1665 |
| ABL-no-restriction | 66/152 | 66 | 0 | 0 | 0/264 | 594/1368 |
| ABL-no-qualification | 152/152 | 160 | 0 | 8 | 0/640 | 1368/1440 |
