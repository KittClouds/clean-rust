# `SYMBIOGENESIS-P3` — Results (Phase III: Regenerative Hidden Memory with `QST-V3` × `KINTSUGI-FANO`)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` · `symbiogenesis-p3` · Tag: `Tempest`
- **Live read-only donors (untouched):** `kintsugi-fano/src` (`kf.Sheet` = `8,192 B`), `qst-v3/src` (`q3.Tracker` = `176 B`, `q3.Receipt_64` = `64 B`), `credit/src` (`crd.crd_clamp`).
- **Build & verification:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds ON); `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`; `3/3` unit tests in `20.3167ms` (`0` heap allocs, `0` leaks, `0` bad frees).
- **Dual-pass determinism:** `run1 == run2` SHA-256 `2f1506c84fa6cb7a7258c2e8e487e10303a7457cfb5f99fd089dd534301cc1fc` (`10,304 B`); `FINAL_RECEIPT_ROOT = 0x4112dbc1b60c955d`.
- **Independent Python 3 stdlib oracle:** `P3_ORACLE_OK=True failed=[]` (`8/8` checks, non-vacuous `q3_false_heals=8`, `q3_caught=8`, `q3_ans_caught=8`, `q3_false_alarms=0`).
- **Authority & qualification:** `proposed` / `HOLD` / `ai_only_self_audit`.

## Memory & Receipt Layout

| Struct | Bytes | Align | Notes |
| --- | ---: | ---: | --- |
| `kf.Sheet` | `8,192` | — | `1,024` cells × `8 B` (`3` payload + `4` Fano notes + `gone`) |
| `q3.Tracker` | `176` | — | `PARITY_EITHER` `K=16` Walsh tracker (`+2.15%` over sheet) |
| `q3.Receipt_64` | `64` | `64` | Live chained QST-V3 receipt |
| `P3_Receipt_64` | `64` | `64` | Phase III summary receipt |

## Experiments A & B — Contiguous Square Harm Horizon (`8` paired seeds)

| Harm | Side | `PredBad` | `WHOLE` | `EXACT` | `NoHeal` | `FalseH` | `Q3Cght` | `Q3Ans` | `Q3FAlm` | `MeanR` | `AvgBadB` | `NoHealB` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `HOLE` | `8×8` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `1.00` | `0.0` | `192.0` |
| `HOLE` | `12×12` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `1.00` | `0.0` | `432.0` |
| `HOLE` | `16×16` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `0.0` | `768.0` |
| `HOLE` | `20×20` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `0.0` | `1,200.0` |
| `HOLE` | `22×22` | `22` | `0/8` | `0/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `46.0` | `1,452.0` |
| `HOLE` | `24×24` | `320` | `0/8` | `0/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `602.0` | `1,728.0` |
| `COLOURS_ONLY` | `12×12` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `1.00` | `0.0` | `429.4` |
| `COLOURS_ONLY` | `20×20` | `0` | `1/8` | `1/8` | `0/8` | `0` | `0` | `0` | `0` | `1.00` | `3.2` | `1,194.2` |
| `COLOURS_ONLY` | `24×24` | `320` | `0/8` | `0/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `318.8` | `1,719.0` |
| `SCRIBBLE` | `12×12` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `1.00` | `0.0` | `430.4` |
| `SCRIBBLE` | `20×20` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `0.0` | `1,195.1` |
| `SCRIBBLE` | `24×24` | `320` | `0/8` | `0/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `842.4` | `1,719.6` |
| `BLANK` | `12×12` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `1.00` | `0.0` | `429.9` |
| `BLANK` | `20×20` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `0.0` | `1,196.0` |
| `BLANK` | `24×24` | `320` | `0/8` | `0/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `2,774.9` | `1,719.1` |
| `STAMP` | `12×12` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `1.00` | `0.0` | `429.5` |
| `STAMP` | `20×20` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `0.0` | `1,193.4` |
| `STAMP` | `24×24` | `320` | `0/8` | `0/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `824.4` | `1,720.0` |
| `SHIFTED` | `12×12` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `1.00` | `0.0` | `430.6` |
| `SHIFTED` | `20×20` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `0.0` | `1,194.1` |
| `SHIFTED` | `24×24` | `320` | `0/8` | `0/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `2,794.8` | `1,721.9` |
| `FOREIGN` | `12×12` | `0` | `8/8` | `8/8` | `0/8` | `0` | `0` | `0` | `0` | `1.00` | `0.0` | `430.4` |
| `FOREIGN` | `20×20` | `0` | `6/8` | `6/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `1.5` | `1,195.9` |
| `FOREIGN` | `24×24` | `320` | `0/8` | `0/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `2,785.0` | `1,719.8` |
| `FOREIGN` | `26×26` | `582` | `0/8` | `0/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `3,059.1` | `2,018.9` |
| `FOREIGN` | `28×28` | `820` | `0/8` | `0/8` | `0/8` | `0` | `0` | `0` | `0` | `2.00` | `3,059.6` | `2,342.9` |
| `FOREIGN` | `32×32` | `1,024` | `8/8` | `0/8` | `0/8` | **`8`** | **`8`** | **`8`** | `0` | `0.00` | `3,056.6` | `3,056.6` |

