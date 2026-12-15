# REPRESENTATIONAL PLASTICITY FACTORIAL (`Stage D`, `12` cells x `4` arms x `120` paired eps, `beta=1.00`)

Model: $S_{t+1} = \lambda S_t + z_t z_t^\top$, $G = W + \beta S / \|S\|_F$.

## 1. Exact Mathematical Witnesses
- **Sign Invariance ($z_t \to -z_t$):** `max_diff = 0.0`
- **Permutation Invariance ($\lambda=1$):** `max_diff = 0.0`
- **Equal Norm (`||S||_F = 1.0`), Opposite Actions:** `action(S1)=+1.0` vs `action(S2)=-1.0` (`opposite=True`)

## 2. Full `3 x 4` Factorial Results (Family-Pooled Balanced Accuracy)
| World | `lambda` | `D00_ref` | `D10_mem` | `D01_plast` | `D11_joint` | `last_event` | `signed_FW` | `norm_LMS` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `D1_orientation` | `0.00` | `0.5000` | `0.8500` | `0.8500` | `0.8500` | `0.8500` | `0.5000` | `0.5000` |
| `D1_orientation` | `0.50` | `0.5000` | `0.8667` | `0.8667` | `0.8667` | `0.8667` | `0.5000` | `0.5000` |
| `D1_orientation` | `0.90` | `0.5000` | `0.9917` | `0.9917` | `0.9917` | `0.8500` | `0.5000` | `0.5000` |
| `D1_orientation` | `1.00` | `0.5000` | `1.0000` | `1.0000` | `1.0000` | `0.8083` | `0.5000` | `0.5000` |
| `D2_temporal_order` | `0.00` | `0.5000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `0.5000` | `0.5000` |
| `D2_temporal_order` | `0.50` | `0.5000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `0.5000` | `0.5000` |
| `D2_temporal_order` | `0.90` | `0.5000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `0.5000` | `0.5000` |
| `D2_temporal_order` | `1.00` | `0.5000` | `0.5000` | `0.5000` | `0.5000` | `1.0000` | `0.5000` | `0.5000` |
| `D3_signed_binding` | `0.00` | `0.5000` | `0.5074` | `0.5074` | `0.5074` | `0.5212` | `1.0000` | `1.0000` |
| `D3_signed_binding` | `0.50` | `0.5000` | `0.4924` | `0.4924` | `0.4924` | `0.4959` | `1.0000` | `1.0000` |
| `D3_signed_binding` | `0.90` | `0.5000` | `0.5076` | `0.5076` | `0.5076` | `0.5076` | `1.0000` | `1.0000` |
| `D3_signed_binding` | `1.00` | `0.5000` | `0.5014` | `0.5014` | `0.5014` | `0.5794` | `1.0000` | `1.0000` |
