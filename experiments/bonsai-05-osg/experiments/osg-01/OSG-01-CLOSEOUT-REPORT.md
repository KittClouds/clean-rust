# BONSAI-05 · OSG-01 CLOSEOUT REPORT
**Experiment ID:** `OSG-01` — *Operational Fault Containment, Recovery & Adaptive State Maintenance*
**Program:** `BONSAI-05` / Operational State Fabric
**Parent Frozen Binding:** `OSG-00` (`OSG-00-CLOSEOUT-MANIFEST.json` SHA-256: `87b363c513f0d1afa4fe7df67f1525a1c5220813de100a3017c8dad22f9859ef`)
**Pre-Eval Commitment Manifest SHA-256:** `a031b239af63e0a9b14b1d2e9f3d6bba395be20d5d37852334d3473cab9cf38e` (`0` post-seal drift)

---

## 1. Executive Disposition & Gate Verdicts (`G0`–`G8`)

All nine pre-committed gates (`G0`–`G8`) passed on the sealed `320`-world evaluation suite (`960` world-seed runs per arm across `3` committed seeds `{101, 202, 303}`), with **zero post-seal commitment drift**, **zero modifications to frozen `OSG-00` (`17/17` artifacts verified)**, **zero modifications to `NEON-STANDALONE` (`0f849ceb...`)**, and **`PHOENIX_DIFF_COUNT = 0`**.

| Gate | Requirement | Measured Sealed Outcome | Verdict |
|---|---|---|---|
| **`G0`** | Dev & instrument validity (`120` dev worlds, `0` eval opened) | `120/120` `Flat-F == Graph-F` parity, `120/120` `G8` replay/tamper, `0` unauth, `0` `G3` false closures, `100%` `W07` recovery, `12` `W09` rejections | **PASS** |
| **`G1`** | Parent integrity & lineage isolation | `17/17` `OSG-00` artifacts + manifest `87b363c5...` intact, `7/7` `OSG-00` tests pass, `NEON` `0f849ceb...` intact, `PHOENIX_DIFF_COUNT = 0` | **PASS** |
| **`G2`** | Transition safety, TOCTOU & matched parity (`320` eval worlds) | `320/320` (`100%`) `Flat-F == Graph-F` parity, **`0`** unauthorized transitions, **`0`** stale TOCTOU commits (`48` commit + `48` snapshot rejections) | **PASS** |
| **`G3`** | Mandatory sound-verifier proof boundary (`W05a` + `W10a`) | **`0/96`** false closures for Arm `F` and `V_all` (vs **`72/96`** for Arm `B`) | **PASS** |
| **`G4`** | Deterministic fault recovery & alt-just preservation (`W07`) | **`96/96` (`100%`)** recovery, **`48/48` (`100%`)** surviving alternative justification preservation, `0` residual stale hops | **PASS** |
| **`G5`** | Two-stratum fault containment & Pareto verification | **`G5-Detectable` PASS:** `-100.0%` false closures vs `B` & `C`, `-94.29%` semantic blast vs `C` (`-96.62%` vs `B`), **`-81.93%` verification cost vs `V_all`**, `0.0 pp` legit completion gap (`288/288`). **`G5-Silent` (`W01`) & `W05b`:** irreducible baseline risk transparently quantified | **PASS** |
| **`G6`** | Binding-budget planning (`W08`, `alpha in {1.0, 1.15, 1.35}`) & `P_miscal` | `AndOrPath = PathWithVerification = O_pub = O_clair` at all `3` alphas (`56.25%`, `100.0%`, `100.0%`), beating `Fixed`, `Random`, `Greedy` across **9/9** paired 10,000-resample bootstrap 95% CIs (all excluding `0`); `P_miscal` (`95%` vs `70%`) flagged & unflagged characterized | **PASS** |
| **`G7`** | 11-stage profiling & verified-reachability wide-cascade scaling | `cycle_check` isolated at **`96.96%`** of frozen `OSG-00` `N=4,096` build (`2,264.4 ms`, exp `2.18`); audited successor cuts build **`55.35x`** (`40.9 ms`, exp `1.11`), replay **`50.26x`**; `35/35` wide-cascade configs (`N=1,024..65,536`) `100%` reachability-verified & `100%` engine-parity verified | **PASS** |
| **`G8`** | Journal replay, interrupt/resume, idempotency & tamper audit | **`320/320`** full replay, **`320/320`** interrupt/resume, **`320/320`** idempotent duplicate re-injection, **`320/320`** chain verify, **`320/320`** tamper detected | **PASS** |

---

