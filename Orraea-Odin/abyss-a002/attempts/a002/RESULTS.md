# `ABYSS-a002` — Results Report (`Amendment A01 · The Freedom to Discover`)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `abyss-a002`
- **Parent Charter:** `owner-go-abyss-a002-spider-who-knocked-v01` (`r-orraenix-f0b5161181b38629fcaa36d68b935ccdd8130713bbc7914e90278cb7cacc11c1`, `06548fd5…`)
- **Package / Binary:** `Orraea-Odin/abyss-a002/` · `G:/abyss-a002-target/abyss_a002_cli.exe` (`568,832` B, SHA-256 `1113f26f3942aede8f02507513c62108eea35c53896c00455e4954d045fc2b20`)
- **Authority / Qualification / Review:** `proposed` / **`HOLD`** / `ai_only_self_audit` (not human-adjudicated, not independently verified, not production-promoted)
- **Holdout Lock:** [AB2-HOLDOUT-LOCK.json](AB2-HOLDOUT-LOCK.json) (`1,860` B, SHA-256 `bba20aea4b5e5952c5a15a5c54a29a64dcab608e0244f8079ce99b7aa8ec41eb`)
- **ABI:** `Knock_Code_64 = 64 B`, `Hollow_Decoder_Tbl = 1,024 B`, `Interrogator_Plan_32 = 32 B`, `Sleeping_Neuron_Diag_32 = 32 B`, `Inheritance_Capsule_128 = 128 B`, **`Abyss_A002_Core = 2,496 B` (`<= 32,768 B`)**
- **Hygiene & Determinism:** `odin test` `3/3` in `1.1607ms` (bounds checks ON, `-o:speed -microarch:native -vet`), `0` leaks, `0` bad frees, `0` warm allocs / `0` bytes across `256` cycles, `files_scanned = 8`, **`float_hits = 0`**, **`bright_eye_hits = 0`**. Byte-identical dual-pass (`RUN-01 == RUN-02`):
  - `GATE-RECEIPT.json`: `2b736381b39a9ec5845d1ccd00507935467a2fcdbbc0e3a270fb34b9689e2829`
  - `ABYSS-A002-HILLCLIMB-LOG.json`: `0cb850c43aa5aa7b59be1248a1fd588b928a68fe111d5a65d12eadc597c0796c`
  - `HILLCLIMB-JOURNAL.jsonl`: `be20e6858b9eb856542c120d02b5f40fc4bccde576c95a4231cde1a8c654d8d7`
  - `GOLDEN-LEDGER.json`: `0602ec1929033517514a65d79bc4c6399c06341a7c5376ce655de7fd380e780c`
  - `PARETO-FRONTIER.json`: `695575f52890ea097bb89f4554993712df9afb2dfe29cfd6a80dc973e88c66e3`
  - `ABYSS-A002-BETS-LEDGER.json`: `e831f2b7b249c725bfaef035918fa94a9f8f7ec68029f0d6284e4bb69433df25`

---

## 1. Core Trials (`AB2-00`–`AB2-07`)

- **`AB2-00` (`The Archaeologist`, [HISTORICAL-ARTIFACT-INVENTORY.json](HISTORICAL-ARTIFACT-INVENTORY.json)):** `526` repo checkpoints (`LFM3`: `24` files incl. `experiments/ff-lfm3-00/model/model.safetensors`; `R-GCN`: `1` file `feas-graph-rgcn/model.pt`) + `127` external weights (incl. `LFM2.5-1.2B-Base`, `K2-Horizon-1B-BF16.gguf`). `FF-UB` and `GREENFIELD` are docs-only; `TP_BINDING` is unavailable (`691` blocked entries skipped). `AB2-05`/`AB2-06` use explicitly disclosed zero-float synthetic substitutes.
- **`AB2-01` & `AB2-02` (`Third Knock` & `Hollow Crown`):** Exact Plotkin bound `M <= 6` for `(5, 4, 3)`. All 4 ternary codes reproduced verbatim:
  - `Luz [4,2,3]_3`: `0/81` hollow, `72/72` 1-err, `216/216` 2-err silent wrong, `288/288` 3-err silent wrong, `54/54` 2-erasures.
  - `Vacated [4,2,3]_3`: `9/81` hollow, `24/192` 2-err `.Unknown`, `168/192` silent wrong, `48/48` 2-erasures.
  - `Paley-5`: `177/243` hollow, `60/60` 1-err, `240/240` 2-err `.Unknown`, `360/480` 3-err caught / **`120/480` silent wrong**, `60/60` 3-erasures.
  - `Linear [6,2,4]_3`: `612/729` hollow, `108/108` 1-err, `540/540` 2-err `.Unknown`, `1,296/1,440` 3-err caught / **`144/1,440` silent wrong**, `180/180` 3-erasures.
  - Model B `N=16, swap (3 <-> 11)`: uniform `+1` returned **`true` (silent false pass!)**; signed binary masks caught it in `4` rounds; bisection isolated `[3, 11]` in `26` fwd / `130` `W_touch` vs `16` naive. Curvature Q16: `ReLU = (0, 0)` vs `SiLU = (6,850, 9,369)`.
