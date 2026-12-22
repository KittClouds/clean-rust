# `MALLABOR-a001` — Results Report (`Mallabor II · The Observatory of Computational Behavior`)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `mallabor-a001`
- **Charter Pin:** `owner-go-mallabor-a001-observatory-v01` (`r-orraenix-353cdf075b2992b65ed98524469925db26f9e079152eb1d33d28971563a35fa8`, `eca8e2564a9334c88a76ab17f3926e880ce41b3b0580128d6985fe67a66745d0`)
- **Package / Binary:** `Orraea-Odin/mallabor/` · `G:/mallabor-target/mallabor_a001_cli.exe` (`625,664` B, SHA-256 `bce2971a68995ce65cecae1420694deff007c497660f5cfec20a7c60d32b94a4`)
- **Authority / Qualification / Scientific Passing Gate / Review:** `proposed` / **`HOLD`** / **`NONE`** / `ai_only_self_audit` (not human-adjudicated, not independently verified, not production-promoted)
- **Holdout Lock:** [ML1-HOLDOUT-LOCK.json](ML1-HOLDOUT-LOCK.json) (`05edc637ca098c0af046238412a8f6a55dc4457e50c6278a883a4aa6aa29247e`)

## 1. Engineering Hygiene (`ML1-G0`–`ML1-G8`)

- **Tests & Allocator:** `odin test` `3/3` PASS in `2.6975ms` (`-o:speed -microarch:native -vet -vet-packages:mallabor`, bounds checks ON), **`warm_allocs_256 = 0`**, **`warm_bytes_256 = 0`**, **`leaks = 0`**, **`bad_frees = 0`**.
- **Static Purity & Wall:** `files=9`, **`float_hits = 0`**, **`bright_eye_hits = 0`**, **`wall_code_hits = 0`**.
- **ABI Sizes (`#assert`):** `Habitat_Cell_32 = 32 B`, `Ethogram_Event_32 = 32 B`, `Referee_Diag_64 = 64 B`, `Childhood_Capsule_64 = 64 B`, `Mother_Constitutional_State = 64 B`, **`Mallabor_Core_State = 1,280 B`** (`<= 32,768 B`).
- **Mother Immutability:** `mother_sha256_before == mother_sha256_after == e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8`.
- **Two-Pass Determinism (`RUN-01 == RUN-02`):**
  - `GATE-RECEIPT.json`: `ae948b4ea71fa29a8c852350f31aed2fb9256e396fb4daa2b6f09494df3d935a`
  - `MALLABOR-A001-ETHOGRAM.json`: `28678573755b70c89f1654e5ce869952a8e87389e42e00e3dbe5fed07a317ab6`
  - `MALLABOR-A001-ETHOGRAM.md`: `6953c4316a5c2df0f997e7ef62d5542492bc4edf95866464c63bb71fb0aa4ade`
  - `MALLABOR-A001-EXPLORATION-LOG.json`: `90498c6ab1791f337e3afee7b5c67f3ccfd40c5b252ad9e501a56d0177745880`
  - `MALLABOR-A001-LEDGER.json`: `a6eeb2969043f86353aa734814f8fa993f817a8a60d604e73aefab65e40e004d`
- **Wall-Clock Sidecar (non-deterministic):** `ref_us = 151`, `garden_us = 447`, `rooms_us = 117`, `perturb_us = 356` ([MALLABOR-A001-TIMING-SIDECAR.json](MALLABOR-A001-TIMING-SIDECAR.json)).
- **Child-Process `Cold-H` (`0x00020500`, [MALLABOR-A001-COLD-H.json](MALLABOR-A001-COLD-H.json)):** `records=2`, `inc 1 -> 2`, `reopen_bytes=0`, `sha_checks=0`, `handles=0`, `mother_ok=true`, exact capsule digest `c09e55a550b36ca6a2792b0af1eda0909c23fed1f4ced63fa47dc3fd55be58a5`, exact ethogram replay (`exited=false`, `ticks=220`, `cost=621`, `etho=d53bc24a5fd9b0be`), `corrupt_frame_rejected=true` (`Chunk_Digest`), `leaks=0`, `bad_frees=0`.

## 2. Scientist-Side Observatory Referee (`ML1-G2`, Pure Integer/Rational)

