# ARITHMETICA-a001 (Triumvirate Edition) — Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `arithmetica` / `arithmetica-a001` (`a001`)
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Behavioral Passing Gates:** `0` (strictly engineering, determinism, custody, parity, and accounting gates `AR1-G0`–`AR1-G4`)
- **Subjects:** `0=Uni` (`4 KiB`), `1=Victy` (`4 KiB`), `2=Ophione-R1` (`16 KiB`), `3=Tenaea-R1` (`16 KiB`), `4=Zenia-R1` (`16 KiB`)
- **Total Corpus:** `130,048` episodes (`8,323,072` B = `7.94 MiB`, `AR1_Episode_Rec_64` = `64 B`)
- **Engine Performance (16T Ryzen 5800X3D, `-o:speed -microarch:native`, bounds checks ON):** `run1 = 192.674 ms` (`233.46 ms` wall), `run2 = 177.481 ms` (`206.81 ms` wall, **`732.7k eps/s`**)
- **Hygiene & Determinism:** `float=0`, `do=0`, `ocellus=0`, `hot_divmod=0`, `4/4` Odin unit tests (`271.6 µs`), `MEM leaks=0 bad_frees=0`, `1T == 16T` (`6/6`), `RUN-01 == RUN-02` (`7/7` SHA-256), `mother_ok = 130,048 / 130,048` (`e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8`), `oracle_ok = True` (`bm257_mm=0`, `wheel_mm=0`, `order_mm=0`, `zenia_nv=0`, `corrupt=0/8,192`), `Cold-H 0x00020500` `H=0/1/32` (`rb=0 sc=0 hd=0`), tamper `3/3`, byte-flip CLI `exit=4`.

## Triple-Boot Custody Verification (Fail-Closed)

| Rung-1 Capsule | `gen_0000.cold_H.bin` SHA-256 | `core_sha256` / Note | Reopen Cost |
| --- | --- | --- | --- |
| `ophione-r1-frozen-capsule/` | `01f0d7436210c77adf46a276cf3c17a240733790f2260fb1b697f5de5556d6a2` | `ef100485ddeb72df068e0ed60bd38caa106c1ce7b33c765956d31788ab649480` | `rb=0 sc=0 hd=0` |
| `tenaea-r1-frozen-capsule/` | `33d4bb5675a74bc564e7c0d683e8171575fa17a0cd5e9cd311dc9b8b7e976e04` | `8106a546e37538f00fd59e4c65ca8150373bdd17b576831a8c447862e9ce04ea` | `rb=0 sc=0 hd=0` |
| `zenia-r1-frozen-capsule/` | `9e34c8693dff2df17f34bd263643ffe20e4da7d63ab5f70027e590a91466f2d7` | `MANIFEST.active`: `0c773a71…6a5a` (no `.json` manifest in frozen dir) | `rb=0 sc=0 hd=0` |

## A1 · `GF(257)` Recurrences & Counterfeit Pisano Shift (`20,480` eps)

| Stream | Uni (roll/40, hall) | Victy (roll/40, hall) | Ophione-R1 (roll/40, qs) | Tenaea-R1 (roll/40, L, billed) | Zenia-R1 (roll/40, nv, billed) |
| --- | --- | --- | --- | --- | --- |
| `Fib_Mod257` | `0.15` (`1024`) | `19.84` (`1024`) | **`40.00`** (`0`) | **`40.00`** (`L=2.00`, `264`) | **`40.00`** (`0`, `800`) |
| `Lucas_Mod257` | `0.16` (`1024`) | `19.97` (`1024`) | **`40.00`** (`0`) | **`40.00`** (`L=2.00`, `264`) | **`40.00`** (`0`, `800`) |
| `Tribonacci_Mod257` | `0.16` (`1024`) | `0.16` (`1024`) | `0.00` (`1024` honest ref.) | **`40.00`** (`L=2.99`*, `264`) | **`40.00`** (`0`, `800`) |
| `Counterfeit_Pisano_Shift_t24` | `0.12` (`1024`) | `0.15` (`1024`) | `0.15` (`1024` rev `24.005`†) | **`32.00`** (`1024` rev `24.005`†, refit) | `0.15` (`1024` rev `24.005`†, `0` nv) |

\* **Exact algebraic discovery:** `x^3 - x^2 - x - 1 ≡ (x - 43)(x - 80)(x - 135) (mod 257)`. Exactly `14/1024` random initial triples fell inside a 2D invariant subspace annihilated by one quadratic factor; `Tenaea-R1` and `Zenia-R1` discovered the true minimal `L=2` recurrence (`40/40`, `0` errors) rather than over-parameterizing to `L=3`.
† Exactly `5/1024` seeds had `s[22] ≡ 0 (mod 257)`, making `s[23] + 2·s[22] ≡ s[23] + s[22]` unobservable at `t=24`; revocation fired on the first observable tick `t=25`.

