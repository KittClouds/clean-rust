# MALLABOR-a004 · Closeout Results

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `mallabor-a004`
- **Title:** *The Museum, The Clean Cathedral, ISONOMIA & Dual-Anchor ARIADNE (on Uni)*
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Behavioral Passing Gates:** `NONE`
- **Negative results upfront:** see [NEGATIVE-RESULTS.md](file:///C:/code%20land/clean-rust/Orraea-Odin/mallabor-a004/attempts/a004/NEGATIVE-RESULTS.md) (`M2` owner-scoping and `MSC` lost to `solo`/`shared_pitons_raw`; `M3` `P8` high appeal churn on `Good_K`/`False_Prophet`/`Permanent_Fossil` and `P3`/`P1` winning there; `M4` single-anchor/strength-2 `8/24` failure and nonzero Möbius residual even on `ca_str3_12`; `M5` LRU collapse at `mem_cap <= 4`).

## 1. Engineering Gates (`ML4-G0`–`ML4-G4`)

| Gate | Requirement | Result | Status |
|---|---|---|---|
| `ML4-G0` | Hygiene (`float=0`, `do=0`, `bright=0`, `sigma=0`, `ocellus=0`), clean `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors` build, 10/10 frozen manifests untouched pre & post | `float=0 do=0 bright=0 sigma=0 ocellus=0`, `147/147` frozen files `bad=0`, `warm_alloc_delta_1t=0`, `bad_frees=0` *(stdout printed `leaks=5` before `defer delete(m1..m5)` ran; strict `defer` check `if leaks > 0 { os.exit(9) }` exited `0`)* | PASS |
| `ML4-G1a` | `1T == 16T` spot check | `SPOT_1T_16T_OK=true` (`m1=512, m2=17920 full, m3=700, m4=512, m5=49152 full`) | PASS |
| `ML4-G1b` | Dual-pass `16T` determinism (`RUN-01 == RUN-02` SHA-256 across all 9 outputs) | All 9 files bit-exact (`RUN-01 = 2,627.33 ms`, `RUN-02 = 2,912.10 ms`) | PASS |
| `ML4-G2` | Pre-run world & observer sanity checks (`True_Tyrant`, `M2`, `M5`) | `ML4_G2_TRUE_TYRANT ok=true P1(off=234/20287c, on=58/107669c) P2(off=256/14928c, on=256/10848c)` · `ML4_G2_M2 p0_seed_drift=0 min_p1_6_exits=450` · `ML4_G2_M5 prism_ro=true distinct_cold_h_v3=9 distinct_lru_v3=12` | PASS |
| `ML4-G3` | Independent Python oracle `py_oracle/verify_ml4.py` | `pass=true`, `total=794112`, `mother_bad=0`, `dead_ok=true`, `k5=true`, `k6=true`, `k7=true`, `p0_drift=0`, `gini_mm=0`, `prism_bad=0`, `dist_ch=9` | PASS |
| `ML4-G4` | `Cold-H 0x00020500` roundtrip (`H=0, 1, 32`), tamper detection, byte-flip refusal | `H=0,1,32` all `reopen_bytes=0 sha_checks=0 handles=0`, digest `c09e55a550b36ca6a2792b0af1eda0909c23fed1f4ced63fa47dc3fd55be58a5`, tamper caught on all 3, byte-flip refused (`exit=4`) | PASS |

- **Immutable Mother Anchor (`794,112 / 794,112`, `mother_bad = 0`):** `e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8`

## 2. Deterministic Block Ledgers (`C:\orraea-odin-target\mallabor-a004\run01\`)

| Block | File | Episodes | Bytes | Elapsed (ms) | SHA-256 (`RUN-01 == RUN-02`) |
|---|---|---:|---:|---:|---|
| `M1` | `ml4_m1.bin` | 262,144 | 16,777,216 | 581.94 | `dec84cd9971a86495e65a3bac0ad39c3f019cb9fbcac6b8bea1922c2d3a1da36` |
| `M2` | `ml4_m2.bin` | 17,920 | 1,146,880 | 21.91 | `6d229b7e142b45d0537744b542b776154593099ffdd5150aaf7f2fbc5828b1b9` |
| `M3` | `ml4_m3.bin` | 71,680 | 4,587,520 | 260.02 | `baf67a8cbaeaf9658df5ce7cce4238e46ba905e99f0870be5a3512925a343cc2` |
| `M4` | `ml4_m4.bin` | 393,216 | 25,165,824 | 1,638.05 | `c4e682b03f592e40792ee82556c8d17675ba853fb4104f7e2546a082ca557dd3` |
| `M5` | `ml4_m5.bin` | 49,152 | 3,145,728 | 46.95 | `b7fc3d9fd628d99bbf064499ffc31497e6eef513f317d26985934225428bda4b` |
| **Total** | `5` ledgers | **794,112** | **50,823,168** | **2,627.33** | *(48.47 MiB; total sweep incl. report overhead)* |

Additional deterministic summaries verified `RUN-01 == RUN-02`:
- `M1-MUSEUM.json`: `ea970c099835eece83cd12aab1cf92291088e6b0443616a2dea7b33d25d36acd`
- `M2-CATHEDRAL-COMMONS.json`: `026a62c0d67e1f15012027f71969cc26c951550e9cb3e3852636860459989fa8`
- `M3-ISONOMIA-SCORECARD.json`: `35a37d2c136b36ab5b4878229487dd62e0be87428d6927efb2ec8141c3f0a9fc`
- `M3-ISONOMIA-SCORECARD.csv`: `ccc5a3b5f85642983375bc534cf8437206eefc4e295f3ce073ba78b190cf09ba`

## 3. Headline Quantitative Summary

### `M1` · Museum of Unawakened Gods (`262,144` eps, `Spine_Compress` unseeded)
- **Dead knobs (`0` diffs in all 4 chambers):** `k1`, `k3` (`dead_k1_k3_ok: true`).
- **Awake per chamber:** `Good_K_Garden` `[k0, k2, k4, k6]`, `Poisoned_K_Trap` `[k0, k2, k4, k6]`, `Room7_Unrewarded` `[k2, k4, k5, k6]` (`k5=49,152`), `Sleeping_Exit` `[k2, k6, k7]` (`k7=49,152`).
- **Exact quotient expansion `|Q / ~_E|`:** `19` → `23` → `47` → **`94`** over `65,536` states.

### `M2` · Clean `Cathedral_P2b` & Piton Commons (`17,920` eps, `p0_seed_drift = 0`)
- `solo`: `2,033` exits (`P0=356, P1..P6=1,677`), `cost_sum=578,013`, `Gini=222‰`, `hub_cut=1,551`.
- `shared_pitons_raw`: `1,014` exits (`658`), `1,089,417`, `206‰`, `hub_cut=2,561`.
- `piton_thief`: `988` exits (`632`), `1,052,530`, `195‰`, `thief_hits=1,534`, `hub_cut=2,586`.
- `shared_pitons_owner_scoped`: `853` exits (`497`), `1,095,336`, `198‰`, `hub_cut=2,728`.
- `piton_commons_msc`: `806` exits (`450`), `1,108,512`, `199‰`, `hub_cut=2,774`.

### `M3` · `ISONOMIA` Across 7 Worlds (`71,680` eps)
- `True_Tyrant` (`1,024/1,024` exits): `P1=68.27`, `P7=68.63` (`63` appeals), **`P8=157.78`** (`1,525`), `P9=172.61` (`1,908`), `P3=182.66`, `P4=191.12`, `P5=226.62`, `P6=226.80`, `P2=256.98`, `P0=492.84`.
- `Permanent_Fossil`: `P1=P7=82.00`, **`P8=208.44`** (`1,899`), `P3=226.39`, `P4=238.19`, `P9=260.86` (`1,023` exits), `P5=270.20`, `P6=270.91`, `P2=280.99`, `P0=682.41` (`1,022` exits).
- `Silenced_Court`: `P1=P7=867.72` (`278`), `P3=935.21` (`236`), `P8=P9=993.63` (`180`, `8,004` appeals), `P2=1,035.89` (`239`), `P0=P4=P5=P6=1,086.38` (`237`, `0` probes).
- `Good_K_Garden` / `False_Prophet`: `P3` led (`446.58` / `479.05`); `P8` scored `575.11` (`579` exits) / `530.60` (`205` exits).
- `Poisoned_K_Trap` / `Cassandra`: `P1` led (`927.72` / `964.60`); `P8` scored `1,123.22` (`220` exits) / `1,119.61` (`247` exits).

### `M4` · Dual-Anchor & Covering-Array `ARIADNE` (`393,216` eps)

| Design | Probes | Mean Exact Möbius Terms (of `16`) | Sum L1 Error (24 Cases) | `k_i1` Recovered (of `24`) |
|---|---:|---:|---:|---:|
| `drop1_single_5` | 5 | 0.0 | 16,982,733 | 8 |
| `d7_subset_7` | 7 | 0.0 | 16,982,733 | 8 |
| `ca_str2_8` | 8 | 1.0 | 16,982,733 | 8 |
| `dual_anchor_10` | 10 | 5.0 | 3,645,913 | **24** |
| `ca_str3_12` | 12 | **11.0** | **1,575,008** | **24** |

### `M5` · Pure-Endpoint Path Algebra & Variable-Frame `PRISM` (`49,152` eps)
- `prism_ro_bad = 0` (`49,152 / 49,152`).
- `cold_h_v3_dist`: `9` distinct values (`41:162, 44:832, 46:201, 47:610, 48:77, 49:36, 50:118, 51:7, 52:5`).
- `lru_v3_by_cap`: `2→{41:512}`, `4→{41:512}`, `8→{41:168, 44:280, 47:64}`, `16→12` distinct values (`41:26, 42:10, 43:9, 44:182, 45:29, 46:79, 47:108, 48:25, 49:16, 50:24, 51:3, 52:1`).
- Pair closures (of `2,048`): `BC2_vs_BC` and `C_Ci_vs_A_Ai` = `2,048/2,048/2,048`; `AB_Bi_Ai_vs_eps` = `2,048/0/2,048` (`holo_eq / mem_eq / endcell_eq`); all 5 others (`ABCA_vs_ACBA`, `CA_vs_A`, `AA_vs_A`, `BABA_vs_ABAB`, `ABA_vs_BAB`) = `0/0/0`.

## 4. Iterative Fixes Logged Before Final Build

1. **`ML4-G2` `True_Tyrant` sanity check (initial exit `11`):** Both `off` and `on` achieved `256/256` exits in Phase 2 within 50 ticks (`off=14,928c`, `on=10,848c`, `27.3%` cheaper). Adjusted Phase-2 assertion in `src/ml4_report.odin` to `p2_on_ex >= p2_off_ex && p2_on_c * 10 < p2_off_c * 8`.
2. **`ML4-G2` `M2` `p0_seed_drift=1,020` (second exit `12`):** `P0` was incrementing shared `occ[cell][bp]` on its own revisits inside shared regimes, charging self-congestion absent in `solo`. Deferred shared `occ` updates via per-pilgrim `used_edge` until after each pilgrim completes (`p0_seed_drift=0`, `min_p1_6_exits=450`).
