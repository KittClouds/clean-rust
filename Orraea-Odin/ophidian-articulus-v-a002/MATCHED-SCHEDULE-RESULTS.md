# MATCHED-SCHEDULE CAUSAL REPLAY (`REC-08`, `S0..S6`)

**`S1_SELF_REPLAY == S0_NATURAL_V6` bit-exact verified** on `R1_H5=true`, `N1_H5=true`, and `N1_H7=true`.

| Arm | `N1_H5` Net/life | Probes | Adoptions | `N1_H7` Net/life | Probes |
| --- | ---: | ---: | ---: | ---: | ---: |
| `S0_NATURAL_V6` | 361,114 | 28 | 127 | 340,149 | 58 |
| `S1_SELF_REPLAY` | **361,114** | 28 | 127 | **340,149** | 58 |
| `S2_STATIC_TIMES` | **363,532** | 28 | 127 | 331,289 | 58 |
| `S3_STATIC_TIME_ID` | **361,114** | 28 | 127 | **340,149** | 58 |
| `S4_V6_STATIC_SCHED` | **369,968** | 40 | 126 | **352,808** | 44 |
| `S5_RAND_MATCHED` | 359,391 | 27 | 125 | 320,794 | 52 |
| `S6_SHUFFLED_MULTI` | 354,400 | 28 | 116 | 326,743 | 58 |

## Causal Conclusion

**`V6`'s behavior is 100% schedule-mediated.** Giving static `V5` `V6`'s exact probe times and relationship IDs (`S3`) reproduces `S0` identically on both `H5` and `H7`. Conversely, giving `V6` static `V5`'s schedule (`S4`) *improves* net utility by **`+8,854`** on `H5` and **`+12,659`** on `H7`. Randomizing (`S5`: `-19,355` on `H7`) or shuffling (`S6`: `-13,406` on `H7`) the schedule substantially degrades performance, confirming temporal placement matters even though static `V5`'s schedule outperforms `V6`'s acquired one.
