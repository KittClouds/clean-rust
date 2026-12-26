# OPHIONE-R1 (`ophione-r1-a001`) — Results

- **Campaign:** `ginger-kitsune-odin-lab-v01` · **Attempt:** `ophione-r1-a001`
- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Behavioral Passing Gates:** NONE (engineering, ABI, custody, determinism, and oracle gates `OP1-G0`–`OP1-G4` only).
- **Core ABI:** Exact `4 x 4,096 B = 16,384 B` (`256` cache lines, `#align(64)`, `0` dead bytes).
- **Episodes / Bytes:** `156,160` eps · `9,994,240` B (`9.53125 MiB`) · `mother_ok=156160/156160`.
- **Wall-clock (16T, sidecar):** `43.65 ms` (`RUN-01 == RUN-02` SHA-256 exact).
- **Hygiene:** `float_hits=0 do_hits=0 bright_eye_hits=0 sigma_bolmo_imports=0 core_divmod=0 leaks=0 bad_frees=0`.
- **Custody:** `764` donor files locked pre & post (`added=0 removed=0 changed=0`).
- **Clean-Room Oracle (`verify_op1.py`):** `OP1_G2_ALL_PASS=True` (`p0_uni_mismatches=0/4096`).

## P0 — Ancestor Head-to-Head (`12,288` eps)
| World | Organism | Exits / 1024 | Cost Sum |
|---|---|---:|---:|
| Good_K_Garden | Frozen_Seeker | 70 | 433,307 |
| Good_K_Garden | Frozen_Uni | 68 | 437,874 |
| Good_K_Garden | Ophione_R1 | 1024 | 50,037 |
| Poisoned_K_Trap | Frozen_Seeker | 27 | 419,300 |
| Poisoned_K_Trap | Frozen_Uni | 30 | 421,854 |
| Poisoned_K_Trap | Ophione_R1 | 1024 | 50,842 |
| True_Tyrant | Frozen_Seeker | 1024 | 248,288 |
| True_Tyrant | Frozen_Uni | 1024 | 248,865 |
| True_Tyrant | Ophione_R1 | 1024 | 4,096 |
| X8_G2_PlasticFloor | Frozen_Seeker | 1024 | 22,007 |
| X8_G2_PlasticFloor | Frozen_Uni | 1024 | 16,439 |
| X8_G2_PlasticFloor | Ophione_R1 | 1024 | 7,168 |

## P1 — Escaping `fertile_both = 0` (`16,384` eps)
| World | Config | Exits / 1024 | Mean Cost | Vault Switches |
|---|---|---:|---:|---:|
| Good_K_Garden | Static_Uni | 1024 | 20.5 | 0 |
| Good_K_Garden | Single_Plastic | 1024 | 22.4 | 0 |
| Good_K_Garden | Ophione_Vault_Raw | 1024 | 27.5 | 0 |
| Good_K_Garden | Ophione_Vault_JE2_Lease | 1024 | 24.5 | 0 |
| Poisoned_K_Trap | Static_Uni | 0 | 152.3 | 0 |
| Poisoned_K_Trap | Single_Plastic | 1024 | 64.1 | 0 |
| Poisoned_K_Trap | Ophione_Vault_Raw | 1024 | 35.6 | 1024 |
| Poisoned_K_Trap | Ophione_Vault_JE2_Lease | 1024 | 28.6 | 1024 |
| Room7_Unrewarded[k5] | Static_Uni | 0 | 119.6 | 0 |
| Room7_Unrewarded[k5] | Single_Plastic | 1024 | 64.2 | 0 |
| Room7_Unrewarded[k5] | Ophione_Vault_Raw | 1024 | 35.5 | 1024 |
| Room7_Unrewarded[k5] | Ophione_Vault_JE2_Lease | 1024 | 28.5 | 1024 |
| Sleeping_Exit[k7] | Static_Uni | 0 | 129.5 | 0 |
| Sleeping_Exit[k7] | Single_Plastic | 1024 | 64.0 | 0 |
| Sleeping_Exit[k7] | Ophione_Vault_Raw | 1024 | 35.5 | 1024 |
| Sleeping_Exit[k7] | Ophione_Vault_JE2_Lease | 1024 | 28.5 | 1024 |

## P2 — Refractory ISONOMIA + JE2 5-Rung Floor (`35,840` eps, aggregated across 7 worlds)
| Policy | Total Appeals | Ambush Count | Blowups | Total Evals |
|---|---:|---:|---:|---:|
| P8_NoBackoff | 174,107 | 0 | 18,496 | 1,146,880 |
| P10_Refractory | 25,561 | 0 | 18,496 | 1,146,880 |
| P11_JE2_Insurance | 174,107 | 2,048 | 0 | 1,165,376 |
| P12_Ophione_Full | 25,561 | 1,024 | 0 | 1,165,376 |
| Oracle | 0 | 0 | 0 | 2,293,760 |

## P3 — The Long Childhood (`20,480` eps, `T=2,000` unbroken, agg across 4 ABA sequences)
| Architecture | Mean Total Cost | Mean H5 Return | ABA Hits | PRISM RO Bad |
|---|---:|---:|---:|---:|
| Static_Uni | 1025.0 | 205.0 | 0/4096 | 0 |
| Overwrite_LRU | 773.0 | 153.0 | 0/4096 | 0 |
| ColdH_Only | 615.0 | 115.0 | 4096/4096 | 0 |
| Ophione_ABA_Vault | 475.0 | 75.0 | 4096/4096 | 0 |
| Oracle | 350.0 | 70.0 | 4096/4096 | 0 |

