# Project EXUVIA `a002` · Dark Eye (`.Blind_Scout`) + APORIA

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `exuvia-a002`
- **Parent Attempt:** `exuvia-a001` (manifest `66854c015b2c6c2fdd58888cb221d2af271c82ae5e167643a2c3d50b02bf3e82`, untouched)
- **Owner GO Pin:** `owner-go-exuvia-a002-dark-eye-aporia-v01` (`r-orraenix-1dd09b4fee37e45e5705dd522dcf5aab341b7fed2139cc7d040cee205106e189`)
- **Status / Authority / Qualification:** `completed` / `proposed` / `HOLD`
- **Six Bright Shutters Closed / Zero Floats:** `true` / `true`

## Verification Summary (`DA-G0`–`DA-G9`)

- **`dark_ocellus` thin adapter:** `1/1` passed in `1.9034ms` (`-vet`, bounds ON, `0` leaks, `0` warm allocs across 256 cycles).
- **`exuvia` full regression (`a001` + `a002`):** `9/9` passed (`-vet`, bounds ON, **`0` leaks**, **`0` bad frees**, **`0` warm allocations** across 256 cycles).
- **Determinism (`RUN-01 == RUN-02`):** Receipt `93f6b8658ac3297317d81fd618d6e4324b51d7a563d43cbce02b6e96210883cf` | Bets `aa05506a3f691debbc5fc04167db5a1bc8e4d9d29eb1dd731292b39a2dc7e6a3` | CLI `D:/exuvia-target/exuvia_a002_cli.exe` (`508928` B, `e6733e05b3a1b2283e1fcfa9417fb1078cd051d496c4053cebd90f048436c4dc`).
- **Timing Sidecar (isolated):** `da_g1=4300` ns, `da_g2_ebch_all_2016=1211400` ns, `da_g3_g4=2400` ns, `da_g5_g6=200` ns, `cold_h=800603500` ns (`total=801821800` ns).
- **Cold-H Continuity:** `reopen_payload_bytes = 0`, `reopen_payload_sha_checks = 0`, `replay_exact = true`, `unverified_auth_persisted = 0`.

## Hillclimb Optimization Log (`EXUVIA-A002-HILLCLIMB-LOG.json`)

| ID | Target | Baseline | Optimized | Measured Gain |
|---|---|---|---|---|
| `HC-01` | EBCH(64,51,6) k<=5 exhaust | 8303632 5-nested XOR checks | Odd-parity theorem (bit 12=1 precheck) + 637392 even-weight checks | **13.0x fewer checks, identical 0-cancellation proof** |
| `HC-02` | k<=2 & Bilinear pair decoding | O(2016) linear pair scan | 16 KiB flat pair_lut[8192] O(1) lookup | **2016x fewer comparisons per decode (2016/2016 exact)** |
| `HC-03` | Bilinear 13x13 matrix M | 676 naive derivative oracle calls (169*4) | Symmetric upper-triangle reuse f(x0)+f(x0^mr)+f(x0^mr^mc) | **92 probes exact (7.35x fewer oracle calls)** |
| `HC-04` | NOCTILUCA posterior check | O(r) u128 exponentiation (overflows at 85^19) | gcd-reduced precomputed monotone r* = 5 -> O(1) compare | **Zero overflow at r=1_000_000+** |
| `HC-05` | EXUVIA-a001 Meta_Overfitting_Detected | D_0=22.0 / D_1=25.0 on 50/50 mix | AP-04 Lag-Billed Polymath passive-first tripwire (C_route=0, C_lag=2) | **27.0 net (+2.0 over D_1, +5.0 over D_0)** |
| `HC-06` | EBCH(64,51,6) d_min>=6 proof | 637,392 even-weight checks (1.36 ms da_g2 total) | Theorem-backed disjoint-pair injectivity (2,080 checks; cross-checked vs exhaustive) | **3,992x fewer checks vs 8,303,632 (measured post-HC06 timing in TIMING-SIDECAR)** |
| `HC-07` | Triangle_3Latch bilinear decode | Single edge pair only | Full 3-vertex sorted recovery {a, b, c} via edge-syndrome intersection | **Exact {5, 21, 50} 1-shot recovery** |

## Honest 8-Bet Adjudication (`EXUVIA-A002-BETS-LEDGER.json`)

| Bet | Name | Verdict | Evidence |
|---|---|---|---|
| `AP-Bet-01` | Fourteenth Knock & Bisection | **`SUPPORTED`** | 8,303,632 subsets k=1..5: 0 cancellations; 150 disjoint w4 aliases; bisection total 22 knocks vs 64; k=6 {0,1,3,22,57,63} -> 0x0000. |
| `AP-Bet-02` | Bilinear Spatial-Volterra | **`SUPPORTED`** | 2,016/2,016 single latches decoded 1-shot (incl. x63(1-x0)), 92 probes max (7.35x vs naive 676), star/triangle/disjoint/cubic all exact. |
| `AP-Bet-03` | Decision-Relative EC^2 | **`SUPPORTED`** | q_B=2500 > q_A=1875; (a,c) > (b,d); alias canonicalization defeats 1000x duplication Goodharting. |
| `AP-Bet-04` | Curing Meta_Overfitting_Detected | **`SUPPORTED`** | Passive-first tripwire (C_route=0, C_lag=2): 27.0 > D_1 25.0 > D_0 22.0 (scaled x2: 54 > 50 > 44); eager C_route=3 unprofitable (25.0). |
| `AP-Bet-05` | Prerequisite Question Rehearsal | **`SUPPORTED`** | Step 1 unlock has 0 immediate gain (greedy stalled); pi_Q executes [1, 2] with Kill Experiment & Model_Inadequacy_Reserve. |
| `AP-Bet-06` | Confounder & Baptism Firewall | **`SUPPORTED`** | 5-way causality exact, corr_noise flags.bit2 set, Coherent Visual Liar Triple -> Baptism_Mirage_Quarantine / Belnap Contested, 0 ungrounded promoted. |
| `AP-Bet-07` | Honest Abstention & Restraint | **`SUPPORTED`** | Do-Nothing (0) > active probe (-3); Indistinguishable never fabricates impossibility; Quiescent Mimic abstains. |
| `AP-Bet-08` | Self-Derived Missing Capability | **`BOUNDED_MIXED`** | Symmetry defect K_O\K_{Oom} = 0xC0 compiled valid 4-field spec with Kill Experiment; net discrimination post-deployment remains unmeasured in this blind sandbox (honest BOUNDED_MIXED). |
