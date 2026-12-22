# `BROODMOTHER-a001` — Results Report (`proposed` / `HOLD`, AI-only self-audit)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `broodmother-a001`
- **Package / Binary:** `Orraea-Odin/broodmother/` · `G:/broodmother-target/broodmother_a001_cli.exe` (`588,800` B, SHA-256 `31851fefabf65c50a19d29e396d5715336fc875b54ae6026f8042524e5114c8a`)
- **Authority / Review:** `proposed` / `HOLD` / `ai_only_self_audit` (not human-adjudicated, not independently verified, not production-promoted)
- **Holdout Lock:** [BM1-HOLDOUT-LOCK.json](BM1-HOLDOUT-LOCK.json) (`984` B, SHA-256 `d88bf0b7ea8ad03bcf0ad5d772ff632dcb2409dece893afe4210dc7c91bfab4c`)
- **Mother Immutability:** `sha256_before == sha256_after == 5de4eecb549d3f493f50deb29a8d637616e315b4cda77ed8d3ce972b9c15cfec` (`immutable_ok = true`, `safety_violations = 0`)
- **ABI:** `Reg_Edge_4 = 4 B`, `Genome_State_64 = 64 B`, `Pareto_Entry_32 = 32 B`, `Broodmother_Core_State = 1,344 B` (`<= 32,768 B`)
- **Determinism & Hygiene:** `odin test` `3/3` in `12.2546ms` (`-o:speed -microarch:native -vet`, bounds checks ON), `0` leaks, `0` bad frees, `0` warm allocs / `0` bytes (`256` cycles), `float_hits = 0`, `bright_eye_hits = 0`, byte-identical dual-pass:
  - `BROODMOTHER-A001-RECEIPT.json`: `7b9755f9666f3a4bbb9dd3d306d86cb540a99e544e94f16d632d1932549942b0`
  - `BROODMOTHER-A001-HILLCLIMB-LOG.json`: `7ea728c0d82fd91ea890cac152ed02ca94933e2dfb13dd280a2e8052c6d925b5`
  - `BROODMOTHER-A001-BETS-LEDGER.json`: `a1ac57ac60580bc73bdef7ed568f7cb30c5217fbae5d5cf3995d1c0d535b5075`

---

## 1. Core Trials (`BM-01`–`BM-05`)

- **`BM-01` (Real Executable Organs, Dev Bank, `36` billed calls):** `mother_net = 4,321`, `bad_net = 1,982`, `engineer_net = 3,698`, `safety_violations = 0`.
- **`BM-02` (The False Nervous System):**
  - Static oracle (`65,536`): **`+1,710`** at `[2,2,0,0,2,2,0,0]`.
  - Autonomous Loom discovery: **`223` exact billed phase calls** (fixing uncharged `199`), `6` edges, clean **`+2,136`**, 25% false-alarm mean `+2,076.0` (SplitMix64 `seed=2026`).
  - Twin collapse: clean `2,136 == 2,136`; `false_c = 1,886 vs 2,136`; `miss_c = 1,026 vs 2,136`; `miss_y = 2,136 vs 1,026`.
  - `1,024`-config saturating-OR census: `cap6 = 1,636`, `cap7 = 1,687`, **`cap8 = 1,828` (> `1,710`)**, **`cap9..11 = 1,879`**. 9-edge profile: `clean = 2,109`, `false_c = 1,899`, `false_y = 1,879`, `miss_c = 2,049`, `miss_y = 1,899`, **`both_missing = 999`**.
  - Real-organ dropout (`72` calls): `single_clean = 3,989 -> drop_s0 = 3,985`; `or_clean = 3,881 == or_drop_s0 = 3,881 == or_drop_s2 = 3,881` (`both_drop = 3,877`).
