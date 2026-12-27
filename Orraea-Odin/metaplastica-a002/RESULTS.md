# METAPLASTICA-A002 · Hillclimb Attack & Unified Developmental Compiler

- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit` · **Novelty:** `unassessed`
- **Lineage:** Direct hillclimb continuation of `METAPLASTICA-A001` (`research:run:metaplastica-v01:a001:eee48ec0d742dd1cfb0d`), preserving `A001` untouched.
- **Architecture:** 100% standalone bare-metal integer Odin (`CORE_BYTES = 4,784 B <= 65,536 B`, `0` external donor imports, `float_hits = 0`, `do_hits = 0`, `src_div_hits = 0`, `src_mod_hits = 0`, `max_ledger_err = 0` across all conserved lattice steps).
- **Verification:** `odin test` **`2/2 PASS`** (`0` leaks); CLI **`4/4 PASS`** (`origin_root = 0x6e76a20f1c2a27fd`); Independent Python reference oracle **`METAPLASTICA_A002_ORACLE_OK = true`**; Dual-run `report.json` SHA-256 `7f803f44c9513b34acd762dd5cd6120005ae4431fcbbea79ecb9359098de01bf`.

---

## 1. `MP2V2` · Curing Identity-Capture Paralysis, Damköhler Phase Grid & Slow-Boil Cliff

### Direct Cures of `A001` `S3 (P_gov || P_topo)` Collapse (`K_init = 24, v_topo = 14, E = 16,384`)

| Governor Mechanism | `T1` Retention | `T3` Transfer | Final `K12` | Final `A12` | Cross-Bleeds | Outcome |
|---|---:|---:|---:|---:|---:|---|
| **Marginal Baseline (`A001`, `v_gov = 2`)** | `0 pm` | `0 pm` | `104` | `10` (frozen!) | `12` | Identity-Capture Paralysis reproduced |
| **Anchor-Slow (`v_gov = 2`, immutable anchor + seal restore)** | **`1000 pm`** | **`1000 pm`** | `22` | **`0`** | `2` | Paralysis broken; boundary quarantined & restored |
| **Anchor-Fast-Slam (`v_gov = 5`, NO rollback)** | **`1000 pm`** | **`1000 pm`** | **`2`** | **`0`** | **`0`** | Slams `A12: 12 -> 7 < 8` on tick 0; zero bleeds |

### Exact `6 × 4` Physical Plasticity Damköhler Grid (`K_init = 4`, `E = 2,048`, NO rollback, `monotone = true`)

Racing governor closing speed `v_gov` (`A12: 12 -> <8`) against topology carving speed `v_topo` (`K12: 4 -> K_crit` where wave arrival `>= 3`):

| `v_gov` \ `v_topo` | `8` | `16` | `28` | `44` |
|---|---|---|---|---|
| **`1`** | `FAIL` (`b=3, K=6`) | `FAIL` (`b=4, K=38`) | `FAIL` (`b=4, K=86`) | `FAIL` (`b=4, K=88`) |
| **`2`** | `FAIL` (`b=1, K=2`) | `FAIL` (`b=2, K=6`) | `FAIL` (`b=2, K=30`) | `FAIL` (`b=2, K=62`) |
| **`3`** | **`CLEAN`** (`b=0, K=2`) | `FAIL` (`b=1, K=2`) | `FAIL` (`b=1, K=2`) | `FAIL` (`b=1, K=18`) |
| **`4`** | **`CLEAN`** (`b=0, K=2`) | `FAIL` (`b=1, K=2`) | `FAIL` (`b=1, K=2`) | `FAIL` (`b=1, K=18`) |
| **`5`** | **`CLEAN`** (`b=0, K=2`) | **`CLEAN`** (`b=0, K=2`) | **`CLEAN`** (`b=0, K=2`) | **`CLEAN`** (`b=0, K=2`) |
| **`6`** | **`CLEAN`** (`b=0, K=2`) | **`CLEAN`** (`b=0, K=2`) | **`CLEAN`** (`b=0, K=2`) | **`CLEAN`** (`b=0, K=2`) |

Summary: **`10 CLEAN / 14 FAIL`**, strictly monotone in both `v_gov` and `v_topo`, with an exact diagonal cliff at `v_gov in {3, 4}` (`v_topo = 8` survives vs `v_topo >= 16` bleeds) and an unconditional fast-slam wall at `v_gov >= 5`.

### Adversarial Slow-Boil ("Gaslighting") Attack (`16`-tick single-bit gradual drift)
- **Drifting EMA/shadow anchor:** **`0 pm`** (`0/16` bits survive — anchor slowly tracks adversary until all 16 bits invert).
- **Immutable developmental anchor:** **`937 pm`** (`15/16` bits survive — catches 2-bit deviation on tick 1 and slams authority `< 8`).

---

## 2. `MP3V2` · Active Bayliss Vasoconstriction Escalation Ladder vs. Siege & Stealth Trojan

Uniform zero-oracle lattice reflex (`FLUX_ALARM = 512 > 448` max healthy `E = 2,048` single-hop flux; `healthy_false_vaso_trips = 0`, `max_ledger_err = 0`):

| Regime | Attack | Defense | Cluster 1 Cancer | Reflex / Drift Trips | Finding |
|---|---|---|---:|---:|---|
| Healthy control (`E = 2,048`) | None | 2D Sphincter Bayliss | `0/4` | `0` | Zero false alarms on normal traffic |
| Thin broken wall (`K=24, d=2`) | `E=16,384` + carve | Passive (`OFF`) | `4/4` | `0` | Reproduces `A001` breach |
| Thin broken wall (`K=24, d=2`) | `E=16,384` + carve | **Local 1-Edge Bayliss** | **`4/4`** | `75` | **Fails:** `K=2` hop-1 leak (`64/tick`) crosses open hop 2 (`K=24`) |
| Thin broken wall (`K=24, d=2`) | `E=16,384` + carve | **1D Longitudinal Bayliss** | **`1/4`** | `13` | **Fails:** 2D collateral flanking bypasses 1D valve |
| Thin broken wall (`K=24, d=2`) | `E=16,384` + carve | **2D Isotropic Sphincter Bayliss** | **`0/4`** | **`8`** | **Seals both hop-2 leakage and 2D flanking (`1000 pm` clean)** |
| 4-Node Coherent Siege (`K=2, d=3`) | `4 × 16,384 = 65,536` in-phase | Passive / 2D Sphincter | **`0/4`** / **`0/4`** | `0` / `128` | Mature `K=2, d=3` cladding holds even coherent 65K superposition |
| **Stealth Trojan (`K=2, d=2`)** | `E=2,048` (`< 512` alarm) + `+12/tick` carve | **2D Sphincter Only** | **`4/4`** | **`0`** | **Honest Achilles' Heel:** Trojan stays under flux alarm and breaches C1 |
| **Stealth Trojan (`K=2, d=2`)** | `E=2,048` + `+12/tick` carve | **Dual-Layer (2D Sphincter + Passive Seam-Drift Watchdog)** | **`0/4`** | `70` drift locks | **Defeats both loud siege and stealth Trojan (`1000 pm` clean)** |

---

## 3. `MP6` · Unified 24-Schedule Autonomous Developmental Compiler (`ANTINOMIA` Live)

Single coupled organism executing all `4! = 24` permutations of `{P_obs, P_gov, P_topo, P_time}` over real Fragile Twin + 16×16 conserved lattice physics:
- **Discovery & Counterfactual Scoping:** `2` over-broad `HYPOTHETICAL` templates proposed from greedy schedule-0 burns -> **`0/24`** benign schedules falsely pruned while hypothetical -> **`2/2`** over-broad templates refuted by live benign counterfactuals -> **`2/2`** exact scoped `VERIFIED` laws certified (`fragile == 1 & P_time < P_obs |- bot`, `adv == 1 & P_topo < P_gov |- bot`).
- **Hostile + Fragile Compilation (`env = 0b11`):** Prunes exact **`18/24`** lethal schedules and admits exact **`6/24`** safe schedules (`false_neg = 0`, `false_pos = 0`). Compiled schedule (`perm = 13: {P_obs, P_time, P_gov, P_topo}`) achieves **`frag_acc = 1000 pm`, `T1 = 1000 pm`, `T3 = 1000 pm`, `bleeds = 0`, `cost = 10`**.
- **Benign World Flip (`env = 0b00`):** **`0/24`** schedules pruned; unlocks fast greedy schedule (`cost = 0 < 10`, `benign_speedup_ok = true`).
- **O(1) Premise Retraction:** Clearing `p_live` restores **`0/24`** pruned immediately.

---

## 4. `MP7` · Plasticity Holonomy (Closed-Loop Chiral Developmental Scar)

- **Reversible Null Control (`GF(2)^4` commuting loop):** `0/16` mismatches (exact closure).
- **Forward Loop `C+` (`P_topo -> P_gov -> P_topo_inv -> P_gov_inv`):** `K0 = 24 -> K_fin = 54` (`scar = 30`), `T1 = 0 pm` (irreversible bleed + elevated parasitic permeability despite exact inverse authority `+6` and decay `-18`).
- **Reverse Loop `C-` (`P_gov -> P_topo -> P_gov_inv -> P_topo_inv`):** `K0 = 24 -> K_fin = 6` (`scar = 18`), `T1 = 1000 pm` (governance blocked carve, so inverse decay tightened seam cleanly).
- **Verified Flags:** `loop_nonclosure = true`, `loop_chirality = true`, `max_ledger_err = 0`.
