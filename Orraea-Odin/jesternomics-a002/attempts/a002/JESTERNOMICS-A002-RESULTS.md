# JESTERNOMICS-a002 (`The Perfected Court & The Foreign Kingdom`) — Results & Golden Ledger

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `jesternomics-a002` (`Orraea-Odin/jesternomics-a002/`)
- **Status / Authority / Qualification:** `completed` · `proposed` · `HOLD` (AI-only self-audit; no independent human adjudication)
- **Charter Pin:** `owner-go-jesternomics-a002-foreign-kingdom-v01` (`r-orraenix-3dbda2bae96b4842b2ec0977c05b60666ab0d359adc6a79b6bcd19bedea59b5e`)
- **Holdout Lock:** `JN2-HOLDOUT-LOCK.json` (SHA-256 `cf207aaec2e7a8ae1a7b370afccddb2e1058975d2aa430275eedb523476eee42`, commitment `6acafd1925c89aa6279d64b34c49ef39788ad56ee1bd1a90f7bbbe6bdc1e6c70`)
- **Compiler / Hygiene:** Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -microarch:native -vet`, bounds checks ON, `float_hits = 0`, `bright_eye_hits = 0`, `3/3` tests (`210.9124ms`), `0` leaks, `0` bad frees, `0` warm allocs (`256` cycles), suite `~768–865 ms`
- **Determinism:** Two-pass byte-identical `RUN-01 == RUN-02` across `RECEIPT` (`d1f693d3aa9b32eac0df65e9a8905b2029fb15593c8ef68910d3e762962c9639`), `HILLCLIMB-LOG` (`a795aac914a7f1144098f1a0827dc33053b03a6754d252c5eda713866a5124bb`), and `BETS-LEDGER` (`4b217bf68403fe8d134b9d2be2dcabb6c3a92696767be5e5c6a0703c95175899`)

---

## Kitt's 3-Column Golden Ledger (Full Disclosure)

| What we gave her | What she became | What she learned to put away |
|---|---|---|
| Blinded 4-channel stream (`perm` randomized per seed), `probe_cost = 3`, bitwise dependency tags `{0,4},{1,4},{2},{3}`, and oscillation counter `osc_score` | `blind_hitset_v2`: learned noisy slot identity online, eliminated `100%` of `shared_01` amputation (`oracle_hitset_v2 = burst_orig`), beat `burst_orig` by `-13.6%` on `joint` | Premature 4-leg amputation on `shared_01`, double-clearing fresh slots (`age <= 8`), and hardcoded `i < 3` channel IDs |
| `275` raw non-trivial fragments in `DX ∪ NA`, `41` Round-2 fragments, and $\pi(x\oplus y) = \pi(x)\oplus\pi(y)$ homomorphism check | Autonomous `[The Little Warper]`: admitted `pi_AND`, refused `pi_OR`, discovered exact guard from `275` raw fragments (`1.00`/target), solved `120/120` `deep` (`270/270` total, `0` errors) | Hardcoded `d2_guards` list and illegal non-homomorphic `pi_OR` projections |
| `7` exact J-03 operator banks (`DX..DXNA`) + `28` singleton/pair rosters + sparse Law III Sentinel | Zero-probe `[The Eighth Chair]`: beat `Forced_All7` at all `3` budgets; `factored7` beat `Single_DXNA` at `B = 700` on holdout (`67.43 vs 66`); `laplace` hit `92.5%` / `91.5%` of `V_B*` at `B = 2800` | Dedicated `91k–364k` upfront probe phases and blind flat exploration across all `28` pairs at `B = 700` |
| `96`-program `5`-topology relational bank (`J-06+`), `480`-program temporal grammar + synthetic $\mathbb{Z}^6$ neighbor geometry (`J-07+`), `mismatch <= 1` noise tolerance | Foreign-Kingdom learner: `0/9,600` `J-06+` errors (`base` & `hold`), `0/9,600` `J-07+` Lights-Out errors (`19,200/19,200` abstentions), `0` errors under 1-bit label noise (`tol1`) | Tautological self-comparison, reliance on geometry during Lights-Out inference, and brittle exact elimination under label noise |
| `mnemosyne-bc01` `Cold-H` (`0x00020500`) + `Question_Seed_16` (`16 B`) | `D2_Artificer` (`320 B`) and `D3_Seeker` (`16 B` = `128` bits) outperforming `D0_Virgin` and `D1_Scholar` (`128,710` util/1k bits for `D3_Seeker`) | World-specific answer tables and stale role bindings inside the developmental inheritance capsule |

---

## Summary Across Trials 1–5 & Open Hillclimb Arenas

### Trial 1 · Unknown-Identity Shock Echo & Shared-Premise `r*` (`32` Seeds `117000..117031`, Permuted Channels)
- `shared_01`: `burst_orig = 135,992` · naive `shock_oracle_id = 143,810` (`+7,818` amputation penalty) · **`oracle_hitset_v2 = 135,992` (`0` penalty, `100%` eliminated!)** · `blind_hitset_v2 = 136,561` (`full_cpu = 142,519`, `bk = 5,958`).
- `joint`: `burst_orig = 171,804` · **`blind_hitset_v2 = 148,381` (`-13.6%` model cost; `155,720` full CPU cost, `bk = 7,339`)**!
- `bias`: `shock_oracle_id = 145,632` · **`blind_hitset_v2 = 137,865` (`-7,767`; `144,321` full CPU)**.
- Noise-learning tax (`model_cost`): `law = +1.6%` (`129,604 vs 127,501`), `stationary = -0.1%` (`118,452 vs 118,623`).
- **Arena B (`HC-ShockEcho-Adaptive`, Holdout Full CPU):** `ema` beat `bhit` on `bias` (`139,262 vs 142,770`) and `joint` (`154,321 vs 156,442`) while adding minor overhead on `law/price/gauge` (`+0.5%..+1.5%`); `o3` edged `bhit` on `shared_01`/`bias`/`joint`.

### Trial 2 · Autonomous `[The Little Warper]` (`275` Raw Guards, `0` Hardcoded)
- `pi_AND = true (ADMITTED)`, `pi_OR = true (REFUSED)`.
- **`120 / 120` `deep` solved (`270 / 270` combined)**, **`0` recoverability errors**, `1.00` mean surviving guard (`120` total), `328` ops/target (`33,000` filter + `4,920` proj + `1,380` lookup + `120` verify), `serial_eq_lw = true`.

### Trial 3 & Arena A · Zero-Probe `[The Eighth Chair]` & `HC-EighthChair-B700`
| Budget (`16` streams) | `forced_all7` | `single_dxna` | `offline_vstar` | Hold `ucb28` | Hold `laplace` | Hold **`factored7`** | Hold `fast_elim` | Hold `ucb_decay` |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`700`** | `34` | `66` | `96` | `66.00` | `54.25` | **`67.43` (`SWAM`!)** | `60.31` | `62.06` |
| **`1,400`** | `108` | `150` | `150` | `113.43` | **`132.50`** | `117.50` | `123.50` | `122.81` |
| **`2,800`** | `126` | `150` | `150` | `128.50` | **`137.25` (`91.5%`)** | `129.37` | `133.37` | `132.43` |

Baseline `B = 2800` `laplace = 138.87` (`92.5%` of `V_B*`); active Law III Sentinel `15` audits/stream; `serial_eq_chair = true`.

### Trial 4 & Arena D · Foreign Kingdom (`J-06+`, `J-07+` & `HC-Foreign-Noise`)
- **`J-06+` (`96` programs, `5` topologies):** `base` `631` train, **`9,600 / 9,600` decided, `0` errors** (`1,998` pos); `hold` `789` train, **`9,600 / 9,600` decided, `0` errors** (`2,105` pos).
- **`J-07+` (`480` opaque-token programs, Lights Out):**
  - `base`: `Blind = 313`, `Shuffled = 323`, **`Real_Geom = 279` (`-10.9%` vs Blind, `-13.6%` vs Shuf)** · `0/9,600` errors, `0` false auth, `9,600/9,600` missing & rename abstentions.
  - `hold`: `Blind = 337`, `Shuffled = 335`, **`Real_Geom = 272` (`-19.3%` vs Blind, `-18.8%` vs Shuf)** · `0/9,600` errors, `0` false auth, `9,600/9,600` missing & rename abstentions.
- **Arena D (`1`-bit label flip @ ex #3 on holdout):**
  - `J-06+`: `exact` **`SANK`** (`1,544` errors, `5,392` unknown) → **`tol1` (`mismatch <= 1`) `9,600 / 9,600` decided, `0` errors (`1,432` train)**!
  - `J-07+`: `exact` **`SANK`** (`302` wrong, `123` false auth) → **`tol1` `0` wrong, `0` false auth, `9,600 / 9,600` missing & rename abstentions (`992` labels)**!

### Trial 5 · Second Childhood (`Cold-H` + `D0..D3`, `32` Unseen Holdout Worlds)
- **Child-Process `Cold-H` (`0x00020500`):** `8` records, `inc = 1 -> 2`, `reopen_bytes = 0`, `reopen_sha = 0`, `max_handles = 0`, `corrupt_frame_rejected = true`, digest `2e591f18aef25f089aa9519eb95aa40b5ae4879231d111e24a3d2fc38de6bcda`.
- **`D0_Virgin` (`0` B):** `fresh = 341,605`, `net = 0`.
- **`D1_Scholar` (`640` B, `5,120` bits):** `fresh = 327,564`, `xfer = 680`, `net = +13,361`, `util/1k bits = 2,609`.
- **`D2_Artificer` (`320` B, `2,560` bits):** `fresh = 325,584`, `xfer = 336`, `net = +15,685`, `util/1k bits = 6,126`.
- **`D3_Seeker` (`Question_Seed_16`, `16` B, `128` bits):** `fresh = 325,110`, `xfer = 20`, `net = +16,475`, **`util/1k bits = 128,710` (`49.3×` `D1`, `21.0×` `D2`)**.

### Honest 10-Bet Ledger
`JN2-Bet-01..05, 07`: **`SUPPORTED`** · `JN2-Bet-06`: **`BOUNDED_MIXED`** (`10.9%–19.3%` geometry savings, just shy of `20%` bar!) · `JN2-Bet-08, 09, 10`: **`BOUNDED_MIXED`**.
