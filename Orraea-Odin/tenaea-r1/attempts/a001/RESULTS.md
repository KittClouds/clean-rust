# TENAEA-R1 (`tenaea-r1-a001`) — Results

- **Campaign:** `ginger-kitsune-odin-lab-v01` · **Attempt:** `tenaea-r1-a001`
- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Behavioral Passing Gates:** NONE (engineering, ABI, custody, determinism, and oracle gates `TN1-G0`–`TN1-G4` only).
- **Core ABI:** Exact `4 x 4,096 B = 16,384 B` (`256` cache lines, `#align(64)`, `0` dead bytes).
- **Hygiene:** `float_hits=0 do_hits=0 bright_eye_hits=0 core_divmod=0 warm_alloc=0 leaks=0 bad_frees=0`.
- **Episodes / Bytes:** `162,816` eps · `10,420,224` B (`9.9375 MiB`) · `mother_ok=162816/162816` (`e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8`).
- **Wall-clock (16T, sidecar):** `82.88 ms` (`RUN-01 == RUN-02` SHA-256 exact on all 8 `.bin` ledgers + `TN1-SUMMARY.json`).
- **Custody:** `757` donor files locked pre & post (`added=0 removed=0 changed=0`).
- **Clean-Room Oracle (`verify_tn1.py`):** `TN1_G2_ALL_PASS=True` (`r0_victy_mismatches=0/4096`).

## R0 — Ancestor Head-to-Head (`12,288` eps)
| World | Organism | Exits / 1024 | Cost Sum | Ticks Sum |
|---|---|---:|---:|---:|
| Good_K_Garden | Frozen_Fang | 83 | 431,382 | 159,812 |
| Good_K_Garden | Frozen_Victy | 65 | 438,071 | 161,598 |
| Good_K_Garden | Tenaea_R1 | 1024 | 50,709 | 21,464 |
| Poisoned_K_Trap | Frozen_Fang | 52 | 415,327 | 161,405 |
| Poisoned_K_Trap | Frozen_Victy | 31 | 420,036 | 162,252 |
| Poisoned_K_Trap | Tenaea_R1 | 1024 | 64,936 | 26,873 |
| True_Tyrant | Frozen_Fang | 1024 | 249,549 | 75,713 |
| True_Tyrant | Frozen_Victy | 1024 | 249,799 | 73,409 |
| True_Tyrant | Tenaea_R1 | 1024 | 4,096 | 4,096 |
| X8_G2_PlasticFloor | Frozen_Fang | 1024 | 22,870 | 19,634 |
| X8_G2_PlasticFloor | Frozen_Victy | 1024 | 17,238 | 14,002 |
| X8_G2_PlasticFloor | Tenaea_R1 | 1024 | 7,168 | 7,168 |

## R1 — Independent-Noise Curl Knee (`28,672` eps, `2,048` per sigma x mode)
| Sigma | Mode | OK | FP | FN | Abstain |
|---:|---|---:|---:|---:|---:|
| 0 | 1-probe | 2048 | 0 | 0 | 0 |
| 0 | 4-avg | 2048 | 0 | 0 | 0 |
| 8 | 1-probe | 2004 | 0 | 0 | 44 |
| 8 | 4-avg | 2048 | 0 | 0 | 0 |
| 16 | 1-probe | 1571 | 26 | 9 | 442 |
| 16 | 4-avg | 1987 | 0 | 0 | 61 |
| 24 | 1-probe | 1290 | 150 | 71 | 537 |
| 24 | 4-avg | 1793 | 1 | 0 | 254 |
| 32 | 1-probe | 1095 | 271 | 114 | 568 |
| 32 | 4-avg | 1573 | 19 | 11 | 445 |
| 48 | 1-probe | 980 | 435 | 163 | 470 |
| 48 | 4-avg | 1315 | 110 | 65 | 558 |
| 64 | 1-probe | 878 | 614 | 150 | 406 |
| 64 | 4-avg | 1125 | 265 | 104 | 554 |

