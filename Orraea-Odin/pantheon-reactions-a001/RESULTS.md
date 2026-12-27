# PANTHEON-REACTIONS-A001 · Results Receipt

- **Campaign:** `pantheon-reactions-v01` · **Attempt:** `pantheon-reactions-a001`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review Kind:** `ai_only_self_audit`
- **Scope:** Standalone Odin crucible testing four cross-tile reactions (`Physis × Fano`, `Symphonia × Liquitsugi`, `Tubulina × Theseus`, `Phantomwing × Chiralia`). All prior/frozen donors untouched.
- **Hygiene & Determinism:**
  - `STATIC_SCAN: float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
  - `odin test`: **5/5 PASS** (`231 ms`, `0` leaks, `-disallow-do`)
  - Binary: `C:\orraea-odin-target\pantheon-reactions-a001\pantheon_reactions_a001.exe` (`23.85 ms`, `28,179,247` integer ops)
  - Dual-run determinism: `det_ok = true`, `origin_root = 0xaba08ea305a88496`, `dual_run_json_sha256 = 89937be3a194d57b0155d77efaa75b69a09b9914e7bed9c327753f6b36a343e5`
  - Independent Python Oracle: `PANTHEON_REACTIONS_A001_ORACLE_OK = true`

---

## R1 · `Physis × Fano`: Acquired Working Memory (`status = 1`)

Zero-register transit working memory on initially uniform cold $K_7$ (`u_next[i] = in_flux[i]`, zero self-hold, strict CFL `K_NODE_CAP = 1000 <= 1024`, exact `wave_sum_postrest == 0`, `neg_clamps == 0` across all 7 arms):

| Arm | Total Mass | Top-7 Mass | Hot (`>=512`) | Cycle | Post-Rest `u` | `nc` | Gap 4 | Gap 8 | Gap 12 | Gap 16 | Sep@8 | Resid@8 |
| :--- | ---: | ---: | ---: | :---: | :---: | :---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `A0_COLD_K7` | 336 | 56 | 0 | `false` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `A1_MASS_MATCHED_UNIF` | 7,000 | 1,169 | 0 | `false` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 6,512 |
| `A2_ACYCLIC_DAG_ONLY` | 6,048 | 5,764 | 6 | `false` | 0 | 0 | 1,000 | 921 | 468 | **0** | 83 | 537 |
| **`A3_ACQUIRED_PHYSIS_K7`** | **7,000** | **6,720** | **7** | **`true`** | **0** | **0** | **1,000** | **1,000** | **1,000** | **1,000** | **8,189** | **6,464** |
| `A4_SCRAMBLED_16X` | 7,000 | 6,720 | 7 | `true` | 0 | 0 | 468 | 468 | 468 | 468 | 3,351 | 6,492 |
| `A5_ENGINEERED_FANO21` | 6,993 | 2,275 | 0 | `false` | 0 | 0 | 1,000 | **0** | **0** | **0** | 0 | 6,443 |
| `A6_SYMMETRIC_NEG_CTL` | 336 | 56 | 0 | `false` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |

**Key Findings:**
1. Starting from isotropic $K_7$, local causal Physis/Tero plasticity + symmetric metabolic conservation carved an exact 7-edge closed cycle (`[960, 960, 960, 960, 960, 960, 960]`, `96.0%` mass concentration) holding **`1,000/1,000` (`100%`)** zero-register occlusion recall across gaps `4..16`.
2. **Not conductance inflation:** `A1_MASS_MATCHED_UNIF` has identical total mass (`7,000`) and surviving energy (`6,512`) yet scores **`0/1,000`** because isotropic diffusion smears all 4 classes to equilibrium.
3. **Cycle closure is necessary:** `A2_ACYCLIC_DAG_ONLY` drains to **`0/1,000`** by `gap = 16`; `A4_SCRAMBLED_16X` drops to **`468/1,000`**.
4. **Unexpected Expander-Mixing Finding (`A5`):** Under pure linear zero-register advection, 3-regular `FANO_CYCLIC_21` mixes in $O(\log 7)$ steps (`1,000 -> 0` between `gap=4` and `gap=8`), whereas `A3`'s carved 1-regular permutation ring has zero branching dispersion.
5. **Symmetry Conservation (`A6`):** Symmetric point pulses preserve exact outgoing isotropy (`k[0][1..6]` bit-identical).

---

## R2 · `Symphonia × Liquitsugi`: Plasticity Pacemaker (`status = 1`)

2×2 factorial (`C0_FIXED`, `C1_LIQUITSUGI_ONLY`, `C2_SYMPHONIA_ONLY`, `C3_JOINT_PACEMAKER`) with identical unmodified Liquitsugi thermostat in `C1`/`C3` and Symphonia `up=4 < down=5`, `bar=24` anti-alias bank in `C2`/`C3` (zero oracle access to $P$, phase, or toxic label):

| Scenario | $P$ | `C0` Fixed | `C1` Liquit | `C2` Symph | **`C3` Joint** | Interaction $I$ | `C0 -> C3` Toxic Upd | `C3` Lock $P$ |
| :--- | :---: | ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| `P08_SENSORY_BEAT` | 8 | 624 | 680 | 607 | **735** | **`+72 pm`** | `93 -> 7` (-92.5%) | **8** |
| `P12_SENSORY_BEAT` | 12 | 626 | 667 | 640 | **786** | **`+105 pm`** | `107 -> 12` (-88.8%) | **12** |
| `P16_SENSORY_BEAT` | 16 | 611 | 645 | 660 | **815** | **`+121 pm`** | `112 -> 17` (-84.8%) | **16** |
| `P12_PHASE_SHOCK` | 12* | 617 | 662 | 625 | **740** | **`+70 pm`** | `105 -> 24` (-77.1%) | 11 |
| `APERIODIC_NEG_CTL` | 0 | 613 | 640 | 613 | 638 | `-2 pm` | `116 -> 117` | **0** |
| `P12_BLIND_ERR_BOUNDARY` | 12 | 626 | **661** | 626 | 614 | **`-47 pm`** | `106 -> 79` | 14 (spurious) |

**Key Findings:**
1. **Super-additive synergy (`mean periodic I = +99 pm` / `+9.9 pp`):** Cadence gating alone (`C2`) starves fixed small `mu=4` inside narrow 3-tick clean windows (`607 < 624` on `P=8`); intensity adaptation alone (`C1`) gets poisoned by `102–115` toxic off-phase updates. Together (`C3`), Symphonia locks exact $P \in \{8, 12, 16\}$ (cutting toxic updates by `85%–92.5%`) while Liquitsugi melts `mu=16` cleanly inside the open window.
2. **Graceful negative controls:** Recovers after mid-run phase jump (`740` vs `662`), refuses false locks on aperiodic shifts (`lockP = 0`, `I = -2 pm`), and honestly exposes the **Noisy Self-Entrainment Boundary** (`I = -47 pm`) when no sensory beat channel exists under `43.75%` chronic toxicity.

---

## R3 · `Tubulina × Theseus`: Developmental Rollback (`status = 1`)

16-cell lattice undergoing beneficial adaptation $G$ followed by simultaneous correlated `12/16` (`75%`) destructive data poison $D$ AND `4/16` (`25%`) active replicating mutable rule cancer $R$ (64 trials/arm):

| Arm | Rule Healed | Bad $D$ Cleared | Beneficial $G$ Retained | Task A Score | Rollback Fired |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `B0_NO_REPAIR` | 750 | 250 | 250 | 250 | 0 |
| `B1_FACTORY_RESET` | 1,000 | 1,000 | **0** | **0** | 1,000 |
| `B2_THESEUS_ONLY` | 1,000 | **0** | **0** | **0** | 0 |
| `B3_TUBULINA_ONLY` | 750 | 750 | 750 | 750 | 1,000 |
| **`B4_TUBULINA_X_THESEUS`** | **1,000** | **1,000** | **1,000** | **1,000** | **1,000** |
| `B5_MIMIC_POISON_TRAP` | 1,000 | 250 | 250 | 250 | **0** |

**Key Findings:**
1. Neither mechanism alone solves the dual attack: `B1` factory reset destroys `100%` of beneficial $G$; `B2` Theseus-only heals `100%` of rule cancer yet gets outvoted by `75%` correlated data poison (`0%` $G$ retained); `B3` Tubulina-only fails on the `25%` rule-cancer cells (`750/1,000`).
2. `B4_TUBULINA_X_THESEUS` executes synchronous one-hand-per-cell rule consensus first, then Tubulina reversible XOR unwind to `good_epoch` -> **`1,000/1,000` rule heal, `1,000/1,000` $D$ cleared, `1,000/1,000` beneficial $G$ retained**.
3. `B5_MIMIC_POISON_TRAP` honestly confirms the exact theoretical limit: an invariant-preserving poison bypasses intrinsic selective rollback (`fired = 0`).

---

## R4 · `Phantomwing × Chiralia`: Structural Perception (`status = 1`)

Q20 division-free Pythagorean `(3,4,5)` Floquet unitary wave engine on `10×10` grid (`norm_ppm = [999,997 .. 1,000,007]`, within `7 ppm` of exact unitarity), 4 boundary sensors only, unknown per-trial launch phase $\phi_0 \in \{0, 1, 2, 3\}$ + additive sensor jitter ($\pm 16,384$), 8 hidden topologies × 16 trials (`128` trials) + disconnected-cavity nullspace pair (`T8` vs `T9`):

| Decoder | 8-Topo Acc | Phase-Twist (`T0..T3`) | Geom/Chiral (`T4..T7`) | Nullspace (`T8 == T9`) |
| :--- | ---: | ---: | ---: | :---: |
| `P0_AMPLITUDE_ONLY` | 617 pm | 234 pm | 1,000 pm | `true` |
| `P1_TIMING_ONLY` | 476 pm | **0 pm** | 953 pm | `true` |
| `P2_LINEAR_WALSH` | 304 pm | 250 pm | 359 pm | `true` |
| **`P3_PHANTOMWING_X_CHIRALIA`** | **1,000 pm** | **1,000 pm** | **1,000 pm** | **`true`** |

**Key Findings:**
1. `P0` and `P1` are blind to pure-phase $\mathbb{Z}_4$ gauge twists (`T0..T3` have bit-identical port amplitudes and arrival times); `P2` linear Walsh rotates with unknown launch phase $\phi_0$ and collapses (`304 pm`).
2. `P3_PHANTOMWING_X_CHIRALIA` uses degree-2 RM(2) quadratic cross-time autocorrelation $\text{conj}(z_{t-1}) z_t$ and $\mathbb{Z}_4$ phase winding — strictly gauge-invariant to $\phi_0$ — achieving **`1,000/1,000`** while honestly scoring `diff = 0` (`INDISTINGUISHABLE`) on the exact disconnected-cavity nullspace (`T8 == T9`).
