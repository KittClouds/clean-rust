# Tile 11 · `BOLMO-ZF` (`bolmo-zf-a001`) — Python Tournament + Native Odin Mint

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `bolmo-zf-a001`
- **Authority / Qualification / Review:** `proposed` / **`HOLD`** / `ai_only_self_audit`
- **Ocellus ABI Slots Added:** `0` (`ocellus_slots=0`)
- **Predecessors:** untouched (`0` edits outside `Orraea-Odin/bolmo_zf/` and `C:\orraea-odin-target\bolmo_zf\a001\`)

## 1. Python Competing-Version Tournaments (`zero_float=0 | zero_div=0` on all 10 runtime classes)

### Subagent A (`variant_mlstm_log.py` / `VARIANT-A-MLSTM-LOG.json`)
- **`log2_pos_q12_nodiv`:** `V5_PWL_16_SLOPE_Q16` (64 B strictly `u16`, 1 mul, `f==0` + rounding-carry guards) beats baseline `V0_LINEAR_SLOPE` (`hello` 5-byte patch err: **`0.1133 b -> 0.000216 b`**, **524× tighter**; p100 max `0.1329 b -> 0.0008 b`).
- **`rcp_u64`:** `R5_16_2NR_Q16` (32 B, 4 muls, `u64` safe for `1<<40` floor) beats `R2_16_2NR` by **2×** (`max rel err 2.548e-5` vs `5.094e-5`). Rejected `R1_16_1NR` (30.5 ULP), `R3`/`R4` (input-rounded bottleneck).
- **`pow2_neg_q16`:** `P1_16_MIDPOINT` (64 B strictly `u16`, `base[0]=65528`) beats `P0` (`base[0]=65536` overflows `u16` by 1) by **1.9×** (`max 7.911` vs `15.225 LSB`).
- **`log2_sigmoid_b2_q12`:** `L5_COMPOSED_P1_V5` (**0 B extra ROM**, eliminates `LOG2_1P_Q12`!) cuts max error **9.5×** (`0.005625 b -> 0.000595 b`).
- **`mLSTM_ZF` vs Kernel-FP64 (`T=512, D=16`):** Winner **`M4B_TIGHT_64B_Q14`** (**160 B math ROM**, `Q16` state, `Q14` readout) achieves `mean_cos=0.999998`, `min_cos=0.999967`, `max|err|=0.000181` (spec) and `min_cos>=0.99994` across all stress suites (`s8`, `neg`, `nz`, `d32`). Rejected: `M1_1NR`, `M3_Q18_STATE` (no gain), `M4C`/`M4D` (+64 B ROM), `M5_CHRONOCYTE_SHIFT` (`0.11–0.56` error / `0.626` min_cos). Negative controls confirmed `M_NEG_NOCLAMP` **`66,999×`** blowup and `M_NEG_NOFLOOR1` **`66,430×`** spike (`21,826.46` max err).

### Subagent B (`variant_codec_aho.py` / `VARIANT-B-CODEC-AHO.json`)
- **`B1` Aho-Corasick (`T_SubwordSuffix`, real UTF-8 `"café"`, `"東京"`, `"🦊"`):** `0` mismatches everywhere; **`A2_EQUIV_CLASS_DFA`** wins with exact Myhill-Nerode byte-class compression (**`5,872 B`** vs `40,092 B` flat on `vocab24`, `6.83×` smaller; `143,766 B` vs `290,410 B` on `vocab256`, `0` fail walks).
- **`B3` Non-Causal Boundary:** `0/10,000` zero-sqrt flips at `D=16` and `D=128`; uses **`i128`** for `D>=128` safety (`[-256,256]` hits 63 b). **1-slot deferred `pending_k` streaming** fixes chunk-edge trigger drops (`0/30` vs `2` stateless mismatches).
- **`B4` Fused 512-Way Sampler + UTF-8 DFA:** Caught & cured **spec `beta_q8==0` bug (`10,000.0 bp TV -> 0.0 bp`)** via **`S2B_MARG_BUCKET256`** (zero-heap `257`-bucket histogram). Rejected `S0_NAIVE_512` (7/10 wrong greedy, up to `6,573.5 bp` TV) and `S2A` (`O(m^2)` regression). **`U2_RFC3629_8STATE`** (256 B) hits `0/5,000` random errors and `0/11` adversarial leaks (vs `U0` `5,000/5,000`, `U1` `3,454/5,000` and `7/11`). `u64_mod_nodiv_2p64` `0/505` mismatches.
- **`B5` BPE + Stitching + Task Arithmetic:** `BPE_DLIST_HEAP` beats `BPE_RESCAN` up to **`15.43×`** (`0/205` mismatches). `n=4` stitching separates `n=0` blind tie (`256 vs 256`) to **`0 vs 16,777,216`**. Task Arithmetic guard MUST use **`u128`** (up to 122 b at `vocab128k, D=4096, q12`).

## 2. Unified Python Reference (`bolmo_best.py`)
- AST: `zero_float=0 | zero_div=0`
- `[B1]` `A2_EQUIV_CLASS_DFA` (states=78, K=35): `mm=0/3323`
- `[B2]` `M4B_TIGHT_64B_Q14`: `mean_cos=0.999998 | min_cos=0.999967 | max|err|=0.000181`
- `[B3]` `0-sqrt mm=0/10000 | 3-chunk pending_k exact=True`
- `[B4]` `S2B marg='s' beta0='t' | TV=78.0 bp | UTF-8 errs=0/2000`
- `[B5]` `Patch log2 err=0.000216 b | BPE 6.62 / 10.05 B/patch | TaskArith True/False`

## 3. Native Odin Mint (`Orraea-Odin/bolmo_zf/`, `C:\orraea-odin-target\bolmo_zf\a001\`)
- **Hygiene:** `float_hits=0 do_hits=0 bright_eye_hits=0 core_divmod=0`
- **Unit Tests:** `3/3` passed in `2.6517ms` (`-vet -warnings-as-errors`, zero memory leaks)
- **Executable:** `bolmo_zf_a001.exe` (`546,304` B, SHA-256 `4cf0246fbb160636b0544befc4b057491faa85bddd096d23b08c588b5dbeec19`)
- **Determinism:** `BLM-A001-RECEIPT.json` double-run identical SHA-256 `4579b7a1fb7195030c19594ba7e3803835ec66e7230a54cc0c8fa1f3e8e39267`
- **Total scalar + UTF-8 ROM:** `416 B` (`64+32+64+256`); **`A2` Aho ROM:** `5,872 B`
- **Key Metrics & Cross-Parity:** `aho_mismatches=0/3323`, `b3_sym_mm_10k=0`, `b4_tv_bp=78` (exact match to Python `78.0 bp`), `b4_utf8_errs=0`, `split_counts=[2937, 3016, 485, 3562]`, `b5_bpe_66_q4=106` (`6.625 B/patch`), `b5_bpe_100_q4=160` (`10.00 B/patch`), `mlstm_hash_u64=0x75adb50895fffc83`
- **Native Hardware Benchmark (`BLM-A001-BENCH.csv`, Python→native L1 inversion!):**
  - `A2_EQUIV_CLASS_DFA` (`5,872 B`, L1-resident): `1,799,600 ns` / `664,600 B` = **`2.71 ns/byte`** (**`1.64×` faster AND `6.83×` smaller** than `A1_FLAT_256_DFA`!)
  - `A1_FLAT_256_DFA` (`40,092 B`): `2,959,400 ns` / `664,600 B` = `4.45 ns/byte`
  - `mLSTM_ZF Q14` (`T=512, D=16`): `374,600 ns` total = **`731.6 ns/step`**
- **Cold-H (`abi=0x00020500`):** `H=0, 1, 32` write/verify `ok=true` (`records=4 reopen_bytes=0 sha_checks=0 handles=0`, receipt SHA-256 `c57f88a048464885ed801ebe3325b65e5e50dc8c5ffc7289cc2708ab55f2257a`), all 3 tamper probes refused (`receipt_ok=false`), `H=32` byte-flip refused **`exit=4`**.

## 4. Open Notes & Non-Claims
- `blm_per_example_bpe_dlist` in Odin uses doubly-linked arrays with an exact L→R tie-break scan (matching `bpe_rescan` bit-for-bit without heap allocation); for `N >> 1024`, port the lazy binary max-heap from `bolmo_best.py`.
- `bolmo_zf_a001` tests synthetic sequences matching the Bolmo equations; trained Bolmo-7B weights were not loaded. Qualification remains **`HOLD`**.
