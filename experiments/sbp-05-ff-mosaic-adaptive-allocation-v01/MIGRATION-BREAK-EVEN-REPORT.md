# Migration Break-Even Report (`H* = C / g`)

- On `W06_recurring_H200` (`T=1,000`, `H=200 >> H*`), `C08_cost_aware_online_192B` achieves **`+3.77%`** loss reduction vs. `C02_fixed_CFG5_hybrid` and regret **`+0.09`** vs. the best fixed single mode in hindsight (`C09`).
- Cold-start warmup (`8`-tick cache fill penalty) + explicit migration cost `C` (`12..38`) are charged honestly on every switch (zero free state recovery).
