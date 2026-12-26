# TOPOLOGY-ATLAS · PANTHEON-PROMETHEUS-a001-R2

**Campaign:** `prometheus-a001-r2` (`a002`) · **Qualification:** `HOLD`

---

## 1. Native Transport Arm Comparison (`AXON_3VC_XBar` vs `AXON_SPSC_Ring` vs `Direct_Call_Ctrl`)

| Transport Mode | Native Donor Calls | Native Capacity Verified (`PF05`) | Holdout Accuracy (`Spec 0` / `Spec 10`) | Supports Plastic Controls (`Graft/Detach/Quiesce/Wake/Fence`) |
|---|---|---|---|---|
| **`AXON_3VC_XBar`** | `axt_xbar_init`, `axt_xbar_push`, `axt_xbar_pop_rr`, `axt_xbar_apply_ctl` | `128` (`VC0→VC1` escape) + `64` (`VC2`) = `192` | `95.39%` (`Spec 0`) | **Yes** (`14,550,399` ctrl ops, `25,904,106` dormant suppressions, `6,075,511` epoch fence rejects) |
| **`AXON_SPSC_Ring`** | `axt_spsc_push`, `axt_spsc_pop` | `63` usable (`AXT_RING_CAP - 1`) | `95.17%` (`Spec 10`, matched `0.00%` delta vs Static XBar) | No (static point-to-point ring) |
| **`Direct_Call_Ctrl`** | Direct function handoff (no AXON ring/delay) | N/A | `99.42%` (zero-delay ideal baseline) | N/A (labeled non-transport control only) |

## 2. Adaptive vs Static vs Predetermined Topology (`Specimen 5 · R05`, `17,927` Matched Pairs)

| Comparison | Pairs | W / T / L | Adaptive Acc | Control Acc | Accuracy Delta | Wire Bytes (Adaptive vs Control) |
|---|---:|---:|---:|---:|---:|---:|
| `R05 Adaptive` vs `Static_Topology` (all 16) | `17,927` | `142 / 16,191 / 1,594` | `93.83%` | `94.99%` | **`-1.16%`** | **`296.79 MB` vs `315.22 MB` (`-5.85%`)** |
| `R05 Adaptive` vs `Predetermined_Topology` (all 16) | `17,927` | `6,200 / 8,435 / 3,292` | **`93.83%`** | `93.77%` | **`+0.06%`** | `296.79 MB` vs `289.05 MB` (`+2.68%`) |
| `R05 Adaptive` vs `Static_Topology` (`H08` Disagreement) | `1,121` | `39 / 835 / 247` | `96.47%` | `97.19%` | `-0.72%` | **`13.85 MB` vs `18.37 MB` (`-24.61%`)** |
| `R05 Adaptive` vs `Static_Topology` (`H07` Holdout) | — | — | `67.53%` | `84.94%` | **`-17.41%`** | *(Quiesce mis-triggered on complementary class mismatch!)* |

## 3. Structural Finding: Why Naive Conflict-Driven `QUIESCE` Hurts Complementary Habitats
`Owner_Adaptive_Response` triggered `QUIESCE` on Observer B whenever `a_cls != b_cls` persisted for `adapt_conf_thr` ticks (`d.conflict_run`). On `H08_Observer_Disagreement`, this saved **`24.61%` wire bytes** (`13.85 MB` vs `18.37 MB`) at minor accuracy cost (`-0.72%`). However, on `H07_Complementary_Observers`, Observer A and Observer B legitimately carry orthogonal sub-bits (`a_cls != b_cls` ~75% of ticks!), so naive class-mismatch `QUIESCE` silenced a **vital complementary observer**, costing `-17.41%` holdout accuracy. Future Layer II topology controllers must gate `QUIESCE` on **dendritic prediction error + `DA_GS_Basis` orthogonality** rather than raw inter-observer class disagreement.
