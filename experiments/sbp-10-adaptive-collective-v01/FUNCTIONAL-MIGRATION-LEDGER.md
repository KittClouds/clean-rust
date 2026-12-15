# FUNCTIONAL-MIGRATION-LEDGER · FIREFLY XII (`SBP-10 Stage A1 & A2`)

- **A1 Round-Trip Lossless Migration:** `4` structural modes (`sparse, packed, common+private, dup`) collapsed to `4` exact behavioral classes across `16` reachable states (`roundtrip_all_modes_equivalent=True`, `0` quotient violations).
- **A2 Irreversible Compression Witness:** Compressing `(0,1)` and `(1,0)` to sum `1` collides (`1 == 1`); witness `['READ_B0']` proves expansion cannot recover lost distinctions.

| Recovery Mode | Bits | `(0,1)/(1,0)` Error | Extra Info Required | Deployable | Notes |
| --- | ---: | ---: | --- | --- | --- |
| `reversible_full_state` | 2 | 0.00 | False | True |  |
| `irreversible_sum_plus_expand_capacity` | 2 | 0.50 | False | True | Capacity expanded after lossy merge CANNOT recover bit 0 |
| `recovery_via_retained_side_bit` | 3 | 0.00 | False | True | Charges +1 bit explicit side metadata |
| `recovery_via_public_evidence_probe` | 2 | 0.00 | True | True | Charges external inquiry +1 step |
| `privileged_oracle_reconstruction` | 2 | 0.00 | True | False |  |
