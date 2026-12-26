# MYCELIUM-SCALE-A001 · Results Receipt
## Smashing the Three Slime-Mold Scaling Walls

**Campaign:** `physis-mycelium-v01`  
**Attempt:** `mycelium-scale-a001` (strictly standalone under `Orraea-Odin/mycelium-scale-a001/`; all prior and frozen tiles untouched)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Verification:** `det_ok=true`, `origin_root=0x160c4133893db6f2`, `neg_clamps=0`, `ops=17,896,013`, `elapsed=43.10 ms`, `MYCELIUM_SCALE_A001_ORACLE_OK=True`

---

## 1. Wall 1 · Distance Wall (`R_carve ~ 7` hops → `63` Hops 1D & `31` Hops 2D `32×32`)

| Configuration | Topology | Measured Reach | Pulses / Details |
| --- | --- | ---: | --- |
| `W1_BASE_1D` (`s_u=4, A=128`, no relays) | 64-node 1D | **`7` hops** | Hits Yukawa–Deadzone wall |
| `W1A_LOW_DAMP` (`s_u=6, A=128`, no relays) | 64-node 1D | **`14` hops** | Exact `2.0×` reach ($\lambda \propto 2^{s_u/2}$) |
| `W1_COLD_CTRL` (relays ON, frozen `K=4`) | 64-node 1D | **`1` hop** | `0` relay fires (zero false ignition) |
| **`W1B_RELAY_LIVE`** (relays every `6` hops) | 64-node 1D | **`63` hops** | `145` pulses (`698` fires); `rest_u0=true` → warm **`86` pulses (`-40.7%`)** |
| `W1_BASE_2D` (`s_u=4, A=128`, no relays) | `32×32` 2D | **`3` hops** | Hits 2D Yukawa wall |
| **`W1C_BREAKER_2D`** (`s_u=5`, relays every `3` hops) | `32×32` 2D | **`31` hops** | `82` pulses across `1,024`-node / `1,984`-edge sheet (`10.3×` base) |

---

## 2. Wall 2 · No-Stealth Living Wall (`50%` Living Joint / `10,624` Scars → `100%` Joint / `0` Active Scars)

96 blind living `8×8` tissues (`48` H, `48` V; `48` LOW, `48` HIGH), adaptive `B = 4` probes:

| Regime | Orient (`/96`) | Band (`/96`) | **Joint (`/96`)** | Active Scars (`D_meas`) | Cold Leakage | Min Carved RX |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `W2_BASE` (`k_min=4, p_r=4, theta=16, A=256`) | `96/96` (`100%`) | `48/96` (`50%`) | `48/96` (`50.0%`) | mean **`10,624`** | — | — |
| **`W2_STEALTH`** (`k_min=2, p_r=16, theta=256, u_bdry=252, s_u=7`) | **`96/96` (`100%`)** | **`96/96` (`100%`)** | **`96/96` (`100.0%`)** | max **`0`** | **`0`** | **`272`** |

**Triple-Locked Waveguide Physics:** Satisfying both the **Tomographic Timescale Ratio** ($4 \times 80 = 320 \ll T_{\text{mem}} = 1,760$) and the **Quadratic Floor–Deadzone–Write Inequality**:
$$u_{\min}^{\text{floor}}(7, K) < u_{\text{boundary}} = 252 < u_{\text{stall}}(K_{\min}=2) = 256 = \theta_{\text{write}}$$
guarantees by the discrete maximum principle that $u_i(t) \le 252 < 256$ everywhere for all $t$, simultaneously producing **`0` active scars**, **`0` flux leakage into cold background**, and **`96/96` (`100%`)** blind living joint recovery.

---

## 3. Wall 3 · Granularity Size Wall (Monolithic `16×16` Dies → Hierarchical `4`-bit & `8`-bit Parity at Constant `A = 68`)

| Architecture | Amplitude | Accuracy | `S = 16` Precision Upgrade | Meaning |
| --- | ---: | ---: | ---: | --- |
| `W3_MONO_16x16` (`256` nodes, `480` edges) | `68` | `8/16` (`50.0%`, `max_sig = 0`) | — | Exponential decay kills signal completely |
| **`W3_HIER_4BIT`** (`3` Granularia `3×3` organs + `8`-hop conduits) | **`68`** | **`16/16` (`100.0%`)** | **`8/16` (`50.0%`)** | Constant-amplitude exact 4-bit parity; granularity-born! |
| **`W3_HIER_8BIT`** (`7` Granularia `3×3` organs + `8`-hop conduits) | **`68`** | **`256/256` (`100.0%`)** | **`128/256` (`50.0%`)** | Constant-amplitude exact 8-bit parity; granularity-born! |

---

## 4. Artifact Integrity (Client-Computed SHA-256)

| Artifact | Bytes | Client-Computed SHA-256 |
| --- | ---: | --- |
| `Orraea-Odin/mycelium-scale-a001/src/ms1_scale.odin` | `28,704` | `fa1c74ea96ac258968face7c5cf2e654f204bf553bebf37b3491c3073201a5d1` |
| `Orraea-Odin/mycelium-scale-a001/cli/main.odin` | `4,935` | `0d99bbbad3f02419dbd4268e8a65690cee3635257b820a4504209c52c5461090` |
| `Orraea-Odin/mycelium-scale-a001/oracles/verify_ms1.py` | `3,247` | `d096ad33ab3ded36911ecf800346c21622058b0b1f2bf734b1550e080044513b` |
| `Orraea-Odin/mycelium-scale-a001/build_and_run.ps1` | `1,447` | `0117c06075a19d49de990524f34a166cb6c16f7dfecfe286e37f1663002c3bbc` |
| `C:/orraea-odin-target/mycelium-scale-a001/mycelium_scale_a001_results.json` | `1,011` | `60799f2d645e2bb0c35ce1b2e4e660fd69ea21bd226587372e678c41f1a52707` |
