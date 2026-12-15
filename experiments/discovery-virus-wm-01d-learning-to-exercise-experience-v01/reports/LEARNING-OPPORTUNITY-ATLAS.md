# Learning Opportunity Atlas (`Stage D1-B` · `LO01..LO13`)

- **Populations Audited:** `DA-ACQ` (`475` clean docs), `DA-CAL` (`163` clean docs), and `DA-REG` (`326` exposed regression docs). `DA-SELECT` (`160`) remains strictly unopened.

## 1. `LO01..LO13` Opportunity Breakdown

| Family / Quantity | `DA-ACQ (475)` | `DA-CAL (163)` | `DA-REG (326, Diag)` |
| :--- | ---: | ---: | ---: |
| Gold `entity_sup` occurrences | 21371 | 10221 | 20417 |
| Gold `type_sup` (`K=4`) occurrences | 7684 | 2735 | 15478 |
| Total `P6` candidate spans | 154726 | 75662 | 200783 |
| `LO01` Gold unproposed by frozen `P6` | 6919 | 4277 | 7930 |
| `LO02` Gold rejected (`q < tau_exist` or `BC1`) | 7051 | 3164 | 6141 |
| `LO03` Admitted gold wrong supported type | 1486 | 491 | 1405 |
| `LO04` Admitted gold wrong ontology (`OOO`) | 110 | 30 | 177 |
| Admitted joint residuals (missed gold + verified FP) | 7698 | 3649 | 8223 |
| — Unbridged under deterministic `DD4` (`LO05+LO10`) | 3995 | 1615 | 4849 |
| `LO05` Same-cluster P6 witness exists, unacquired by `DD4` | 183 | 53 | 232 |
| — Recoverable by `DD3` (`AQ1/AQ3/AQ5/AQ6`) | 26 | 10 | 22 |
| — Recoverable by bounded `P_learned` (`<=24` shortlist) | 161 | 41 | 169 |
| `LO10` Isolated singleton (no admitted same-cluster witness) | 3812 | 1562 | 4617 |
| `LO06` Witness acquired, wrong cluster/identity | 1879 | 1098 | 2448 |
| `LO07` Correct identity witness, unreliable value | 1531 | 868 | 555 |
| `LO08` Correct reliable witness ignored (`g=0`) | 159 | 39 | 197 |
| `LO09` Harmful evidence exercised (damage) | 0 | 0 | 0 |
| `LO11` Competing surface identities (`AQ7` / >=2 hyp) | 2249 | 1284 | 1740 |
| `LO12` Stopped / pruned difference (`DD4` vs `DD3`) | 19 | 4 | 15 |
| `LO13` Official deferral (`EntityTypeUnknown`) | 89 | 34 | 93 |
