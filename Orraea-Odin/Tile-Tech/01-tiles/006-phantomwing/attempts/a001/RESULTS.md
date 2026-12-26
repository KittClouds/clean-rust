# `phantomwing-a001` (Σ5) + Beyond-Scope `v2/` (Phantomwing-Ω) Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `phantomwing-a001` (Tag: **Tempest**, Tile 4 Peer · Zero `ocellus_abi_v2` Slot Allocation)
- **Disposition:** **`PHANTOMWING_A001_COMPLETE__READY_FOR_REVIEW`**
- **Authority / Qualification / Review:** `proposed` | **`HOLD`** | `ai_only_self_audit`
- **Protocol Lock:** [PROTOCOL-FREEZE-A001.json](../../PROTOCOL-FREEZE-A001.json) (frozen before results)
- **Hygiene & Footprint:** `float_hits = 0`, `do_hits = 0`, `bright_eye_hits = 0` (`src/`, `cli_a001/`, `v2/`); `PW_Core_State = 448 B` (`<= 16,384 B`, `36.6×` headroom); `PW_Shadow_Proposal_64 = 64 B`, `PW_Witness_Receipt_64 = 64 B`, `PW_Capsule_64 = 64 B`; `0` warm allocs (`1,000` ops), `0` leaks/bad frees, `5,000/5,000` label-isolation fuzz, `0` predecessor mutations (`GW_TinyWingV5 = 47,788 B`, `Chronospindle_Tile = 10,240 B`, `PRISM_Observatory_Core = 6,272 B`), `0` new `ocellus_abi_v2` slots (slots `0..22` preserved).
- **Binary:** `C:/orraea-odin-target/phantomwing/a001/phantomwing_a001.exe` (`680,960 B`, SHA-256 `6aaf3d8915feccf5da514fb84d718c3d8f3065bc731872b9e4b6c7f9f0eb8084`), runtime `1,570.32 ms` dual-pass byte-identical (`RUN-01 == RUN-02`).

## 1. Clean-Room Oracle & Acceptance Thresholds (`10/10` PASS, `0` Mismatches)

- **New sealed compositions vs strongest matched incumbent (`matched_beam12`, 1,374 gates):** **`+6.1035 pp` aggregate, 95% CI `[+5.5542, +6.6528]`** (strictly > 0 across 512 independent worlds).
- **Breakthrough on `sealed_neg_parity` (`((a|c)&(b^d))^e`):** `beam = 2,117` (`0` exact), `soft = 2,117` (`0` exact), `matched_beam12 = 2,498` (`0` exact), **`shadow_pw = 3,889/4,096` (`94.95%`, `445/512` exact — `+33.96 pp [+31.67, +36.50]` vs `matched_beam12`, `+43.26 pp` vs `beam`/`soft`)**.
- **Legacy families (`<= 1.0 pp` regression ceiling):**
  - `pair`: `0.00 pp` (`4,096/4,096`, `512/512` exact)
  - `mux`: `0.00 pp` vs `beam` / **`+1.123 pp [+0.415, +1.8555]`** vs `matched_beam12`
  - `mixed`: **`+28.47 pp [+27.17, +29.74]`** vs `matched_beam12` (`478/512` exact)
  - `dual`: **`+26.93 pp [+25.44, +28.49]`** vs `matched_beam12` (`456/512` exact)
  - `poison`: **`+26.49 pp [+25.32, +27.69]`** vs `matched_beam12` (`461/512` exact)
  - `flip`: **`+19.34 pp [+17.58, +21.19]`** vs `matched_beam12` (`315/512` exact)
  - `random`: `-0.27 pp [-1.64, +1.12]` vs `matched_beam12` (within noise floor)
- **Other sealed compositions vs `matched_beam12`:** `unseen_xor_or_and = +3.32 pp [+2.47, +4.22]` (`361` exact vs `243`), `sealed_maj3_gated = +0.68 pp [+0.07, +1.29]`, `sealed_perm_dual = +0.42 pp [-0.71, +1.66]` (`394` exact vs `384`), `sealed_chain_xor = +0.71 pp [-0.17, +1.66]`, `sealed_mux_or = -2.47 pp [-3.71, -1.22]` (logged in `NEGATIVE-RESULTS.md`).

## 2. Witness Channels, Retraction, Online Archive & `Cold-H`

