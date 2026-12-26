# SPECTRE · `spectre-a001` & `Spectre-Ω v2` Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `spectre-a001` (tag: `Tempest`)
- **Workspace:** `C:/code land/clean-rust/Orraea-Odin/spectre/`
- **Target / Outputs:** `C:/orraea-odin-target/spectre/a001/` and `C:/orraea-odin-target/spectre/v2/`
- **Authority:** `proposed`
- **Scientific Qualification:** **`HOLD`**
- **Review Class:** `ai_only` (`reviewers: []`; automated self-audit + independent clean-room Python `fractions.Fraction` verifiers)
- **Toolchain:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -warnings-as-errors`, bounds checks ON)
- **Hygiene:** `odin_files=10`, `float_hits=0`, `do_hits=0`, `bright_eye_hits=0`, `0` RNG in dephasing/sampling, `0` warm heap allocations (`10,000` ops), `0` leaks, `0` bad frees, `0` new `ocellus_abi_v2` slot allocations (slots `0..22` untouched).

---

## 1. Exit Gate Summary (`SP-G0`–`SP-G6`)

| Gate | Requirement | Verified Result | Status |
| --- | --- | --- | --- |
| `SP-G0` | Custody, zero-padding ABI, hygiene, determinism | `Spectre_State_64 = 64 B`, `Spectre_Op_16 = 16 B`, `Spectre_Receipt_64 = 64 B`, `core = 11,584 B` (`<= 16,384 B`), `ocellus_slots_allocated = 0`, `float/do/bright_eye = 0`, `4/4` `odin test` PASS (`572.725 ms`), byte-identical `RUN-01 == RUN-02` across all 4 deterministic outputs | **PASS** |
| `SP-G1` | `n=4`, `1,000` random Real-Clifford gates (`{H,X,Z,CX}`) | `norm_viols = 0`, `max_p2 = 4`, `max_abs_amp = 1` (exact in `i8`) | **PASS** |
| `SP-G2` | Exact dyadic Grover (`n=3, n=4`) & 4-state Bell readout | Bell `V_Bell^dag = H0 o CX01`: `4/4` (`100%`) vs `Z`-only `2/4` (`50%`); `n=3`: `25/32`, `121/128`, `169/512`; `n=4`: `121/256`, `3721/4096`, `63001/65536`, **`609961/1048576`** (`58.1704%`), `norm_viols = 0` | **PASS** |
| `SP-G3` | Lock #1 dual `\|0>` + All-Pairs reporting & Lock #2 `c_gate = 1/20` carry-rent | `M_2` (`24` states): R1 ADMIT (`delta=143`, `roi_q12=508`, `all 1312->1169 max 4`, `src0 60->49 max 3`); `M_3` (`240` states): R1 ADMIT (`delta=13750`, `roi_q12=488`), R2 ADMIT (`delta=11482`, `roi_q12=272`), R3 **HALT** (`delta=9665`, `roi_q12=171`) | **PASS** |
| `SP-G4` | Lock #3 prime-stride (`37, 73, 19, 101`) `Z`-dephasing + banned controls | `norm_viols = 0` across all 7 rows × `256` trajectories; strict monotonic `it3` decay (`96.1319% -> 71.4104% -> 53.6383% -> 36.9136% -> 30.3186%`); hard `p2_cap` collapse (`horizon_collapsed=true`, `horizon_norm_ok=true`); `naive_shift` & `stoch_round` negative controls fail norm conservation as designed | **PASS** |
| `SP-G5` | Matched-budget baselines & honest CPU timing | Query-matched exact wins on Bell (`4/4` vs `2/4`), `n=3` `it2` (`94.53%` vs `25.00%`/`37.50%`), `n=4` `it3` (`96.13%` vs `18.75%`/`25.00%`); CPU sidecar honestly splits cheap oracle (`<1 ns` classical vs `662 ns` SPECTRE) from `1,000`-iter expensive oracle (`6,019 ns` SPECTRE vs `21,607 ns` classical, `3.59×`) | **PASS** |
| `SP-G6` | Child-process `Cold-H` (`0x00020500`), clean-room oracle, custody, R02 | `H0/H1/H32` `ok=true` (`reopen_bytes=0`, `reopen_sha=0`, `live_h=0`), tamper `mother_ok=false` on all 3, byte-flip refused (`exit=4`); `verify_sp.py`: **`13/13` PASS, `0` mismatches**; predecessor snapshot unchanged | **PASS** |

---

## 2. Exact `spectre-a001` Measurements

### 2.1 Macro Forge & `c_gate = 1/20` Saturation (`SP-A001-FORGE.csv`)

Criterion: `delta_all * 20 > gate_len * |M|^2` (exact integer cross-multiplication).

| `n` | Round | `\|M\|` | `gate_len` | Admitted | `all_before -> all_after` (`max_d`) | `src0_before -> src0_after` (`max_d`) | `delta_all` | `lhs` vs `rhs` | `roi_q12` |
| ---: | ---: | ---: | ---: | :---: | --- | --- | ---: | --- | ---: |
| 2 | 1 | 24 | 2 | `true` | `1312 -> 1169` (`4`) | `60 -> 49` (`3`) | `143` | `2,860 > 1,152` | `508` |
| 3 | 1 | 240 | 2 | `true` | `196304 -> 182554` (`7`) | `1073 -> 902` (`6`) | `13,750` | `275,000 > 115,200` | `488` |
| 3 | 2 | 240 | 3 | `true` | `182554 -> 171072` (`5`) | `902 -> 850` (`5`) | `11,482` | `229,640 > 172,800` | `272` |
| 3 | 3 | 240 | 4 | `false` | `171072 -> 161407` (`5`) | `850 -> 801` (`5`) | `9,665` | `193,300 <= 230,400` | `171` |

`n=3` `src0`-only ablation (reported in `GATE-RECEIPT.json`): `r1 = 902 (max 6)`, `r2 = 783 (max 5)`.

### 2.2 Prime-Stride `Z`-Dephasing Sweep (`SP-A001-DEPHASE.csv`, `n_traj=256`, `norm_viols=0`)

| `stride_mode` | `gamma_q8` | `it1` | `it2` | `it3` | `it4` |
| --- | ---: | ---: | ---: | ---: | ---: |
| `prime` (`37,73,19,101`) | `0` | `47.2656%` | `90.8447%` | `96.1319%` | `58.1704%` |
| `prime` (`37,73,19,101`) | `16` | `47.2656%` | `77.6108%` | `71.4104%` | `42.2448%` |
| `prime` (`37,73,19,101`) | `32` | `47.2656%` | `66.3956%` | `53.6383%` | `32.1530%` |
| `prime` (`37,73,19,101`) | `64` | `47.2656%` | `49.5728%` | `36.9136%` | `25.0446%` |
| `prime` (`37,73,19,101`) | `128` | `47.2656%` | `35.8902%` | `30.3186%` | `20.7510%` |
| `pow2_alias` (`64,128,64,128`) | `64` | `47.2656%` | `76.4893%` | `65.3702%` | `37.9407%` |
| `pow2_alias` (`64,128,64,128`) | `128` | `47.2656%` | `47.7783%` | `34.3521%` | `26.4401%` |

### 2.3 Banned Negative Controls (`GATE-RECEIPT.json`)

- **`naive_shift`:** raw `[-2]*7, [22]` (`p2=9`, target `p2=5`, `expected_norm=32`), round-half-away-from-zero by `4` yields `[-1]*7, [6]`, **`norm_sq = 43` vs `32`** (`+34.38%`), `fake_target_num = 36`, `norm_ok = false`.
- **`stoch_round` (analytical, 0 RNG):** `n=4` Grover `it3` (`15 × (-13), 251`, `exact_norm_sq = 65,536`) quantized to `step = 16` gives **`E[q²] = 66,176` vs `65,536`** (`blowup_pct_bp = 97`, `+0.9766%` in 1 step).

### 2.4 Isolated `Spectre-Ω v2` Beyond-Scope Experiment (`verify_v2.py`: `5/5` PASS, `0` mismatches)

- **`V2-I` Minimax Active Basis Measurement (`16` `n=2` Real-Clifford states, `512` trials, `3` fresh-copy shots):**
  - `Z_only`: `0/512` (`0.00%`) unique ID, mean survivors `6.87`
  - `random_basis`: `9/512` (`1.76%`) unique ID, mean survivors `4.38`
  - `minimax_basis`: **`29/512` (`5.66%`)** unique ID, mean survivors **`3.12`**
- **`V2-II` Recurrent Phase Memory (`1,024` ticks, `0` norm violations across all `gamma_q8`):**
  - `gamma_q8 = 0`: `V_Bell^dag` phase `1,024/1,024` (`100%`) & joint `(bit, phase)` `1,024/1,024` (`100%`) vs `Z`-only phase `501/1,024` (`48.93%`).
  - `gamma_q8 = 32` & `128` (uncompensated constant-stride `carry[0]` overflow `Z_0`): `512/1,024` (`50.00%`) phase parity, `norm_viols = 0`.
- **`V2-III` Exact `O(2^n)` CPU Scaling Wall (`SP-V2-SCALING-SIDECAR.json`, `[]i32` hot butterfly buffer = `2 × bytes_i16`):**

| `n` | `bytes_i16` | Hot `i32` buf | `run1` `ns/H` | `run2` `ns/H` |
| ---: | ---: | ---: | ---: | ---: |
| 2 | `8 B` | `16 B` | `15` | `16` |
| 3 | `16 B` | `32 B` | `26` | `27` |
| 4 | `32 B` | `64 B` | `35` | `46` |
| 6 | `128 B` | `256 B` | `65` | `108` |
| 8 | `512 B` | `1,024 B` | `201` | `217` |
| 10 | `2,048 B` | `4,096 B` | `659` | `1,026` |
| 12 | `8,192 B` | `16,384 B` | `2,165` | `3,778` |
| 14 | `32,768 B` | `65,536 B` | `8,147` | `13,133` |
| 16 | `131,072 B` | `262,144 B` | `32,870` | `53,416` |

---

## 3. Binary & Deterministic Artifact SHA-256

| Artifact | Bytes | SHA-256 |
| --- | ---: | --- |
| `spectre_a001.exe` | `521,728` | `9111f377e2190e39003fc54c7fb857b613b658115201dbf9b1493c1187d1853a` |
| `spectre_test.exe` | `519,680` | `50633f1f1a784cf4347da3a0cd2640d24d307634b32fa4caa03d44f3ea6c5d87` |
| `GATE-RECEIPT.json` (`run1 == run2`) | `1,176` | `1c65617df02d7b8ef07094c0a8ee976f60c27b1724ecdfc91410ad6f00e6e262` |
| `SP-A001-FORGE.csv` (`run1 == run2`) | `370` | `bb70163343ab919cf42d95e9b20f06441b602bc9eb114492fbdb415f60f3435c` |
| `SP-A001-DEPHASE.csv` (`run1 == run2`) | `666` | `f673d55111e5582f7eab5fe1426914a2a2861a4c64e49cca156e09b279d4881a` |
| `SP-A001-BASELINES.csv` (`run1 == run2`) | `487` | `d7086eaed15e256ad728aa0d490830755755c8c10f72ec54e257b07a69e298c8` |
| `SP-A001-TIMING-SIDECAR.json` | `158` | `ce91ce3dde7ec44548787b2e9842149a8961c3b0de1640bc0e0d9f508101fbbe` |
| `SP-A001-ORACLE-VERIFY.json` | `802` | `391ebc47f8abb03679abd681f3a0d2b642ae175644a6835169247b75af38bf22` |
| `sp_v2.exe` | `410,112` | `ba4592d467d6cd6dce06ef1cef786a7a188a06a9c8caa08f070aa1f86f7231de` |
| `SP-V2-RECEIPT.json` (`run1 == run2`) | `364` | `5938b8a743d841abec2730ce1f36b9d0055ceadbf92886512a1f0707e4c9465b` |
| `SP-V2-SCALING-SIDECAR.json` (`run1`) | `415` | `08ff524e5c206c738a56f9325d05ac42372538f07cdfa32ce3457469e7534b5d` |
| `SP-V2-ORACLE-VERIFY.json` | `283` | `a4e642e31a3a0dbb708aeae5dacde99b4d5d4e4dfc7aee21b097d35ad12c91ed` |

*Scope note:* Exact simulation of `n <= 4` dyadic quantum states (`Z[1/sqrt(2)]`) does not claim physical quantum speedup over classical hardware; see `BASELINE-FAIRNESS.md` and `NEGATIVE-RESULTS.md`.
