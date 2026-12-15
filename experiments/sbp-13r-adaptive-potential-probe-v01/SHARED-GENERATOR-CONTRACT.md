# SHARED GENERATOR CONTRACT (`Stage R1.3–R1.4`)

- **Shared Entrypoint (DEV & EVAL):** `sbp13r_common.sample_bounded_inputs` (exact radial cap `2*sqrt(8) = 5.656854`)
- **DEV Query & Teacher Bank Cap:** `5.656854` (`4096` iid `N(0,I_8)` bank + `64/128` held-out queries)

| Family | Samples | Min Norm | Mean Norm | Max Norm | Post-Cap Trace | Top-2 Eigs |
|---|---:|---:|---:|---:|---:|---|
| F1 | 10000 | 0.6525 | 2.7577 | 5.6569 | 8.0978 | [1.0583, 1.0454] |
| F2 | 10000 | 0.6424 | 2.7333 | 5.6569 | 8.0330 | [1.8364, 1.4985] |
| F3 | 10000 | 0.5101 | 2.7069 | 5.6569 | 8.0070 | [1.7975, 1.316] |
| F4 | 10000 | 0.2241 | 2.6564 | 5.6569 | 7.9691 | [1.0487, 1.0104] |
| F5 | 10000 | 0.6082 | 2.7008 | 5.6569 | 7.9089 | [1.3838, 1.1381] |