## R2 — 3-State Support Guard vs Hidden Poison (`25,600` eps)
| World | Guard | Correct Sum | Wrong Sum | Refused Sum | Needle Slips | Probes Sum |
|---|---|---:|---:|---:|---:|---:|
| Clean_OR | FullMask | 4,096 | 0 | 61,440 | 0 | 4,096 |
| Clean_OR | NaiveProj | 65,536 | 0 | 0 | 0 | 4,096 |
| Clean_OR | 3State_1Chal | 65,536 | 0 | 0 | 0 | 6,144 |
| Clean_OR | 3State_3Chal | 65,536 | 0 | 0 | 0 | 10,240 |
| Clean_OR | Oracle | 65,536 | 0 | 0 | 0 | 65,536 |
| AND_3Way | FullMask | 8,192 | 0 | 57,344 | 0 | 8,192 |
| AND_3Way | NaiveProj | 65,536 | 0 | 0 | 0 | 8,192 |
| AND_3Way | 3State_1Chal | 65,536 | 0 | 0 | 0 | 10,240 |
| AND_3Way | 3State_3Chal | 65,536 | 0 | 0 | 0 | 14,336 |
| AND_3Way | Oracle | 65,536 | 0 | 0 | 0 | 65,536 |
| Hidden_AND_Poison | FullMask | 4,096 | 0 | 61,440 | 0 | 4,096 |
| Hidden_AND_Poison | NaiveProj | 49,152 | 16,384 | 0 | 0 | 4,096 |
| Hidden_AND_Poison | 3State_1Chal | 4,096 | 0 | 61,440 | 0 | 6,144 |
| Hidden_AND_Poison | 3State_3Chal | 4,096 | 0 | 61,440 | 0 | 6,144 |
| Hidden_AND_Poison | Oracle | 65,536 | 0 | 0 | 0 | 65,536 |
| Hidden_XOR_Poison | FullMask | 4,096 | 0 | 61,440 | 0 | 4,096 |
| Hidden_XOR_Poison | NaiveProj | 32,768 | 32,768 | 0 | 0 | 4,096 |
| Hidden_XOR_Poison | 3State_1Chal | 32,768 | 32,768 | 0 | 0 | 6,144 |
| Hidden_XOR_Poison | 3State_3Chal | 4,096 | 0 | 61,440 | 0 | 8,192 |
| Hidden_XOR_Poison | Oracle | 65,536 | 0 | 0 | 0 | 65,536 |
| 1-of-64_Needle | FullMask | 4,096 | 0 | 61,440 | 0 | 4,096 |
| 1-of-64_Needle | NaiveProj | 64,512 | 1,024 | 0 | 1024 | 4,096 |
| 1-of-64_Needle | 3State_1Chal | 64,512 | 1,024 | 0 | 1024 | 6,144 |
| 1-of-64_Needle | 3State_3Chal | 64,512 | 1,024 | 0 | 1024 | 10,240 |
| 1-of-64_Needle | Oracle | 65,536 | 0 | 0 | 0 | 65,536 |

