# GR-03 DEVELOPMENT Run Summary

- **Seed:** `20261209`
- **P2 subset seed:** `5778771729523163481`
- **Disposition:** `QUALIFIED`

## Population & Audit

- Trials: 256 (`S`: 112, `D`: 144)
- Held-out families present (0): 
- Status audit mismatches: `0` | Held-out people in acquisition: `0`

## Conformance

- Eligible identified exact: `161/161`
- Structural eligible rate: `80/80` (100.0%)
- Joint S eligible qualified: `28/28` (100.0%) | Joint D eligible qualified: `28/28` (100.0%)
- Forced singletons: `0` | Unauthorized pubs: `0` | World digest violations: `0` | Replaced interpretations: `0`
- Exhaustive reference parity (S): `0/112` mismatches (`PASS`)

## Principal Findings (1-8)

1. **Coverage (eligible):** all `161/161` (100.0%, 95% CI [0.977, 1.000]); dev families `161/161`; unseen families `0/0` (0.0%, 95% CI [0.000, 1.000])
2. **Observation efficiency:** mean first-singleton obs `2.23` (max `10` vs ceil(log4 32)=`3`); mean semantic obs `5.53`; applicability obs `49`
3. **Underdetermination:** observed `54` (expected `54`); P2 direct underdetermined `14`/16 -> P2 composed identified `14`/16
4. **Out-of-space:** identified `8/16`, false publications `8/16` (95% CI [0.247, 0.753])
5. **Applicability generalization:** qualification `169/169`; later near-miss false matches `0/676` (95% CI [0.000, 0.005])
6. **Compositional transfer:** conditional `1449/1521` (95.3%, 95% CI [0.941, 0.963]); end-to-end eligible `1449/1449` (100.0%)
7. **Registry interference:** cumulative base `164/169`, ID collisions `5` (full bank checked `169`, collisions `0`)
8. **Resource cost:** synthesis p50/p95 `1.40/9.09 ms`; restriction `0.71/10.37 ms`; K0 `0.16/2.97 ms`; application `104.0/332.2 us`

## Condition Replays (Joint)

| Condition | Eligible exact | Published | Underdetermined | Unsupported | Transfer (applicable) | Transfer (all) |
|---|---|---|---|---|---|---|
| P1 | 56/56 | 56 | 4 | 4 | 112/112 | 112/520 |
| P2-direct | 0/0 | 0 | 14 | 2 | 0/0 | 0/130 |
| P2-composed | 14/14 | 14 | 0 | 2 | 126/126 | 126/130 |

## Baselines & Ablations

| ID | Eligible exact | Published | Forced singletons | OOS pub | Near-miss false | Transfer |
|---|---|---|---|---|---|---|
| B0 | 0/112 | 0 | 0 | 0 | 0/0 | 0/2206 |
| B1 | 82/161 | 86 | 0 | 4 | 0/344 | 738/1485 |
| B2 | 59/161 | 70 | 9 | 3 | 0/280 | 594/1548 |
| B3 | 161/161 | 190 | 54 | 8 | 0/760 | 1593/1710 |
| ABL-no-restriction | 76/161 | 76 | 0 | 0 | 0/304 | 684/1449 |
| ABL-no-qualification | 161/161 | 169 | 0 | 8 | 0/676 | 1449/1521 |