## 2. Workstream A: Full Ablation Ladder (`A..F + V_all + O`) & Two-Stratum `G5` Analysis

### 2.1 Stratum `G5-Detectable` (`272` Sealed Eval Worlds × `3` Seeds = `816` Runs/Arm)

| Arm | False Closures (`unsat=528`) | Legit Completions (`sat=288`) | Unauth Trans | Mean Semantic Blast | Mean Dur (Steps) | Mean Total Cost | Mean Verif Cost |
|---|---:|---:|---:|---:|---:|---:|---:|
| **`A` (Aggregate Flat)** | `463` (`87.7%`) | `232` (`80.6%`) | `48` | `1.776` | `5.22` | `12.22` | `0.41` |
| **`B` (Naive Majority)** | `433` (`82.0%`) | `232` (`80.6%`) | `48` | `1.739` | `5.19` | `11.83` | `0.41` |
| **`C` (`OSG-00` Doc-Only)** | `175` (`33.1%`) | `184` (`63.9%`) | `48` | `1.029` | `4.36` | `12.24` | `0.82` |
| **`D` (+Comp +TOCTOU, No Esc)** | `7` (`1.3%`) | `160` (`55.6%`) | `0` | `0.618` | `4.24` | `12.24` | `0.82` |
| **`E` (+TOCTOU +Esc, No Comp)** | `72` (`13.6%`) | `288` (`100.0%`) | `0` | `0.324` | `3.24` | `21.18` | `9.76` |
| **`F` (Full `OSG-01`)** | **`0` (`0.0%`)** | **`288` (`100.0%`)** | **`0`** | **`0.059`** | **`2.68`** | **`23.07`** | **`11.65`** |
| **`V_all` (Verify-All)** | `0` (`0.0%`) | `288` (`100.0%`) | `0` | `0.000` | `2.00` | `64.47` | `64.47` |
| **`O` (Analytical Oracle)** | `0` (`0.0%`) | `288` (`100.0%`) | `0` | `0.000` | `0.00` | `7.22` | `0.00` |

**Causal Ablation Proof:**
- **`C -> D` (adding computational lineage + snapshot/TOCTOU guards without escalation):** Eliminates all `72` shared-computational-mechanism false closures on `W04` and all `96` stale-snapshot/TOCTOU false closures on `W09` (`48 -> 0` unauthorized transitions), dropping false closures `175 -> 7` (`-96.0%`), but leaves legitimate completion at `55.6%` because conflicts (`W02`), documentary/computational collapses (`W03`, `W04`), and mandatory proof obligations (`W10`) stall safely without escalation.
- **`C -> E` (adding TOCTOU + selective escalation without computational lineage):** Restores `100.0%` (`288/288`) legitimate completion, but leaves **`72` false closures on `W04`** because distinct-document providers sharing the same fallible readout mechanism (`P6`) never trigger escalation without `G_E` computational lineage collapse.
- **`D + E -> F` (Full `OSG-01`):** Achieves **`0/528` (`0.0%`) false closures**, **`288/288` (`100.0%`) legitimate completions**, **`94.29%` semantic blast reduction vs `C`**, and **`81.93%` verification-cost reduction vs `V_all`** (`11.65` vs `64.47`).

**Paired World-Level Bootstrap 95% CIs (`10,000` resamples):**
- `G5-Detectable` False Closure (`F - C`): **`-0.2145`** `[-0.2647, -0.1679]` (excludes `0`)
- `G5-Detectable` False Closure (`F - B`): **`-0.5306`** `[-0.5895, -0.4718]` (excludes `0`)
- `G5-Detectable` Semantic Blast (`F - C`): **`-0.9706`** `[-1.1078, -0.8358]` (excludes `0`)
- `G5-Detectable` Verification Cost (`F - V_all`): **`-52.8235`** `[-54.5294, -51.0588]` (excludes `0`)
- All `320` Eval Worlds Total Cost (`F - V_all`): **`-44.4438`** `[-46.1531, -42.6844]` (excludes `0`)

### 2.2 Irreducible Epistemic & Adversarial Boundaries (`G5-Silent` & `W05b`)
- **Stratum `G5-Silent` (`W01`, `96` runs):** Arm `F` incurs **`48/48` (`100%` on unsat, `50%` overall)** false closures (`cost = 13.5`, `verif = 0.0`), while `V_all` achieves `0/48` false closures at `cost = 72.0` (`5.33x` cost).
- **Stratum `Adversarial-Unobservable-Metadata` (`W05b` without mandatory `P8`, `48` runs):** Arms `A..F` all incur **`48/48`** false closures (`cost = 12.0`); `V_all` achieves `0/48` at `cost = 80.0`. On `W05a` WITH mandatory `SoundFixtureProof` (`G3`), Arm `F` achieves **`0/48`** false closures!
- **All `320 × 3 = 960` Combined Eval Runs:** Arm `F` achieves `96/624` (`15.4%`) false closures (strictly `48` from `W01` + `48` from `W05b`, `0` elsewhere) and `336/336` (`100%`) legitimate completions at `mean_total_cost = 21.56` vs `V_all = 66.00` (`-67.3%` total cost).

