# Causal Ablation Results (`ophidian-articulus-v-a001`)

All interventions run on `V6_ACQ_VISC` (`EMA_Q12`, frozen `V_ASYM`, `n = 256` paired lifetimes, `4,096` ticks).

| Intervention | `H1_SYN` Net | `H2_VOID` Inv | `H5_BLOOM` Lat | `H5_BLOOM` Net | `H7_SEASONS` Net | Causal Finding |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| **`FULL_V6`** | **`382,237`** | **`797`** | `316` | `353,575` | `355,424` | Reference baseline |
| `FREEZE_VISC` | `341,383` (`-40,854`) | **`1,574` (`+97.5%`!)** | `44` | `363,656` | `349,652` | Freezing viscosity nearly **doubles** wasted `VOID` probing and hurts `H1_SYNERGIA` |
| `RESET_VISC_ONLY` (at `t=2048`) | `379,837` | `831` | `316` | `362,181` | `354,614` | Modest drop on `H1`/`H7`; faster re-probe on `H5` |
| `RESET_UTIL_ONLY` (at `t=2048`) | `382,010` | `807` | `316` | `349,179` | `350,343` | Retained viscosity preserves `H1`/`H2` behavior |
| `SEVER_COOP` | **`196,412` (`-48.6%`!)** | `791` | `310` | `353,283` | `354,841` | Proves `SYNERGIA` surplus physically depends on wire `(0→1)` |
| `NO_FEEDBACK` | **`261,395` (`-31.6%`!)** | `1,159` | `39` | `338,771` | **`293,625` (`-17.4%`!)** | Consequence feedback drives both synergy and seasonal adaptation |
| `MATCHED_FIXED_CD` (`tau=192`) | `374,582` | **`641`** | **`35`** | **`369,703`** | **`376,976`** | **Honest negative:** static cooldown `192` matched `H7` & beat `V6` on `H2/H5/H7` |
| `SHUFFLE_REL_VISC` (at `t=2048`) | `381,055` | `793` | `316` | `359,875` | `354,076` | Small effect because `B`/`COOP` had similar histories here |

*Note on matched-schedule replay:* Listed in charter §8; not yet separately parameterized in `run_causal_ablations` (logged as open obligation for `a002` in `NEGATIVE-RESULTS.md` NR-4).
