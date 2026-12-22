# AEON-FORGE-a003 — Results & Closure of Four Scientific Cautions

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `aeon-forge-a003` (`Orraea-Odin/aeon-forge-a003/`, additive sibling; `a001`, `a002`, and all 23 predecessor roots untouched)
- **Status / Authority / Qualification:** `completed` · `proposed` · `HOLD` (AI-only self-audit; no independent human adjudication)
- **Compiler / Hygiene:** Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -microarch:native -vet`, bounds checks ON, `0` floats, `0` bright-Ocelli imports, `3/3` tests (`102.3517ms`), `0` leaks, `0` bad frees, `0` warm allocs (`256` cycles)
- **Binary:** `G:\aeon-forge-a003-target\aeon_forge_a003_cli.exe` (`503,296` B, SHA-256 `4350b437fc4a4cfdbec985de4cf7526a8863a60a9241484d5419128f44fcc609`)
- **Receipt:** `AEON-FORGE-A003-RECEIPT.json` (`18,148` B, SHA-256 `59f1e69bf0631e2c90a9b50dcc1c9bde35d9640c9c577e3e2589c694fb44541d`, two-pass `RUN-01 == RUN-02`)
- **Holdout Lock:** `AF3-HOLDOUT-LOCK.json` (SHA-256 `f93c6c5d087da2f4d5e7b05342a78de7557e154682f92a9b3dbf7a142900396`, seed commitment `aff5e2ff0af9a12ccb101477b010abc85fc49a6f20ecad46a7bbb8294b8d8754`, `16` unique seeds, `0` overlap with `a002` `dev_seeds`, `blind_seeds`, or `20261220`)
- **`a002` Audit:** `AF2-ACCOUNTING-AUDIT.json` (SHA-256 `f635815c40205f9f7dee8f183b25b8925dbc70f2e3184d65fec457cd4711ae47`)

---

## Executive Disposition of the Four Cautions

| Caution | Question | Outcome in `a003` |
|---|---|---|
| **1. Universal Equivalence** | Finite 90-bit trace agreement is not a universal equivalence proof. | **CLOSED.** `af3_certify_exact` exhaustively checks all $2^k$ assignments over distinct `(ch, lag)` variables across both interior (`t = max_lag + 1`) and every zero-fill boundary (`t ∈ [2..max_lag]`). Across **`3,877 / 3,877`** winning ASTs (`3,861` Mode G + `16` Mode P): **`3,877` `EXACT_CERTIFIED`**, **`0` `BOUNDED_TRACE_ONLY`**, **`0` `COUNTEREXAMPLE`**, **`0` `tr64_pass_cert_fail`**. |
| **2. Fresh Holdout for Hillclimbs** | `HC0/HC1/HC2` were authored after observing `a002`. | **BOUNDED REPLICATION (see Negative Results).** On `16` disjoint random holdout streams (`384` tasks/arm, zero tuning), `HC1_HybridEcho_3P4R` stays #1 (`336/384`, `6,466,640`, beats `A3_dev` by `+8,796.00/stream`), `HC2_InnerWeb_ScanOnly` beats `A7` and `A5` (yet loses to `A3_dev`), and `HC0_DevGentleWake` fails (`288/384`). However, because the 24-task schedule is fixed and `perm5` is symmetric, deterministic arms collapse to identical per-task cost (`Δ = +0.00/task` vs `a002`). Unseen **task-template/schedule** generalization remains untested. |
| **3. Mode G vs. Mode P Separation** | Separate gen-time early exit from pop-time minimum-cost optimality. | **CLOSED.** Mode G (`BOUNDED_DISCOVERY_ONLY_GEN_TIME_EXIT`, `B = 15,000`) and Mode P (`STRICT_POP_TIME_MIN_COST_OPTIMALITY`, `B = 50,000`) execute separately with separate labels. On the 4 Mode P targets completing within `50,000` evals (`d2_a`, `l1x_ab`, `eq_ab`, `diff_a`), `unit1_zombie_w3` wins **`0/4`** macros, `qstep_a002_6699912` wins **`3/4`** (`eq_ab` loses `9 > 8` to cost-0 `ATOM_ONES`), and `qstep_fixed_669669` wins **`4/4`** (`cost = 6 < 8`, `5,014` evals, all `EXACT_CERTIFIED`). Three heavier targets (`or_ab`, `nor_ab`, `lag3_xor`) timed out honestly at `B = 50,000`. |
| **4. Exact Accounting Decomposition** | Why did `a002` `c_v1` exceed `192 × 15,000 = 2,880,000`? | **CLOSED.** `c_v1` sums **all** billed work classes (`candidate_eval + ast_op + lookup + match_scan + update + verify + sync_birth*4 + timeout_penalty + vf_penalty`). Zero tasks exceeded `15,000` `candidate_eval` in either `a002` (`3,072/3,072` rows, `over_budget_tasks = 0`, `exact_match = true` on every arm; e.g. `A3_dev` `candidate_eval = 767,136`, `ast_op = 1,398,856`, `lookup = 766,944`, `verify = 10,752`, `timeout_penalty = 360,000` → `3,303,688`) or `a003` (`4,608/4,608` tasks, `max_per_task_evals = 15,000`, `over_budget_tasks = 0`, `accounting_mismatch = 0`). |

---

## Mode G — 16-Stream Holdout Table (`384` tasks/arm, `B = 15,000`)

Guarantee label: `BOUNDED_DISCOVERY_ONLY_GEN_TIME_EXIT`. Frozen `a002` parameters verbatim (`DEV_W = {5,5,10,9,OFF,12}`, `CEXP = {8,8,12,12,12,20}`).

| Arm | Solved / 384 | Cert (Ex/Bnd/Cex) | Mac Wins | Max Evals | `cost_v1` | `cost_v1 / task` | vs `a002 / task` | `reg_slv` |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| **`HC1_HybridEcho_3P4R`** | **336 (87.5%)** | 336 / 0 / 0 | 272 | 15,000 | **6,466,640** | **16,840.21** | `+0.00` | `[64, 32, 48, 64, 64, 64]` |
| `A3_dev` | 336 (87.5%) | 336 / 0 / 0 | 272 | 15,000 | 6,607,376 | 17,206.71 | `+0.00` | `[64, 32, 48, 64, 64, 64]` |
| `A9_reset` | 336 (87.5%) | 336 / 0 / 0 | 224 | 15,000 | 7,405,272 | 19,284.56 | `+0.59` | `[64, 32, 64, 48, 64, 64]` |
| `HC2_InnerWeb_ScanOnly` | 336 (87.5%) | 336 / 0 / 0 | 272 | 15,000 | 7,527,152 | 19,601.96 | `+0.00` | `[64, 32, 48, 64, 64, 64]` |
| `A5` | 320 (83.3%) | 320 / 0 / 0 | 192 | 15,000 | 7,793,337 | 20,295.15 | `+0.80` | `[48, 32, 48, 64, 64, 64]` |
| `A7_scalar_ctrl` | 320 (83.3%) | 320 / 0 / 0 | 192 | 15,000 | 7,793,337 | 20,295.15 | `+0.80` | `[48, 32, 48, 64, 64, 64]` |
| `A8_7slot` | 320 (83.3%) | 320 / 0 / 0 | 208 | 15,000 | 7,971,361 | 20,758.75 | `-0.16` | `[48, 32, 48, 64, 64, 64]` |
| `A4` | 320 (83.3%) | 320 / 0 / 0 | 224 | 15,000 | 8,225,847 | 21,421.48 | `-0.31` | `[48, 32, 48, 64, 64, 64]` |
| `A7` | 336 (87.5%) | 336 / 0 / 0 | 192 | 15,000 | 8,613,408 | 22,430.75 | `+0.00` | `[48, 48, 48, 64, 64, 64]` |
| `A7_shuffled_ctrl` | 309 (80.5%) | 309 / 0 / 0 | 174 | 15,000 | 8,641,244 | 22,503.24 | `-1,371.94` | `[48, 33, 49, 57, 62, 60]` |
| `A9` | 304 (79.2%) | 304 / 0 / 0 | 208 | 15,000 | 8,918,391 | 23,224.98 | `-0.02` | `[48, 32, 48, 48, 64, 64]` |
| `HC0_DevGentleWake` | 288 (75.0%) | 288 / 0 / 0 | 224 | 15,000 | 9,925,424 | 25,847.46 | `+0.00` | `[48, 32, 48, 32, 64, 64]` |

### Paired 10,000-Resample Bootstrap 95% CIs (16 Streams; positive = challenger saves cost)

| Base → Challenger | Δ Solved | Mean Save / Stream | 95% Bootstrap CI | Excludes 0? |
|---|---:|---:|---:|---|
| `A3_dev` → `HC1_HybridEcho_3P4R` | `0` | `+8,796.00` | `[+8,796.00, +8,796.00]` | Yes (degenerate†) |
| `A3_dev` → `HC0_DevGentleWake` | `-48` | `-207,378.00` | `[-207,378.00, -207,378.00]` | Yes (degenerate†) |
| `A3_dev` → `HC2_InnerWeb_ScanOnly` | `0` | `-57,486.00` | `[-57,486.00, -57,486.00]` | Yes (degenerate†) |
| `A7` → `HC2_InnerWeb_ScanOnly` | `0` | `+67,891.00` | `[+67,891.00, +67,891.00]` | Yes (degenerate†) |
| `A5` → `HC2_InnerWeb_ScanOnly` | `+16` | `+16,636.56` | `[+16,573.00, +16,707.68]` | Yes |
| `A4` → `A5` | `0` | `+27,031.87` | `[+26,959.75, +27,092.06]` | Yes |
| `A5` → `A7` | `+16` | `-51,254.43` | `[-51,318.00, -51,183.31]` | Yes |
| `A7_scalar_ctrl` → `A7` | `+16` | `-51,254.43` | `[-51,318.00, -51,183.31]` | Yes |
| `A7_shuffled_ctrl` → `A7` | `+27` | `+1,739.75` | `[-20,330.87, +30,001.68]` | **No** |
| `A8_7slot` → `A9` | `-16` | `-59,189.37` | `[-59,196.00, -59,183.31]` | Yes |
| `A9_reset` → `A9` | `-32` | `-94,569.93` | `[-94,584.81, -94,556.25]` | Yes |

†Zero cross-stream variance explained in `AEON-FORGE-A003-NEGATIVE-RESULTS.md` §1.

---

## Mode P — Strict Pop-Time Minimum-Cost Table (`B = 50,000`)

Guarantee label: `STRICT_POP_TIME_MIN_COST_OPTIMALITY`.

| Target (`fn_id`) | `prim_only` (`w_core=4`) | `unit1_zombie_w3` (`1, w=3`) | `qstep_a002_6699912` | `qstep_fixed_669669` |
|---|---|---|---|---|
| `d2_a` (`23`) | `cost=8`, prim (`1,484`), `EXACT` | `cost=2`, prim (`5,014`), `EXACT` | **`cost=6`, `M_D2`** (`5,014`), `EXACT` | **`cost=6`, `M_D2`** (`5,014`), `EXACT` |
| `l1x_ab` (`10`) | `cost=8`, prim (`1,484`), `EXACT` | `cost=2`, prim (`5,014`), `EXACT` | **`cost=6`, `M_L1X`** (`5,014`), `EXACT` | **`cost=6`, `M_L1X`** (`5,014`), `EXACT` |
| `eq_ab` (`24`) | `cost=8`, prim (`1,484`), `EXACT` | `cost=2`, prim (`5,014`), `EXACT` | `cost=8`, prim (`20,995`), `EXACT` | **`cost=6`, `M_EQ`** (`5,014`), `EXACT` |
| `diff_a` (`9`) | `cost=8`, prim (`1,484`), `EXACT` | `cost=2`, prim (`5,014`), `EXACT` | **`cost=6`, `M_L1X`** (`5,014`), `EXACT` | **`cost=6`, `M_L1X`** (`5,014`), `EXACT` |
| `or_ab` (`4`) | timeout (`50,000`) | timeout (`50,000`) | timeout (`50,000`) | timeout (`50,000`) |
| `nor_ab` (`14`) | timeout (`50,000`) | timeout (`50,000`) | timeout (`50,000`) | timeout (`50,000`) |
| `lag3_xor` (`2`) | timeout (`50,000`) | timeout (`50,000`) | timeout (`50,000`) | timeout (`50,000`) |

Macro wins on the 4 targets solved within `B = 50,000`: **`0/4`** (`unit1_zombie_w3`), **`3/4`** (`qstep_a002_6699912`), **`4/4`** (`qstep_fixed_669669`, using true cost-0 `ATOM_ONES` expansion bounds `{8,8,12,8,8,12}`).
