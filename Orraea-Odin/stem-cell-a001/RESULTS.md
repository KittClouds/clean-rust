# STEM-CELL-A001 · The First Bit — Experimental Results

- **Campaign:** `stem-cell-v01`
- **Attempt:** `stem-cell-a001`
- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **TwinTsugi Used:** **NO** (`twintsugi_hits = 0`)
- **Predecessor Readback Verified:** `lacey-first-bit-act1-20261226` (`r-orraenix-5022d71d9101d187f3670540de86306390b848f2d2253944e33979f913bb58ec`, `994 B`, exact SHA-256 match `fc2c0ca48d163b7ca840c5ba08a8d041ae2fe18227bee6684ce3e39d05731ed0`)
- **Live Native Substrate:** Unmodified `Orraea-Odin/gmn-a001/src` (`16×16` `Gmn_Pool`, 8 isolated 2-hop channels at rows `1, 5, 9, 13` × cols `1→3` and `9→11`) + independent simpler Reference Substrate (`Ref_Sub`, 8 integer channels `g[0..7] ∈ [2, 112]`)
- **Runtime & Determinism:** `320 ms` / `340 ms`, `87,402,624` ops, `odin test`: **1/1 PASS** (`1.51 s`, `0` leaks), dual-pass byte-identical SHA-256 `1890980a53500151259c1d020c16c23fafe8f68fd192c0c1a0d736f23267dbc0`, `origin_root = 0x611ae5addafe3268`, `max_lerr = 0`, `total_neg_clamps = 0`, `total_eval_scars = 0`, `total_wave_leaks = 0`, Python 3 oracle **`STEM_CELL_A001_ORACLE_OK = true` (6/6)**.

---

## Scoreboard Verdict on Lacey's Prediction

> *"A zero-bit cell will be capable of expressing an acquired function when embedded in a suitably trained material substrate. Its first individually held bit will become valuable not primarily for remembering the function, but for regulating its relationship with that substrate."*

- **Part 1 — CONFIRMED (`100%`):** A `0`-bit cell (`b = 0`) expresses **16/16** two-input Boolean functions across all 3 presentation orders (`gmn_order_invar_b0 = true`), **256/256** three-input functions (`Ref_Sub`), and **3/3** `SC-G5` benchmarks (`PARITY 8/8`, `MAJORITY 8/8`, `MUX 8/8`) in unmodified live `GMN` `.PHYSIS` / `.HYBRID` (`min_on_rx = 300`, `max_off_rx = 0`, `eval_scars = 0`). In `SC-G3` transplantation, a brand-new virgin `0`-bit cell placed into trained `GMN_A` inherits **`8/8` `PARITY`** immediately, while the trained `0`-bit cell moved to virgin `GMN_0` collapses to **`4/8` (const-0)**.
- **Part 2 — CONFIRMED WITH TWO SHARP MATHEMATICAL BOUNDARIES:**
  - Across **three distinct regulatory roles**, `1` individual bit (`b = 1`) regulating the cell's relationship to the substrate vastly outperforms `1` bit of direct function memory (`MEM_1B`, `4/8` on 3-input `PARITY`):
    1. **Polarity / Sense Coupling (`REG_1B_POL`, `SC-G3` & `SC-G7A`):** On a frozen trained GMN pool holding `~PARITY`, `b = 0` gets `0/8`, `MEM_1B` gets `4/8`, while `REG_1B_POL` recovers **`8/8` (`100%`)** in **1 local error observation** with **0 substrate carving** (`8×` functional leverage per bit) and switches `PARITY <-> ~PARITY` with **0% catastrophic forgetting**.
    2. **Plasticity Write-Lock Gate (`REG_1B_LOCK`, `SC-G6`):** Under post-teaching spurious write noise (`3` distractor channels), `b = 0` degrades to `5/8`, while `REG_1B_LOCK` preserves **`8/8` (`100%`)**.
    3. **Substrate Bank Selector (`REG_1B_BANK`, `SC-G7B`):** On `OR → AND` in a living 2-bank GMN pool, `b = 0` fails (`2/4`), isolated `4`-bit cell forgets `OR` (`2/4`), while `REG_1B_BANK` acquires **`4/4` `AND`** AND preserves **`4/4` `OR`** untouched in Bank 0 (**0% catastrophic forgetting**).
  - **Two Honest Boundaries Found (detailed in `NEGATIVE-RESULTS.md`):** (a) 1-bit polarity spans only `{f, ¬f}` (`4/8` on orthogonal `MUX → PARITY` transplant); (b) on a *living adaptive* GMN pool without external freeze, `1` bit cannot encode *both* lock and polarity/bank simultaneously, so worst-case `x=0`/`x=3`-first task-switch orders suffer 1-lane contamination (`7/8`, `3/4`) until a **second individual bit (`b = 2`: `lock + polarity` / `lock + bank`)** closes the seam completely (`8/8`, `4/4`).

---

## Gate-by-Gate Summary (`SC-G0` through `SC-G8`)

