# `attn-law-a001` — Complete Verification Results

**Standing:** `proposed` · Qualification: **`HOLD`** · Review: `ai_only_self_audit`  
**Elapsed:** `36,427 µs` (`run1`), `37,577 µs` (`run2`) · **Chain Root:** `6f94b269a45a44cd` (byte-exact snapshot match)

## Summary Scorecard

| Suite | Metric | Result | Control / Comparison |
| --- | --- | --- | --- |
| **AT3-T1** | Inhibitory silent credit | **`+480`** (`1.00×` cancel: `net=abs=4,080`) | Symmetric cap: **`0`** |
| **AT3-T1** | Excitatory dense monopolist (`87.5%`) / dense inhib FP (`93.75%`) | **Killed / Killed** (`0` FP silent) | Self-derived mask matches oracle |
| **AT3-T2A** | Unigram regime update / Bigram disambig / No-match | **`12 @ pos 6`** / **`11 @ pos 2`** / **`-1`** | Separate exact `sconv4_induction` & `sconv4_ngram` |
| **AT3-T2B** | Depth-4 nested brackets (`2×2` ablation) | `flat: 3/6`, `belnap: 6/6`, `depth: 6/6`, `both: 6/6` | Depth-6: **`7/7`**, Unbalanced: **`flagged`** |
| **AT3-T3** | Noisy 2-way (`64` seeds) / 3-way multi (`64` seeds) | **`64/64`** / **`64/64`** (`0` drift) | `0b011` temporal / `0b111` quarter-4 |
| **AT3-T3** | Oblique `x0+x1` (`64` seeds) / Pure noise (`64` seeds) | **`57/64`** `UNALIGNED` (`100%` in `E`) | Pure noise: **`0/64`** false gov, **`0/64`** false contest |
| **AT3-T4** | `512`-law `[L,G,L,G]` shortlist recall (`64` seeds) | `base`: `285/384` (`74.2%`) → **`+L1_norm`: `384/384` (`100.0%`)** | `eq7_mm = 0`, `overflow_guard = ST_REFUSED_OVERFLOW (5)` |
| **AT3-T4** | 300-tick stream (seed `20261224`) | Cryo **`282/300` (`94.00%`)**, **`12`** scans (`25.0×`), **`12/12`** glitch | Stateless: `277/300` (`92.33%`), `300` scans, `0/12` glitch |
| **AT3-T4** | **64-seed stream (`19,200` ticks)** | Cryo **`17,989/19,200` (`93.69%`)**, **`785`** scans (**`24.5×`**), **`768/768`** glitch, **`0`** drift | Stateless: `17,570/19,200` (`91.51%`), `19,200` scans, `0/768` glitch |
| **AT3-T4** | 3-tick burst glitch trade-off (`thaw=3`) | **`4/6`** survived (expected thaw on tick 3) | Honest boundary |
| **AT3-T5** | Equal-mass OV ablation (fixture / `64` seeds) | **`4` vs `200` (`50.0×`)** / **`328` vs `12,800` (`39.0×`)** | Belnap non-interference: `true`; full-veto refusal: `true` |
| **Cold-H** | `cbwa-v2` crystal seal & reconstitution | **`512` B**, `ok = true` (`19a2f37c…`) | Snapshot `--byte-flip` exit `4` |

## Chained 64-Byte Receipt Ledger (`AL_CHAIN_SEED = 0xA7741A0100000001`)

| Epoch | Organ | Status | Split | Result | Aux | Delta L1 | Resid L1 | Root |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | `SILENCE_CAP` | `0` | `0` | `480` | `3600` | `4080` | `0` | `12c13f1e462daca9` |
| 2 | `SCONV_INDUCTION` | `0` | `0` | `720908` | `458758` | `0` | `0` | `2104ecc4720fd96a` |
| 3 | `NESTED_BRACKETS` | `0` | `0` | `6` | `3` | `0` | `0` | `f46c4c72c99b7f7b` |
| 4 | `CONTESTED_AUDIT` | `2` | `4` | `7` | `3` | `128` | `0` | `e147fc8e98d47dfc` |
| 5 | `DOSA_512_SCREEN` | `0` | `0` | `6` | `0` | `0` | `0` | `83002c994a44c7ac` |
| 6 | `CRYO_STREAM` | `0` | `0` | `282` | `12` | `0` | `0` | `c43edf54c3c2b31a` |
| 7 | `BAND_POTENCY` | `0` | `0` | `200` | `4` | `0` | `0` | `550f873b57b72b36` |
| 8 | `CBWA_SEAL` | `0` | `0` | `512` | `1` | `0` | `0` | `6f94b269a45a44cd` |