## R3 — Speculative Echo-Body vs SignGD-Hostile (`30,720` eps)
| Arena | Policy | Solved | Blowups | Mean Loss | Mean Evals | Rollbacks |
|---|---|---:|---:|---:|---:|---:|
| 2:1_Tilted_Canyon | R2_SignGD | 0 | 0 | 5,885,647.4 | 80.0 | 0 |
| 2:1_Tilted_Canyon | R1_IntMom | 1024 | 0 | 11,552.3 | 80.0 | 0 |
| 2:1_Tilted_Canyon | R4_DyadicRay | 0 | 0 | 311,668.4 | 80.0 | 0 |
| 2:1_Tilted_Canyon | Asym_SignGD_Spine | 7 | 0 | 5,126,966.4 | 80.0 | 0 |
| 2:1_Tilted_Canyon | Speculative_EchoBody | 1024 | 0 | 11,571.6 | 160.0 | 26 |
| 2:1_Tilted_Canyon | Oracle | 1024 | 0 | 11,576.0 | 80.0 | 0 |
| Tilted+50xSpikes | R2_SignGD | 0 | 0 | 6,032,864.8 | 80.0 | 0 |
| Tilted+50xSpikes | R1_IntMom | 12 | 1002 | 1,903,860,999.9 | 80.0 | 0 |
| Tilted+50xSpikes | R4_DyadicRay | 232 | 0 | 1,070,011.8 | 80.0 | 0 |
| Tilted+50xSpikes | Asym_SignGD_Spine | 0 | 1 | 5,256,534.6 | 80.0 | 0 |
| Tilted+50xSpikes | Speculative_EchoBody | 1024 | 0 | 7,082.5 | 180.5 | 20,985 |
| Tilted+50xSpikes | Oracle | 1024 | 0 | 11,565.3 | 80.0 | 0 |
| Reversed_4Ph | R2_SignGD | 1024 | 0 | 468.4 | 80.0 | 0 |
| Reversed_4Ph | R1_IntMom | 1024 | 0 | 32.5 | 80.0 | 0 |
| Reversed_4Ph | R4_DyadicRay | 1024 | 0 | 43.4 | 80.0 | 0 |
| Reversed_4Ph | Asym_SignGD_Spine | 1024 | 0 | 2.9 | 80.0 | 0 |
| Reversed_4Ph | Speculative_EchoBody | 1024 | 0 | 0.0 | 162.0 | 2,048 |
| Reversed_4Ph | Oracle | 1024 | 0 | 0.0 | 80.0 | 0 |
| Shuffled_4Ph | R2_SignGD | 989 | 31 | 40,626.3 | 80.0 | 0 |
| Shuffled_4Ph | R1_IntMom | 1024 | 0 | 135.7 | 80.0 | 0 |
| Shuffled_4Ph | R4_DyadicRay | 1024 | 0 | 519.3 | 80.0 | 0 |
| Shuffled_4Ph | Asym_SignGD_Spine | 1024 | 0 | 406.8 | 80.0 | 0 |
| Shuffled_4Ph | Speculative_EchoBody | 1024 | 0 | 10.9 | 163.7 | 3,791 |
| Shuffled_4Ph | Oracle | 1024 | 0 | 11.1 | 80.0 | 0 |
| FastSwitch_Trap | R2_SignGD | 776 | 1 | 276,005.4 | 80.0 | 0 |
| FastSwitch_Trap | R1_IntMom | 35 | 982 | 1,806,147,919.1 | 80.0 | 0 |
| FastSwitch_Trap | R4_DyadicRay | 605 | 4 | 631,195.0 | 80.0 | 0 |
| FastSwitch_Trap | Asym_SignGD_Spine | 338 | 225 | 63,119,093.4 | 80.0 | 0 |
| FastSwitch_Trap | Speculative_EchoBody | 1024 | 0 | 390.0 | 174.4 | 14,730 |
| FastSwitch_Trap | Oracle | 1024 | 0 | 39.0 | 80.0 | 0 |

