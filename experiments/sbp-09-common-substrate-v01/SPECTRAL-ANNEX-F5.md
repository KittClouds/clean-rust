# SPECTRAL-ANNEX-F5 · FIREFLY XI (`SBP-09 Stage F5`)

Corrected exploratory spectral reference annex (`elapsed = 0.0021s <= 600s`, binary diagonal flattening ranks `[2, 2, 2]`, `log2(rank) = [1.0, 1.0, 1.0]`).

| Mode | Field | Target H (dist-bits) | H_initial | H_new_wire | H <= H_init + H_wire | Actual Runtime B |
| --- | --- | ---: | ---: | ---: | --- | ---: |
| `uncached_path_A_B_C` | `R & F2` | 3.0000 | 0.0000 | 4.0000 | True | 46 |
| `uncached_steiner_hub` | `R & F2` | 3.0000 | 0.0000 | 3.4641 | True | 64 |
| `cached_prior_AB_plus_wire_AC` | `R & F2` | 3.0000 | 2.0000 | 2.0000 | True | 64 |

- Conflicting version divergence & unseen external revocation: **`SPECTRAL_PRICE_NOT_ESTABLISHED`** (`H = unknown`).
