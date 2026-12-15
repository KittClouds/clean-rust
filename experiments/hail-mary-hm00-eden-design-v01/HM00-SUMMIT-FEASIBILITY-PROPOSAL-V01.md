# HM00-SUMMIT-FEASIBILITY-PROPOSAL-V01
## HAIL-MARY-00 · Commission 01 · Work Package E

**Campaign:** `hail-mary-hm00-eden-design-v01` (Summit Camp S0–S1)  
**Status:** `PROPOSED / DESIGN ONLY / HOLD` *(Not an authorized execution run or budget approval)*

---

## 1. Bounded Exact Reference Fixtures (Pre-Neural Constructive Sanity `S3`)

Before any RL controller trains, EDEN's `Engine + Examiner + CHIASMA + Grimoire` infrastructure must pass three exact constructive reference suites (deterministic zero-training fixtures):

1. **`EDEN-Micro-4` (2-relation minimal loop, $|J_0| \le 16$):**
   - $K=4$ slots, 2 unknown operators (`op_0`, `op_1`), quantifier-free unrolled join ($\le 80$ AST nodes), exact $J_t$ bitmask fits in a single `u16`/`u64`.
   - Verifies: `OBS_COARSE` leaves $|J_t| \ge 4$ (`UNKNOWN`), single `OBS_PROBE` collapses ambiguous split (`ESTABLISHED`), premature `COMMIT` rejected cleanly.
2. **`EDEN-Split-6` (Uncertainty & Incomplete Synthesis Frontier, $|J_0| \le 64$):**
   - 1 `u64` two-bit-plane block (`Planes{pos, neg}` in `body.rs`).
   - Tests: `Interval::query` correctly drives `OBS_EXACT_CELL_SPLIT`; depth-limited synthesis triggers explicit `SYNTHESIS_INCOMPLETE` rather than false `UNSAT`; under-identified instances trigger valid `DEFER`.
3. **`EDEN-Trap-Shift` (Misleading Familiarity & Return-to-Origin Retention):**
   - 12-task synthetic lifetime: Tasks `0..3` teach recurring composition `def_A` (`GR-04R2` probe savings $> 20\%$); Tasks `4..7` permute `op_0 <-> op_2` while keeping `OBS_COARSE` identical (**Misleading Familiarity** — must trigger `StaleEvidence`, invalidate cache, reacquire `def_B`); Tasks `8..11` return to World A (`def_A` must still verify intact on restored provenance).

---

## 2. Proposed Integrated Summit Population & Split Contract

- **Disjoint Seed Generation:** SHA-256 keyed PCG64 streams (`["hm00", split, family, seed, lifetime_id, task_id, stream]`) completely isolated from all CHIASMA (`DE01`), Grimoire (`GR00/GR04R2`), Firefly (`CA-4`), and Ettin (`AE-04R`) seed blocks.
- **Proposed Splits:**
  - `PREFLIGHT_EXACT`: Exact fixtures `EDEN-Micro-4/Split-6/Trap-Shift` (`0` neural params).
  - `TRAIN` (Controller development): `4` world families (`Identifiable_Static`, `Ambiguous_Defer`, `Recurring_Composition`, `Regime_Cost_Shift`), randomized $\pi$, opaque tokens, $K=4$, $|J_0| \le 64$ (`2` random neural seeds planned initially).
  - `DEV`: Fresh calibration lifetimes (`24` lifetimes $\times$ `12` tasks = `288` tasks) to tune observation-vs-compute curriculum schedules cleanly before locking.
  - `EVAL` (Locked post-freeze): `48` out-of-sample lifetimes $\times$ `16` tasks = `768` tasks across both unseen permutations AND novel cost ratios (`World A`/`B`) + Return-to-Origin checks.

---

## 3. Information & Resource Parity Contracts Across `H0`–`H4` + `HO`

