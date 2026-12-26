# ATTENTION · `attention-a001` Foundational Engineering Report

- **Campaign:** `attention-a001` (Tile 03 · The Contextual Computational Cell)
- **Machine / Compiler:** AMD Ryzen 7 5800X3D 8-Core · Odin `dev-2026-12-nightly:709b1cf` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -vet-atomic-access -warnings-as-errors`)
- **Executable:** `C:/orraea-odin-target/attention/a001/attention_a001.exe` (`629,248` B, SHA-256 `914d2ed295a93b76c2d3f51758963e8bc1708ca0a44093673a9eeb2276164640`)
- **Hygiene:** `float_hits=0 do_hits=0 bright_eye_hits=0` · `ocellus_slots_used=0` · `PREDECESSOR_CUSTODY=VERIFIED_UNCHANGED (16 dirs)`
- **Odin Tests:** `5/5` PASS (`3.6052 ms`) · **Clean-Room 60-Digit Python Oracle:** `15/15` PASS · **Dual-Pass Determinism:** `5/5` SHA-256 exact (`RUN1_WALL_MS=769.68`)
- **Authority:** `proposed` · **Scientific Qualification:** **`HOLD`** · **Review:** `ai_only_self_audit`

---

## 1. Primary Specifications Acquired Verbatim

- **BCA (`arXiv:2612.22625v1`):** *BCA: Bidirectional Causal Attention* (Bailin Wang & Chong Wang, Meta, 14 Dec 2026) — HTTP 200 (`661,700` B HTML). Exact Eqs. 1–8, 9–14, 21 (Algorithm 1 two-level 16-token numerical tiling), SW-BCA (§2.6), value-axis GLA vector gate, right-context scalar gate `eta`.
- **Gated DeltaNet-2 (`arXiv:2605.22791v2`):** *Gated DeltaNet-2: Decoupling Erase and Write in Linear Attention* (Ali Hatamizadeh, Yejin Choi & Jan Kautz, NVIDIA, 06 Nov 2026) — HTTP 200 (`920,385` B HTML). Exact Eqs. 8–10, 18–25, 30–47 (chunkwise WY form), App. A.5 (KDA & Gated DeltaNet tied-gate reductions), App. D (numerical details).
- **Inherited anchor verified:** `ATTN-CRUCIBLE-R2-MANIFEST.json` SHA-256 `cc99729573384535caa6bf250c5b5ca0751d43b66fc1ff73b837bf4eada448b2`.

---

## 2. Core Native Results & Complete Economics

### A02 · Certified Outward-Rounded `exp(x)` (Q20, `16,385` points step `1/1024` + `4,000` wide intervals)

| Mode | ROM | Point Fails | Interval Fails | Mean Width (Q20 ULP) | Max Width (Q20 ULP) | Native Latency (`250k` calls) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `taylor3` | `0 B` | **`0`** | **`0`** | `1,260.744` | `58,009` | **`38 ns/call`** |
| `taylor4` | `0 B` | **`0`** | **`0`** | `21.433` | `1,394` | `76 ns/call` |
| `lut8` | `64 B` | **`0`** | **`0`** | `3.266` | `111` | `55 ns/call` |
| **`lut16`** | **`128 B`** | **`0`** | **`0`** | **`1.879`** | **`19`** | **`57 ns/call`** *(faster than `taylor4`!)* |

- Formal 60-digit `Decimal` + exact `Fraction` receipt: [ATTN-EXP-FORMAL-PROOF.json](ATTN-EXP-FORMAL-PROOF.json).
- Original R2 failed anchors preserved verbatim (`LUT8_LO[1]=961549` excess `+1` ULP, `LUT16_LO[1]=1004123` excess `+4` ULP); machine-checked Lean/Coq proof remains future work (`HOLD`).

### A01 / A03 / A04 / A05 · Standard, Ratio-Space, Division-Free & Consumer-Directed

- **Standard dense vs streaming softmax (`A01`):** `<= 2` Q12 ULP parity; `ALL_MASKED` explicitly returns `status=ALL_MASKED, belnap=UNKNOWN` (zero divide-by-zero).
- **Division-free obligation vs rational ratio-space (`A03`/`A04`):** **`1,000 / 1,000`** exact equivalence (strict `>` and non-strict `>=`, exact equality verified, 256-bit safe cross-multiplier). Ratio-space strictly beats marginal probability simplex on **`134 / 1,000`** random cases.
- **Consumer-directed `d_v = 32`, `N = 64` (`A05`, `100` native trials):** **`100 / 100`** exact parity; **`1.379 ms`** (`13.79 µs/trial`) vs materialized per-coordinate **`16.792 ms`** (`167.92 µs/trial`) = **`12.17×` real native speedup**.

### A06 · Progressive Acquisition — Honest Native Crossover Finding!

- **`0` errors** across all 18 rows in [ATTN-A001-ODA.csv](ATTN-A001-ODA.csv); **`constant` rescue = `100.00%`** (`10,000` bp vs uniform `87.50%`).
- `N=128, D=32`: `uniform_lut16` saved **`79.92%`** in **`2.58 ms`** vs `ratio_sens_B32_l16` saving **`82.36%`** (`near_boundary`: `62.50% → 71.40%`, `const`: `87.50% → 100.00%`) in **`8.17 ms`** (`3.16×` slower!).
- `N=256, D=64`: `uniform_lut16` saved **`77.49%`** in **`5.19 ms`** vs `ratio_sens_B64_t4` saving **`79.68%`** (`near_boundary`: `58.75% → 65.51%`, `const`: `87.50% → 100.00%`) in **`25.50 ms`** (`4.91×` slower!).
- **Why native flipped vs Python:** `uniform` performs a branchless sequential scan, while `a001`'s `ratio_sens` uses an `O(B * N)` nested top-`B` loop with `i128` comparisons (at `B=64, N=256` that is `16,384` comparisons per iteration). *Honest takeaway:* raw bitplane pruning (`+2.4 pp` avg, `+8.9 pp` near-boundary) does NOT automatically beat sequential native execution unless selection overhead is `O(N)` or amortized across multiple consumers (see `omega-v2` `Ω05` achieving **`1.65×` native wall-clock speedup!**).

### A07 · Published BCA (`arXiv:2612.22625v1`) & Rebasing

- Plain BCA (`T=48, eta=2`): **`1,176 / 1,176`, `0` mismatches**.
- SW-BCA (`T=48, w=12, eta=2`): **`510 / 510`, `0` mismatches**.
- Vector-gated GLA BCA (`T=48`, value-axis gate): zero-decay **`0` error**; active Q20 decay **`max_err_fold = 12,998`** vs **two-level 16-token tiled `max_err_tiled = 10,642` (`18.1%` tighter!)**, `83` exact fold==tiled matches.
- Rebasing (`T=64..8,192, E=16/32/64`, `random/coherent/alternating`, `35` rows = `8,960` checks): **`0` mismatches**.
  - `T=4,096, E=16` random: `naive 10b → same_epoch 6b` (`-4b`).
  - `T=8,192, E=16` coherent: `naive 17b → same_epoch 7b` (`-10b`, `1,024×` smaller local range), while `cross_max = 29,440 (16b)` honestly confirms local width reduction does NOT shrink cross-epoch anchor magnitude!

### A08 · Published Gated DeltaNet-2 (`arXiv:2605.22791v2`)

- Chunkwise WY (relative-decay division-free) vs tokenwise (`C=16, d_k=8, d_v=8`): **`max_state_err = 5` Q20 ULP, `max_out_err = 4` Q20 ULP, `0` overflows**.
- Tied-gate reduction vs KDA: exact `0` diff at `beta = 1.0`, `<= 2` Q20 ULP rounding associativity at `beta = 600,000`.
- **Asymmetric non-contraction witness** (`||k||_2 = 1.0`, `b = [1,0,0,0] in [0,1]`, `alpha = 1`): exact **`||M||_inf = 1.250000`** (`1,310,720` Q20 > `1.0`!). Negative-eigenvalue witness (`b = [2,0,0,2]`): exact **`||M||_inf = 2.000000`** (`2,097,152` Q20).
- Pre-acquisition canonical delta candidate preserved separately: `a224 = 3:0:2`, `a256 = 4:0:19`.

### A10 · Child-Process Cold-H (`0x00020500`) Continuity

- `H0`, `H1`, `H32`: `COLD_WRITE_OK`, `COLD_VERIFY_OK` (`reopen_bytes=0 sha_checks=0 handles=0`, `digest=07eb66424fe47667`), `COLD_TAMPER_CAUGHT state_ok=false`, byte-flip corrupt frame refused (`exit=4`).

---

## 3. Repair & Negative-Result Lineage

1. `attn_bca.odin:435`: fixed `int` vs `u32` cast in `delta_bytes` accounting.
2. `attn_test.odin:212`: caught `1` Q20 ULP fixed-point associativity diff (`-48362` vs `-48361`) between GDA-2 tied-gate and KDA factorized step; retained authentic KDA formula, checked `<= 2` ULP for general `beta` and exact `0` diff at `beta = 1.0`.
3. `cli_a001/main.odin`: escaped JSON braces `{{` in Odin `fmt.sbprintf` format strings.
4. Honest negative/crossover result: `O(B*N)` `ratio_sens` selection overhead loses native wall-clock vs branchless `uniform` on single-consumer `N<=256` workloads.
5. Formal proof boundary: machine-checked Lean/Coq theorem proof, RoPE/soft-cap trained-model parity, and trained-model GDA-2/BCA rollouts remain outside this synthetic integer qualification (`HOLD`).
