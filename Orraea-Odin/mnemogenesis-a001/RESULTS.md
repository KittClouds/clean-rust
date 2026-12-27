# `MNEMOGENESIS-A001` · Experimental Results & Formal Proof Receipt

- **Campaign / Attempt:** `mnemogenesis-v01` / `mnemogenesis-a001`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review Kind:** `ai_only_self_audit`
- **Native Verification:** `3/3` Odin unit tests PASS (`2.06 s`, `0` leaks, bounds ON, `-vet`); `STATIC_SCAN: float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0 truth_leak_hits=0`; dual-run bit-exact JSON SHA-256 `463c7489b2ec8abd0d8d761e444fb3dcfc887e65044fc843488cb64f4806d71a`; `origin_root = 0x7c3a72b1b77a542a`; **`MNEMOGENESIS_A001_ORACLE_OK = true`**.

---

## Stage S01 · Lean 4 Formal Foundations (`orraenix_lean`)

- **Source:** `Orraea-Odin/mnemogenesis-a001/lean/Mnemogenesis_S01.lean` (`source_sha256 = 523338c6a0958e941dcfee082c05348951d23f7b659fdcededbc7c59b59172dd`)
- **Verdict:** `status = ok`, **`12 / 12` theorems `proved`**, `checked_by = ["Lean kernel", "con-leche"]`, `3.89 s`, `0.756 GB` peak RAM, standard Lean axioms only (`[]`, `["propext"]`, or `["Quot.sound", "Classical.choice", "propext"]`; zero `sorry`, zero `native_decide`).
- **Audited `own` definitions:** Only `evalAffine` (`a * x + b`) and `evalQuad` (`a * x * x + b * x + c`).
- **Key Proved Theorems:** `semantic_norm_double_eq_mul2`, `semantic_norm_shift1_eq_mul2`, `semantic_norm_shift2_eq_mul4`, `semantic_norm_linear_combine`, `semantic_norm_const_fold`, `affine_solver_exact_unique`, `affine_secant_exact`, `quad_solver_exact_unique`, `affine_compose_closed`, `xor_peel_involution`, `premolt_compose_preservation` (+ domain-scoped `premolt_zero_forgetting`).

---

## Arena A1 · The Forgotten Teacher Crucible (`D3_BIT6`, `8` Childhood + `24` Unseen Adult Worlds)

All 4 organisms acquire the exact same `8` childhood worlds blindly (`4` Affine incl. disguised `x+x`, `x<<2`; `4` XOR-Shift), then childhood acquisition state is destroyed (`EXUVIA` molt), leaving only each organism's survival tier before encountering `24` unseen adult worlds (`12` in-family, `6` unseen compositions $a(x \oplus k) + b$, `6` out-of-family Quadratic shock worlds):

| Organism | Adult Exact | Childhood Recall (Post-24) | Probes (Total · In · Cmp · OOF · Late OOF) | Ops Total | Ops In-Fam | Ops Compose | Ops OOF Shock | OOF Det / Silent Miss | Gens | Final B |
| :--- | ---: | ---: | :--- | ---: | ---: | ---: | ---: | :---: | ---: | ---: |
| `O0_Virgin` | 24/24 | 0/8 | 288 (`144 / 72 / 72 / 48`) | 110,386 | 20,501 | 64,083 | 25,802 | `0 / 0` | 0 | 512 |
| `O1_Archivist` (M1) | 24/24 | 0/8 | 288 (`144 / 72 / 72 / 48`) | 110,770 | 20,693 | 64,179 | 25,898 | `0 / 0` | 0 | 512 |
| `O2_Scholar` (M2) | 24/24 | **8/8** | 288 (`144 / 72 / 72 / 48`) | 117,207* | 20,501 | **48,483** | 48,223* | `0 / 0` | 4 | 832 |
| **`O3_Apprentice` (M3)** | **24/24** | **8/8** | **171 (`73 / 54 / 44 / 20`)** | **8,428** | **120** | **126** | **8,182** | **`2 / 0`** | **4** | **832** |