### SC-G0 · Exhaustive 1-Bit Baseline Reproduction
Exact bit-for-bit match against Lacey's Act 1 Notebook (`lacey-first-bit-act1-20261226`):
- `epoch = 1`: `[1412, 2424, 260, 0, 0]` (`sum = 4096`)
- `epoch = 2`: `[1332, 2584, 180, 0, 0]` (`sum = 4096`)
- `epoch = 4`: `[1332, 2584, 180, 0, 0]` (`sum = 4096`)
- Two-bit direct truth-table control (`4` targets × `254` length-8 sequences): **`1016 / 1016` exact**.

### SC-G1 · Attainable Function Diversity (`b = 0..8` Bits)

| Regime | `b=0` | `b=1` | `b=2` | `b=3` | `b=4` | `b=5` | `b=6` | `b=7` | `b=8` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Theoretical `min(4, 2^b)` (`k=1`) / Iso `LOCAL_TABLE` | 1 | 2 | 4 | 4 | 4 | 4 | 4 | 4 | 4 |
| Theoretical `min(16, 2^b)` (`k=2`) / Iso `LOCAL_TABLE` | 1 | 2 | 4 | 8 | 16 | 16 | 16 | 16 | 16 |
| Theoretical `min(256, 2^b)` (`k=3`) / Iso `LOCAL_TABLE` | 1 | 2 | 4 | 8 | 16 | 32 | 64 | 128 | 256 |
| Fixed-Blank `Ref_Sub` & Frozen-Blank `GMN` (`k=2`) | 1 | 2 | 4 | 8 | 16 | 16 | 16 | 16 | 16 |
| Frozen Pre-Trained `XOR` (`Ref_Sub` & `GMN`, `k=2`) | 1 (`XOR`) | 2 (`XOR,XNOR`) | 4 | 8 | 16 | 16 | 16 | 16 | 16 |
| Adaptive `Ref_Sub` & Live `GMN_PHYSIS` (`k=2`) | **16** | **16** | **16** | **16** | **16** | **16** | **16** | **16** | **16** |
| Adaptive `Ref_Sub` (`k=3`, all 256 ternary) | **256** | **256** | **256** | **256** | **256** | **256** | **256** | **256** | **256** |

### SC-G2 · Fixed vs Adaptive Substrates (`Ref_Sub` vs Live `GMN`, 3-Input `PARITY 0x96`, `b = 0`)
- `Ref_Sub` Fixed Blank: **`4/8`** vs Adaptive: **`8/8`**
- Live `GMN` `.FROZEN` Blank: **`4/8`** vs `.PHYSIS`: **`8/8`** (`min_on_rx = 300`, `max_off_rx = 0`, `eval_scars = 0`) vs `.HYBRID`: **`8/8`**

### SC-G3 · Memory Transplantation (`PARITY 0x96` / `~PARITY 0x69` / `MUX 0xCA`)
- `b = 0` Self `(Cell_A, GMN_A)`: **`8/8`**
- `b = 0` Cell-Only `(Cell_A, GMN_0)`: **`4/8`** (const-0; competence vanished with material!)
- `b = 0` Material-Only `(Cell_0, GMN_A)`: **`8/8`** (`Ref_Sub`: `8/8`; virgin 0-bit cell inherits full `PARITY`!)
- `b = 8` Isolated Cell-Only: **`8/8`** vs Material-Only: **`4/8`** (competence stays inside cell)
- Complement Transplant (Frozen `~PARITY` GMN, env expects `PARITY`, 1 local obs): `b = 0` → **`0/8`**, `MEM_1B` → **`4/8`**, **`REG_1B_POL` → `8/8`** (`Ref_Sub`: `8/8`)!
- Orthogonal Negative Control (Frozen `MUX` GMN, env expects `PARITY`): `REG_1B_POL` → **`4/8`**.

### SC-G4 · All 16 Two-Input Boolean Functions
- Isolated `LOCAL_TABLE(b)`: `[1, 2, 4, 8, 16, 16, 16, 16, 16]`
- Adaptive `Ref_Sub` & Live `GMN_PHYSIS`: **`16/16` at every `b = 0..8`**, and **`16/16` across all 3 presentation orders `(0,1,2,3)`, `(3,2,1,0)`, `(2,0,3,1)` at `b = 0`** (`gmn_order_invar_b0 = true`).

### SC-G5 · Three-Input Challenge (`PARITY 0x96`, `MAJORITY 0xE8`, `MUX 0xCA`)
- Isolated `LOCAL_TABLE(b)` (`b = 0..8`):
  - `PARITY`: `[4, 4, 5, 6, 6, 7, 7, 7, 8]` (exact `8/8` only at `b = 8`)
  - `MAJORITY`: `[4, 4, 4, 4, 5, 5, 6, 7, 8]` (exact `8/8` only at `b = 8`)
  - `MUX`: `[4, 4, 5, 5, 6, 6, 6, 7, 8]` (exact `8/8` only at `b = 8`)
