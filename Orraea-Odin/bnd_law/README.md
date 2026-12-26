# `bnd-law-a001` — Gen-2 Native Law-Domain Boundary Discovery

Standalone, zero-dependency, integer-only Odin library for law-domain boundary discovery, conservative domain partitioning ($P_{\Omega \setminus S}(L_A) + P_S(L_B) + E' \equiv P_\Omega(Y)$), 2-level conservative boundary trees, and Belnap margin abstention.

- **Status / Authority / Review:** `proposed` / **`HOLD`** / `ai_only_self_audit`
- **Source:** `C:\code land\clean-rust\Orraea-Odin\bnd_law\`
- **Target:** `C:\orraea-odin-target\bnd_law\` (`bnd_law_a001.exe`, `497,152` B, SHA-256 `564472be37066d1beb846f918137f0fb88a3119b41a81b35d15c01b189bffca8`)
- **Final Chain Root:** `da9825a0e359747a` (`12` chained 64-byte receipts; `run1 == run2` byte-exact JSON & snapshot)
- **Hygiene:** `0` floats, `0` `do`, `0` `/` or `%` inside `src/*.odin`, `0` leaks, `0` warm allocs across `10,000` hot calls
- **Tamper Defense:** `--byte-flip` exit `4` · `--tamper-sweep`: **`2,416 / 2,416` refused (`0` missed)** across body/digest flips, forged-digest chain flips, and truncated prefixes
- **Custody:** `16 / 16` read-only reference `.odin` files unchanged (`boundary`, `act_law`, `attn-law-a001`)

## Build & Verify

```powershell
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\bnd_law\build-bnd-law.ps1"
```

CLI modes: default (`--out=<dir>`), `--timing`, `--byte-flip`, `--tamper-sweep`, `--verify-snapshot=<path>`.

## Gates (`BD-G0..BD-G7`, ALL PASS)

| Gate | Scope | Measured Result |
| --- | --- | --- |
| `BD-G0` | Hygiene, ABI, `0` warm allocs, determinism | `0` float/`do`/div/mod, `64 B` receipt, `0` warm allocs, `json_byte_eq=true`, `snap_byte_eq=true` |
| `BD-G1` | 6 grammars (`B0..B5`), offset circle, cessation (`L_B=NULL`) | **`[0,0,0,0,0,0,0,0]`** `resid_L1`, `0` drift |
| `BD-G2` | Noisy `tau*=29` (`±40`) & oblique `2x0-x1>=3` (`±50`) | `tau=29` (`err=0`), `ob=(2,-1,3)`, `0` drift |
| `BD-G3` | Adaptive margin calibration (`±2` jitter) | `m_star=3`: hard `11` → **`0`** certified errors (`130` cert / `30` `BELNAP_CONTESTED`) |
| `BD-G4` | 2-level trees (3-way temporal, nested circle+oblique, 2D XOR) | **`0` / `0` / `0`** `resid_L1` (`XOR`: `888 → 0`), `0` drift |
| `BD-G5` | Closed-loop 16-law `ATTENTION → BOUNDARY` | `pair=[2,9]`, `bnd=[1,1,1,2,0]`, **`resid_L1=0`**, `0` drift |
| `BD-G6` | 30-seed audit + hash wall + `B5`-disabled circle | `0/10` global, `0/10` uniform, `0/10` `±60`; hash `leaf=true`; `nob5`: `B4` **`132/3,780` (`96.5%` cut)**, `0` drift |
| `BD-G7` | Oracle, tamper sweep, timing, manifest | `verify_bnd_law.py PASS`, `2,416/2,416` tamper refused |

## Native Timing (p50 / p95, `-o:speed -microarch:native`)

| Benchmark | p50 | p95 | Notes |
| --- | ---: | ---: | --- |
| `EVAL_BND_DIST` (×1000) | `900 ns` | `1,000 ns` | **`0.9 ns/op`** |
| `CALIBRATE_MARGIN` | `500 ns` | `500 ns` | `0.5 µs` |
| `DIFF_ADV_160` | `1,700 ns` | `1,700 ns` | `1.7 µs` |
| `DISCOVER_1LVL` | `701,900 ns` | `1,156,000 ns` | `0.70 ms` |
| `CLOSED_LOOP_16B` | `715,300 ns` | `1,178,800 ns` | `0.72 ms` |
| `DISCOVER_TREE_2L` | `34,405,700 ns` | `41,182,500 ns` | `34.4 ms` |

## Known Limits

- Cryptographic spatial hash partitions (`SplitMix64`) are honestly refused (`leaf=true`, `100%` conserved in `E`).
- With `B5_CIRCLE` disabled, curved circles approximate conservatively via `B4_DIAMOND` (`132/3,780` remaining residual, `0` drift).
- Timing ran on a normal desktop host (no isolated quiet-host CPU-load gate implemented; labeled accordingly).
- `ai_only_self_audit`, no human review; qualification remains **`HOLD`**.
