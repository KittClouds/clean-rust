# `JANUS-A001` — Results (Bidirectional Reversible Shadow Organs & Disagreement-Driven Learning)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` · `janus-a001` · Tag: `Tempest`
- **Origin question:** *"What happens if every organ in Ouroboros has a reversible shadow organ that evolves in the opposite temporal direction, and they learn by resolving disagreements where their timelines meet?"*
- **Live read-only donors (100% untouched):** `palindromia/src` (`5` bijective Margolus rules, `Planes = 32 B`), `qst-v3/src` (`176 B` `q3.Tracker`), `credit/src` (`crd.crd_clamp`).
- **Build & verification:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds ON); `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`; `3/3` tests in `4.5456ms` (`80/80` exact bijections, `0` heap allocs, `0` leaks, `0` bad frees).
- **Determinism & oracle:** `run1 == run2` SHA-256 `a546fa2aa669c990129b8ac3f9c791396a1b2f71849ccf41b749d1bc0754e26a` (`4,557 B`), `FINAL_RECEIPT_ROOT = 0xa5e23835058afd00`, `JANUS_ORACLE_OK=True failed=[]` (`5/5`).
- **Sizes:** `J_Organ = 2 B`, alphabet = `80` (`L=4` space = `40,960,000`), `J_Mitm_Table = 262,144 B` (`256 KiB`), `pal.Planes = 32 B`, `q3.Tracker = 176 B`, `Janus_Receipt_64 = 64 B`.
- **Authority & qualification:** `proposed` / `HOLD` / `ai_only_self_audit`.

## Experiment A — Meet-in-the-Middle on Hidden `L=4` Reversible Chain (`80^4 = 40.96M`, `12` paired seeds)

| Arm | `Solved` | `S2Latent` | `Unseen` | `AvgEvals` | `AvgMinDist` (bits) |
| --- | ---: | ---: | ---: | ---: | ---: |
| `FWD_ONLY_12800` | `0/12` | `0/12` | `0.00%` | `12,800.0` | `97.58` |
| `REV_ONLY_12800` | `0/12` | `0/12` | `0.00%` | `12,800.0` | `96.08` |
| **`JANUS_MITM`** | **`12/12`** | **`12/12`** | **`100.00%`** | **`9,318.3`** | **`0.00`** |

## Experiment B — Disagreement-Driven Structural Growth (`12` paired seeds)

| Target | Arm | `Solved` | `Unseen` | `AvgLen` | `Growth` | `AvgEvals` | `AvgSeam` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `L=2` | `FIXED_2` | `12/12` | `100.00%` | `2.00` | `0` | `117.1` | `0.00` |
| `L=2` | `FIXED_4_RAND` | `0/12` | `0.00%` | `4.00` | `0` | `16,000.0` | `103.17` |
| **`L=2`** | **`JANUS_GROW`** | **`12/12`** | **`100.00%`** | **`2.00`** | **`0`** | **`117.1`** | **`0.00`** |
| `L=3` | `FIXED_2` | `0/12` | `0.00%` | `2.00` | `0` | `160.0` | `97.33` |
| `L=3` | `FIXED_4_RAND` | `0/12` | `0.00%` | `4.00` | `0` | `16,000.0` | `105.42` |
| **`L=3`** | **`JANUS_GROW`** | **`12/12`** | **`100.00%`** | **`3.00`** | **`12`** | **`6,586.1`** | **`0.00`** |
| `L=4` | `FIXED_2` | `0/12` | `0.00%` | `2.00` | `0` | `160.0` | `98.83` |
| `L=4` | `FIXED_4_RAND` | `0/12` | `0.00%` | `4.00` | `0` | `16,000.0` | `102.75` |
| **`L=4`** | **`JANUS_GROW`** | **`12/12`** | **`100.00%`** | **`4.00`** | **`24`** | **`9,868.8`** | **`0.00`** |

*(Note: `solve_pair` for `L=2` counts `80+80=160` single-organ evals plus up to `6,400` cheap Hamming `distance` comparisons; `JANUS_GROW` reuses the already-built `6,400`-entry forward table across `3→4` growth.)*

## Experiment C — Unannounced Mid-Flight `1`-Organ & `2`-Organ Fault Repair (`12` paired seeds)

| Faults | Arm | `Repaired` | `LocExact` | `Unseen` | `KeptIntact` | `Q3Tracked` | `AvgEvals` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `1` | `RELEARN_ALL` | `12/12` | `0/12` | `100.00%` | `36/48` | `12/12` | `8,571.2` |
| `1` | `FWD_SWEEP` | `12/12` | `12/12` | `100.00%` | `36/48` | `12/12` | `200.5` |
| `1` | **`JANUS_SHADOW`** | **`12/12`** | **`12/12`** | **`100.00%`** | **`36/48`** | **`12/12`** | **`200.5`** |
| `2` | `RELEARN_ALL` | `12/12` | `0/12` | `100.00%` | `24/48` | `12/12` | `8,800.5` |
| `2` | `FWD_SWEEP` | `0/12` | `0/12` | `0.00%` | `24/48` | `0/12` | `320.0` |
| `2` | **`JANUS_SHADOW`** | **`12/12`** | **`12/12`** | **`100.00%`** | **`24/48`** | **`12/12`** | **`951.0`** |

*(Accounting note: each `FWD_SWEEP` step runs a full `4`-organ chain whereas `JANUS_SHADOW` runs `1`-organ checks after one forward+reverse pass; `RELEARN_ALL` keeps `36/48` or `24/48` intact because random `80^4` pipelines are gauge-rigid, not because it localized faults.)*

## Experiment D — Honest Traps (`12` seeds)

| Trap | `Unseen` | `LatentMatch` | `ZeroSeam` | `AvgMinSeam` |
| --- | ---: | ---: | ---: | ---: |
| `LOSSY_BOTTLENECK` | `0.00%` | `0/12` | `0/12` | `89.17` |
| `GAUGE_AMBIGUITY` | `100.00%` | **`0/12`** | `12/12` | `0.00` |
| `NOISE_1PAIR` (`12.5%` corrupt) | `0.00%` | `0/12` | `0/12` | `1.00` |
| **`NOISE_8VOTE`** (`8`-pair vote) | **`100.00%`** | **`12/12`** | **`12/12`** | **`0.00`** |

## Prediction Verdicts

| ID | Verdict | Summary |
| --- | --- | --- |
| `J-1` | **SUPPORTED** | `80/80` exact bijections; `JANUS_MITM` `12/12` (`9,318.3` evals, `4,395× < 40.96M`) vs `0/12` for both `FWD_ONLY` and `REV_ONLY`. |
| `J-2` | **SUPPORTED** | `JANUS_GROW` grew `0`, `1`, and `2` times cleanly for `L=2,3,4` (`12/12` exact, `100%` unseen) vs `0/12` for `FIXED_2` (`L=3,4`) and `FIXED_4_RAND`. |
| `J-3` | **SUPPORTED** | `JANUS_SHADOW` repaired & localized **`12/12` 1-fault** (`42.7×` faster than `RELEARN_ALL`) and **`12/12` 2-fault** (`9.25×` faster, vs `FWD_SWEEP 0/12`). |
| `J-4` | **SUPPORTED** | All 3 traps behaved as predicted (`LOSSY` floor `89.17` bits; `GAUGE` `100%` unseen / `0/12` latent; `NOISE_8VOTE` `100%` vs `NOISE_1PAIR` `0%`). |