- Isolated `LOCAL_PERCEPTRON` (`4`-bit sign weights): `PARITY = 5/8`, **`MAJORITY = 8/8`**, `MUX = 5/8` (`8`-bit: `4/8`, `8/8`, `4/8`) — cleanly separates linearly separable `MAJORITY` from nonlinear `PARITY`/`MUX`!
- `b = 0` + Adaptive `Ref_Sub` & Live `GMN_PHYSIS`: **`PARITY = 8/8`, `MAJORITY = 8/8`, `MUX = 8/8`**.

### SC-G6 · Retention After Teaching Disappears (`T = 0..2,048` Ticks)
- Isolated `b = 8` @ `2048`: **`8/8`** · Live `GMN_FROZEN` @ `2048`: **`8/8`**
- Live `GMN_PHYSIS` silent curve (`0, 256, 512, 768, 1024, 1280, 1536, 2048`): **`[8, 8, 8, 8, 7, 4, 4, 4]`**
- Live `GMN_PHYSIS` active teacher-free usage @ `2048`: **`4/8`** (sub-threshold `u = 240` cannot maintain `.PHYSIS`!)
- Live `GMN_HYBRID` silent @ `2048`: **`4/8`** (decays when unused!)
- **Live `GMN_HYBRID` active teacher-free usage @ `2048`: `8/8` (`100%`)** — genuine **use-it-or-lose-it** material memory without a teacher (`.TERO` flux maintains carved `K >= 24` lanes while leaving uncarved `K = 2` lanes strictly `0`)!
- Spurious-pulse noise shield: `b = 0` → `5/8` · `REG_1B_LOCK` → **`8/8`** · premature-lock failure mode → `5/8`.

### SC-G7 · Sequential Respecialization & Catastrophic Forgetting (Zero Task IDs)
- **7A (`PARITY → ~PARITY → PARITY` in Live GMN):**
  - `b = 0` no wipe: `4/8` (catastrophic merge) · `b = 0` with `1,280`-tick wipe: `8/8` on `~PARITY`, **`0/8` retention on `PARITY`** (100% forgetting)
  - `REG_1B_POL` (frozen trained GMN): **`8/8` on `~PARITY`, `8/8` return on `PARITY`** (`0` carve ticks, `0` forgetting)
  - `REG_1B_POL` (living adaptive GMN): conflict-first `C1` → **`8/8`**, zero-first `Z0` → **`7/8`** (1-lane contamination)
  - `REG_2B_LOCK_POL` (`b = 2`, living adaptive GMN, worst-case `Z0`): **`8/8` on `~PARITY`, `8/8` return on `PARITY`** (`0` carve on switch)
- **7B (`OR → AND` and `XOR → AND` in 2-Bank Live GMN):**
  - `b = 0` single-bank `OR → AND`: `2/4` (fails) · Isolated `4`-bit cell `OR → AND`: `4/4` `AND`, **`2/4` `OR` retained** (catastrophic forgetting)
  - `REG_1B_BANK` `OR → AND`: **`4/4` `AND`, `4/4` `OR` preserved in Bank 0**
  - `REG_1B_BANK` `XOR → AND`: conflict-first `C1` → **`4/4`**, `x=3`-first → **`3/4`** (Bank 0 1-lane contamination)
  - `REG_2B_LOCK_BANK` (`b = 2`, `x=3`-first): **`4/4` `AND` AND `4/4` `XOR` untouched in Bank 0!**

### SC-G8 · Total Memory, Operations, Latency & Communication Accounting (`PARITY 0x96`)

| Architecture | Cell Bits | Active Sub Bits | Total Sub Bits (Packed / Raw) | Volatile Flushed | Train Ops / Ticks | Eval Ops / Ticks | Comm Train / Eval | Eval Scars |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `iso_b0` (fails: `4/8`) | `0` | `0` | `0 / 0` | `0` | `8 / 8` | `8 / 8` | `0 / 0` | `0` |
| `iso_b4` (2-in `16/16`) | `4` | `0` | `0 / 0` | `0` | `4 / 4` | `4 / 4` | `0 / 0` | `0` |
| `iso_b8` (3-in `8/8`) | `8` | `0` | `0 / 0` | `0` | `8 / 8` | `8 / 8` | `0 / 0` | `0` |
| `ref_b0` (`8/8`) | `0` | `56` | `56 / 256` | `0` | `4 / 4` | `8 / 8` | `2,048 / 1,920` | `0` |
| `gmn_b0` (`8/8`) | `0` | `112` | `3,360 / 15,360` | `8,192` | `117,760 / 160` | `141,312 / 192` | `16,971 / 7,414` | `0` |
| `gmn_b1_reg` (switch `8/8`) | `1` | `112` | `3,360 / 15,360` | `8,192` | **`0 / 0`** | `441,600 / 600` | **`0 / 24,476`** | `0` |
| `gmn_b2_reg` (full `8/8`) | `2` | `112` | `3,360 / 15,360` | `8,192` | `117,760 / 160` | `724,224 / 984` | `16,959 / 34,579` | `0` |
