# CAMP FANG-Ω · `a001` · Harvested Zero-Float Equations & `Tenaea · Rung 1` Capsules

- **All equations execute strictly in integer arithmetic (`Q12` / `Q16`, `0` floating-point types).**
- **Exported bundle:** `C:/orraea-odin-target/camp-fang-a001/tenaea-r1-seed-pack/` (sealed under `Cold-H 0x00020500`, `cap_hex = 3c206d22d0622532ecbc3c746f038d12a0efd4ea19405cfcceea7b8124469600`).

## 1. Blind Observatory Recovery Matrix (`F1A`, `12,288` Shuffled Unlabeled Traces)

| True Foreign `float64` Optimizer | `R0_IntSGD` | `R1_IntMom` | `R4_DyadicRayMom` | `R3_SignMom_s1/s2/s3` | `R2_SignGD` | Accuracy |
|---|---:|---:|---:|---:|---:|---:|
| **`SGD`** (`4,096`) | **4,096** | 0 | 0 | 0 | 0 | **100.00%** |
| **`Momentum`** (`4,096`) | 0 | **4,096** | 0 | 0 | 0 | **100.00%** |
| **`Adam`** (`4,096`) | 0 | 0 | **4,034** | 59 *(5/4/50, `QK_Attn`)* | 3 *(`QK_Attn`)* | **98.49%** |

- **Matched-Substrate Cascade (`V1 → V2 → V3`):** `V2 == V3` algebraic idempotence = **`12,287 / 12,288` (99.99%)**.
- **Tightened `0`-State Cascade (`V1 → 0-state V2`):** `SGD → 4,096 R0`; `Momentum → 2,652 R0, 1,373 R5, 71 R2`; `Adam → 2,690 R2, 960 R0, 446 R5`.

## 2. Standalone Harvested Integer Rules (`Q12` Unit = `4096`)

1. **`R0_IntSGD` (0-state):**
   $$\Delta\theta_j = -\operatorname{clamp}\bigl((g_j \cdot 140) \gg 12,\; -2500,\; 2500\bigr)$$
   - Best on `TP_Binding_Q12` (`0.00` loss, `1,024/1,024`) and `RGCN_4Rel_Q12` aggregate (`50.99`, but rare `Rel3` MSE `102.20`).
2. **`R1_IntMom` (1-moment, exact rational $\beta = 17/20 = 0.85$):**
   $$m_j \leftarrow \lfloor 17 m_j / 20 \rfloor + g_j, \qquad \Delta\theta_j = -\operatorname{clamp}\bigl((m_j \cdot 90) \gg 12,\; -2500,\; 2500\bigr)$$
   - Best on `Ravine_Diag_Z2` (`29.13` loss, `1,024/1,024`, `288` finite-diff evals).
3. **`R2_SignGD` (0-state — Exported `tenaea_r1_opt_capsule.bin` winner over worlds `0..3`):**
   $$\Delta\theta_j = -380 \cdot \operatorname{sign}(g_j) \quad (\text{capsule } \text{lr}=380/4096;\; \text{standalone } 420)$$
   - **Why it won the aggregate `F1B` crucible (`3,935 / 4,096` solved, mean loss `224` across worlds `0..3`):** crushed `QK_Attn_Q12` saturated plateau (`726.42`, `863/1,024` vs `0/1,024` for `R0`/`R1`/`R4`) AND drove rare `Rel3` MSE on `RGCN_4Rel_Q12` down **`34×`** (`102.20 → 2.98`)!
4. **`R3_SignMom_s2` (1-moment dyadic $\beta = 3/4$):**
   $$m_j \leftarrow m_j - (m_j \gg 2) + g_j, \qquad \Delta\theta_j = -380 \cdot \operatorname{sign}(m_j)$$
   - Lowest bilinear gauge drift on `TP_Binding_Q12` (`3,640.99` vs `5,020.89` for `R0`).
5. **`R4_DyadicRayMom` (2-moment dyadic Adam analog using exact `u128` `isqrt`):**
   $$m_j \leftarrow m_j - (m_j \gg 3) + (g_j \gg 3), \quad v_j \leftarrow v_j - (v_j \gg 5) + (g_j^2 \gg 8), \quad \Delta\theta_j = \operatorname{clamp}\!\left(-\frac{520\, m_j}{\operatorname{isqrt}(v_j \ll 8) + 256},\; -2500,\; 2500\right)$$
   - Matched `Adam` on `98.49%` of unlabeled `float64` traces AND dominated **`Noisy_Nonconvex_Trap`** (`581.09` loss, **`1,002/1,024`** solved vs `47–145` for all rivals!).
6. **`R5_SecondDiffDirect` (rejected by `Noisy_Nonconvex_Trap`):**
   $$\Delta\theta_j = \operatorname{clamp}\!\left(-\frac{2048\, g_j}{\operatorname{floor\_abs}(g_j - g_{j,\text{prev}},\, 32)},\; -16000,\; 16000\right)$$
   - Blew up `1,023–1,024 / 1,024` across every world (`170,666.83` loss on `Noisy_Nonconvex_Trap`). Flagged `nonconvex_flag = 1` in exported capsule as contraindicated.

## 3. Exported `<= 64 B` Capsules (`tenaea-r1-seed-pack/`)

| File | Bytes | Magic | SHA-256 | Verified Contents |
|---|---:|---|---|---|
| `tenaea_r1_opt_capsule.bin` | 64 | `0x314F4E54` (`TNO1`) | `704d3968b3364017cc1da89315c589bb10dcca147bf2aa0d2ac495bb7c3c4290` | `rule_id=2` (`R2_SignGD`), `lr=380/4096`, `beta=7/8`, `wins=3,935`, `source_loss_q10=224`, `nonconvex_flag=1` |
| `tenaea_r1_faculty_capsule.bin` | 64 | `0x31464E54` (`TNF1`) | `84839172e862ec8b5e8fd953f6109b3dab77287d69c21a1eca21ed16695f3284` | `OR_Redundant_Mask`, `guard=1`, `train_shots=16`, `train_err=0`, `anf_i8 = [-1, 2, 2, -2, 0×12]` |
| `gen_0000.cold_H.bin` | 792 | `Cold-H 0x00020500` | `698d7e61174e6526ed527b1d0c1198105b2633a4f9a66ebc62226d1b2e747295` | `reopen_bytes=0, sha_checks=0, handles=0`, byte-flip `exit=4` |
| `MANIFEST.active` | 232 | `A007` | `3b0864a342568530b2d8d12d274b37cab91a8886e4a587d9c93421829c9b0742` | Active manifest |

- **Exact `TNF1` executable polynomial (`OR_Redundant_Mask`):**
  $$\widehat{\mathcal{I}}(a, b, c, d) = -1 + 2a + 2b - 2ab = 2(a \lor b) - 1 \in \{-1, +1\}$$
  Verified `1,000.0‰` accuracy and `0.0` L1 error across `1,024 / 1,024` runs at `16` shots.