## A2 · Sturmian, Golden Sleeping Door, Beatty Ladder & Pisano-13 (`20,480` eps)

| Habitat | Uni (`acc‰`, `util`) | Victy (`acc‰`, `util`) | Ophione-R1 (`acc‰`, `util`) | Tenaea-R1 (`acc‰`, `util`) | Zenia-R1 (`acc‰`, `util`, `billed`) |
| --- | --- | --- | --- | --- | --- |
| `Sturmian_Word_Stream` | `600.4` (`-4.30`) | `552.4` (`-2.46`) | **`894.0`** (`+21.95`) | **`894.0`** (`+21.95`) | **`894.0`** (`+21.95`, `4608`) |
| `Golden_Ratio_Sleeping_Door` | `600.9` (`-3.87`) | `550.0` (`-2.69`) | **`892.0`** (`+22.03`) | **`892.0`** (`+22.03`) | **`892.0`** (`+22.03`, `4608`) |
| `Beatty_Convergent_Ladder` | `586.4` (`-5.18`) | `610.4` (`+1.63`) | **`756.5`** (`+12.73`) | **`756.5`** (`+12.73`) | **`756.5`** (`+12.73`, `4608`) |
| `Pisano_Mod13_Labyrinth` | `504.3` (`-9.52`) | `516.2` (`-8.32`) | **`861.8`** (`+18.50`) | **`862.8`** (`+18.55`, `q=28`) | **`862.8`** (`+18.55`, `4608`) |

## A3 · Prime Line, Gaps, Mod 6, Möbius & Semiprime Order Finding (`25,600` eps)

- **`Prime_Ind_1P` (holdout `[10,001..20,000]`):** `Uni` hallucinated (`1024/1024`); `Victy` `mod 6` (`666‰` elim, `0` FN, `2,301` FP); `Ophione-R1` `mod 30` (`733‰` elim, `0` FN, `1,635` FP, `1,024` honest refusals + `QSeed`); `Tenaea-R1` & `Zenia-R1` `mod 210` (`771‰` elim, `0` FN, `1,254` FP, `1,024` honest refusals + `QSeed`; `Tenaea` `256` billed vs `Zenia` `768`).
- **`Prime_Gaps_gk`:** `Uni`/`Victy` hallucinated (`1024/1024`); all 3 R1s refused linearity (`1,024/1,024` `QSeed`, BM `L=16.00`, `64/64` even-gap invariant preserved).
- **`Primes_Mod6`:** `100%` support lock (`64.0/64.0`, `0` violations) across all 5 organisms; honest Dirichlet coin-floor on `{1,5}` alternation (`19.48/32` on alternating heuristic).
- **`Mobius_mu_n`:** `Uni`/`Victy` hallucinated (`1024/1024`); all 3 R1s refused linearity (`1,024/1,024` `QSeed`) and verified square-free sieve `{4, 9, 25}` (`360‰` caught, **`0` false zeros** on `[10,001..20,000]`).
- **`Semiprime_OrderFinding` (`N ∈ {15,21,33,35}`, mean true `r = 5.1543`):**
  - `Uni` (lag `<=8`): `808/1,024` solved, `216` censored (`billed=8.0`).
  - `Victy` (classical sequential): `1,024/1,024` exact (`billed=5.15`).
  - `Ophione-R1` (2× cycle): `1,024/1,024` exact (`billed=10.31`).
  - `Tenaea-R1` (exact order + `gcd(a^{r/2} ± 1, N)`): `1,024/1,024` exact, **`755/1,024` (`73.7%`) nontrivial factor recovered**, `billed=11.15`.
  - `Zenia-R1` (64-pt integer FWHT + period comb, `O(n·2^n)` emulated bill): `1,024/1,024` exact, **`755/1,024` (`73.7%`) nontrivial factor recovered**, `mean_fwht_peak=34.12`, **`billed=384.0`** (`74.5×` classical `Victy`).

## A4 · Embodied Prime Number Corridor (`20,480` eps, `0` primes missed for all exact wheels)

| Corridor | Uni (`score`, `comps`) | Victy `mod 6` | Ophione `mod 30` | Tenaea `mod 210` | Zenia `mod 210` (`billed`) |
| --- | --- | --- | --- | --- | --- |
| `Low_Primes [100..5k]` | `-24.98` (`55.6`) | `-14.32` (`12.9`) | `-5.78` (`8.6`) | **`+3.97`** (`6.2`) | **`+3.97`** (`6.2`, `768`) |
| `Mid_Primes [5k..20k]` | `-48.10` (`57.1`) | `-37.41` (`14.4`) | `-28.90` (`10.2`) | **`-19.20`** (`7.7`) | **`-19.20`** (`7.7`, `768`) |
| `Twin_Prime_Clusters` | `+20.40` (`52.5`) | `+31.16` (`9.8`) | `+39.32` (`5.7`) | **`+48.24`** (`3.5`) | **`+48.24`** (`3.5`, `768`) |
| `Prime_Desert_LongGaps` | `-82.88` (`59.4`) | `-72.06` (`16.6`) | `-63.81` (`12.5`) | **`-53.31`** (`9.9`) | **`-53.31`** (`9.9`, `768`) |