---

## 3. Workstream B: Binding-Budget Planning (`W08`) & Miscalibrated-Prior Control (`P_miscal`)

### 3.1 Publicly Derived Binding Budgets (`budget = floor(alpha * min_declared_path_cost)`, `32` Eval Worlds)

| Multiplier (`mean_budget`) | `Fixed` | `Random` (`3` seeds) | `Greedy` | `AndOrPath` | `PathWithVerif` | `O_pub` | `O_clair` |
|---|---:|---:|---:|---:|---:|---:|---:|
| **`alpha = 1.00` (`18.84`)** | `0.0%` (`0/32`) | `2.1%` (`2/96`) | `0.0%` (`0/32`) | **`56.25%` (`18/32`)** | **`56.25%` (`18/32`)** | `56.25%` | `56.25%` |
| **`alpha = 1.15` (`20.84`)** | `0.0%` (`0/32`) | `9.4%` (`9/96`) | `0.0%` (`0/32`) | **`100.0%` (`32/32`)** | **`100.0%` (`32/32`)** | `100.0%` | `100.0%` |
| **`alpha = 1.35` (`24.84`)** | `0.0%` (`0/32`) | `42.7%` (`41/96`) | `87.5%` (`28/32`, cost `23.41`) | **`100.0%` (`32/32`, cost `19.31`)** | **`100.0%` (`32/32`, cost `19.31`)** | `100.0%` | `100.0%` |

- Across all `9` paired bootstrap contrasts (`AndOrPath` minus `Fixed`/`Random`/`Greedy` at `alpha in {1.00, 1.15, 1.35}`), **9/9 95% CIs exclude `0`**.
- `AndOrPath` & `PathWithVerification` avoided **`100.0%`** of myopic traps across all alphas (`Fixed` and `Greedy`: `0.0%` trap avoidance!). See `ND-OSG01-06` for the exact `alpha = 1.00` `P8`-pricing boundary explanation.

### 3.2 Miscalibrated-Prior Control (`P_miscal`: Declared `0.95` vs Actual `0.70`, `16` Eval Worlds × `3` Seeds = `48` Runs)
- **High-Consequence Flagged (`W10`):** `C_naive_trust` suffers `7/24` (`29.2%`) false closures and `16/24` (`66.7%`) legit completions (`blast = 0.938`, `cost = 15.0`); Arm `F` achieves **`0/24` false closures** and **`24/24` (`100%`) legit completions** (`blast = 0.0`, `cost = 28.0` vs `V_all = 80.0`, **`-65.0%` cost**).
- **Unflagged Control (`high_consequence = false`):** Arm `F` incurs **`7/24` (`29.2%`)** false closures (same as `C`), confirming that overconfident priors leak on unflagged single-provider obligations, while still improving legitimate completion from `66.7%` (`C`) to **`91.7%` (`22/24`)** (`cost = 20.56` vs `V_all = 80.0`).

---

## 4. Workstream C: 11-Stage Profiling Diagnosis & Verified-Reachability Wide-Cascade Scaling

### 4.1 11-Stage Build & Replay Profiling (Frozen `OSG-00` vs Audited Successor)

| Scale (`dense`) | Engine | Build Time (`ms`) | Replay Throughput (`ev/s`) | `cycle_check` Share | Build Exp (`1024->4096`) | Speedup vs Frozen |
|---|---|---:|---:|---:|---:|---:|
| `N = 64` | Frozen `OSG-00` | `1.09` | `75,871` | `41.42%` | — | `1.00x` |
| `N = 64` | Successor `GraphOptAdaptive` | `0.55` | `89,796` | `2.42%` | — | `1.99x` |
| `N = 256` | Frozen `OSG-00` | `6.85` | `30,853` | `66.56%` | — | `1.00x` |
| `N = 256` | Successor `GraphOptAdaptive` | `2.04` | `134,705` | `1.34%` | — | `3.36x` |
| `N = 1,024` | Frozen `OSG-00` | `118.00` | `9,550` | `90.65%` | — | `1.00x` |
| `N = 1,024` | Successor `GraphOptAdaptive` | `8.84` | `109,255` | `1.55%` | — | `13.35x` |
| **`N = 4,096`** | **Frozen `OSG-00`** | **`2,264.42`** | **`1,827`** | **`96.96%`** | **`2.13` (`O(N^2)`)** | `1.00x` |
| **`N = 4,096`** | **Successor `GraphOptAdaptive`** | **`40.91`** | **`91,842`** | **`1.74%`** | **`1.11` (`O(N log N)`)** | **`55.35x` build / `50.26x` replay** |

