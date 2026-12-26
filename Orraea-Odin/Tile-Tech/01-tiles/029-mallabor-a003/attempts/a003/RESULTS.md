# `MALLABOR-a003` · *The Unlived Childhood & The Bell Atlas* (`1,099,776` Episodes)

* **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `mallabor-a003`
* **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
* **Behavioral Passing Gates:** `NONE` (see [NEGATIVE-RESULTS.md](NEGATIVE-RESULTS.md) first!)
* **Binary Target:** `C:\orraea-odin-target\mallabor-a003\mallabor_a003.exe` (`67.125 MiB` total `.bin` ledgers)
* **Total 16T Wall Time (Odin `-o:speed -microarch:native`, bounds checks ON):** **`3.986 s`** (`3,985,948,900 ns`, **`275,913` eps/s**)

## 1. Engineering & Custody Gate Matrix (`ML3-G0`–`ML3-G4`)

| Gate | Status | Verified Result |
| --- | --- | --- |
| **`ML3-G0` Hygiene & Custody** | **PASS** | `float=0 do=0 bright=0 sigma=0 ocellus=0`, `warm_alloc=0`, `leaks=0`, `bad_frees=0`, `mother_ok=1,099,776/1,099,776` (`e1adacbf...`), `8/8` frozen predecessor manifests untouched pre/post (`10/10, 9/9, 15/15, 8/8, 8/8, 45/45, 6/6, 17/17`, `bad=0`) |
| **`ML3-G1` Thread & Dual-Pass Determinism** | **PASS** | `SPOT_1T_16T_OK=true` (`b0..b4=512ea`, `b5=49,152` full, `b6=18,432` full); `RUN-01 == RUN-02` SHA-256 bit-exact across all `7` `.bin` ledgers (`70,385,664 B`) and all `9` summary files (`16/16` match) |
| **`ML3-G2` Clean-Room Python Oracle** | **PASS** | `verify_b0_parity.py` (`python -I -B`, `Pool(16)`): **`0 / 32,768` mismatches** (`Seeker=0, Uni=0, Fang=0, Victy=0`, `20.295 s`); `verify_ml3.py`: `pass=True`, `b1_mm=0`, `b2_mm=0`, `prism_bad=0`, `gini_mm=0`, `x8_iso_bad=0`, `mother_bad=0`, `b4_posthoc_crossing=0/1550` |
| **`ML3-G3` Audit & Exemplars** | **PASS** | `RESULTS.md`, `NEGATIVE-RESULTS.md`, `DISCOVERY-LEDGER.md`, `SOURCE-ATTRIBUTION.md`, `ML3-TIMING-SIDECAR.json`, `EXEMPLAR-TRACES-32.json` (`32` tick-by-tick traces incl. `Tyrant_Jester`, `Silenced_Court`, `Poisoned_K_Trap`, and `X8`) |
| **`ML3-G4` Cold-H & R02 Seal** | **PASS** | `Cold-H 0x00020500` roundtrip `H=0, 1, 32` (`reopen_bytes=0, sha_checks=0, handles=0`, `digest=c09e55a5...`), tamper caught on all 3, byte-flip refused (`exit=4`); manifests & R02 seal verified (see receipt) |

## 2. Per-Block Binary Ledger Digests (`RUN-01 == RUN-02`, `64 B` `#align(64)`)

| Block | Episodes | Elapsed (ms) | Bytes | SHA-256 |
| --- | ---: | ---: | ---: | --- |
| `ml3_b0.bin` | `32,768` | `69.10` | `2,097,152` | `443f7bfab14da8ce4b289176d0ee45b110554ea76df1adb31260ca2382ecbe49` |
| `ml3_b1.bin` | `393,216` | `1,649.41` | `25,165,824` | `ae1f62b0c4690703347a8c423ad33c9e43627c87c23515468bb9a64a94773c31` |
| `ml3_b2.bin` | `524,288` | `1,768.64` | `33,554,432` | `f05dc2ab731a5fec747c6b8bb2d0f12b0819f2629f677337d06445b42fed2206` |
| `ml3_b3.bin` | `32,768` | `125.40` | `2,097,152` | `45f275a93be8b51a9b16c32cfb1bc1d0112bba08b65440337102aec60ecf56bc` |
| `ml3_b4.bin` | `49,152` | `187.69` | `3,145,728` | `cd82a9aa7a9998d37e317870e2bb7a3cefb092cff97e3bdc295c6a84b0f3398e` |
| `ml3_b5.bin` | `49,152` | `47.47` | `3,145,728` | `c53181676578cdf2f3b995c860c9fc9963a7a5a74fb8f804be12880b96fd7f63` |
| `ml3_b6.bin` | `18,432` | `18.31` | `1,179,648` | `e7b5a2d224c41e53f7242b8b2e381908c6e644ed0cdfcafecea0f5071df74506` |
| **Total** | **`1,099,776`** | **`3,985.95`** | **`70,385,664`** | `mother_ok = 1,099,776 / 1,099,776` |

