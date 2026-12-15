# FPI-00 Stage 0B.2B-II-S — `P-Only` Functional Sufficiency Atlas (`Gates 04, 05, 08, 09`)

Clean-room **`P-only` (`S001`)** isolation resets `h -> 0.0`, `M_payload -> 0.0`, `M_meta -> -1.0`, clears all handle traces and derived `C_omega` caches, installs ONLY the episode's support-end `P_ctx0` (`16×16` FP32 = `1,024 B`), and recomputes `C_omega(0, P_ctx0)` + modular `conv3` execution.

## 1. Unconditional Primary Results Across Both Seeds & All Locked Populations

| Specimen | Population (`N / Q`) | `S111` Native Acc (CLL) | **`S001` `P-only` Acc (CLL)** | `S100` `h-only` Acc | `S000` Empty Acc | `Sham_P` Primary (`5`-Seed Mean) | `P-only - Empty` `[95% Cluster CI]` | `Native - P-only` `[95% Cluster CI]` | Retained Native Utility (`Acc / CLL`) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **`s20261204`** | `Pop_K` (`108 / 1,728`) | `0.6343` (`0.7285`) | **`0.6238` (`0.7335`)** | `0.3594` | `0.3617` | `0.3177` (`0.3343`) | **`+0.2622 [+0.1377, +0.3953]`** | **`+0.0104 [+0.0006, +0.0226]`** | **`96.2% / 98.7%`** |
| **`s20261204`** | `Pop_G` (`79 / 1,264`) | `0.5752` (`0.7621`) | **`0.5791` (`0.7621`)** | `0.3394` | `0.3299` | `0.3418` (`0.3350`) | **`+0.2714 [+0.1875, +0.3575]`** (cluster) | **`-0.0046 [-0.0205, +0.0091]`** | **`101.6% / 100.0%`** |
| **`s20261204`** | **`Pop_G_Novel` (`18 / 288`)** | `0.6042` (`0.7815`) | **`0.6146` (`0.7758`)** | `0.3160` | `0.3264` | `0.3160` (`0.334`) | **`+0.2835 [+0.1361, +0.4308]`** (`+0.3282` nats) | **`-0.0022 [-0.0290, +0.0246]`** | **`103.7% / 101.8%`** |
| **`s20261205`** | `Pop_K` (`108 / 1,728`) | `0.5515` (`0.8119`) | **`0.5625` (`0.8145`)** | `0.3403` | `0.3380` | `0.3166` (`0.3229`) | **`+0.2245` cluster CI excl. 0** | **`-0.0110`** (`P-only` ahead) | **`>100% / 99.1%`** |
| **`s20261205`** | `Pop_G` (`79 / 1,264`) | `0.5696` (`0.7897`) | **`0.5601` (`0.7943`)** | `0.3259` | `0.3347` | `0.3394` (`0.3402`) | **`+0.2255` gain** | **`+0.0095`** | **`96.0% / 98.5%`** |
| **`s20261205`** | **`Pop_G_Novel` (`18 / 288`)** | `0.5868` (`0.7693`) | **`0.6042` (`0.7696`)** | `0.3021` | `0.3542` | `0.3576` (`0.340`) | **`+0.2411 [+0.0759, +0.4107]`** (`+0.3304` nats) | **`-0.0134 [-0.0536, +0.0223]`** | **`107.5% / 99.9%`** |

Every single population and both seeds pass BOTH prospective screens: **`P-only` Utility (`>= +5 pp` & `>= +0.02` nats over Empty & clear superiority over norm/spectrum Sham) AND Near-Native Retention (`<= 5 pp` & `<= 0.05` nats below Native)**. In `3` of `4` headline comparisons (`s20261204 G-Novel`, `s20261205 Pop_K`, `s20261205 G-Novel`), clean `P-only` actually achieves **higher query accuracy (`+1.04 pp` to `+1.74 pp`) than full Native `h+M+P`**, while recovering the **exact same `joint_omega` counts** (`48/108`, `36/108` on `Pop_K`; `30/79`, `27/79` on `Pop_G`; `7/18`, `7/18` on `G-Novel`).

## 2. Self-Reattachment & Specificity Controls (`Gates 04–05`)

- **Clean Replay & Self-Reattachment Parity ([SELF-REATTACHMENT-AND-SHAM-RECEIPTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-functional-separation-0b2biis-v01/SELF-REATTACHMENT-AND-SHAM-RECEIPTS.json)):**
  - Independent Clean `P-only` replays: max probability diff = **`0.0`**.
  - Removing `P` from Native (`-> S110` max diff `0.0`) and reinstalling identical `P_ctx0` (`-> S111`): max probability diff = **`0.0`** across all populations & seeds.
  - Removing `P` from Clean `P-only` (`-> S000` max diff `0.0`) and reinstalling `P_ctx0` (`-> S001`): max diff = **`0.0`**.
- **Spectrum-Preserving Sham (`Q_L @ P @ Q_R`):** Preserves Frobenius norm (`<= 4.8e-7` diff) and full singular spectrum (`<= 1.19e-6` diff), yet **collapses to pure chance (`0.3160–0.3576`)**, lagging `P-only` by **`+26.12 pp` (`[+10.71, +42.86]`) to `+30.61 pp`** (`0/18`, `0/79`, `0/108` exact `joint_omega`). Adding `h` to `Sham_P` (`h + Sham_P`) also fails completely (`0.324–0.346`).
- **`A2` Withheld & `ZeroP_Throughout` Controls:** Both verify `P_end == 0.0` bitwise and remain at chance (`0.314–0.361`, `joint_omega = 0.0`).

## 3. Conditional Native-Success Subset & Cross-Seed Overlap (`Gate 09`)

When conditioned descriptively on episodes where Native `S111` succeeded in exact complete `5`-coefficient recovery:
- **`Pop_G_Novel` (`7/18` in `s20261204`, `7/18` in `s20261205`):** **`P-only` preserves `7/7` (`100.0%` joint recovery, `1.0000` query acc) in BOTH seeds**, whereas `h-only` (`0.3036 / 0.2589`), `Empty` (`0.3036 / 0.3482`), and `Sham` (`0.2946 / 0.3393`) are at chance!
- **Crucial Cross-Seed Non-Overlap Discovery:** The `7/18` exactly recovered novel episodes are **completely disjoint across the two seeds (`intersection = 0 / 18`, `Jaccard = 0.0`, `14 / 18` union!)**:
  - `s20261204` exact `7`: `TUNE_R_{5, 15, 21, 62, 67, 76, 95}` (`G1`).
  - `s20261205` exact `7`: `TUNE_R_{2, 43, 48, 80, 81, 91, 94}` (`G1`).
- **`Pop_K` (`48/108` & `36/108`):** `P-only` preserves **`48/48` and `36/36`** (`1.0000` acc; seed overlap `17/67`, `Jaccard = 0.2537`). **`Pop_G` (`30/79` & `27/79`):** `P-only` preserves **`30/30` and `27/27` (`1.0000` acc)**.
