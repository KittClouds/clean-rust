# ELITZUR-A001 — Negative Results, Decoherence Ceilings & Honest Physical Scope

Every hard boundary and physical caveat of `ELITZUR-A001` is documented explicitly here.

## 1. Semi-Transparent / Weakly-Absorbing Bomb Breakdown (`Crucible 5`)

Interaction-free Zeno bomb testing relies on a **strong absorber** to collapse Cavity B to `0` on every cycle. When a target is only partially absorptive (semi-transparent, opacity $\alpha < 1$), unabsorbed amplitude stays coherent in Cavity B and interferes constructively into higher absorption:
- At `N = 64`: dropping bomb opacity from `100%` → `10%` causes `IFM` to plunge from **`96.22% → 30.60%`**, causes `Boom` (absorbed energy) to **surge `16×` from `3.78% → 60.31%`**, and creates **`9.09%` false-empty errors**.
- **Implication:** For living-gel (`PHYSIS`) low-scar probing, IFM requires a strongly resonant probe frequency (high absorption cross-section on conditioned cells, zero absorption on cold cells); weakly-coupled probes actually scar MORE than expected!

## 2. Arm Phase Decoherence Wall & Finite-$N$ Goldilocks Optimum (`Crucible 6`)

In an ideal noiseless cavity, larger $N$ monotonically improves Bomb IFM ($1 - \pi^2/(4N) \to 1$). Under realistic arm phase jitter (`5.72°/cycle` random phase walk), `Empty → Port B` coherence decays with $N$:
- `N = 4`: `Empty → B = 99.50%`, `Joint = 528,149 ppm`
- **`N* = 32` (Goldilocks peak):** `Empty → B = 96.92%`, `Bomb IFM = 92.58%`, **`Joint = 897,240 ppm`**
- `N = 256`: `Empty → B` collapses to **`74.41%`**, dragging `Joint` down to **`736,978 ppm`** (`-160,262 ppm` below `N* = 32`).
- **Implication:** Under finite hardware phase stability, pushing $N$ arbitrarily high backfires — an intermediate cycle budget $N^*$ is strictly optimal.

## 3. SLAZ Counterfactual Communication Abort / Retry Overhead (`Crucible 3`)

While every *accepted* bit in `elz_counterfactual_tx64` (`64 / 64` bits of `0xDEADBEEFCAFEBABE`) had zero particles detected in Channel C, **aborted trials DO send a photon into Channel C / Detector `D3`**:
- At `(M = 16, N = 256)`: `Bit 0` aborts `14.32%` of trials into `D3`, and `Bit 1` hits Bob's blocker on `7.75%` of trials (producing `5` aborted retries across the 64-bit transfer, plus `576 ppm` residual `Bit 1 → Port A` bit-flip probability).
- Counterfactual communication therefore trades **cycle depth ($M \times N = 4,096$ beam-splitter passes per bit!)** and **post-selected abort overhead** for arbitrarily low channel particle presence.

## 4. Crucial Classical-Simulation vs Physical-Hardware Guardrail

`ELITZUR-A001` computes the **exact single-photon wave-mechanics amplitudes and probabilities** in zero-float integer arithmetic (`0 ppm` vs analytical quantum optics). However:
- On a **classical CPU**, simulating an Elitzur–Vaidman cavity still requires software code to read the boolean `has_bomb` flag in RAM to branch between `b = 0` and `b = b`!
- True physical interaction-free measurement (detecting an object without exchanging a physical quantum of energy with it) is a **physical wave-interference phenomenon** realized by actual coherent single-particle waves (optical/microwave/matter-wave interferometers) — in software, `ELITZUR-A001` serves as an **exact zero-float physics kernel and interferometer controller/simulator**, not a way to inspect unreadable classical RAM without reading memory!

Qualification remains **`proposed` / `HOLD` / `ai_only_self_audit`**.
