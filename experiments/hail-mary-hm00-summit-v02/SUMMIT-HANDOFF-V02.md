# HAIL-MARY-00 · Summit Camp V02 Consolidated Scientific Handoff

**Campaign:** `hail-mary-hm00-summit-v02`  
**Attempts:** `S3 PASS` -> `S4 a001` (HALTED at `EVAL H0_random`) -> `S4 a002` (COMPLETED)  
**Qualification:** `HOLD` | **Review:** `ai_only` | **Hardware:** CPU-only (`CUDA_VISIBLE_DEVICES=""`, `OMP/MKL=1`, single-threaded PyTorch `2.9.0+cpu`)  
**Parent Design Commission (Preserved Unchanged):** `hail-mary-hm00-commission01-eden-design-v01` (`r-orraenix-6b86ffb29c2aabcfe22d76e7b67e25a929ac5e213bafd36dcf7305cb2593b363`)

---

## 1. Packet Integrity, Source Manifest & Donor Parity

- **V02 Packet SHA-256 (`HAIL-MARY-SUMMIT-PACKET-V02.zip`):** `9e6a1570f3c5ed340c5c6ffe6a7e446cc897743e537351bd92e24f259cc00f30` (`MATCH=True`, all `7` files in `SHA256SUMS.txt` verified byte-for-byte).
- **Donor Preservation:** Zero edits made to `hail-mary-hm00-eden-design-v01/`, `CHIASMA` (`abyss-chiasma-bci-01-first-incarnation-v01`), `Grimoire` (`grimoire-gr00-sisa-kernel-v01`, `grimoire-gr04r2-semantic-forge-v01`), or `CMM / Plastic-RNNs` (`cmm-01-developing-organism-v01`).
- **Isolated Native Adapters (`experiments/hail-mary-hm00-summit-v02/`):**
  - Rust bridge (`rust_bridge/target/debug/hm00-summit-donor-bridge.exe`): offline compiled link to `chiasma-bci01`, `grimoire-k0`, and `grimoire-forge` returning `PASS` (`16` explicit quotient states, `16` cells / `64` transitions verified, SISA-K0 canonical encoding & quantifier refusal verified, Belnap–Dunn `Top & Bot = (0,1)` and `Top | Bot = (1,0)` verified).
  - Source-pinned `Plastic CTM` (`d_model=64`, `plastic=True`, `ctm_ticks=4 <= 10`) imported read-only from `references/plastic-rnns/models/cells/ctm.py` under pinned `D:\cmm-01-developing-organism-v01\envs\plastic-cpu` (`torch==2.9.0+cpu`, `numpy==2.2.6`): equation check, deterministic sequence replay, serialized checkpoint `load_state_dict` restore (`max_abs_err = 0.0`), and all `27` trainable parameter gradients finite (`S3-EXAMINATION-RECEIPT.json`).

---

## 2. World Specification, Transactional ABI & Config Lock

