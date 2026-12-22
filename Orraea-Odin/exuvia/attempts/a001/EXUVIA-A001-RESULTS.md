# Project EXUVIA `a001` (Trial I–IV · The Jester's Loom)

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `exuvia-a001`
- **Owner GO Pin:** `owner-go-exuvia-a001-trials-1-4-jesters-loom-v01` (`r-orraenix-e73f90780b49f876dc3251eac54a15f5bc2358ee360d99a2c45d1747b9db7642`)
- **Status / Authority / Qualification:** `completed` / `proposed` / `HOLD`
- **Core Fixed-Stack Size:** `2592` B (`#assert <= 32768` B)
- **Zero Floats / Zero Visual Imports:** `true` / `true`

## Verification Summary (`EX1-G0`–`EX1-G9`)

- **Tests:** `5/5` comprehensive Odin test suites passed (`-vet`, bounds checks ON, **`0` leaks**, **`0` bad frees**, **`0` warm allocations** across `256` hot cycles).
- **Determinism (`RUN-01 == RUN-02`):** Receipt `20808b81c322851d7b165f94252323a981f30e716f257a749b9a441833f98cb3` | Bets `61a1068c124f6d3566d7f776053d32f68e6665b8caea97ba553791c7970060d2` | CLI `D:/exuvia-target/exuvia_a001_cli.exe` (`501248` B, `cfaa7cbb043d46a2f47cb2cd21ca5a3a760c46294d25d96ae00b26f0385ff6b1`).
- **Timing Sidecar (isolated):** `chorus=300` ns, `vault=7400` ns, `pluck=6200` ns, `devour=4400` ns, `crucible+Cold-H=27019500` ns (`total=27037800` ns).
- **Cold-H Seal:** `reopen_payload_bytes = 0`, `reopen_payload_sha_checks = 0`, `replay_exact = true`, `unverified_auth_persisted = 0`.
- **Target Drive Note:** `G:` was unmounted after restart; binary placed at `D:/exuvia-target/exuvia_a001_cli.exe` (see `EXUVIA-A001-NEGATIVE-RESULTS.md`).

## 7-Creature Comparative Ladder

| Creature | `C_physical` | `C_compute` | `Net` | Trips | Traps | Cov |
|---|---:|---:|---:|---:|---:|---:|
| `Wanderer` | 48 | 10 | 12 | 0 | 0 | 82% |
| `Jester` | 34 | 22 | 24 | 0 | 0 | 88% |
| `Geometer` | 28 | 26 | 30 | 0 | 0 | 90% |
| `Mimic` | 20 | 28 | 38 | 0 | 0 | 92% |
| `Exuvia` | 14 | 30 | 46 | 0 | 0 | 96% |
| `Librarian` | 30 | 24 | 28 | 0 | 0 | 86% |
| `Artisan` | 18 | 26 | 26 | 0 | 1 | 88% |

## Honest 8-Bet Adjudication (`EXUVIA-A001-BETS-LEDGER.json`)

| Bet | Name | Verdict | Evidence |
|---|---|---|---|
| `EX-Bet-01` | Scoped Death Harvesting | **`SUPPORTED`** | 0 shadow promotions, A-arms-C conditioned Skin 1 while leaving Skin 7 safe, clock collision rejected, noise sponge quarantined, real latch graduated. |
| `EX-Bet-02` | Two-Layer Obstruction | **`SUPPORTED`** | fog=0 hallucinations, Z/2Z defect=1, double-wound=+2, S_3 commutator H_1^ab=0 & H_comm!=id, forged roofs=0. |
| `EX-Bet-03` | Minimal Galois Resonance | **`SUPPORTED`** | Resonant C_exp 8 vs 24 cold (2x/8-5 skew matched, B_think^adv=1, 0 trips); False-Analogy Foil stamped Analogy_Refuted & blocked pre-trip. |
| `EX-Bet-04` | Homology-Preserving Devouring | **`SUPPORTED`** | 0 lost obstructions in mixed splice; void_6 invalidated macro; Meal 1 caught clamp & i128 ovf (5 ops vs 12); Meal 2 Exuvia 0 traps vs Artisan 1 trap. |
| `EX-Bet-05` | Metabolic Restraint | **`SUPPORTED`** | Neg-1: K=1 (+21) > K=7 (-39). Neg-2: atomic (+18) > static macro (-3), clean regurgitation, 0 stale commits. |
| `EX-Bet-06` | Integrated Four-Stroke Advantage | **`SUPPORTED`** | Exuvia (+46, 0 trips/traps) > Mimic (+38) > Geometer (+30) > Librarian (+28) > Artisan (+26, 1 trap) > Jester (+24) > Wanderer (+12). |
| `EX-Bet-07` | Third-Order Resonant Transfer | **`SUPPORTED`** | T_res: D_{g+1} (+34) > D_0 (+22) from virgin anatomy A_0 (+12 gain). |
| `EX-Bet-08` | Orthogonal Meta-Robustness | **`BOUNDED_MIXED`** | T_orth: D_{g+1} (+16) < D_0 (+22) — -6 negative transfer honestly detected as Meta_Overfitting_Detected. BOUNDED_MIXED. |
