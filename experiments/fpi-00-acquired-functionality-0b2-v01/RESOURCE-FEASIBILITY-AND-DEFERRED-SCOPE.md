# Stage 0B.2 Resource Feasibility & Deferred Engineering Register (`DESIGN_ONLY`)

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01`
- **Authorization:** `DESIGN_ONLY` (`execution_authorized: false`, `Qualification: HOLD`)
- **CPU Calibration Anchor:** Measured Stage `0B.1` timings (`CUDA_VISIBLE_DEVICES="-1"`, `2` threads, `BelowNormal 0x4000`, `<= 2,048 MiB` inc RSS, `>= 2,048 MiB` host avail RAM, `<= 1,800 s` wall/phase).

---

## 1. Explicitly Deferred Engineering (Section 7)

The following candidate architectural modifications remain **strictly deferred** out of initial Stage `0B.2` frozen-transfer and rule-acquisition experiments so architectural redesign never confounds frozen-mechanism vs acquired-operation attribution:

| Deferred Item | Originating Gap | Preserved Prospective Question (Post-0B.2 Only) |
|---|---|---|
| **1. Eligibility-trace fast-weight update rule** | Stage `0B.1` `DELAYED8` credit gap (`-6.45` to `-7.12 pp` below `IMMEDIATE`; `7/8` recovery `0.652`) | Does an explicit trace-modulated plasticity law improve multi-step delayed credit assignment without hurting `ctx1` isolation? |
| **2. Adaptive-rank / low-rank factorized `P_t` compression** | Stage `0B.1` `eff_rank_1 ~ 2.56–2.65` vs full `2x16x16 = 512`-float matrix | Can `P_t` be restricted to rank-`r` factors (`r <= 4`) without losing `CYCLIC`/`RETURN` proper log-loss or operation transfer? |
| **3. Redesigned plastic update law / feedback authenticity filter** | `CI-05` sham update vulnerability (`-10.52 / -10.86 pp`), `B6b`/`PlasticCTM` gate sensitivity | Can learned consistency checks filter corrupted feedback channels without crippling genuine rule-switch response? |

**Non-contamination rule:** No modified `PlasticCTM` cell topology, eligibility trace, rank constraint, or gate redesign may be mixed into `Stage 0B.2A` or initial `Stage 0B.2B` (`DESIGN_ONLY` preserves the exact Stage `0B.1` update equations and parameter census).

---

## 2. Empirical CPU & Memory Feasibility Projections

Grounded in exact Stage `0B.1` measured runtimes (`Gate04` confirm `1,152` worlds across `39` evaluations + `CI-01..10` + `Anatomy` took `653.875 s` CPU / `300.29 MiB` inc RSS; `PlasticCTM_W64` single `1,152`-world batched pass took `7.70–8.00 s` CPU; `CMM_Ctrl_W64` took `2.94–2.95 s`; `PlasticCTM_W64` `12`-epoch `DEV_TRAIN` took `~551 s` CPU/seed):

### 2.1 Option A — Stage `0B.2A` Frozen Zero-Retraining Pack (`E2-T`, `34` Frozen Stage `0B.1` Checkpoints)

| Sub-Phase | Scope | Projected CPU (`s`) | Projected Inc RSS (`MiB`) |
|---|---|---|---|
| `Gate 00_0B2A`: Lexicon disjointness & invariance parity | Build `12`-cluster disjoint `A0..A4` suite + `NC_09` parity check (`<=1e-12`) | `~25 s` | `< 180 MiB` |
| `0B.2A` Factorial Confirm (`A0..A4`, `5` slices x `576w` or `1,152w`, `34` frozen ckpts + det. refs) | Batched forward + causal `ZeroP`/`FreezeP`/`CI-09b` + SVD anatomy | `~750–1,350 s` | `< 450 MiB` |
| **Total `Stage 0B.2A` Zero-Retraining Estimate** | **Zero `DEV_TRAIN` cost** | **`~775–1,375 CPU-s`** (suggested cap **`2,400 CPU-s`**) | **`<= 500 MiB`** (`<< 2,048 MiB` cap) |

### 2.2 Option B — Separate Stage `0B.2B-Meta` Offline-Trained Rule-Learning & Transplant Pack (Future Separate Authorization Only)

| Sub-Phase | Scope | Projected CPU (`s`) | Projected Inc RSS (`MiB`) |
|---|---|---|---|
| `Gate 00_0B2B`: `E2-OP` firewall, `ID_AMBIGUOUS_TWINS` check & census parity | Verify `E_supp/E_qry` disjointness, lookup ceiling `<=0.35`, census lock | `~30 s` | `< 200 MiB` |
| Fresh `DEV_TRAIN_0B2B` (`8` neural archs x `W64`, `2` seeds = `14–16` runs, capped `<=12` epochs) | `~550s x 2` (`PlasticCTM`) + `~380s x 2` (`FixedP`) + `~255s x 2` (`CMM_Ctrl`) + `~70–195s x 2` (`R0/R1/CTM/MDis`) | `~3,100–3,400 s` | `< 600 MiB` |
| `DEV_TUNE_0B2B` lock (`B3`/`B6`/`B6b` + checkpoint SHA freeze) | Single frozen tune pass | `~250 s` | `< 350 MiB` |
| `DEV_CONFIRM_0B2B` + Controlled Transplant (`T0..T5` x `C0..C3`) + Info Bounds | Serial/batched donor support + factorial reset query + SVD anatomy + bootstraps | `~1,100–1,600 s` | `< 650 MiB` |
| **Total `Stage 0B.2B-Meta` Separate Experiment Estimate** | *(Or `W64` + `W32`: add `~3,000 s` `W32` trains)* | **`~4,500–5,300 CPU-s` (`W64` only)** / `~8,000 CPU-s` (`W64+W32`) | **`<= 700 MiB`** (`<< 2,048 MiB` cap) |

Both Option A (`2,400 CPU-s` cap) and Option B (`6,500 CPU-s` `W64` or `10,800 CPU-s` `W64+W32` cap) fit comfortably within existing host CPU/RAM guardrails (`>= 2,048 MiB` avail RAM check pre-child, `100%` process isolation via subprocess workers, honest aborted-attempt billing if triggered).
