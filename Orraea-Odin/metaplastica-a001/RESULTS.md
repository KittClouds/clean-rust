# METAPLASTICA-A001 · The Algebra of Plasticity

> *Does learning in order $P_i \circ P_j$ produce the same organism as $P_j \circ P_i$?*  
> **Phase II Opening Experiment:** Measures live plasticity commutators $[P_i, P_j]$ across Observation, Time, Governance, Topology, and Scoped Impossibility — and tests whether physical `K = 2` cladding acts as a Blood-Brain Barrier against a 3-hand bytecode cancer soliton.

- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Package:** `Orraea-Odin/metaplastica-a001/` (100% standalone native bare-metal integer implementation; zero external `../../` donor imports, zero frozen-package edits)
- **Charged Memory Footprint:** **`3,656 B`** (`5.58%` of `65,536 B` strict cap; 100% of lattice, VM, authority, and certificate RAM charged inside `Metaplastica_Core`)
- **Hygiene:** `STATIC_SCAN: float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` (`src/*.odin`)
- **Tests:** `2/2` Odin unit, determinism & conservation tests PASS (`665.96 ms`, **`0`** memory leaks)
- **Determinism & Oracle:** Dual-run JSON SHA-256 `88071bda06579750a50846c318214390dc21c5b3522e65ed1a130bcd548a8ba1` · `origin_root = 0xb95a503bdf4ee3b3` · `METAPLASTICA_A001_ORACLE_OK = true`

---

## Five Crucibles Scorecard (`MP1`–`MP5` — **5/5 PASS!**)

| Crucible | Scientific Question | Headline Measured Outcome | Verdict |
| --- | --- | --- | :---: |
| **`MP1` · Masked Observation–Time Commutator `[P_obs, P_time]`** | Does `NOETICA` pacing $\circ$ `DENDRACLAVE` Switched Twins commute? | **Rigid control (`B=1000`):** `P_obs→P_time = 1000 pm`, `P_time→P_obs = 1000 pm` (**`delta = 0 pm`**). **Fragile medium (`L=3, B=5, rho=1`):** `P_obs→P_time = 1000 pm` (**`0/64` damage, `z_T = 0`**) vs `P_time→P_obs = 0 pm` (**`64/64` permanent damage**, irreversible law scar) → **`delta = 1000 pm`**! Exact **masked non-commutativity** | **PASS** |
| **`MP2` · Governance–Topology Commutator `[P_gov, P_topo]`** | Does `METACHIMERA` authority $A_{ij}$ $\circ$ `AUTOPHONIA` lattice $K_e$ commute? Does interleaved `P_gov \|\| P_topo` beat sequential? | **`S1 (gov→topo)` WINS:** `T1 = 1000 pm, T3 = 1000 pm, K12 = 2` (clean cladding!), `K13 = 104, A12 = 0, bleeds = 0, led_err = 0`. **`S2 (topo→gov)`:** `T1 = 0 pm, T3 = 0 pm, K12 = 104` (parasitic highway!), `A12 = 12, bleeds = 12`. **`S3 (gov \|\| topo)` (Unexpected Discovery!):** `T1 = 0 pm, T3 = 0 pm, K12 = 104, A12 = 10, bleeds = 12` — **Identity-Capture Governor Paralysis!** | **PASS** |
| **`MP3` · Blood-Brain Cladding Barrier (`3-Hand Cancer Soliton × K=2 Cladding`)** | Can physical `K=2` cladding contain a real 3-hand bytecode cancer soliton that defeats cellular quorum? | **Unclad (`K=96, d=3, E=2048`):** Cancer devours the whole organism — **`C0 = 4/4, C1 = 4/4` (`0 pm` clean, `36` live `OP_INFECT_PEER` executions)**. **Clad (`K_intra=96, K_inter=2`, SAME `d=3, E=2048`):** `C0 = 4/4`, yet **`C1 = 0/4` (`1000 pm` clean, `led_err = 0`)!** **Active Siege (`E=16,384 + siege_carve`):** Mature `K=2, d=3` holds **`C1 = 0/4`**; thin immature `K=24, d=2` *(Achilles' Heel)* is **BREACHED (`C1 = 4/4`)** | **PASS** |
| **`MP4` · Autonomous Developmental Law Discovery (`ANTINOMIA`)** | Can the organism discover its own developmental ordering law without human hints? | Biased fragile witness proposes over-broad `HYPOTHETICAL` `(P_time < P_obs)` (**`0` valid rigid schedules pruned**); live rigid counterfactual self-challenge refutes it and certifies exact scoped law **`K_intact & (fragile == 1) & (P_time < P_obs) |- bot`** (`fragile_bad_pruned = true`, `rigid_both_allowed = true`); retracting `K_intact` restores in $O(1)$ (`retracted_restored = true`) | **PASS** |
| **`MP5` · Orthogonal Disjoint Null Control (`[P_even, P_odd]`)** | Does our commutator framework report exact zero on genuinely commuting plasticities? | Exact bit-for-bit commutation across all **`64/64`** states (`eo = 0x1f == oe = 0x1f`, **`0` false non-commutativity flags**) | **PASS** |

---

## Unexpected Scientific Discovery · Identity-Capture Governor Paralysis (`MP2` `S3`)

We did **not** pre-cook `S3 (P_gov || P_topo)` to win or lose — and the live integer physics exposed a sharp developmental race condition:
- At `step = 0` (`do_gov`), `A[0][1]` tightened `12 → 10` (still above the `>= 8` wave-gate threshold).
- At `step = 1` (`do_topo`), conflicting task `T2` pushed a wave across the open membrane and overwrote `T1`'s active bias (`0 → 1`).
- At `step = 2` (`do_gov`), because `T1` had already been overwritten to match `T2`, the marginal witness delta $\Delta U_{12} = \text{Err}(T1_{\text{before}}) - \text{Err}(T1_{\text{after}})$ collapsed to **`0`** (`1000 - 1000 = 0`), **permanently paralyzing the witness-based membrane governor at `A[0][1] = 10`**, leaving `T2` free to carve a permanent `K12 = 104` parasitic scar and poison cooperative transfer to `T3` (`T3 = 0 pm`)!
- **Developmental Consequence:** Co-developing governance and topology requires either strict developmental precedence (`P_gov < P_topo`) or a governor closure rate strictly faster than the first topological write (`eta >= A_init - A_thresh + 1`), or an absolute-error anchor (not purely relative before-vs-after marginal delta).