- **Three-Process Isolation:** Separate `eden_engine.py` (`w_true`, Engine RNG, `target_ast_by_h` strictly private), `eden_abi.py` + `eden_env.py` (`EDEN-Organism-ABI` public wire/checkpoint barrier), and `eden_examiner.py` (independent `ref_eval_bd` & set replay checker + oracle-free tractable `HO` DP reference).
- **Grammar & World Scope:** Quantifier-free Belnap–Dunn (`TRUE, FALSE, ATOM, NOT, AND, OR`), `4` slots, `4` relations with randomized opaque per-regime handles (`h0..h3`), grounded `2`-hop composition (`15` binary AST nodes per fixed pair `(u,v)` / `240` nodes across all `16` pairs, explaining V01's `80` unrolled conjunction-disjunction blocks), `32`-objective lifetimes split into `4` blocks of `8` (Birth/Discovery, Compositional/Bridge, Environmental Rupture + `W02` obstruction + `W04` trap/context wipe, Return-to-Origin).
- **Transactional DRO & Budget Conservation:** `PROPOSED -> ADMITTED -> PENDING -> VERIFYING -> COMMITTED | ABORTED`; single authoritative `pending_op`; gate fee `1` charged upfront with clean `BUDGET_EXHAUSTED` termination; exact `B0 = spent + reserved + available` enforced across commits, cancellations, stale epochs (`STALE_EVIDENCE`), and verification failures; strict live-posterior partition refinement applied only to pure observations; checkpoint isolation verified against `_w_true`/Engine-RNG mutation checks.
- **Frozen S4 Config (`S4-FROZEN-CONFIG.json`, SHA-256 `0a2fad76a5d8848ccf2c78a0180b8f60746ba61af297cb6e1754d4ffb5bbd1a2`):** Masked recurrent PPO (`gamma=1.0`, `gae_lambda=1.0`, `clip=0.2`, `Adam lr=3e-4`, `ent=0.01`, `vf=0.5`, `bptt_chunk=16`, `cost_lambda=0.01`, `aux_weight_h2=0.1`, `d_model=64`, `ctm_ticks=4`), `80` training lifetimes per fit (`20` updates $\times$ `4` lifetimes, `ppo_epochs=2`), `3` seeds (`101, 202, 303`) $\times$ `5` neural arms = `15` fits, paired over `32` held-out `EVAL` lifetimes (`1,024` objectives per fit / `3,072` per neural arm).

---

## 3. Stage S3 Zero-Neural Examination Chamber (`PASS_AUTHORIZED_FOR_S4`)

Executed in `63.938 CPU-s` (`65.124 wall-s`, `63.47 MB` peak traced Python RAM; `artifacts/S3-EXAMINATION-RECEIPT.json`):
- **All mandatory gates PASSED (`0` mismatches, `0` invalid admissions):**
  - Native Rust + PyTorch `2.9.0+cpu` donor parity (`PASS`)
  - `SegmentedBitset` boundaries at `[63, 64, 65, 129]` & all 4 Belnap–Dunn connectives (`PASS`)
  - Constructive Menagerie `W01..W09` parity against V02 references (`870` ledger cases, `W02` obstruction/repair, `W03` `3`-unit construction & bypass rejection, `W04` epoch invalidation & drift re-expansion, `W05` `7 vs 3` node compression, `W06` `12/8/3` transactional reserve/release/mutated-ckpt rejection, `W07` divided-mind equivalence) (`PASS`)
  - `PREFLIGHT` (`12` full `32`-obj EDEN lifetimes): `H0` achieved **`372/372` (`100%`) certified correct**, **`12/12` (`100%`) certified abstains**, **`0` illegal commits**; `HO` objective-0 tractable mean exact cost = `2.833`.
- **S3 CPU Preflight Measurements:** `H1 = 11.79 ms/trans`, `H2 = 12.20 ms/trans`, `H3 = 62.14 ms/trans`, `H4-P = 11.58 ms/trans`, `H4-M = 18.38 ms/trans`. Single-thread PyTorch (`OMP=1`) avoided 2x CPU barrier inflation observed earlier at 2 threads.

---

## 4. Stage S4 Results (`a001` Halted Receipt + `a002` Completed Paired `EVAL`)

- **Halted Attempt `a001` Preservation:** Completed `15` training fits (`3,619.891 CPU-s`, `192,373` transitions; `artifacts/S4-A001-HALTED-PROGRESS.jsonl`) before crashing in `EVAL H0_random` on `IndexError` when `budget_exhausted` left `legal_acts == []`. Zero neural `EVAL` results were scored in `a001`. Fixed with fallback `if not legal_acts: ai = 0`, verified dry-run on `PREFLIGHT`, and added `.pt` checkpoint persistence for `a002`.

### Held-Out Paired `EVAL` Comparison (`32` Paired `32`-Objective Lifetimes = `1,024` Objectives/Seed)

*(Note: During initial compilation of `S4-SUMMIT-RESULTS.json`, `block_cert_rates` averaged only objectives that reached a terminal submission before the `18`-step timeout; true unconditional per-block solve rates including timeouts were extracted post-hoc cleanly from frozen `a002` checkpoints into `artifacts/S4-DETAILED-BREAKDOWN.json` and are reported below alongside overall completion.)*

| Arm | Certified Rate (Overall `32` obj/life) | Unconditional Block Rates `[B1, B2, B3, B4]` | Env Cost (Mean) | Illegal / Life | `diff_cert vs H0` (±95% CI) |
|---|---:|---|---:|---:|---:|
| **`H0` (Deterministic + Acq)** | **`1.0000`** | `[1.00, 1.00, 1.00, 1.00]` | **`333.22`** | `0.000` | `0.0000 (±0.000)` |
| **`H0_noacq` (Constructed, No Acq)** | **`1.0000`** | `[1.00, 1.00, 1.00, 1.00]` | **`333.22`** | `0.000` | `0.0000 (±0.000)` |
| **`H0_random` (Uniform Legal)** | `0.2568` | `[0.25, 0.27, 0.27, 0.25]` | `558.00` | `0.000` | `-0.7432 (±0.027)` |
| **`H1` (`GRU` + Organs, 3 seeds)** | **`0.7477`** | `[0.78, 0.79, 0.71, 0.72]` | `784.39` | `0.000` | `-0.2523 (±0.012)` |
| **`H2` (`Pred-GRU` + Organs, 3 seeds)** | `0.6810` | `[0.69, 0.67, 0.70, 0.67]` | `828.52` | `0.000` | `-0.3190 (±0.019)` |
| **`H3` (`Plastic CTM d=64, T=4` + Organs)** | `0.5127` | `[0.50, 0.50, 0.55, 0.50]` | `1078.68` | `0.000` | `-0.4873 (±0.002)` |
| **`H4-P` (Neural Primitive Only)** | `0.0000` | `[0.00, 0.00, 0.00, 0.00]` | `421.33` | `0.000` | `-1.0000 (±0.000)` |
| **`H4-M` (Neural Prim + Slot Memory)** | `0.0003` | `[0.00, 0.00, 0.00, 0.00]` | `32.00` | **`10.656`** | `-0.9997 (±0.001)` |

### Per-Seed Outcomes (`H1–H3`) — Bimodal / Trimodal Convergence Exposed
- **`H1`:** seed `101 = 67.97%` (`cost 936.47`), seed `202 = 56.35%` (`922.88`), **seed `303 = 100.00%`** (`cost 493.81`, `0` timeouts across all `32` lifetimes!).
- **`H2`:** **seed `101 = 100.00%`** (`cost 544.56`), seed `202 = 54.30%` (`cost 839.69`, `109.19` failed `INVOKE_DEF` probes/life), seed `303 = 50.00%` (`1101.31`, `acq=459.38` churn).
- **`H3` (`Plastic CTM`):** seed `101 = 3.81%` (`cost 1520.22`, stuck churning `ACQUIRE_DEF` `890.0` units & hitting 18-step timeouts on Block 1/2/4), seed `202 = 50.00%` (`1102.66`), **seed `303 = 100.00%`** (`cost 613.16`, `100%` across all `4` blocks & all `6` families!).

---

## 5. Five-Question Causal Disposition & Reverse Descent Failure Atlas

1. **Does the integrated creature work?** **Yes on converged seeds (`100%` on `H1_s303`, `H2_s101`, `H3_s303` with `0` invalid commits), `51–75%` aggregate across `3` seeds.**
2. **Does learned coordination beat `H0`?** **Negative.** Even converged `H1_s303` (`493.81`) and `H3_s303` (`613.16`) spend `1.48x–1.84x` more env cost than `H0` (`333.22`).
3. **Does `Plastic CTM` (`H3`) beat simpler RL (`H1/H2`)?** **Negative inside the authorized CPU/80-lifetime budget:** `H3` (`51.27%`, `1078.68` cost, `1,683 CPU-s` train) trails both `H1` (`74.77%`, `784.39` cost, `554 CPU-s`) and `H2` (`68.10%`, `828.52` cost, `584 CPU-s`).
4. **Do constructed organs (`Eye` + `Grimoire`) help over neural-only (`H4-P`/`H4-M`)?** **Strong Positive:** `H1/H2/H3` (`51–75%`) crush `H4-P/H4-M` (`0.00–0.03%`), while `H4-M` collapsed on 2/3 seeds into immediate invalid submission spam (`10.656` illegal commits/life).
5. **Do library acquisitions pay for themselves cleanly?** **Null (`0.0` net ROI for `H0` vs `H0_noacq`: `333.22` vs `333.22`)** under the tested V02 parameterization: `-8.5` comp savings + `-1.56` bridge/obs offset by `+4.0` `ACQUIRE_DEF` cost + `+2.93` gate/probe overhead from `3.875` non-matching `INVOKE_DEF` checks (`H0_noacq` stays at `0` `VERIFICATION_FAILED`).

- **Screening Gate Verdict (`H3 vs H0`):** `cert_diff = -48.73 pp` (`< -2 pp`), `cost_saving = -223.71%` (`< +5%`), `illegal = 0.0` -> **`FAIL` (`HOLD`, no promotion)**.
- **Reverse-Descent Targets (`§7`):**
  1. **Primary (`Instinct`):** Masked PPO over `80` lifetimes frequently gets trapped in non-terminating `ACQUIRE_DEF` (`duration=2`, zero immediate penalty beyond step fee) and `INVOKE_DEF` churn instead of committing `SYNTH_CONSTRUCT`.
  2. **Secondary (`Genesis`):** EDEN motif recurrence frequency vs. `acq=4 / probe_fail=1` pricing must deliver strictly net-positive `H0` acquisition savings before expecting an RL agent to learn delayed acquisition foresight.

---

## 6. Resource Ledger (`34,200 CPU-s` Envelope Compliant)

| Stage / Item | CPU-s | Wall-s | Notes |
|---|---:|---:|---|
| **`S3` Examination Chamber** | `63.94` | `65.12` | All gates & parity checks `PASS` |
| **`S4 a001` (Halted at `EVAL H0_random`)** | `3,619.89` | `3,758.00` | `15` fits preserved in `S4-A001-HALTED-PROGRESS.jsonl` |
| **`S4 a002` Train (`15` fits, `192,373` trans)** | `3,412.28` | — | Max single fit: `576.48s` (`H3 s101`) `<< 1,800s` cap |
| **`S4 a002` `DEV` + `EVAL` (`H0..H4-M`)** | `485.69` | — | Paired `32` `EVAL` lifetimes (`1,024` obj $\times$ `18` runs) |
| **`S4 a002` Subtotal** | `3,897.97` | `3,963.17` | Peak Python traced memory: `65.41 MB` |
| **Combined Aggregate (`S3 + a001 + a002`)** | **`7,581.80`** | `~7,786` | **`22.2%` of `34,200.0 CPU-s` authorized cap** |
