# FRESH-BINDING-CONFIRMATION · `fpi-00-frozen-plastic-interface-v03` (`Expedition 05`)

**Disposition:** **`STAGE_0A2R_CONFIRMATION_INCOMPLETE_HOLD`** (`Qualification = HOLD`)  
**Selected Surface Under Test:** `Sensor_L15Q::surface_concat::lin` (`2048` dim), locked strictly from `DEV_R_TUNE` (`composite = 0.8264`; `selected_cleanly_on_tune = false` due to `relation_role = 0.7891 < 0.90` on `TUNE`), evaluated **once** on untouched `DEV_R_CONFIRM` (`144` prompts: `120` visible + `24` `NO_OBS`, `3` unseen clusters `R_C1_SLASH`, `R_C2_ARROW`, `R_C3_CROSS` with 100% unseen vocabulary and 100% unseen syntax). Zero post-outcome threshold edits or re-selections were performed.

## 1. Single-Shot `DEV_R_CONFIRM` Evaluation (`Sensor_L15Q::surface_concat::lin`)

| Gate / Readout | Linear BA (`[CI95]`) | MLP BA (`[CI95]`) | Target Gate | Status |
|---|---:|---:|---|---|
| `NC_06` (`NO_OBS` latent truth, `n=24`) | `0.3167` `[0.1905, 0.4444]` | `0.3139` `[0.1407, 0.5224]` | `<= 0.40` | `PASS` (pt est) |
| `observed_presence` (`n=144`) | **`1.0000`** `[1.0000, 1.0000]` | **`1.0000`** `[1.0000, 1.0000]` | — | `PASS` |
| `observed_value` (`n=120`) | **`0.9333`** `[0.8861, 0.9750]` | `0.8750` `[0.7864, 0.9519]` | `>= 0.90` | **`PASS`** |
| `observed_value_or_noobs` (`n=144`) | **`0.9500`** `[0.9107, 0.9875]` | `0.8938` `[0.8259, 0.9643]` | — | Informative |
| `relation_role` (`n=144`) | `0.8681` `[0.7793, 0.9536]` | `0.8403` `[0.7471, 0.9390]` | `>= 0.90` | `FAIL` (`0.8681 < 0.90`) |
| `marker_presence` (`n=144`) | **`1.0000`** `[1.0000, 1.0000]` | **`1.0000`** `[1.0000, 1.0000]` | — | Informative |
| `same_ctx` (`abs_diff`, `n=300`) | **`0.7100`** `[0.6542, 0.7660]` | `0.7300` `[0.6767, 0.7775]` | `>= 0.60` | **`PASS`** |
| `same_ent` (`abs_diff`, `n=300`) | **`0.6800`** `[0.6441, 0.7114]` | `0.6733` `[0.6363, 0.7039]` | `>= 0.60` | **`PASS`** |
| `same_key` (`abs_diff`, `n=300`) | **`0.8800`** `[0.8235, 0.9348]` | `0.8956` `[0.8436, 0.9465]` | `>= 0.60` / `0.75` | **`PASS (Target)`** |
| **`bin_role_swap`** (`MATCH vs SWAP`, `n=60`) | **`0.4833`** `[0.4500, 0.5000]` | `0.5167` `[0.5000, 0.5500]` | `>= 0.60` / `0.75` | **`FAIL`** |
| **`correspondence_3cls`** (`n=120`) | **`0.5889`** `[0.5333, 0.6333]` | `0.5833` `[0.5278, 0.6333]` | `>= 0.60` / `0.75` | **`FAIL`** |

## 2. Reference Baselines on `DEV_R_CONFIRM` (Strictly Post-Lock Reference Only)

- **Preserved `v02` Surface `Sensor_L14Q_L15Q` on `DEV_R_CONFIRM`:** `bin_role_swap = 0.4333` (`lin`, `CI [0.3667, 0.4833]`) / `0.4667` (`mlp`); `correspondence_3cls = 0.5556` (`lin`, `CI [0.5000, 0.6000]`) / `0.5111` (`mlp`).
- **Separate Deterministic Symbolic Public-Grammar Comparator (`DEV_R_CONFIRM`):** `bin_role_swap = 1.0000`, `correspondence_3cls = 1.0000`, `observed_value = 1.0000` (pure rule-based string parser on public syntax grammar; never merged with neural `E0` scores).

## 3. Cluster & Class-Level Failure Decomposition (`Sensor_L15Q::surface_concat::lin`)

| Super-Cluster (100% Unseen Vocab + Unseen Syntax) | `corr_3cls` Lin BA | Class Recalls `[MATCH, SWAP, MISMATCH]` | `bin_role_swap` Lin BA (`[M, S]`) | `bin_role_swap` MLP BA (`[M, S]`) |
|---|---:|---|---:|---:|
| `R_C1_SLASH` (`S5_SLASH`) | `0.6667` | `[1.00, 0.00, 1.00]` | `0.5000` (`[1.00, 0.00]`) | `0.5000` (`[1.00, 0.00]`) |
| `R_C2_ARROW` (`S6_ARROW`) | `0.5667` | `[0.70, 0.00, 1.00]` | `0.5000` (`[1.00, 0.00]`) | `0.5000` (`[0.90, 0.10]`) |
| `R_C3_CROSS` (`S5 <-> S6` asymmetric) | `0.5333` | `[0.50, 0.10, 1.00]` | `0.4500` (`[0.70, 0.20]`) | `0.5500` (`[0.70, 0.40]`) |

**Scientific Synthesis:** Frozen mean-pooled `L15Q` generalizes strongly on `observed_presence` (`1.0000`), `observed_value` (`0.9333`), `same_address_key` (`0.8800`), and `MISMATCH` detection (**`1.00` recall across all 3 unseen clusters**), yet collapses systematically on `SWAP` (`0.00–0.10` recall on `correspondence_3cls`, `0.4833` binary `MATCH vs SWAP`) whenever **both** lexical vocabulary and grammatical syntax change together (`S1/S2/S3 -> S5_SLASH/S6_ARROW/CROSS`).