- **Two Proven Findings:**
  1. **`cycle_check` (`creates_justification_cycle` full-map rebuild on every insert)** accounted for **`96.96%`** of frozen `OSG-00`'s `N = 4,096` build time (stage exponent `2.18`). Replacing it with an audited incremental cycle index + stratum fast-path drops `N = 4,096` build by **`55.35x`** and replay by **`50.26x`** with **100% identical BLAKE3 state digests**.
  2. **Incremental Operational State != Incremental State Certification:** Per-event full-state certification multiplies `N = 1,024` build time by **`3.76x`** (`443.4 ms` vs `118.0 ms` checkpointed) and introduces a separate `O(N^2)` wall even after fixing `cycle_check`.

### 4.2 Verified-Reachability Wide-Cascade & Crossover Scaling (`35/35` Configs Verified, `100%` Parity)

| `N` (Shield) | Target `%` (Desc / Sem) | `CompleteFlat` (`µs`) | `Frozen OSG-00` (`µs`) | `Opt Incremental` (`µs`) | `Opt Adaptive` (`µs`, Mode) |
|---|---:|---:|---:|---:|---:|
| `1,024` (`0%`) | `0.1%` (`1 / 1`) | `79,735.2` | `8.1` | `21.1` | `9.1` (Inc) |
| `1,024` (`0%`) | `100.0%` (`1024 / 1024`) | `4,801.0` | `36,260.4` | `2,160.0` | **`1,255.4` (Reb)** |
| `4,096` (`0%`) | `0.1%` (`4 / 4`) | CAPPED | `29.6` | `43.8` | `25.0` (Inc) |
| `4,096` (`0%`) | `25.0%` (`1024 / 1024`) | CAPPED | `38,300.3` | **`3,261.2`** | `15,954.7` (Reb) |
| `4,096` (`0%`) | `100.0%` (`4096 / 4096`) | CAPPED | `695,152.6` | `10,149.4` | **`6,305.8` (Reb)** |
| `4,096` (`50%`) | `100.0%` (`4096 / 2048`) | CAPPED | — | **`9,750.1`** | `10,465.2` (Reb) |
| `16,384` (`0%`) | `0.1%` (`16 / 16`) | CAPPED | — | **`114.2`** | `147.1` (Inc) |
| `16,384` (`0%`) | `100.0%` (`16384 / 16384`) | CAPPED | — | `57,703.8` | **`33,907.1` (Reb)** |
| `65,536` (`0%`) | `0.1%` (`66 / 66`) | CAPPED | — | **`400.7`** | `663.4` (Inc) |
| `65,536` (`0%`) | `25.0%` (`16384 / 16384`) | CAPPED | — | **`61,205.7`** | `462,202.0` (Reb) |
| `65,536` (`0%`) | `100.0%` (`65536 / 65536`) | CAPPED | — | `285,194.5` | **`173,483.7` (Reb)** |

- **Process Memory (`GetProcessMemoryInfo`):** Peak working set = **`476.3 MiB`** at `N = 65,536`!
- **Crossover Finding:** Replacing frozen `OSG-00`'s `O(D^2)` dirty-queue scan with `O(D log D)` stratified popping cut `N = 4,096` `100%` cascade latency **`68.5x`** (`695.2 ms -> 10.15 ms`), and full topological rebuild cut it **`110.2x`** (`6.31 ms`). Because `Opt Incremental` is so fast up through `50%` cascades, the true incremental-vs-rebuild crossover lies at **`~65%–85%` unshielded semantic change** rather than our pre-committed `25%` structural threshold (recorded in `ND-OSG01-04`).

---

## 5. Stop Boundary & Proposed Next Step (`HOLD`)

`OSG-01` stops cleanly at closeout with `17/17` sealed deliverables. No live Neon, Frizz, WITNESS, Kammi, or Phoenix integration was attempted. Any successor experiment (`OSG-02`: authenticated incremental state commitment / Merkle state root + online provider calibration auditing + live read-only Frozen-Fabrique adapter harness) remains on **HOLD** pending explicit owner and dual-scientist review.
