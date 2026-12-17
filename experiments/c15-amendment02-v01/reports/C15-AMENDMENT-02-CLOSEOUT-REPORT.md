# Operation Looking Glass · Commission 15 Amendment 02 Closeout Report

- **Campaign:** `LG-C01` · **Volume IV · Chapter XXVIII · Part VI**
- **Owner GO Pin:** `looking-glass-c01-c15-owner-go-amendment-02-maeris-15a-v04-and-15b-rs-v01` (`r-orraenix-06ec2fb10fa6adb7499328ff59d79f220a82c9a1e6a0b1a8fa33e31fc98eb1f6`)
- **Qualification:** **`HOLD`** (`15B-omega`, `15C`–`15E`, Phase II BCA, and `scientific_qualification` remain `STRICT HOLD`)

## 1. Gate 0 · `15-Ledger-Reconcile` (`GATE0_GREEN`)
- Reconciled pre-amendment C15 upper-bound CPU across `15A-v02` (`15.78125 s`), `15A-v03-a001` (`0.34375 s`), `15A-v03-a002` (`6.15625 s`), `15B-ext-eval-a001` main guard (`350.0 s` conservative bound), and continuation (`13.0 s`) = **`385.28125 s` (`0.107023 CPU-h`)**.
- On top of `LG-C01` `a001`–`a082` (`2.431721 h`), cumulative spend before Amendment 02 was `2.538744 h` (`1.461256 h` reserve; **`0.381903 h` unprotected headroom** above `1.079353 h` floor, clearing `0.105 h`).
- Output: [C15-RESOURCE-LEDGER-RECONCILED-V01.json](file:///c:/code%20land/clean-rust/experiments/c15-amendment02-v01/results/C15-RESOURCE-LEDGER-RECONCILED-V01.json) (`2.7812 s` CPU).

## 2. Track A · `15A-v04` (`Omega Book v04`, `PASS_15A_V04_PRESEAL`)
- **Read-only diagnosis of `v03`'s `55` runs `>= 16` words:** `54/55` runs had `max_df >= 3` (`8/55` had `>= 100` words, led by `210`-word IETF Trust boilerplate shared across `12` RFCs).
- **Blind pre-split $G_{16}$ clustering ([build_omega_book_v04.py](file:///c:/code%20land/clean-rust/experiments/omega-book-v04/scripts/build_omega_book_v04.py)):** grouped `31` families into `28` $G_{16}$ components (`0` quarantined; `14` dev / `14` confirm components; `48` dev / `52` confirm items) on pass one with zero reshuffling.
- **Independent verification:** `0` family crossings, `0` $G_{16}$ crossings, `0` duplicate documents, **`0` shared cross-split $8..16$-grams** (`cross8 = 0`, `0.0%`), dev `LexicalStore8MiB` **`4,078,769 B <= 8 MiB`**, `3.0781 s` CPU (`0.734 s` diag). Note: `physical_science` (`5`) and `historical_literary` (`2`) landed wholly in `confirm` under the blind component hash.
- Receipt: [15A-V04-PRESEAL-RECEIPT-V01.json](file:///c:/code%20land/clean-rust/experiments/omega-book-v04/run-15a-v04-a001/15A-V04-PRESEAL-RECEIPT-V01.json).

## 3. Track B · `15B-rs` (`arc_hybrid_rs` & Dual-Mode Grading)
- **Surgical Rust (`190` non-blank LOC):** [lib.rs](file:///c:/code%20land/clean-rust/experiments/c15-amendment02-v01/arc_hybrid_rs/src/lib.rs) (`161,280 B` release DLL). Preserved failed collision-prone draft; open-addressed 64-bit tagged version passed exact parity on both `P50` (`3,546/3,546` training steps, `50/50` arcs/robust sets) and `P300` (`21,579/21,579` training steps, `50/50` arcs/robust sets, `max_abs_margin_diff = 1.82e-12`).
- **10-epoch UD fit (`23,230` projective EWT+GUM trees):** `126.766 s` total CPU (`8.36–9.67 s/epoch`, mistakes `85,491 -> 23,887`).
  - **Gold-Tree Membrane:** `100%` complete (`2001/2001` EWT dev, `1575/1575` GUM dev, `2077/2077` EWT test, `1464/1464` GUM test); `UAS/LAS` = `0.6649/0.6382` (EWT dev), `0.6400/0.6112` (GUM dev), `0.6573/0.6296` (EWT test), `0.6373/0.6117` (GUM test). Quantized `i32` (`2^16`) dev matched `f64` to 4 decimals.
  - **Raw-Text End-to-End (lexical-majority UPOS):** exact token alignment `1523/2001` EWT dev / `1359/1575` GUM dev; whole-dev conservative lower bounds `UAS/LAS` = `0.4518/0.4077` (EWT) and `0.4867/0.4401` (GUM).
  - **A1/A2/B LIFO-vs-Polychrony Cage (repaired fixture):** `10,000/10,000` exact (`95%` CP `[0.99963, 1.0]`, `3/n = 0.0003`) across `A1`, `A2`, and `B`.
  - **External Benchmarks:** FraCaS `9/14` (`0.6429` on `7.61%` coverage); MED `76/79` (`0.9620` on `6.58%` coverage; `0/2` downward-monotone); WSC273 `5/10` (`3.66%` decisive); SyntaxGym `3,304/3,304` (`3/n = 0.000908`) & Marvin–Linzen `3,000/3,000` (`3/n = 0.001`) structural parse coverage only; `SuffixFST` morphology `0.4243` EWT / `0.4153` GUM; Luz's 10-seam gauntlet `UNAVAILABLE_LOCALLY_NOT_TRANSFERRED`.
- Full failure & limitation ledger: [15B-RS-NEGATIVE-RESULTS.md](file:///c:/code%20land/clean-rust/experiments/c15-amendment02-v01/reports/15B-RS-NEGATIVE-RESULTS.md) and [15B-RS-RESULTS-A001.json](file:///c:/code%20land/clean-rust/experiments/c15-amendment02-v01/results/15B-RS-RESULTS-A001.json).

## 4. Custody & Final Resource Verification
- **Custody Check ([C15-AMENDMENT-02-FINAL-LEDGER-V01.json](file:///c:/code%20land/clean-rust/experiments/c15-amendment02-v01/results/C15-AMENDMENT-02-FINAL-LEDGER-V01.json)):** **`2,674/2,674`** baseline immutable files verified byte-identical (`all_immutable_preserved: true`).
- **Amendment 02 Total CPU:** **`184.4062 s` (`0.051224 CPU-h <= 0.110 CPU-h` cap)** | **Cumulative `LG-C01`:** `2.589968 / 4.000000 CPU-h` | **Reserve:** **`1.410032 CPU-h >> 1.079353 CPU-h`** floor.
- **Peak RSS Observed:** `591,937,536 B` (`~0.551 GiB <= 2.0 GiB`).