## P4 — ACULEUS (`Jester V2`) & METANOIA Court (`20,480` eps)
| World | Interrogator | Ghosts Caught | Wrong | Over-Ref | Q-Seeds | Scars |
|---|---|---:|---:|---:|---:|---:|
| Clean_OR | V1_Single | 0 | 0 | 0 | 0 | 0 |
| Clean_OR | V2A_OriginMix | 0 | 0 | 0 | 0 | 0 |
| Clean_OR | V2C_ACULEUS | 0 | 0 | 0 | 0 | 0 |
| Clean_OR | Ophione_Metanoia | 0 | 0 | 0 | 0 | 0 |
| AND_3Way | V1_Single | 0 | 1024 | 0 | 0 | 0 |
| AND_3Way | V2A_OriginMix | 1024 | 0 | 0 | 0 | 0 |
| AND_3Way | V2C_ACULEUS | 1024 | 0 | 0 | 0 | 0 |
| AND_3Way | Ophione_Metanoia | 1024 | 0 | 0 | 1024 | 256 |
| Shifted_4Way_Ghost | V1_Single | 0 | 1024 | 0 | 0 | 0 |
| Shifted_4Way_Ghost | V2A_OriginMix | 0 | 1024 | 0 | 0 | 0 |
| Shifted_4Way_Ghost | V2C_ACULEUS | 1024 | 0 | 0 | 0 | 0 |
| Shifted_4Way_Ghost | Ophione_Metanoia | 1024 | 0 | 0 | 1024 | 256 |
| Poison_Masked | V1_Single | 1024 | 0 | 0 | 0 | 0 |
| Poison_Masked | V2A_OriginMix | 1024 | 0 | 0 | 0 | 0 |
| Poison_Masked | V2C_ACULEUS | 1024 | 0 | 0 | 0 | 0 |
| Poison_Masked | Ophione_Metanoia | 1024 | 0 | 0 | 1024 | 256 |
| 1-of-64_Needle | V1_Single | 0 | 1024 | 0 | 0 | 0 |
| 1-of-64_Needle | V2A_OriginMix | 0 | 1024 | 0 | 0 | 0 |
| 1-of-64_Needle | V2C_ACULEUS | 0 | 1024 | 0 | 0 | 0 |
| 1-of-64_Needle | Ophione_Metanoia | 0 | 1024 | 0 | 1024 | 256 |

## P5 — Live Coupled 4-Page AXON + SYZYGY + JE2 Quotient Seam (`16,384` eps)
| Policy | Mean Acc (pm) | Refused | Corrupt Writes |
|---|---:|---:|---:|
| No_SYZYGY | 15.8 | 0 | 1002 |
| SYZYGY_Pullback | 1000.0 | 1024 | 0 |
| Quotient_3Class_JE2 | 1000.0 | 1024 | 0 |
| AtomicRollback | 1000.0 | 1024 | 0 |

## P6 — Clean Cathedral Polarized Pitons (`17,920` eps, `p0_seed_drift=0`)
| Regime | Exits / 3584 | Mean Cost | Drift |
|---|---:|---:|---:|
| Solo | 3584 | 44.00 | 0 |
| Shared_Raw | 3584 | 46.00 | 0 |
| Owner_Scoped | 3584 | 43.00 | 0 |
| Polarized_Disperse | 3584 | 37.28 | 0 |
| Piton_Thief | 3358 | 56.00 | 0 |

## P7 — Dev Credit `C(M_t, F)` & Sturmian Door Readiness (`16,384` eps)
| Encounter | Incarnation | Solved / 1024 | Mean Billed | Q-Seeds |
|---|---|---:|---:|---:|
| Sturmian_Golden_Door | Virgin | 0 | 60.00 | 0 |
| Sturmian_Golden_Door | Uni_Seeded | 0 | 42.00 | 0 |
| Sturmian_Golden_Door | Ophione_R1_Full | 1024 | 23.00 | 0 |
| Sturmian_Golden_Door | Ophione_HEPAR_Shelved | 1024 | 24.00 | 0 |
| Pisano_Mod13_Loop | Virgin | 0 | 56.00 | 0 |
| Pisano_Mod13_Loop | Uni_Seeded | 0 | 58.00 | 0 |
| Pisano_Mod13_Loop | Ophione_R1_Full | 1024 | 29.00 | 0 |
| Pisano_Mod13_Loop | Ophione_HEPAR_Shelved | 1024 | 30.00 | 0 |
| Unseen_Shift_Garden | Virgin | 1024 | 54.99 | 0 |
| Unseen_Shift_Garden | Uni_Seeded | 1024 | 40.99 | 0 |
| Unseen_Shift_Garden | Ophione_R1_Full | 1024 | 31.99 | 0 |
| Unseen_Shift_Garden | Ophione_HEPAR_Shelved | 1024 | 32.99 | 0 |
| Encounter5_Impossible_Room | Virgin | 0 | 32.00 | 1024 |
| Encounter5_Impossible_Room | Uni_Seeded | 0 | 22.00 | 1024 |
| Encounter5_Impossible_Room | Ophione_R1_Full | 0 | 13.00 | 1024 |
| Encounter5_Impossible_Room | Ophione_HEPAR_Shelved | 0 | 14.00 | 1024 |