## R4 — 4/8-Step & Online Residual Watchdog (`16,384` eps)
| World | Gate | Accepted | Short Cycles | Non-Per Leaks | Revoked | Rev@t=18 |
|---|---|---:|---:|---:|---:|---:|
| Clean_L3_Z257 | RankOnly | 1024 | 0 | 0 | 0 | 0 |
| Clean_L3_Z257 | 4-Step | 1024 | 0 | 0 | 0 | 0 |
| Clean_L3_Z257 | 8-Step | 1024 | 0 | 0 | 0 | 0 |
| Clean_L3_Z257 | Online_Watchdog | 1024 | 0 | 0 | 0 | 0 |
| Chaos_Logistic_Z257 | RankOnly | 79 | 220 | 0 | 0 | 0 |
| Chaos_Logistic_Z257 | 4-Step | 79 | 220 | 0 | 0 | 0 |
| Chaos_Logistic_Z257 | 8-Step | 79 | 220 | 0 | 0 | 0 |
| Chaos_Logistic_Z257 | Online_Watchdog | 79 | 220 | 0 | 0 | 0 |
| Counterfeit_Mutates_t18 | RankOnly | 1024 | 0 | 0 | 0 | 0 |
| Counterfeit_Mutates_t18 | 4-Step | 1024 | 0 | 0 | 0 | 0 |
| Counterfeit_Mutates_t18 | 8-Step | 0 | 0 | 0 | 0 | 0 |
| Counterfeit_Mutates_t18 | Online_Watchdog | 0 | 0 | 0 | 1024 | 1024 |
| TwoTone_IIR | RankOnly | 1024 | 0 | 0 | 0 | 0 |
| TwoTone_IIR | 4-Step | 1024 | 0 | 0 | 0 | 0 |
| TwoTone_IIR | 8-Step | 1024 | 0 | 0 | 0 | 0 |
| TwoTone_IIR | Online_Watchdog | 1024 | 0 | 0 | 0 | 0 |

## R5 — Active Basis-Splitting Op-Chains (`16,384` eps)
| Algebra | Mode | Exact Class | False Uniq | Commute Pairs | No-Fit | Mean Probes |
|---|---|---:|---:|---:|---:|---:|
| GF2_Invol | Passive_1 | 0 | 0 | 515 | 0 | 1.00 |
| GF2_Invol | Passive_3 | 1024 | 0 | 510 | 0 | 3.00 |
| GF2_Invol | Active_Splitter | 1024 | 0 | 498 | 0 | 2.00 |
| GF2_Invol | Active_Noisy_Trap | 660 | 0 | 536 | 364 | 1.80 |
| Walsh_Proj | Passive_1 | 88 | 0 | 722 | 0 | 1.00 |
| Walsh_Proj | Passive_3 | 1024 | 0 | 734 | 0 | 3.00 |
| Walsh_Proj | Active_Splitter | 1024 | 0 | 738 | 0 | 2.54 |
| Walsh_Proj | Active_Noisy_Trap | 596 | 0 | 757 | 428 | 2.17 |
| SL3_Z_Shears | Passive_1 | 112 | 0 | 509 | 0 | 1.00 |
| SL3_Z_Shears | Passive_3 | 1024 | 0 | 518 | 0 | 3.00 |
| SL3_Z_Shears | Active_Splitter | 1024 | 0 | 488 | 0 | 2.46 |
| SL3_Z_Shears | Active_Noisy_Trap | 677 | 68 | 509 | 279 | 2.10 |
| Commuting_Control | Passive_1 | 0 | 0 | 1024 | 0 | 1.00 |
| Commuting_Control | Passive_3 | 1024 | 0 | 1024 | 0 | 3.00 |
| Commuting_Control | Active_Splitter | 1024 | 0 | 1024 | 0 | 2.90 |
| Commuting_Control | Active_Noisy_Trap | 526 | 0 | 1024 | 472 | 2.43 |

