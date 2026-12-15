# Capability Expansion & Shared-Information Map (`SBP-06 Stage A5`)

- **Monotone Nondecreasing Quotients (`C3-04`):** `True`
- **Irrelevant Operation Neutrality (`F2 == F1`):** `True`

| Family | Classes (`N`) | Min Bits | State (B) | Decoder+LUT (B) | Total (B) | Packed Full (B) | Reduction (%) | Passes 20% Economy Gate |
|---|---|---|---|---|---|---|---|---|
| `F0_const` | `1` | `0` | `1` | `4` | `5` | `65` | `+92.31%` | `True` |
| `F1_parity` | `2` | `1` | `1` | `8` | `9` | `65` | `+86.15%` | `True` |
| `F2_parity_plus_irrel` | `2` | `1` | `1` | `12` | `13` | `97` | `+86.60%` | `True` |
| `F3_payload_plus_step` | `4` | `2` | `1` | `24` | `25` | `97` | `+74.23%` | `True` |
| `F4_payload_auth` | `8` | `3` | `1` | `64` | `65` | `129` | `+49.61%` | `True` |
| `F5_full_universe` | `16` | `4` | `1` | `192` | `193` | `193` | `+0.00%` | `False` |