**Key Verified Findings:**
1. **Strict 4-Way In-Family + Compositional Ordering:** `Apprentice (246 ops) << Scholar (68,984 ops) < Virgin (84,584 ops) < Archivist (84,872 ops)`. On in-family worlds, Apprentice cuts search ops **`170.8×`** (`120` vs `20,501`) and probes **`-49.3%`** (`73` vs `144`); on unseen compositions $G_{\text{affine}} \circ G_{\text{xor}}$, Apprentice cuts ops **`508.6×`** (`126` vs `64,083`)!
2. **Honest M2 Discovery (`*`):** Across all 24 worlds including 6 out-of-family Quadratic shocks, `O2_Scholar` paid a **real M2 Inductive-Bias Search Tax** (`48,223` OOF ops vs `25,802` Virgin) because without M3 falsifier solvers, Scholar exhaustively searched its 11,200-candidate composed parameter grid on Shock #1–#2 before falling back.
3. **M3 Apprentice Dissolves the Tax & Matures Live:** Synthesized solvers falsified `Affine`/`XOR`/`Composed` in $O(1)$ ops (`2` honest `OUT_OF_FAMILY` detections, **`0` silent misses**), discovered Quadratic #1 & #2 raw, **minted `SOLVER_QUAD_3P` mid-adulthood**, and dropped Shock #3–#6 to **`20` probes (`5`/world vs `48` Virgin = `-58.3%`)** and **`8,428` total ops (`13.10×` faster than Virgin, `13.91×` faster than Scholar)**!
4. **Zero-Forgetting Regression Gate:** Both `Scholar` and `Apprentice` recalled **`8/8` childhood worlds** after 24 unseen adult worlds (`0` pre-molt fails), while `Archivist` lost **`8/8`** (`0/8` recalled) due to 8-slot FIFO eviction.

---

## Arena A2 · Breaking the 8-Slot Pigeonhole Wall (`64` Worlds across `D1_GF257`, `D2_INT128`, `D3_BIT6`)

| Organism | Reconstructed | Gens | Tickets | Juv Left | Molts | Charged B | Worlds / KiB | Early-16 Ops → Late-16 Ops | Early-16 → Late-16 Probes | Regen Ops |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- | :--- | ---: |
| `O1_Archivist` (M1) | 8/64 | 0 | 0 | 8 | 0 | 512 | `16.00` | `40,299 → 47,174` *(flat/rising)* | `192 → 192` | 8 |
| `O2_Scholar` (M2) | **64/64** | 4 | 64 | 0 | 8 | 1,344 | **`48.76`** | `27,300 → 21,318` (`1.28×` drop) | `192 → 192` | 128 |
| **`O3_Apprentice` (M3)** | **64/64** | **5** | **64** | **0** | **8** | **1,424** | **`46.02`** | **`19,038 → 120` (`158.6×` drop!)** | **`142 → 92` (`-35.2%`)** | **128** |

- `O1_Archivist` hit the 8-slot Pigeonhole Wall immediately (`8/64`). Both `Scholar` and `Apprentice` consolidated & molted across all 3 declared domains with **`64/64` exact exhaustive reconstruction** and **`0` pre-molt fails**, boosting density **`~3×`** (`46.02–48.76` vs `16.00` worlds/KiB) while Apprentice slashed marginal acquisition ops **`158.6×`** (`19,038 → 120`, **`177.6×` lower than Scholar's late ops**).

---

## Arena A3 · Semantic Disguise Ablation (Lacey Red Mark #1)

7 syntactically distinct expressions over `D3_BIT6` (`x+x`, `x<<1`, `x<<2`, `2*x+x`, `(x+3)+4`, `(x^5)^5`, `3*x`):
- **`Naive_AST_AntiUnify` (`use_semantic_norm = false`):** `0` generators, **`0/7` consolidated**, `448 B`.
- **`Full_Semantic_Consolidator` (`use_semantic_norm = true`):** **`1` generator**, **`7/7` consolidated**, **`7/7` exhaustive recall**, **`192 B` (`-57.1%` bytes, `2.33×` compression)**.

---

## Arena A4 · Deliberately Incompressible Random-World Negative Control (`16` LUTs)

`8` pseudo-random incompressible LUTs on `D1_GF257` + `8` on `D3_BIT6`, tested against a pre-seeded `O3_Apprentice`:
- **`16 / 16` honest `REFUSED_INCOMPRESSIBLE`**, **`0` fake generator promotions**, **`0` false accepts**, **`8,224 B` (`16 × 514 B`)** honestly charged.

---

## Arena A5 · Corruption + Legitimate Shift Dual-Stress

- **Live `TwinTsugi_Array_Cell` (`[8,4,4]` SEC-DED):** **`8 / 8` 1-bit cosmic-ray flips healed**, **`8 / 8` 2-bit burst hits caught as `CONTESTED_2BIT`** (`0` silent miscorrections).
- **Live `CBWA v2.5` (`0x00020500`) SHA-256 `Revision_Capable_Crystal`:** `seal_ok = true`, 1-bit tamper caught (`Digest_Mismatch = true`), forged parent caught (`Broken_Gen_Chain = true`).
- **Legitimate Shift Without Foreclosure:** `4 / 4` unseen `Abs-Affine` worlds on `D2_INT128` acquired & consolidated into a new generator **after** sealing, while `4 / 4` original `Affine` worlds still reconstructed `100%` exact.