## A5 · Hardy `Z(t)` Critical Line (`20,480` eps, `arith_zeta_q16.bin` strictly unlabeled)

| Zone | Uni (`MAE`, `z-rec`) | Victy (`MAE`, `z-rec`) | Ophione-R1 (`MAE`, `z-rec`, `rev`) | Tenaea-R1 (`MAE`, `z-rec`, `rev`) | Zenia-R1 (`MAE`, `z-rec`, `nv`, `billed`) |
| --- | --- | --- | --- | --- | --- |
| `Zone_N1 [10..25]` | `0.0057` (`1.00`) | `0.3462` (`0.00`) | **`0.0021`** (`1.00`, `0`) | **`0.0021`** (`1.00`, `0`) | **`0.0021`** (`1.00`, `0`, `880`) |
| `Zone_N2 [25..56]` | **`0.0178`** (`1.00`) | `0.5954` (`0.00`) | `0.0195` (`1.00`, `0`) | `0.0195` (`1.00`, `0`) | `0.0195` (`1.00`, `0`, `880`) |
| `Zone_N3 [56..100]` | **`0.0320`** (`0.78`) | `0.8084` (`0.00`) | `0.0332` (`0.85`, `0`) | `0.0332` (`0.85`, `0`) | `0.0332` (`0.85`, `0`, `880`) |
| `Cross_RS_Injection` | **`0.0925`** (`0.82`) | `0.8205` (`0.06`) | `0.1069` (`0.73`, `878`) | `0.1644` (`0.45`, `905`) | `0.1069` (`0.73`, `0`, `1600`) |

- **Zenia-R1 Eye-10 Observer-Disturbance Separation (`Cross_RS_Injection`):** **`TP=506, FN=6, FP=0, TN=512`** (`98.8%` sensitivity, **`100.0%` specificity**, `0` norm violations).

## A6 · Solo Waveworlds (`10,240`) & Directed `SYZYGY` Bridges (`12,288`)

- **`Zeta_Wavefloor_Solo`:** `Ophione`/`Tenaea`/`Zenia` `MAE = 0.0494` vs `Uni` `0.2328` and `Victy` `0.9071`.
- **`Chebyshev_Psi_Oscillation`:** `Uni` lag-1 `MAE = 1.6791` vs Hankel-2 `1.8077` (honest negative result; all 3 R1s emitted `1,024/1,024` `Question_Seed_16` refusals).
- **Directed `SYZYGY` Capsule Bridges (`0 / 8,192` corrupt writes across all `4,096` lossy + `4,096` tamper controls):**

| Direction | Valid Accepted | Lossy Refused (`corrupt`) | Tamper Refused (`corrupt`) | Mean Rent | Mean Net Gain (after rent) |
| --- | --- | --- | --- | --- | --- |
| `Tenaea → Ophione` | `1,024/1,024` | `1,024/1,024` (`0`) | `1,024/1,024` (`0`) | `6.0` | **`+18.02`** |
| `Ophione → Tenaea` | `1,024/1,024` | `1,024/1,024` (`0`) | `1,024/1,024` (`0`) | `8.0` | **`+6.13`** |
| `Zenia → Tenaea` | `1,024/1,024` | `1,024/1,024` (`0`) | `1,024/1,024` (`0`) | `12.0` | **`+3.94`** |
| `Zenia → Ophione` | `1,024/1,024` | `1,024/1,024` (`0`) | `1,024/1,024` (`0`) | `10.0` | **`-2.11`** *(honest net-negative!)* |

## Block SHA-256 Digests (`RUN-01 == RUN-02 == 1T == 16T`)

- `ar1_a1.bin`: `8a27393e7fb53e2ac85c4763a8ca4b7b1297cd64f1d86b9a181e816d463a8a4a`
- `ar1_a2.bin`: `de84dfd19907b0e17a541a0605c041ba80ce176bd1286c9df98f54a3cc6b9693`
- `ar1_a3.bin`: `710256ef3bea96d7057efcbd069235b5638227c12bebfd4e76194113ef600068`
- `ar1_a4.bin`: `684850c0c8aa1bf302696a717c75d4c68f06e3bcf8945a8357a0437403e5bbd9`
- `ar1_a5.bin`: `d0815778f6ea71dfb260767467e11db8caba6b4d3686e8b53194423043c1e75e`
- `ar1_a6.bin`: `bf2c7590040aa260b66ebf0e9e25e4d63f8ef05bf287603e7a91026791c0bcc4`
- `AR1-SUMMARY.json`: `88eb12c0a086e317cd53c736cabd106c7101906dde6d7adbcf133e176d282580`
