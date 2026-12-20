# ROLE-POINTER-ARCHITECTURE-ATLAS · `fpi-00-frozen-plastic-interface-v04`

Comparative summary of all architectures evaluated in **Expedition 03** on `DEV_B_TRAIN` (`552` prompts) -> `DEV_B_TUNE` (`276` prompts), strictly before any `DEV_B_CONFIRM` contact. Every learned candidate remained strictly `<= 250,000` parameters and ran over the identical disk-sharded dual-depth (`L14_conv + L15_global`, `4096` dim) public word representations.

## 1. Architecture Roster & `DEV_B_TUNE` Selection Results

| Arm (`Seed`) | Trainable Params | `corr_3cls` (`[CI95]`) | `bin_role_swap` | `swap_recall` | `seen / unseen syn` | `obs_val` | `relation_role` | `exact_full_rec` | `wrong_qry_writes` | TUNE Eligible |
|---|---:|---:|---:|---:|---|---:|---:|---:|---:|---|
| **`R4_Antisym_RISC` (`s20261203`, Winner)** | **`231,881`** | **`0.8889`** `[0.850, 0.928]` | **`0.8583`** | **`0.8333`** | `0.8583 / 0.8583` | `1.0000` | `1.0000` | **`0.7355`** | **`0`** | **`true`** |
| `R4_Antisym_RISC` (`s20261202`) | `231,881` | `0.8778` | `0.8583` | `0.8333` | `0.8583 / 0.8583` | `1.0000` | `1.0000` | `0.7065` | `0` | `true` |
| `R2_DirectRole_RISC` (`s20261202`) | `61,471` | `0.7500` `[0.683, 0.817]` | `0.7833` | `0.6667` | `0.7833 / 0.7833` | `1.0000` | `1.0000` | `0.6558` | `0` | `true` |
| `R2_DirectRole_RISC` (`s20261203`) | `61,471` | `0.7556` | `0.7667` | `0.6667` | `0.7667 / 0.7667` | `1.0000` | `1.0000` | `0.6594` | `0` | `true` |
| `R3_OrderedRouter_RISC` (`s20261203`) | `167,609` | `0.7833` `[0.711, 0.850]` | `0.7167` | `0.6333` | `0.7167 / 0.7167` | `1.0000` | `1.0000` | `0.7138` | `12` | `false` (`writes>0`) |
| `R3_OrderedRouter_RISC` (`s20261202`) | `167,609` | `0.7111` `[0.628, 0.783]` | `0.6000` | `0.5500` | `0.6000 / 0.6000` | `1.0000` | `1.0000` | `0.6014` | `16` | `false` |
| `R0_PooledRef` (`L15Q` Lin / MLP) | `6,144` (Lin) | `0.8194` / `0.7944` | `0.7500` / `0.7750` | — | — | — | — | N/A | N/A | Ref (`non-RISC`) |
| `R1_FullPublicGrammar` (Non-learned) | `0` | `1.0000` | `1.0000` | `1.0000` | `1.0000 / 1.0000` | `1.0000` | `1.0000` | `1.0000` | `0` | Ceiling Ref |
| `R1_TrainOnlyParser` (Non-learned) | `0` | `0.5000` (`50%` abstain) | — | — | `1.00 / 0.00` | — | — | — | `0` | Grammar Floor |

## 2. Shared `DEV_B_TUNE` Gates (`R0` & Within-Split Address Pairs)

- `NC_06` (`NO_OBS` query-only, `n=24`): linear = `0.3333` (`CI [0.3333, 0.3333] <= 0.45`), MLP = `0.2917` (`CI [0.2083, 0.3333] <= 0.45`) — **PASS**.
- Within-split correspondence pairs (`abs_diff` over `L14O+L15Q`, `n=172`): `same_ctx = 0.7151`, `same_ent = 0.7326`, `same_key = 0.7674` (`>= 0.60`) — **PASS**.
- Attention-pooled `observed_value = 1.0000` and `relation_role = 1.0000` across every RISC arm (`>= 0.90`) — repairing `v03`'s `0.8681` `relation_role` deficit.
