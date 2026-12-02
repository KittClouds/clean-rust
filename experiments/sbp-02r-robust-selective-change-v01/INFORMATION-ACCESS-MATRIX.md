# Information Access Matrix (`SBP-02R`)

| Variable / Signal | Clean Diagnostic Arm | Ordinary Inference (`R00..R10`) | Calibrated Ordinary Arm | Sealed / Prohibited |
|---|---|---|---|---|
| Current noisy query `q_obs`, `v_req` | Yes | Yes | Yes | N/A |
| Public address estimates `K_est` | Yes | Yes | Yes | N/A |
| True canonical keys `K_clean` at write time | **Yes (oracle ceiling/diagnostic only)** | **NO** | **NO** | Evaluation readout only (post-write metric) |
| True latent target index `j*` | **Yes (diagnostic only)** | **NO (must use `q_obs` or public matcher)** | **NO** | Never fed into ordinary `u` |
| Exact true noise radius `eta_true` | **Yes (known-bound regime only)** | Declared `eta_pub` only if part of arm contract | Estimated online from `q_obs`/`K_est` history | Hidden misspecified shift |
| Historical public trace / recent anchors | Yes | Only if mechanism specifies history access | Yes | Zero hidden ground-truth resets |
| Foreign/sealed/custody datasets | **NEVER** | **NEVER** | **NEVER** | Forbidden |

**Strict Isolation Rule:** No ordinary mechanism or comparator may inspect `K_clean`, true target index `j*`, hidden oracle `eta_true`, or oracle value resets during action selection.