## 3. Headline Findings (Detailed Tables in JSON/CSV Siblings)

* **B0 Dual-Lineage Parity (`B0-SUMMARY.json`, `B0-PY-ODIN-PARITY.json`):** `Seeker↔Uni` E0 `1,024/1,024`, E1 `7,168/7,168`; `Fang↔Victy` E0 `1,024/1,024`, E1 `7,168/7,168`; `frozen-python/` vs Odin `0 / 32,768` mismatches.
* **B1 Unlived Childhood (`B1-MOBIUS-TENSORS.json`):** Exact integer Möbius tensors match Python `0` mismatches. $\Delta_P$ reverses sign cleanly between `ESH/EHS/SEH` (hurts: `+93,716` cost / `-96` exits on `Poisoned_K_Trap`) and `HES/HSE` (helps: `-272,668` cost / `+469` exits). Non-zero $\mathcal{I}_4$ (`+29,481` cost on `Poisoned_K_Trap`); 7-daughter bounded subset misses `|I_3|+|I_4|` up to `264,089` cost / `392` exits.
* **B2 Exhaustive `4^8` Phase Atlas (`B2-KNOB-ATLAS-SUMMARY.json`):** `fertile_both = 0`, `good_only_fossils = 0`, `poisoned_only_cautious = 55,296`, `dead_zones = 10,240`; `Good_K` cost `p0..p100 = [756,756,844,866,879,891,894]`; `Poisoned_K` cost `p0..p100 = [884,884,992,1019,1031,1082,1083]`.
* **B3 `CASSANDRA` Bell Autopsy (`B3-BELL-AUTOPSY.json`):** `Ω1` cuts `Good_K_Garden` alarms `41,713 -> 30,608` (`-26.6%`) strictly via reduced `bells_raw` (`41,968 -> 30,824`), with `100%` bus/recv/alarm pass-through. Median-split incremental lift beyond `(T,R,C)` is only `0.0024..0.0136` bits (`B_alarm`) and `0.0000..0.0030` bits (`B_dedup`).
* **B4 `ANTIGONE` Contested Authority (`B4-ANTIGONE-SCORECARD.csv`):** `P5` beat `P2/P3/P4` on `Cassandra` (`561` exits, `1213.67` cost), while `P3/P2` beat `P5/P6` on `Good_K_Garden`, `False_Prophet`, and `Silenced_Court`. `P5` beat `P6` on `Tyrant_Jester` (`935` vs `900` exits, `592.51` vs `635.87` cost).
* **B5 Path Algebra + Read-Only `PRISM` (`B5-PATH-ALGEBRA.json`):** `prism_live_mutations = 0`, `prism_ro = true` on `49,152/49,152`; `512/512` seeds classified `.Genuine_Geometric_Phase`, `V_S(3) = 41.00` (Cold-H and LRU tied on uniform mask).
* **B6 Ecology (`X4/X5/X7`) & Isolated `X8` (`B6-ECOLOGY-X8.json`):** `baseline_solo_p2b` `2,012/3,584` (`Gini=222 ‰`) vs `shared_pitons` `355/3,584` (`+544,979` cost, `Gini=108 ‰`), `piton_thief` `373/3,584` (`1,535` steals), `online_exosoma_nonce` `356/3,584` (`1,532` spoofs caught). Isolated `X8`: `1,024/1,024` exits across all 4 variants, `groove_smooths` `-402` cost / `-200` revisits, `parity_flip` `289` vs `342` bells.