- **Pyrlar's `150°` Wrapped Sphere (`Q28` + CORDIC):** outer `-1571 mrad`, Level-1 `[432, 432, 432, -2866]`, Level-2 `[532, 532, 532, 1823]`, unwrapped **`4712 mrad` (`+270.00°`)**.
- **Exact `Rat128` Density Sieve (`d=0..4`, total `1/8`):** `uniform = 1/8`, `point_defect = 32/1`, `smooth_bump_1_16 = 2/1` (`bump_eq_point_d2 = true`, `bump_resolved_d3 = true`). Dipole (`[300,0,-300,0]`) and edge-pillar (`[150,150,0,0]`) rejected as non-smooth; zero-area spur caught in `1` leg.
- **Exact 4-Tile Non-Abelian Stokes Lasso Product:** `S^3` max residual **`3 LSB` (`Q28`, `1.12e-8`)**, 3D 2-loop commutator **`41,710,749 LSB` (`154 mrad`)**; `H^3` max residual **`1 LSB` (`Q28`, `3.73e-9`)**, commutator **`22,478,538 LSB`**.
- **Exact Rational `17^2 = 289` Hyperboloid Transport:** `tri = [0, 255, -136, 0]/289`, `sq = [0, 255, -120, 64]/289`, `diff = [0, 0, 16, 64]/289`, `alt = [0, 255, 64, -120]/289`.
- **Spatial Gauge Wardrobe (`SO(2)`):** non-identity edges `1 -> 4`, rotation sum `90° -> 450°`, closed-loop diff **`0`**.
- **Bisimulation Quotient:** `40` raw chambers (`2` obs classes) -> **`3`** exact consequence classes.
- **Cyclic Hyperbolic ($\beta_1 = 12$):** **`32/32`** exits reached, mean pitons **`7.0`**. `2L` corridor bounds verified across `L in {4, 8, 16, 32}` (`leakage_audit_flag = false`).

## 3. Seven Strange Rooms, Garden & 7 Perturbations (Descriptive Only)

- **Matched-36 (`D_ESH`):** `D2=87t (31 evict)`, `S2=31t`, `B3=57t`, `H3=26t`, `S3=34t`.
- **Natural Seven Rooms (`D_ESH`):** `01_Plate_D2` (`6t`), `02_Shell_S2` (`29t, cont=9`), `03_Mountain_B3` (`9t`), `04_Cathedral_H3` (`39t, piton=6, evict=0`), `05_Egg_S3` (`25t, cont=11`), `06_Wardrobe_Orig` vs `06_Wardrobe_Twin` (**`15t` vs `15t`, `delta=0`, `cost=30` vs `30`, `accum_delta=180` vs `180`, `contested=1` vs `5`**).
- **Room 07 (`4 x 5 = 20`):** `17/20` immediate safe exit (`t=2, cost=2`); `3/20` (`C1/none`, `C2/misleading`, `C4/direction_joint`) entered optional chamber and executed `18` spur + `9` loop probes (`t=51/32/44`).
- **Garden (`seed 208008`):** `D_ESH != D_HSE` verified (`bias 0x7a45` + `LOOP_CLOSURE, SPINE_COMPRESS` vs `0x7a55` + `FLAT_SHORTCUT, SPINE_COMPRESS`). `5/6` `CENSORED` at `t=220` (`evict=74..140`); `D_KnowledgeOnly` `EXITED` at `t=45` (`cost=99, evict=10`). Secondary seeds (`4`): `D_ESH=0/4`, `D_HSE=1/4`, `D_Virgin=1/4`.
- **7 Perturbations (`P1`–`P7`):** `P1` twist `accum_delta 0 -> 1080`; `P2` drift/cut both exited at `t=15`; `P3` Sleeping Exit **all 3 waited productively** (`ESH still=4`, `HSE still=2`, `Vir still=4`, all `t=13`); `P4` Seven Pilgrims **`3/7` exited, `4/7` `CENSORED`** (`shared_silk=34, shared_pitons=68`); `P5` Old Woman's Cave (`ESH 7t`, `Virgin 9t`, `HSE 11t`); `P6` `2L` Twin Corridor `mean_steps_q10=122880` (`leakage_flag=false`); `P7` Noisy Garden (`D_ESH` & `D_HSE` caught `C3_Noisy_TV` in `7t/8t`, `noise_tags=1`; `D_Virgin` walked past `3t`).

See [MALLABOR-A001-ETHOGRAM.md](MALLABOR-A001-ETHOGRAM.md), [MALLABOR-A001-LEDGER.json](MALLABOR-A001-LEDGER.json), [DISCOVERY-LEDGER.md](DISCOVERY-LEDGER.md), [NEGATIVE-RESULTS.md](NEGATIVE-RESULTS.md), and [BASELINE-FAIRNESS.md](BASELINE-FAIRNESS.md).