- **`AB2-03` (`The Interrogator`, 7 Controls):** `2_Fixed_Naive_624` (`12r/128wt/2 cliff`, negative control) vs `1_Direct_Individual` (`12r/12wt/0 cliff`), `3_Constraint_Aware_Eng` (`12r/12wt/0 cliff`), `4_Adaptive_Conv_Sel` (`8r/12wt/0 cliff`), **`5_Seeker_No_Jester` (`5r/12wt/0 cliff`, `493 synth_ops`, scalar `167`)**, `6_Seeker_With_Court` (`5r/12wt/0 cliff`, `153 synth_ops`, scalar `164`), `7_Bounded_Offline_Opt` (`5r/12wt`, scalar `162`).
- **`AB2-04` (`The Sleeping Neuron`, 5 States):** `3` certified inactive (`0` probes), `2` awakened (`2` probes), `1` unresolved shadowed (`x* = [+1]^10`), `1` functionally irrelevant demo. Balanced-sign manifold solver certifies unit `15` inactive (`u = -7,400 <= 0`) and wakes the mixed unbalanced neuron.
- **`AB2-05` & `AB2-06` (Controls & Foreign Anatomy):** Iso-marginals `hist_dist = 0` vs `I4_HomogM = 7,819,694,536,027,799,552`; iso-accuracy `out_dist = 0` vs `struct_dist = 4`. All 6 architectures mapped including failed `ReLU`/`SiLU`/`SwiGLU`/`INT8` transports.
- **`AB2-07` (Child-Process `Cold-H`, `0x00020500`):** `records=3`, `inc 1 -> 2`, `reopen_bytes=0`, `sha_checks=0`, `handles=0`, unseen foreign holdout `{1, 6, 14}` solved (`r=5, wt=12, cliff=0, d=4`), **`digest` exact match `ecf315e50138e789055c9dc92c23085bdcd66a6307026e6c985ad948ac997138`**, `corrupt_frame_rejected=true`, `leaks=0`, `bad_frees=0`.

---

## 2. Expanded Hillclimbing Arenas (`AB2-G6` — 10 Standard + 1 Emergent)

| ID | Arena | Verdict | Key Finding |
| --- | --- | --- | --- |
| `H01` | `HC-Hollow-Burst` | `SWAM` | Hybrid `1`-erasure + `1`-sub: `0` silent wrong (`Paley-5` `240/240`, `[6,2,4]_3` `540/540`) |
| `H02` | `HC-ModelB-Scale` | `SWAM` | Fast verify `4/6/8` fwd (`N=16/64/256`); `k=1` isolation crosses over at **`N = 64`** (`47<64`, `72<256`) |
| `H03` | `HC-Waking-Manifold` | `SWAM` | Balanced-sign, L1-`K=4`, and L2-`R=2` all certify `u15` inactive; mixed neuron wakes on-manifold |
| `H04` | `HC-Trajectory-Drift` | **`MIXED`** | `4/4` convergent, `0/4` plateau/forgetting, **`1/4` short-horizon Brownian** |
| `H05` | `HC-Interrogator-Synthesis` | `SWAM` | `5×` lane penalty tie (`28 == 28`, `r=5`) |
| `H06` | `HC-Functional-Cancellation` | `SWAM` | Uniform `+1` blind `3/3`; signed masks catch `3/3` |
| `H07` | `HC-Alphabet-Metamorphosis` | `SWAM` | Min `r` for `M=3, d=4`: binary `6`, ternary `5`, mixed `5`, quinary `4` |
| `H08` | `HC-Foreign-Gauge` | `SWAM` | Gauge survival: `GL=4/4`, `PD+=2/4`, `P-Only=1/4` |
| `H09` | `HC-Inheritance-Rent` | `SWAM` | `4_Question_Seeds` wins `T=1..13`; `2_Executable_Instrument` wins `T>=14` (`3,132` vs `7,808` Virgin at `T=16`) |
| `H10` | `HC-Direct-Crossover` | `SWAM` | `FL-08` crossover at **`N = 32`** (`722 < 992`) |
| `EM1` | `HC-EM-Adaptive-Confirm-Crown` | **`SANK`** | **Refuted:** conditional `r=5` misses `216/216` 2-error collisions (`syndrome==0`) vs `Paley-5` `0` |

See [DISCOVERY-LEDGER.md](DISCOVERY-LEDGER.md), [NEGATIVE-RESULTS.md](NEGATIVE-RESULTS.md), [BASELINE-FAIRNESS.md](BASELINE-FAIRNESS.md), and [HILLCLIMB-JOURNAL.jsonl](HILLCLIMB-JOURNAL.jsonl).
