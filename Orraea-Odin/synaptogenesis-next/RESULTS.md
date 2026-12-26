# RESULTS · `SYNAPTOGENESIS-NEXT` (`PALINGENESIS`)

- **Status:** `completed` · `proposed` / `HOLD` / `ai_only_self_audit`
- **Principal Discovery Run:** `605.048 s` · **`217,056`** genomes · **`555,663,360`** single-pass prequential ticks (**`918,378` ticks/s**)
- **Untouched Confirmation:** `64` seeds × `20` habitats (`H00..H19`)
- **Cryostasis Invariance (Catch-3):** `alpha < 1` `drift_100 = 1,247,214` · `alpha == Q20_ONE` **`drift_1000 = 0`**
- **Standalone `cap-a002`:** `N=16,32,64`, `float=0 do=0 div=0 mod=0`, `317.2 µs` tests, **`drifts=0`**, **`CAP_A002_ORACLE_OK=True`**
- **Cold-H (`7,620 B`, `CBWA_ABI_V2_5`):** `verified=true`, rejects malformed / bad index / corrupted CYTOPLASMA ledger, byte-exact fresh-process 128-tick parity (`92d59341eca852cb4d5e0ba4af11ecf13f6b2bb90bbffa4cbcfe6caab1c59041`)
- **Independent Python 3 Oracle:** `SGN_NEXT_ORACLE_OK=True`

## Untouched 64-Seed Confirmation Table
| Arm | Resident B | Work Ops | Overall | Restore-Before-Upd | Standout Habitats |
| --- | ---: | ---: | ---: | ---: | --- |
| `SP_ONLY` | `712` | `94,184` | **`712‰`** | `0` | Pareto winner overall (`H01=997‰`, `H08=817‰`, `H17=785‰`) |
| `VERNALIS_TRI` | `4,552` | `250,128` | `693‰` | **`642`** | `qst_switches=732`, `30,224` cryo-locked hits |
| `PALINGENESIS_CAP` | `7,616` | `250,347` | `692‰` | `589` | `cap_births=9`, `cap_reversals=5`, **`cap_drifts=0`** |
| `CYTOPLASMA` | `4,552` | `190,309` | `603‰` | `1,338` | `cyto_balanced=true`, **`H12=672‰` (+189‰ vs SP_ONLY!)**, **`H10=469‰` (+55‰)** |
| `POLYMORPH_SELECT` | `4,552` | `394,395` | `487‰` | `1,852` | Honest negative (domain mismatch switching on 8-class habitats) |
| `WALSH_GF2` | `280` | `81,920` | `128‰` | `0` | 1-bit domain witness (`H17=498‰` binary, `125‰` ceiling on 8-class) |
