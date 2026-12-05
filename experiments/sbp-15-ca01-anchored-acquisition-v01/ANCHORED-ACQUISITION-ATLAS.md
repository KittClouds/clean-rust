# ANCHORED ACQUISITION ATLAS (`Stage P1 · Exhaustive 1,296 GL(2,2) Chains`)

- **Exact Clean Reciprocal (`R2`):** `1296 / 1,296` (`1.0000`), `donor_off = 1.0000`, retention trajectory `0 -> 1 -> 2 -> 3 -> 4` on `100%` of chains.
- **Acquisition Productivity (`3.6`):** `4.0000` obligations acquired per chain vs `3.1065` distinct transformations (`6*(1-(5/6)^4) = 3.1065` theoretical expectation!).
- **Causal Enablement:** `R0_isolated` `1.000` (`M0` only), `R1_oneway` `2.000` (`M0, M1`), `R7_withheld_new` `[0, 0, 0]` identified when new support withheld (`0`!).
- **Matched Sham Control (`R8`):** `204 / 1,296` (`0.1574` = exact `1/6` chance-correct retained!).

| Arm | Exact Full Chain | Stage Rates (M0,M1,M2,M3) | Obligations | Distinct | Obs Msgs | Bridge Msgs | Total Bytes |
|---|---:|---|---:|---:|---:|---:|---:|
| R0_isolated | 0 (0.0000) | `[1.0, 0.0, 0.0, 0.0]` | 1.00 | 1.00 | 8.0 | 0.0 | 1281.1 |
| R1_oneway | 0 (0.0000) | `[1.0, 1.0, 0.0, 0.0]` | 2.00 | 1.83 | 8.0 | 1.0 | 1508.1 |
| R2_reciprocal | 1296 (1.0000) | `[1.0, 1.0, 1.0, 1.0]` | 4.00 | 3.11 | 8.0 | 3.0 | 1961.9 |
| R3_raw_fwd | 1296 (1.0000) | `[1.0, 1.0, 1.0, 1.0]` | 4.00 | 3.11 | 20.0 | 0.0 | 3202.9 |
| R4_centralized | 1296 (1.0000) | `[1.0, 1.0, 1.0, 1.0]` | 4.00 | 3.11 | 8.0 | 0.0 | 1281.1 |
| R5_product_only | 6 (0.0046) | `[1.0, 0.166667, 0.166667, 0.166667]` | 0.00 | 0.00 | 8.0 | 0.0 | 1281.1 |
| R6_supplied_anchor | 1296 (1.0000) | `[1.0, 1.0, 1.0, 1.0]` | 3.00 | 2.11 | 6.0 | 3.0 | 1641.7 |
| R7_withheld_new | 0 (0.0000) | `[0.0, 0.0, 0.0, 0.0]` | 0.00 | 0.00 | 0.0 | 0.0 | 0.0 |
| R8_sham_bridge | 204 (0.1574) | `[1.0, 0.157407, 0.157407, 0.157407]` | 0.00 | 0.00 | 0.0 | 0.0 | 1961.9 |