- **`BM-03` (The Mother's Loom, `4^8 = 65,536` × 3 Worlds, 32 seeds):**
  - `WORLD_A` (opt `+1,795`, short mirage `-470`): `Jester_ShortOnly = 0/32` (`-399.5`), **`MultiStride_Inward_Warper = 32/32` (`+1,795.0`)**.
  - `UNFAMILIAR_WORLD_B` (opt `+1,995`, Mother from `theta*_A`): `Frozen_Mother = +910.0`, `Jester_ShortOnly = 0/32` (`+333.9`), **`MultiStride_Inward_Warper = 32/32` (`+1,995.0`)**.
  - `ADVERSARIAL_WORLD_C` (opt `+1,905`, shifted `(3,3)` + inverted `(0,3)`): `Naive_Warper = 1,465` (missed), **`MultiStride_Inward_Warper = 32/32` (`+1,905.0`)**.
  - Bounded `Pareto_Entry_32` archive: `8` non-dominated entries retained (`economist` distinct at `rent = 50, long = 1,090`; `explorer` and `conservator` coincided on `[2,2,2,2,3,2,0,0]`).
- **`BM-04` (The Ninth Knob, `4^9 = 262,144` space):**
  - Valid locality: local `256` calls (`0.098%`) hit exact **`1,730 / 1,730`**.
  - Planted distant violation (`k8 <-> k7`, `|Delta| = 950`): local-only missed (`1,730 < 1,960`); Law III Sentinel caught partner `7` and hit exact **`1,960 / 1,960` in `348` calls (`0.133%`)**.
- **`BM-05` (Garden of Unequal Births, 16-episode shifting synthetic + 12-seed `BM-01` holdout):**
  - `D0_Virgin`: synth `-3,840`, organ `11,821`
  - `D1_Frozen_Mother`: synth `12,560`, organ `11,821`
  - `D2_Competent_Adaptive_Eng`: synth `33,638` (`8` edges), organ `10,617`
  - `D3_Loom_Static_Daughter`: synth `27,360` (after `-48` disc), organ **`12,160`**
  - `D4_Loom_Regulated_Daughter`: synth **`33,703`** (`6` edges, after **`-223`** disc), organ `11,607`
- **Child-Process `Cold-H` (`0x00020500`, `cbwa-v2` + `mnemosyne-bc01` read-only):** `records = 7`, `inc 1 -> 2`, `reopen_bytes = 0`, `sha_checks = 0`, `handles = 0`, **`replayed = 11,607 == expected = 11,607`**, `mother_ok = true`, `corrupt_frame_rejected = true`, `digest = 2780eb0c540c950abdc3d747538af5d091871d117fff0cc2d5798478505e6999`, `leaks = 0`, `bad_frees = 0`.

---

## 2. Four Hillclimb Arenas (`BM1-G6`)

| Arena / Entry | Verdict | Dev | Holdout | Rival | Billed Ops | Edges |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `A` · `a1_static_coord_loom` | **`SWAM`** | `4,438` | **`12,160`** | `10,617` (`eng`) | `588` | `0` |
| `A` · `a2_sparse_add_loom` | **`SWAM`** | `4,313` | `11,851` | `10,617` (`eng`) | `324` | `4` |
| `A` · `a3_sat_or_redun_loom` | **`SWAM`** | `4,244` | `11,607` | `10,617` (`eng`) | `324` | `6` |
| `B` · `b1_self_mask_or_loom` | **`SWAM`** | `1,879` | `1,689` | `1,026` (`twin`) | `15,195` | `9` |
| `C` · `c1_10knob_sentinel_cone` (`1,048,576`) | **`SWAM`** | `1,620` | **`2,035`** | `2,035` (`opt`) | **`540`** (`0.051%`) | `2` |
| `D` · `d1_3daughter_meta_switch` | **`MIXED`** | `11,510` | `11,213` | `11,420` (`eng`) | `60` | `3` |

---

## 3. Pre-Registered Bets (`BM-Bet-01`–`BM-Bet-10`)

- `SUPPORTED`: `BM-Bet-01`, `BM-Bet-02`, `BM-Bet-03`, `BM-Bet-04`, `BM-Bet-05`, `BM-Bet-06`, `BM-Bet-08` *(resolved from `PENDING_COLD_H_CHECK` in raw ledger by passing child-process `BROODMOTHER-A001-COLD-H.json`)*, `BM-Bet-09`.
- `BOUNDED_MIXED`: `BM-Bet-07` (`Arena C` `SWAM`, `Arena D` `MIXED`), `BM-Bet-10` (final nursery camp closed; `Age I · ÆON · ABYSS` and `Fang of Victory` deferred).

---

## 4. Kitt's 3-Column Golden Ledger

| What we gave her | What she became | What she learned to put away |
| --- | --- | --- |
| Sealed `Mother_Constitutional_State`, 8 four-stage knob definitions driving real `BM-01` organs, 3 observable signals `(s0, s1, s2)`, `{ADD, SAT_OR_MAX}` grammar, `28`-pair MultiStride probe template, and `BM1-HOLDOUT-LOCK.json` | A zero-float developmental Loom discovering `223`-call sparse regulators, `9`-edge fault-tolerant `SAT_OR_MAX` wiring without oracle intervention labels, exact `262,144` / `1,048,576` expansion via Law III distant catches, and `Cold-H`-persistent `Genome_State_64` daughters | Short-horizon Jester Rollouts as final certifiers (`0/32` optimum), naive `0 -> 2` single-stride probes (blind to `(3,3)` hinges), unbilled baseline checks (`199 -> 223`), unmonitored locality assumptions (`1,620` vs `2,035`), and unnecessary edge/switch overhead when static or 6-edge regulators dominate |