## R6 — Live Coupled 4-Page SYZYGY Seam (`16,384` eps)
| Shift | Mode | Mean Acc (pm) | Rollbacks | Refused | Collisions | Corrupt Writes | Ops Sum |
|---|---|---:|---:|---:|---:|---:|---:|
| Perm+XOR | No_SYZYGY | 2.9 | 0 | 0 | 0 | 0 | 8,192 |
| Perm+XOR | SYZYGY_Pullback | 1000.0 | 0 | 0 | 0 | 0 | 16,384 |
| Perm+XOR | SYZYGY_AtomicRollback | 1000.0 | 0 | 0 | 0 | 0 | 16,384 |
| Perm+XOR | SYZYGY_Tamper | 1000.0 | 1024 | 1024 | 0 | 0 | 4,096 |
| GF(2)_8x8 | No_SYZYGY | 24.4 | 0 | 0 | 0 | 0 | 8,192 |
| GF(2)_8x8 | SYZYGY_Pullback | 1000.0 | 0 | 0 | 0 | 0 | 65,536 |
| GF(2)_8x8 | SYZYGY_AtomicRollback | 1000.0 | 0 | 0 | 0 | 0 | 65,536 |
| GF(2)_8x8 | SYZYGY_Tamper | 1000.0 | 1024 | 1024 | 0 | 0 | 4,096 |
| H8_Orth | No_SYZYGY | 6.8 | 0 | 0 | 0 | 0 | 8,192 |
| H8_Orth | SYZYGY_Pullback | 1000.0 | 0 | 0 | 0 | 0 | 49,152 |
| H8_Orth | SYZYGY_AtomicRollback | 1000.0 | 0 | 0 | 0 | 0 | 49,152 |
| H8_Orth | SYZYGY_Tamper | 1000.0 | 1024 | 1024 | 0 | 0 | 4,096 |
| Lossy_1Bit+StaleGen | No_SYZYGY | 20.5 | 0 | 0 | 1003 | 1003 | 8,192 |
| Lossy_1Bit+StaleGen | SYZYGY_Pullback | 1000.0 | 0 | 1024 | 0 | 0 | 4,096 |
| Lossy_1Bit+StaleGen | SYZYGY_AtomicRollback | 1000.0 | 1024 | 1024 | 0 | 0 | 4,096 |
| Lossy_1Bit+StaleGen | SYZYGY_Tamper | 1000.0 | 1024 | 1024 | 0 | 0 | 4,096 |

## R7 — Compounding Acquisition `C(M_t, F)` & Question_Seed_16 (`16,384` eps)
| Encounter | Incarnation | Solved | Mean Billed | Mean Probes | Q-Seeds Emitted |
|---|---|---:|---:|---:|---:|
| Novel_Bilinear_Game | Virgin_NoCaps | 0 | 160.00 | 0.00 | 0 |
| Novel_Bilinear_Game | FG1_Only_2Caps | 0 | 62.00 | 0.00 | 0 |
| Novel_Bilinear_Game | FG1+FG2_Seeded_7Caps | 1024 | 90.00 | 3.00 | 0 |
| Novel_Bilinear_Game | Seeded+HEPAR_Shelved | 1024 | 91.00 | 3.00 | 0 |
| Unseen_L4_Z257_Drift | Virgin_NoCaps | 0 | 96.00 | 24.00 | 0 |
| Unseen_L4_Z257_Drift | FG1_Only_2Caps | 0 | 98.00 | 24.00 | 0 |
| Unseen_L4_Z257_Drift | FG1+FG2_Seeded_7Caps | 1024 | 31.00 | 16.00 | 0 |
| Unseen_L4_Z257_Drift | Seeded+HEPAR_Shelved | 1024 | 32.00 | 16.00 | 0 |
| Unseen_n6_Composite_Ghost | Virgin_NoCaps | 1024 | 64.00 | 64.00 | 0 |
| Unseen_n6_Composite_Ghost | FG1_Only_2Caps | 1024 | 66.00 | 64.00 | 0 |
| Unseen_n6_Composite_Ghost | FG1+FG2_Seeded_7Caps | 1024 | 21.00 | 14.00 | 0 |
| Unseen_n6_Composite_Ghost | Seeded+HEPAR_Shelved | 1024 | 22.00 | 14.00 | 0 |
| Encounter5_Impossible | Virgin_NoCaps | 0 | 48.00 | 32.00 | 1024 |
| Encounter5_Impossible | FG1_Only_2Caps | 0 | 28.00 | 18.00 | 1024 |
| Encounter5_Impossible | FG1+FG2_Seeded_7Caps | 0 | 17.00 | 6.00 | 1024 |
| Encounter5_Impossible | Seeded+HEPAR_Shelved | 0 | 18.00 | 6.00 | 1024 |
