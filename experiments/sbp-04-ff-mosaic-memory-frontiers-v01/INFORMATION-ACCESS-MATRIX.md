# Information Access Matrix (`SBP-04`)

| Signal / Variable | Ordinary Mechanism Arms | Stronger Diagnostic (`oracle_diag`) | Post-Hoc Evaluator |
|---|---|---|---|
| Public query sigs `q_obs`, value payload `v_t` | Yes | Yes | Yes |
| Public identity tables / `K_est` (if budgeted in `B`) | Only if charged against `B` | Yes | Yes |
| Categorical codebook (when task decodes) | Charged symmetrically against `B` (`Stage A`) | Yes | Yes |
| Canonical clean keys `K_clean`, true index `j*` | **FORBIDDEN (`AttributeError`)** | Yes (segregated) | Yes |
| Hidden supersession masks, true `v1/v2` backing status | **FORBIDDEN** | Yes (segregated) | Yes |
| Future queries/writes, oracle replacement policies | **FORBIDDEN** | Yes | Yes |
