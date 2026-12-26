# THESEUS-AEGIS-A001 — Results (`AEGIS-V4` vs `theseus-a003 HEALER`)

- **Authority / Status:** `proposed` · `HOLD` · `ai_only_self_audit` · exploratory research
- **Upstream Preservation:** `Orraea-Odin/theseus-a003/` is **100% untouched** (`THESEUS_A003_UNTOUCHED ok=24 bad=0` verified against `THESEUS-A003-MANIFEST.sha256`). `theseus-aegis-a001` imports `../../theseus-a003/src` directly and runs on `theseus-a003`'s **exact unmodified 16-instruction healing-blind `physics.odin`, `machine.odin`, `cancer.rule`, and `greedy.rule`**.
- **Rule Length:** **`94 / 96` instructions** (1 instruction **shorter** than `theseus-a003`'s `healer.rule` at `95 / 96`), stored inside every cell as ordinary breakable data (words `0..23`).

---

## 1. Five Mathematical Breakthroughs Inside `AEGIS-V4` (94 Instructions)

1. **Immutable-by-Vote DNA:** Self-votes only value words `36..47` (`j = 11..0`), never DNA words `0..35`. Healthy cells never self-convert into cancer, liars, or blanks even when surrounded by `>50%` damaged neighbors.
2. **Single-Pass DNA-Authenticated Quorum (`DNA-AQ`):** Inside `hear:` (words `47..36`), any neighbor with `who[0] != self[0]` is skipped before casting a vote. This filters out `100%` of broken-DNA cells (`Cancer`, `Liar`, `Hasty`, `Late`, `Dark`, `Noise`), `100%` of dead cells, and `100%` of broken-DNA lying wires, cutting the vote loop to a single pass (`28` ops vs `healer.rule`'s `50` ops).
3. **Long-Range `[-8..+7] × [-8..+7]` Immune Patrol (Stride `53 mod 256`):** Separates voting geometry (local Toom-32 `ASKS`, `[-4..+4]`) from immune patrol geometry (full `16 × 16 = 256`-cell physical reach of `physics.odin`). Healthy cells snipe straight into the cores of giant `14×14` cancer meteors and `16×16` traitor meteors from beyond `cancer.rule`'s `[-4..+4]` `ASKS` reach while saving 1 instruction (`inc dice 53; and who dice wrap`).
4. **Full-36-Word DNA Verification + Word-36 Traitor Check:** A 7-instruction loop verifies all 36 DNA words (`35..0`) of every patrolled neighbor on **every wake** (`100%` detection of all `2,304` 1-bit `Slip`s and stealth partial-`Noise` corruption, max `~14,790` cycles << `BUDGET = 40,000`), followed by same-clock word-36 Traitor detection.
5. **Exact-Witness Lying-Wire Canary Abort + Multi-Hand Patrol:** Before copying all 48 words, writes **only** the exact mismatched witness word `j` (`0..35` for DNA/Slip/Cancer/Liar/Dark/Noise, or `36` for Traitor) and immediately reads it back. Over any lying wire, dead cell, or exhausted hand, readback `!= best` → **ABORT** immediately. Zero healthy neighbors are turned into working cancer over lying wires, while all `m.hands` (`1, 2, 3, 4, ...`) heal live multi-hand greedy cancers hand-for-hand.

---

## 2. Head-to-Head Scoreboard (`theseus-a003 HEALER` vs `AEGIS-V4`)

### 2.1 Five-Step Damage Limits (`2^12`, `0.5%` grid, 2 seeds, exact `theseus-a003` protocol)

Each row keeps all damage of the rows above (`Cells → +Wires → +Dead → +10% Start → +8×8 Meteors`):

| Step | Noise | Dark | Liar | Hasty | Late | Traitor | Cancer |
|---|---:|---:|---:|---:|---:|---:|---:|
| `+Cells` | `25.0 → 25.0%` | `25.5 → 25.5%` | `25.5 → 25.5%` | `25.5 → 25.5%` | `25.5 → 25.5%` | `29.5 → 24.0%` | `20.5 → 20.5%` |
| `+Wires` | `12.0 → 13.5%` | `9.5 → 13.5%` | `10.0 → 13.5%` | `10.0 → 13.5%` | `10.0 → 13.5%` | `7.5 → 12.5%` | `6.0 → 7.0%` |
| `+Dead` | `8.0 → 11.5%` | `6.5 → 10.5%` | `7.0 → 10.5%` | `7.0 → 10.5%` | `7.0 → 10.5%` | `4.5 → 10.0%` | `4.5 → 5.5%` |
| `+Start` | `5.5 → 11.0%` | `6.5 → 11.0%` | `7.0 → 11.0%` | `7.0 → 11.0%` | `7.0 → 11.0%` | `6.5 → 10.0%` | `4.5 → 5.0%` |
| **`+Meteors` (ALL)** | **`5.5 → 11.0%`** | **`5.0 → 10.5%`** | **`6.5 → 10.5%`** | **`6.5 → 10.5%`** | **`6.5 → 10.5%`** | **`5.5 → 10.0%`** | **`3.5 → 5.0%`** |

### 2.2 Fresh 10-Seed Sweep (`3^12`, ALL damage + `8×8` meteors = 280 trials)

| Harm | `2%` | `3%` | `4%` | `5%` | Total (`HEALER → AEGIS-V4`) |
|---|---:|---:|---:|---:|---:|
| `Noise`, `Dark`, `Liar`, `Hasty`, `Late`, `Traitor` (6 harms) | `60/60 → 60/60` | `60/60 → 60/60` | `60/60 → 60/60` | `60/60 → 60/60` | `240/240 → 240/240` |
| **`Cancer`** | `10/10 → 10/10` | `9/10 → 10/10` | **`0/10 → 10/10`** | **`0/10 → 10/10`** | **`19/40 → 40/40`** |
| **Grand Total** | `70/70` | `69/70 → 70/70` | `60/70 → 70/70` | `60/70 → 70/70` | **`259/280 → 280/280 (100%)`** |

### 2.3 Single Giant Meteor (`2%` background + all damage, `meteor_every=80, limit=159`)

| Hole | Share | `Noise` | `Dark` | `Liar` | `Hasty` | `Late` | `Traitor` | `Cancer` |
|---|---:|---|---|---|---|---|---|---|
| `12×12` | `25%` | OK → OK | OK → OK | OK → OK | OK → OK | OK → OK | OK → OK | OK → OK |
| **`14×14`** | **`34%`** | OK → OK | OK → OK | OK → OK | OK → OK | OK → OK | OK → OK | **XX → OK** (`fw=0, turned=259`) |
| **`16×16`** | **`44%`** | OK → OK | OK → OK | OK → OK | OK → OK | OK → OK | **XX → OK** | XX → XX (`3,626` vs `10,368`) |
| `18×18` | `56%` | OK → OK | OK → OK | OK → OK | OK → OK | OK → OK | XX → XX | XX → XX |
| **`20×20`** | **`69%`** | OK → OK | **XX → OK** | **XX → OK** | **XX → OK** | **XX → OK** | XX → XX | XX → XX |

### 2.4 Multi-Hand Greedy Cancer (`hands = 1..4`, 3 seeds each)

| Hands | `0.5%` | `1.0%` | `2.0%` | `3.0%` | `4.0%` | `5.0%` | `6.0%` | `7.0%` | `8.0%` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **1H** | `3/3 → 3/3` | `3/3 → 3/3` | `3/3 → 3/3` | `3/3 → 3/3` | `n/a → 3/3` | `n/a → 3/3` | `0/3` | `0/3` | `0/3` |
| **2H** | `3/3 → 3/3` | `3/3 → 3/3` | **`0/3 → 3/3`** | **`0/3 → 3/3`** | **`n/a → 3/3`** | **`n/a → 3/3`** | **`n/a → 3/3`** | **`n/a → 2/3`** | `0/3` |
| **3H** | **`0/3 → 3/3`** | **`0/3 → 3/3`** | **`0/3 → 3/3`** | **`0/3 → 3/3`** | **`n/a → 3/3`** | **`n/a → 3/3`** | **`n/a → 3/3`** | **`n/a → 3/3`** | **`n/a → 1/3`** |
| **4H** | **`0/3 → 3/3`** | **`0/3 → 3/3`** | **`0/3 → 3/3`** | **`0/3 → 3/3`** | **`n/a → 3/3`** | **`n/a → 3/3`** | **`n/a → 3/3`** | **`n/a → 3/3`** | `0/3` |

### 2.5 Big Sums, 4,000-Moment Holds, Slips, Calm, No-Hand & Live Swap

| Test | Configuration | Cells | Strikes | Moments (fin) | Result |
|---|---|---:|---:|---:|---|
| Big `2^200` (61 digits) | `2.0%` 1H Cancer | `151,488` | `4,623,059` | `970 (870)` | **RIGHT**, `fw=0`, reads `[56, 999, 1000]` |
| **Extreme Big `2^200`** | **`3.5%` 1H Cancer** *(above a003 ceiling)* | `151,488` | **`8,180,896`** | `1,033 (933)` | **RIGHT**, `fw=0`, reads `[2, 998, 1000]` |
| **Extreme Big `2^200`** | **`3.0%` 2H Greedy** *(kills a003 @ 2%)* | `151,488` | **`7,650,855`** | `1,112 (1,012)` | **RIGHT**, `fw=0`, reads `[10, 999, 1000]` |
| Big `3^120` (58 digits) | `2.0%` 1H Liar | `103,680` | `2,168,121` | `663 (563)` | **RIGHT**, `fw=0`, reads `[72, 1000, 1000]` |
| Big `2^150` (46 digits) | `2.0%` 1H Traitor | `114,048` | `2,696,524` | `750 (650)` | **RIGHT**, `fw=0`, reads `[0, 733, 1000]` |
| Big `3^100` (48 digits) | `2.0%` 1H Dark | `86,400` | `1,546,341` | `569 (469)` | **RIGHT**, `fw=0`, reads `[157, 1000, 1000]` |
| Big `2^150` (46 digits) | `2.0%` 1H Noise | `114,048` | `2,697,324` | `750 (650)` | **RIGHT**, `fw=0`, reads `[0, 1000, 1000]` |
| 4,000-moment Holds | All 7 harms @ `2.0%` (`2^12 = 4096`) | `10,368` | `1,318,114` ea | `4,055 (55)` | **`7 / 7` RIGHT**, `fw=0`, reads `1000/1000` |
| Every 1-bit `Slip` | All `2,304` bits of words `0..35` @ `3%` | `1,024` | — | `50` | **`2,304 / 2,304` (100.0%) HEALED** |
| Calm (`0%` damage) | `side = 12, 16, 24`, `3^20` | up to `18,432` | `0` | `135 (85)` | **`3 / 3` RIGHT**, `astray = 0` |
| Mutual vs No-Hand | `Dark 0%`, `10%` start (`271` blanked) | `2,880` | `271` | `70` | **Mutual: `0` broken · No-hand: `271` broken** |

---

## 3. Verification & Artifact Manifest (Client-Computed SHA-256)

- **Unit tests (`odin test tests -o:speed`):** `5 / 5` passed, `0` leaks — includes **18/18 bit-exact digest proof** (`aegis_v4_shortcut == th.run_body` across all 9 `th.Harm` modes × `{1, 3}` hands).
- **Determinism (`run1` vs `run2`):** `285 / 285` overlapping trials matched exact 64-bit FNV-1a cell digest.
- **Independent Python Instruction-by-Instruction Oracle (`oracles/check_aegis.py`):**
  - Full study (`run1`): `1,333 / 1,334` passed (`11 / 11` replay 64-bit digests matched bit-for-bit; the single mismatch `replay aegis Traitor broken` uncovered an upstream `theseus-a003` `deliver()` `m.clean` cache staleness bug on `w=36` writes, documented in `INSPECTION-AND-CLEANUP.md`).
  - Post-readout-refresh replay verification (`replay_verify`): **`AEGIS_PYTHON_CHECKS=123 MISMATCHES=0`**.

| Artifact | Bytes | SHA-256 (client-computed) |
|---|---:|---|
| `Orraea-Odin/theseus-aegis-a001/rules/aegis.rule` | `4,300` | `0a6b7fcf7d565b7ac3ba51c69ea33536e0458ee3cbd7b3536d78e7eae2303a95` |
| `Orraea-Odin/theseus-aegis-a001/src/aegis_fast.odin` | `7,083` | `27e7ed6ee5542390b7f32052a7014283e8670e51fc70656fc19ca4fc23d8225f` |
| `Orraea-Odin/theseus-aegis-a001/cli/main.odin` | `11,103` | `ac09e56cc7e98f772a41b3478be65d79aaf139d85e81b4d5783a5ea954824796` |
| `Orraea-Odin/theseus-aegis-a001/tests/aegis_test.odin` | `4,039` | `fd0a22dda4bc8266d6a70c07461bef214e5206bea882e5a578939cb6d6ccc378` |
| `Orraea-Odin/theseus-aegis-a001/oracles/check_aegis.py` | `13,795` | `4e0c463c8773b5277121f4ee5e54ff485ffa95715990286926908bbe2c8b9eeb` |
| `C:/orraea-odin-target/theseus-aegis-a001/aegis.exe` | `476,672` | `6599304755f550c7a46ec8b5ff6a84ca08379d95995fe690dc3e6e48f84611f7` |
| `C:/orraea-odin-target/theseus-aegis-a001/run1/trials.json` | `257,804` | `2c4c1aae7e84f8a120d4d2f66250caaeb597161fee69ad7367375b8dacec0c76` |
| `C:/orraea-odin-target/theseus-aegis-a001/run1/limits.json` | `4,547` | `a8cb36de8ffcc5457016d18dc36d421422920388b76de3ddf3163453036b9112` |
| `C:/orraea-odin-target/theseus-aegis-a001/run1/slips.json` | `79,539` | `c5fbe4f11f529b0180124e67da8d75f4436087f22d5b80c13648e81139082816` |
| `C:/orraea-odin-target/theseus-aegis-a001/run2/trials.json` | `146,003` | `dc95553e32184b555a2dc452e7fe7d43d78f3a01066d1a3a3dad8cf052891b1d` |
| `C:/orraea-odin-target/theseus-aegis-a001/replay_verify/trials.json` | `5,128` | `82217e9283da027d4c847458dab0180b874df216a1d6fd6fc2cd42b7d37efb0c` |
