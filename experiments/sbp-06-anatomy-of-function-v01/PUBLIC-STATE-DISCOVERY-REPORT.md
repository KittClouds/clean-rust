# Public State Discovery Report (`SBP-06 Stage C`)

Fresh `EVAL_PRIMARY_FAM` worlds (`120` paired episodes/regime). Zero latent labels exposed to `H0..H3`.

## Regime R1 (`Multi-Step Intervention 2-of-6 Features`, Distractors Present)

| Mechanism | Pers (B) | Peak (B) | Vs History (%) | Eval Acc [95% CI] | Closure Err |
|---|---|---|---|---|---|
| `H0_Full_Public_History_288B` | `288` | `352` | `+0.0%` | `0.6496` [0.6360, 0.6645] | `0.0000` |
| `H1_Explicit_Suff_Stat_28B` | `28` | `44` | `+90.3%` | `0.9990` [0.9969, 1.0000] | `0.0000` |
| `H2_Public_Quotient_36B` | `36` | `96` | `+87.5%` | `0.9990` [0.9969, 1.0000] | `0.0000` |
| `H3_1Step_Feature_Select_48B` | `48` | `80` | `+83.3%` | `0.8019` [0.7833, 0.8210] | `0.2021` |
| `H4_Oracle_Quotient_Diag` | `28` | `44` | `+90.3%` | `1.0000` [1.0000, 1.0000] | `0.0000` |
| `H5_No_Memory_0B` | `0` | `0` | `+100.0%` | `0.4977` [0.4836, 0.5120] | `1.0000` |

## Regime R3 (`Latent Unidentifiable Twin` — Information Access Negative Control)

| Mechanism | Eval Acc [95% CI] | Notes |
|---|---|---|
| `H0_Full_Public_History_288B` | `0.5040` [0.4897, 0.5173] | Public arms stay bounded near 0.50; H4 segregated oracle = 1.0000 |
| `H1_Explicit_Suff_Stat_28B` | `0.5048` [0.4923, 0.5194] | Public arms stay bounded near 0.50; H4 segregated oracle = 1.0000 |
| `H2_Public_Quotient_36B` | `0.5038` [0.4901, 0.5203] | Public arms stay bounded near 0.50; H4 segregated oracle = 1.0000 |
| `H3_1Step_Feature_Select_48B` | `0.4979` [0.4820, 0.5123] | Public arms stay bounded near 0.50; H4 segregated oracle = 1.0000 |
| `H4_Oracle_Quotient_Diag` | `1.0000` [1.0000, 1.0000] | Public arms stay bounded near 0.50; H4 segregated oracle = 1.0000 |
| `H5_No_Memory_0B` | `0.5127` [0.5002, 0.5266] | Public arms stay bounded near 0.50; H4 segregated oracle = 1.0000 |
