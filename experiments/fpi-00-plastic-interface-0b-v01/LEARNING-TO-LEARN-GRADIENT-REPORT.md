# LEARNING-TO-LEARN-GRADIENT-REPORT · `fpi-00-plastic-interface-0b-v01` (PILOT)

**Authorization:** `TRAIN_ONLY_PILOT` (`Qualification: HOLD`)  
**Differentiation Policy:** Full `64`-step out-of-place differentiable episode unrolling (`loss_start_step = 16`, post-due prediction cross-entropy backpropagated through `apply_P_delta_update` with `AdamW lr=3e-3, wd=1e-4`, Frobenius clip subgradient, grad clip `2.0`). Zero future target inputs in forward runtime pass.

## Matched Detached-`P` Gradient Isolation (`16` Non-Degenerate `DEV_TRAIN` Fixture Worlds)

| Parameter Group | Param Count | Full Unroll Grad L2 (`detach_P=False`) | Detached-`P` Grad L2 (`detach_P=True`) | Forward Loss (`Full` / `Detached`) | Interpretation |
|---|---:|---:|---:|---|---|
| `w_e` (`3 -> 16` + bias) | 64 | **`2.525551e-02`** | **`0.000000e+00`** | `0.200201` / `0.200201` (`|diff|=0.00e+00`) | Strictly finite L2L gradient flows solely through plastic `P_t`! |
| `w_g` (`5 -> 1` + bias) | 6 | **`1.526393e-02`** | **`0.000000e+00`** | (identical forward trajectory) | Strictly finite L2L gate gradient flows solely through `P_t`! |
| `proj_z` (`104 -> 16` + bias) | 1,680 | `1.440892e-01` | `1.417569e-01` | `||grad_full - grad_det|| = 1.509544e-01` | Isolates `P`-mediated write/read gradient from direct step inference |
| `gru_obs` (`56, 64`) | 23,424 | `1.117101e-01` | `1.357849e-01` | — | Controller recurrence gradient |
| `out_head` (`104 -> 3`) | 315 | `7.636411e-02` | `1.181607e-01` | — | Direct readout gradient |
