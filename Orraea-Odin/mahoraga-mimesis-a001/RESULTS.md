# MAHORAGA-MIMESIS-A001 · The Eight-Handled Mimesis Wheel

- **Campaign:** `mahoraga-mimesis-v01` · **Attempt:** `a001`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review Kind:** `ai_only_self_audit`
- **Live Unmodified Donors Welded (zero edits to any donor):**
  - `mahoraga-wheel-a001` (Tile #107: L1–L4, `copywheel-a002`, `nemesis`, `walshveil`, `jester_echo_v2`, `cbwa-v2`)
  - `mimesis` (`Mind`, `Box`, `Mask`, `meet`, `answer`, `face`, `sure_wires`, `old` recall & wire-borrowing)
- **Hygiene & Determinism:**
  - `STATIC_SCAN: float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
  - `odin test`: **2/2 PASS** (`38.95 ms`, `0` memory leaks)
  - Binary: `C:\orraea-odin-target\mahoraga-mimesis-a001\mahoraga_mimesis_a001.exe` (`8.20 ms`, `det_ok = true`, `all_ok = true`, `origin_root = 0x19387af70a636cd2`)
  - Independent Python Oracle: `MAHORAGA_MIMESIS_A001_ORACLE_OK = true`, `dual_run_json_sha256 = e9a7871883409b687cecb9eba4457a8c2d19be4eceb0781146903df5bbd2c5c8`

---

## Headline Comparison Across All 3 Arms

| Arm | Det Post-32 (8 Stages) | Revisit Post-32 (S5–S7) | Total Pokes | Revisit Pokes | White-Noise Pokes (S8) | Stoch 12.5% Post-32 (S9) | Spokes | Wheel Rots | Refusals | Wires Borrowed | CBWA v2.5 Seal |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| `M0_MAHORAGA_ONLY` | 597 pm | 607 pm | 0 | 0 | 0 | 416 pm | 0 | 0 | 0 | 0 | `true` |
| `M1_MIMESIS_NAIVE_NO_WHEEL` | 983 pm | 979 pm | 104,366 | 24,984 | 35,245 | **760 pm** | 0 | 0 | 0 | 0 | `true` |
| **`M2_MAHORAGA_X_MIMESIS`** | **1,000 pm** | **1,000 pm** | **33,405** | **0** | **2,296** | 510 pm | **4** | **3** | **2** | **1** | **`true`** |

---

## Stage-by-Stage Breakdown (`M2_MAHORAGA_X_MIMESIS`)

| Stage | Curse | Revisit? | `M0` Post-32 | `M1` Post-32 (Pokes) | **`M2` Post-32 (Pokes)** | Discovered Class | Active Spoke | Canonical `face()` |
| :---: | :--- | :---: | ---: | ---: | ---: | :--- | :---: | :--- |
| `S0` | `C0_NEMESIS_ARITH` | `false` | 1,000 | 1,000 (5,040) | **1,000 (0)** | `NEMESIS` | `-1` (core) | native Mahoraga |
| `S1` | `C1_BENT_6W` | `false` | 468 | 1,000 (2,802) | **1,000 (2,771)** | `FORMULAS` | `0` | `0xa950b283f34d68f4` |
| `S2` | `C2_GF2_LFSR_STATE` | `false` | 479 | 1,000 (3,180) | **1,000 (3,175)** | `ODD_EVEN` | `1` | `0x115da3cc434df208` |
| `S3` | `C3_MEALY_4STATE` | `false` | 739 | 927 (20,577) | **1,000 (20,102)** | `MACHINE` | `2` | `0x58562ed99b21c1fb` |
| `S4` | `C4_CHIMERA_SHARED` | `false` | 270 | 1,000 (2,834) | **1,000 (2,736, bor=1)** | `FORMULAS` | `3` | `0x87934657813d5ddd` |
| `S5` | `C1_BENT_6W` | **`true`** | 562 | 1,000 (2,805) | **1,000 (0, rot=1)** | `FORMULAS` | **`0`** | `0xa950b283f34d68f4` |
| `S6` | `C3_MEALY_4STATE` | **`true`** | 697 | 937 (19,410) | **1,000 (0, rot=1)** | `MACHINE` | **`2`** | `0x58562ed99b21c1fb` |
| `S7` | `C5_BENT_OBFUSCATED` | **`true`** | 562 | 1,000 (2,769) | **1,000 (0, rot=1)** | `FORMULAS` | **`0`** | `0xa950b283f34d68f4` |
| `S8` | `C6_WHITE_NOISE` | `false` | 510 | 458 (35,245) | **614 (2,296, ref=1)** | refused | `0` (kept) | `0xa950b283f34d68f4` |
| `S9` | `C7_STOCHASTIC_12P` | `false` | 416 | **760 (9,704)** | 510 (2,325, ref=1) | refused | `0` (kept) | `0xa950b283f34d68f4` |

**Key Verified Gains (`M2` vs `M0` and `M1`):**
1. **Universal Cross-Class Adaptation (`+40.3 pp` over `M0`):** Mahoraga alone solves `C0` arithmetic (`1,000 pm`) and collapses on bent, stateful GF(2) LFSR, Mealy automaton, and chimera curses (`597 pm`). `M2` hits **`1,000 pm` across all 8 deterministic stages**, automatically separating `NEMESIS`, `FORMULAS`, `ODD_EVEN`, and `MACHINE`.
2. **Zero-Poke Revisit & Obfuscated-Clone Rotation (`24,984 → 0` pokes):** Fast-lane Law-2 Airlock Wheel rotation instantly recalls Spoke 0 (`C1` and obfuscated clone `C5`) and Spoke 2 (stateful 4-state `C3`) with **zero Mimesis probes**.
3. **Wire Borrowing (`S4`):** Mimesis borrowed wire 0 (`C1_BENT_6W`) directly from Spoke 0 (`borrowed = 1`) when adapting to the 2-output Chimera.
4. **`15.35×` White-Noise Probe Savings (`35,245 → 2,296`) & Live CBWA v2.5 Sealing:** `M2` refuses to mount a hallucinated spoke on white noise and seals all 4 spoke `face()` digests + Mahoraga core into a verified SHA-256 `Revision_Capable_Crystal` (tamper & broken-chain both caught).