| Arm | Organs Available | Information Barrier (`EDEN-Organism-ABI`) | Purpose & Parity Law |
|---|---|---|---|
| **`H0`** | CHIASMA + Grimoire + deterministic coordinator (`Interval::query` + bounded 109-candidate probe) | Exact same ABI & costs | Strong non-neural comparator (already incorporates `GR-04R2` S1 optimizations!). |
| **`H1`** | CHIASMA + Grimoire + small recurrent RL (`GRU`) | Exact same ABI & costs | Tests sequential RL value without explicit predictive loss or fast plasticity. |
| **`H2`** | CHIASMA + Grimoire + predictive recurrent RL ($F_\theta, P_\phi$) | Exact same ABI & costs | Isolates predictive world model against mathematical receipts ($\lambda_p, \lambda_c$). |
| **`H3`** | CHIASMA + Grimoire + Plastic CTM controller ($\mathcal{C}_t$) | Exact same ABI & costs | Summit candidate (`alpha/sqrt(beta)` synch + `PlasticLinear`), throttled to matched step compute. |
| **`H4`** | **Neural-only** (`Plastic CTM` or `GRU` **without** CHIASMA/Grimoire symbolic search/planes) | **Same public receipts & cost rates!** Every execution test (`OBS_EXEC_TEST`) & commit pays identical unit costs. | Strict counterfactual proving whether Eye+Grimoire organs contribute beyond giving neural controller richer features! |
| **`HO`** | Exact joint DP / omniscient planner (small tractable instances only) | Privileged reference upper bound | Measures absolute headroom & regret on `EDEN-Micro-4` / `Split-6`; **never** reported as an organism capability. |

**Full `HM-I01` Metabolic Vector (Never Masked by Neural-Only Accuracy):**
Every arm reports full uncollapsed `(obs_queries, obs_cost, grim_search_steps, grim_confirm_ms, chiasma_cell_ops, neural_forward_flops, plastic_update_flops, active_bytes_state, retained_def_bytes, invalidations, illegal_commits)`.

---

## 4. Quantitative Resource & Bottleneck Analysis

Calculations verified in `scratch/verify_hm00_math.py`:

### 4.1 Explicit Joint World–Program State $|J_t|$
- Full naive world $\times$ bijection enumeration over unconstrained $K=4$ slots and $4!$ primitives explodes ($> 2^{16} \cdot 24 > 1.5\times 10^6$ states).
- **Recommended Summit S1 Regime:** Constrain per-episode uncertainty via partial template observation masks so initial ambiguous sets satisfy $|J_0| \le 64$ (fitting in **one single `u64` two-bit-plane word** `16 B` per proposition in `GR-04R2 body.rs`!), scaling at most to $64$ words (`|J_max| = 4096` = `512 B`/plane) with hard fail-closed `RESOURCE_LIMIT`.

### 4.2 Grimoire Enumeration Bottleneck
- `GR-04R2` establishes search becomes `94%` of certified runtime, and literal-cover guidance degrades (`1.46x` slower) when cover counts explode on wide signatures (`> 40` literals) or depth $> 6$.
- **Mitigation:** Enforced depth ceiling `B <= 6`, max candidate probe `<= 109`, and explicit auto-bypass of cover guidance above `40` active literals.

### 4.3 Plastic CTM Quadratic $d_{\text{model}}^2$ Synchronization & Compute Estimate
Measured per single controller step (`T_think = 10` internal deliberation ticks, `A = 16` output action logits, FP32):

| `d_model` | Sync Dim ($d^2$) | Recurrent+Plastic State (`B`) | MACs / 10-tick step (`FLOPs`) | Assessment for `3,600 CPU-s` (`CPU-only`, `No GPU`) |
|---:|---:|---:|---:|---|
| `32` | `1,024` | `8,320` (`8.1 KiB`) | `389,120` | Fast (`< 5` CPU-min for `500k` steps); safest initial `H3` capacity |
| `64` | `4,096` | `33,024` (`32.2 KiB`) | `1,556,480` | **Recommended balanced summit cap** (`~1.56 MFLOPs`/step); keep batch small |
| `128` | `16,384` | `131,584` (`128.5 KiB`) | `6,225,920` | Heavy for CPU RL rollouts + BPTT; risks starving exact synthesis budget |
| `256` | `65,536` | `525,312` (`513.0 KiB`) | `24,903,680` | **Infeasible under dense $d^2$ on CPU** within `3,600 CPU-s`; requires CMM sparse pair subsampling ($S \ll d^2$) |

- **Tentative S3/S4 Compute Envelope (Prospective Planning Estimate Only, NOT Authorized):**
  Single-process or paired IPC CPU execution (`BELOW_NORMAL` `0x4000`, `OMP/MKL=1`, `CUDA_VISIBLE_DEVICES=-1`, `< 2 GiB` peak tree RSS). Recommended provisional cap of `6` planned fits (`H1, H2, H3` $\times$ `2` seeds or `(H1/H3/H4 x 2 seeds)`) at `d_model = 64` (dense) OR `d_model = 128` with sparse $S=256$ synchronization pairs, strictly gated behind passing all `S3` exact fixtures (`0` neural training).
