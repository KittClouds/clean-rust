# FPI-00 · Frozen Plastic Interface · Stage 0A v02 Design (`Stage 0A.1 GO / 0A.2+ HOLD`)

- **Campaign Identity:** `fpi-00-frozen-plastic-interface-v02`
- **Authorization Posture:** **`OWNER:GO` strictly for `Stage 0A.1` (`0A.1_GENERATOR_AND_EXPOSURE_READINESS`)**; Stages `0A.2`, `0A.3`, `0B`, `QUAL`, and `EVAL` remain **LOCKED (`NOT_AUTHORIZED`)**.
- **Qualification Status:** **`HOLD`**
- **Frozen Target Substrate (Design Only in 0A.1; Zero Model Contact):** `LiquidAI/LFM3-1.7B-Base` (`24` layers × `2048` hidden dim; local snapshot `C:\code land\clean-rust\experiments\ff-lfm3-00\model\`, `model.safetensors = 3,457,635,448 B`).
- **Pre-FPI Conceptual Framing (`note_604c8151c0894362`):** Organ tuple $\mathcal{O} = (\mathcal{S}, \mathcal{X}, \mathcal{Y}, F, R, U, G, \mathcal{C})$, dual clocks ($t$ experience vs $\tau$ recurrence), consumer-relative equivalence ($\mathcal{S}/\sim_R$), content vs transformation vs authority state ($S_t = (C_t, M_t, P_t, A_t)$), and information sufficiency before plasticity ($P_e^* = \frac{1 - \operatorname{TV}(P_A, P_B)}{2}$).
- **Immutable Ancestor (`v01`):** `C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v01\` (`research:fpi-00-stage0a-design-package-v01`) preserved 100% untouched.

---

## 1. Stage 0A v02 Contract Suite (11 Files)

| File | Responsibility |
|---|---|
| `FPI-00-DESIGN-v02.md` | Master v02 overview, Pre-FPI framework inheritance, staged ladder |
| `v01-to-v02-delta.md` | Explicit delta from `v01` (`LFM2.5` -> `LFM3`, `E0` clock/id firewall, `DEV` sub-splits, `NC_09..NC_12`) |
| `parent-binding-v02.json` | Immutable hashes for `v01`, `FAS-00`, `FAS-S05-S11`, `CLAUDIA-GF-A02-CS`, `ff-lfm3-00` manifest, `BBT-G9`, and exclusions |
| `stream-contract-v02.json` | `64`-event stream, `G0–G4`, `8` families, true-twin / history-resolvable / supersession / return instruments, state-floor audit |
| `exposure-abi-v02.json` | Clock-stripped `E0_PRIMARY`, `E1_TYPED_ADDRESSING`, `E2_RAW_TYPED_PUBLIC`, source-linked `DELAYED8` firewall |
| `split-and-collision-v02.json` | `DEV_TRAIN`, `DEV_TUNE`, `DEV_SENSOR_TEST`, `DEV_BASELINE_TEST` (`QUAL`/`EVAL` unopened); `0` cross-split collision |
| `sensor-selection-v02.json` | Proposed Stage 0A.2 LFM3 model-contact spec (`M`, `F`, `MF`, `L14F+L15Q`, `L15F+Q`, `L14Q+L15Q`, `MM`, `FF`) — **unexecuted** |
| `metric-contract-v02.json` | Tie-guarded scoring, regime-pure `7/8` Criterion, short-segment metrics, `Delta_L_return`, paired cluster CIs |
| `resource-contract-v02.json` | `B_C`, `B_M`, `B_phi` bytes (incl. `65,536 B` / `131,072 B` `DELAYED8` trace buffer), CPU caps |
| `scorer-negative-controls-v02.json` | `NC_01..NC_12` (`0A.1` executed checks vs `0A.2`/`0A.3`/`0B` deferred checks) |
| `authorization-boundary-v02.json` | Explicit gate flags (`0A.1 = AUTHORIZED`, `0A.2+ = LOCKED`) |

---

## 2. Hard Boundaries Preserved

Zero LFM3 loading or forward passes, zero downloads, zero feature extraction/sensor/baseline/CTM execution, zero `FAS phase1-v03` reuse, zero `BANK-06`/`JEV`/`R3`/`H1`/`NEON`/protected contact, zero parent modifications, and **`Qualification = HOLD`**.