## Experiment B2 — Scattered Random Erasure / Corruption (`8` paired seeds)

| Mode | Rate/16 | Pct | `WHOLE` | `EXACT` | `FalseH` | `Q3Cght` | `Q3FAlm` | `AvgBadB` | `NoHealB` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `ERASE` | `1/16` | `6.2%` | `7/8` | `7/8` | `0` | `0` | `0` | `0.1` | `180.0` |
| `ERASE` | `2/16` | `12.5%` | `0/8` | `0/8` | `0` | `0` | `0` | `2.4` | `384.8` |
| `ERASE` | `4/16` | `25.0%` | `0/8` | `0/8` | `0` | `0` | `0` | `47.8` | `786.0` |
| `ERASE` | `6/16` | `37.5%` | `0/8` | `0/8` | `0` | `0` | `0` | `208.5` | `1,172.6` |
| `ERASE` | `8/16` | `50.0%` | `0/8` | `0/8` | `0` | `0` | `0` | `514.0` | `1,512.8` |
| `ERASE` | `9/16` | `56.2%` | `0/8` | `0/8` | `0` | `0` | `0` | `855.0` | `1,755.4` |
| `SCRIBBLE` | `1/16` | `6.2%` | `8/8` | `8/8` | `0` | `0` | `0` | `0.0` | `189.4` |
| `SCRIBBLE` | `2/16` | `12.5%` | `2/8` | `2/8` | `0` | `0` | `0` | `3.1` | `384.5` |
| `SCRIBBLE` | `4/16` | `25.0%` | `0/8` | `0/8` | `0` | `0` | `0` | `41.6` | `767.1` |
| `SCRIBBLE` | `6/16` | `37.5%` | `0/8` | `0/8` | `0` | `0` | `0` | `206.1` | `1,147.5` |
| `SCRIBBLE` | `8/16` | `50.0%` | `0/8` | `0/8` | `0` | `0` | `0` | `622.1` | `1,553.2` |
| `SCRIBBLE` | `9/16` | `56.2%` | `0/8` | `0/8` | `0` | `0` | `0` | `852.8` | `1,701.5` |

## Experiment C — Repeated Shocks + Genuine Identity Shift @ tick `60` (`8` seeds × `120` ticks)

| Arm | `PreExact` | `PostExact` | `ShocksHealed` | `FalseH` | `Q3_Pre` | `Q3_Post` | `Q3FAlm` | `TotalB` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `NO_HEAL` | `25.00%` (`120/480`) | `25.00%` (`120/480`) | `0/48` | `0` | `0.00%` | `0.00%` | `0` | `8,192` |
| `HEAL_ONLY` | `34.38%` (`165/480`) | `56.25%` (`270/480`) | `13/48` | `0` | `0.00%` | `0.00%` | `0` | `8,192` |
| `HEAL_PLUS_QST3` | `34.38%` (`165/480`) | `56.25%` (`270/480`) | `13/48` | `0` | **`100.00%`** (`480/480`) | **`100.00%`** (`480/480`) | `0` | `8,368` |

*(Note: `PREDICTIONS.md` P3-4 referenced tick `100` in draft prose; actual implemented stream schedule uses `120` ticks with genuine shift at tick `60` and shocks at `{15, 30, 45, 75, 90, 105}` — `2` pre/post windows of equal `60`-tick length.)*

## Prediction Verdicts

| ID | Verdict | Summary |
| --- | --- | --- |
| `P3-1` | **SUPPORTED SCOPED** | `HOLE` `8×8..20×20` (`PredBad=0`) all recover `8/8 EXACT`, `0.0` B bad in `1–2` rounds; fails sharply at `22×22` (`PredBad=22`). |
| `P3-2` | **SUPPORTED** | All `6` harms heal `8/8 EXACT` at `12×12`; `FOREIGN 32×32` heals silently into `8/8 WHOLE`, `0/8 EXACT`. |
| `P3-3` | **SUPPORTED SCOPED** | `QST-V3` catches `8/8` silent false heals strictly via `q3.Tracker` answer/changed (`Q3Ans=8/8`), `0` false alarms across all `39` harm+scatter rows. Scoped to tested `K=16` Walsh identity separation (`key_id+5`). |
| `P3-4` | **SUPPORTED SCOPED** | `HEAL_PLUS_QST3` beats `NO_HEAL` (`13/48` vs `0/48` shocks, `34.38%/56.25%` vs `25.00%/25.00%`), tracks `480/480` pre- and post-shift at `+176 B` (`+2.15%`). |
| `P3-5` | **SUPPORTED** | Exact sizes, failure boundaries (`22×22` hole, `24×24` coherent damage amplification, `12.5%` scattered cliff, `50–56%` collapse), and `13/48` compounding limit documented. |
