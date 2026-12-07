# Witness Read vs Retention Frontier (`k_read x R`)

- **Population:** `DA-REG` (`326` docs, `200,783` P6 candidates)
- **Fixed Settings:** `DR7_BOUNDED_MULTI_WITNESS`, `ExecutionMode::OfflineSymmetric`, `SP7_SELECTIVE_PRESERVATION`, `EvictionPolicy::CompetingPreserving`
- **Design Principle:** Read cardinality `k_read` in `{1, 2, 4, all}` is varied independently of per-key retained capacity `R` in `{1, 2, 4, all}` (`16` cells).

## `k_read x R` Grid (`Delta Joint F1` in `pp`, `r / l / a / f`, Peak Bytes)

| `k_read` \ `R` | `R = 1` (`1,089,220 B`) | `R = 2` (`1,089,279 B`) | `R = 4` (`1,089,295 B`) | `R = all` (`1,090,999 B`) |
| :--- | :--- | :--- | :--- | :--- |
| **`k_read = 1`** | `+0.66 pp` (`120/27/45/119`) | `+0.66 pp` (`141/47/71/141`) | `+0.67 pp` (`141/46/70/143`) | `+0.67 pp` (`141/46/70/143`) |
| **`k_read = 2`** | `+0.64 pp` (`108/18/37/112`) | `+0.72 pp` (`115/13/43/122`) | `+0.83 pp` (`152/34/73/159`) | `+0.84 pp` (`153/34/73/160`) |
| **`k_read = 4`** | `+0.65 pp` (`109/18/39/113`) | `+0.70 pp` (`112/13/45/121`) | **`+0.93 pp` (`149/18/56/158`)** | `+0.91 pp` (`147/19/56/156`) |
| **`k_read = all`** | `+0.65 pp` (`109/18/39/113`) | `+0.70 pp` (`112/13/46/121`) | `+0.91 pp` (`146/18/57/154`) | `+0.84 pp` (`136/17/56/143`) |

## Key Findings

1. **Both `k_read >= 2` and `R >= 4` are needed for peak performance:**
   - Reading only `k_read = 1` caps the gain at `+0.66..+0.67 pp` even when `R = all` (unable to aggregate corroboration or detect conflict across witnesses).
   - Retaining only `R = 1` caps the gain at `+0.64..+0.65 pp` even when `k_read = all`.
2. **Sweet spot at `(k_read = 4, R = 4)`:** Achieves **`+0.93 pp [+0.71, +1.15]`** (`r=149, l=18, a=56, f=158`), slightly outperforming `(k_read = all, R = all)` (`+0.84 pp`) because bounding `k_read = 4` focuses aggregation on the 4 highest-reliability / nearest witnesses instead of diluting consensus with noisy peripheral edges (`AQ5`/`AQ6`).
3. **Byte Budget Discipline:** Per-key `R = 4` adds only `+75` bytes peak over `R = 1` (`1,089,295 B` vs `1,089,220 B`), bounded well below `DR_UNRESTRICTED_REF`.