- **Two-hypothesis witness (`2,048` worlds):** `indep_rand = 1,497 (73.1%)` vs **`indep_targ = 2,048 (100.0%)`**; `noisy_rand = 1,402 (68.5%)` vs **`noisy_targ = 1,843 (90.0%)`**; `shared_guard_fp = 0`.
- **Audit arbitration (`shared_source` deception across 6 tasks × 512 worlds):** `targetfit` = **`318` false promotions**, `fit` = **`52` false promotions**, **`pw_guarded` = `0` false promotions** (`474` clean abstentions on `mixed`). `closed` channel: `pw_guarded = 0` false promotions (`471` abstentions).
- **Retraction:** Verified in `odin test` — 1 contradicting independent observation sets `Contested`, 2nd retracts cleanly back to original `active_tt` (`PW_AUTH_RETRACTED`).
- **4-Slot Sleep Archive (`2,048` worlds):** `recency` (`cov=27.0`, `close=1,840`, `remote=168`), `reach` (`cov=36.0`, `close=731`, `remote=990`, `mislead=1,370`), **`pw_utility`** (`cov=34.0`, `close=1,011`, `remote=681`, `mislead=1,293`).
- **Full Online Acquisition (`32` worlds, `D=3` abrupt, `D=5` & `D=8` > cap=4 with `16`-tick gradual drift):**
  - `d5_drift16` `early32` return recall: `plain = 6,419`, `recency = 6,431`, **`pw_utility = 6,714`** (`unfam_probe`: `exp = 638` vs `clone = 597`).
  - `d8_drift16` `early32` return recall: `plain = 4,525`, `recency = 4,533`, **`pw_utility = 4,611`** (`unfam_probe`: `exp = 636` vs `clone = 614`).
  - `d3_abrupt` (`D=3 <= 4`): `recency` wins (`12,667` vs `pw_utility 9,794` vs `plain 8,462`); see `NEGATIVE-RESULTS.md`.
- **Native Spectral Parity (`n=4,6,8`):** `0/4096`, `0/16384`, `0/65536` mismatches. `POPCNT` wins `n=4` (`8.6 µs` vs `40.6 µs`), `n=6` (`32.3 µs` vs `162.4 µs`), `n=8` (`254.7 µs` vs `668.6 µs`).
- **`Cold-H` (`0x00020500`) child-process `H0` / `H1` / `H32`:** All 3 `ok=true`, `reopen_bytes=0`, `reopen_sha=0`, `live_h=0`, all 3 mother-tamper checks refused (`mother_ok=false`), byte-flip corruption refused (`exit=4`).

## 3. Isolated Beyond-Scope `v2/` — **Phantomwing-Ω** (`10/10` Oracle PASS, `0` Mismatches)

Binary: `C:/orraea-odin-target/phantomwing/v2/pw_v2.exe` (`425,472 B`, SHA-256 `6db347e9b8bcac086371bfe067a9c7bc17c73795f233bb1eae34bcbfd268543f`), `float_hits = 0`, `do_hits = 0`, dual-pass SHA-256 `c412e5156f6a68049d1d848f08cf5d22aba655ad97d3a7125b38e94182c80f55`.

- **`V2-I` · 6-Wire Single-Register `u64` Shannon-Cofactor + Neg-Guard + XOR-Peel (`256` worlds × `16` held-out):**
  - `w6_neg_guard`: `beam/soft = 2,654` (`0` exact) → **`omega = 4,069/4,096` (`99.34%`, `249/256` exact)**
  - `w6_maj3_mux`: `beam/soft = 2,631` (`0` exact) → **`omega = 4,025/4,096` (`98.27%`, `231/256` exact)**
  - `w6_deep_and`: `beam = 3,390` (`0`), `soft = 3,803` (`162`) → **`omega = 3,880/4,096` (`94.73%`, `174/256` exact)**
  - `w6_mux_comp`: `beam/soft = 2,812` → **`omega = 3,091`** (`+279` hits)
  - `w6_xor_peel`: `beam/soft = 1,785` → **`omega = 2,240`** (`+455` hits)
- **`V2-II` · `K=16` Version-Space Minimax-Halving QBC (`256` worlds, 4 queries):**
  - Clean: `first_disagree (a001)` = `19/256`, `random` = `42/256`, **`minimax_qbc` = `87/256` (`4.58×` over `a001`, `9,022` vs `7,865` hits)**
  - Noisy (10%): `first_disagree` = `14/256`, `random` = `26/256`, **`minimax_qbc` = `56/256`** (`8,956` hits)
  - Shared-source deception false promos: **`0`**
- **`V2-III` · Cross-Law Wake-Sleep Macro Forge (hidden 3-wire `MUX(a,b,c)`):** `0/512 → 377/512` (`73.63%`) exact; unrelated null control `64/64 → 64/64` (zero negative transfer).
- **`V2-IV` · Native Hardware Crossover Scan (`n=4,6,8,10`, `0/0/0/0` exact mismatches):** `POPCNT` wins `n=4` (`1.94 µs` vs `6.04 µs`), `n=6` (`7.24 µs` vs `21.82 µs`), `n=8` (`103.58 µs` vs `185.48 µs`); **`WHT` overtakes at `n* = 10` (`652.3 µs` vs `1,181.4 µs`, `1.81×` faster)**.
