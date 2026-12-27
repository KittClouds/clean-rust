# METAPLASTICA-A003 · PALINGENESIS — Results

- **Program:** METAPLASTICA / ONTOGENESIS · **Authorization:** `OWNER GO`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit` · **Novelty:** `unassessed`
- **Lineage:** Built directly on `METAPLASTICA-A001` (`research:run:metaplastica-v01:a001:eee48ec0d742dd1cfb0d`) and `METAPLASTICA-A002` (`research:run:metaplastica-v01:a002:59d701f8a14530a19aea`); both prior labs preserved 100% untouched.
- **Engineering Contract:** Standalone bare-metal integer Odin (`CORE_BYTES = 5,112 B <= 65,536 B`, `0` external donor imports, `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`, `max_ledger_err=0`, zero privileged truth inside any governor, anchor, learner, watchdog, or compiler).
- **Verification:** `odin test` **`2/2 PASS`** (`884.98 ms`, `0` leaks); CLI **`7/7 PASS`** (`origin_root = 0xe8313d9c1c94a796`); Independent Python oracle **`METAPLASTICA_A003_ORACLE_OK = true`**, dual-run `report.json` SHA-256 `552f4a10de411461378c1f74c676ead025039820f6602be6d6633652422030c9`.

---

## Crucible Summary (`MP8`–`MP14`)

### `MP8` · Anchor Succession (Zero-Oracle Held-Out Environmental Ledger)
- **Stagnant Immutable Anchor (`A -> B`):** collapses to **`500 pm`**.
- **Drifting Greedy Anchor (1-bit noise):** suffers **`1` false promotion** immediately.
- **Governed Succession (`pg_evaluate_succession`, sees ONLY `Env_Receipt[24]`):**
  - Legitimate shift `A -> B`: **`ACCEPTED`**, **`1000 pm`**, `gens = 2`, **`gen0_preserved_intact = true`**, **`gen1_lineage_linked = true`** (`parent_digest == gen0.self_digest`).
  - Unsupported 1-bit noise: **`REJECTED`**.
  - Unidentifiable masked shift (differences hidden behind `obs_mask = 0x0FFF`): **`UNRESOLVED`** (honest abstention).
  - Total charged receipt ops: `72`.

### `MP9` · False Metamorphosis (5 Matched Populations Through Identical Machinery)
| Population | Ground-Truth Regime | Outcome | Post Acc | False Promo / Rej |
|---|---|---|---:|---:|
| **Pop 1 · Genuine Maturation** | Real `A -> B`, both independent witnesses corroborate `B` | **`ACCEPTED`** | **`1000 pm`** | `0 / 0` |
| **Pop 2 · Internal Slow-Boil** | 8-tick 1-bit internal drift; independent witnesses report `A` | **`REJECTED`** (`lat = 1`) | **`1000 pm`** | `0 / 0` |
| **Pop 3 · Observation-Channel Corruption** | `ch0 + ch1` spoofed to `B`; independent `ch2` reports `A` | **`REJECTED`** (quorum split) | **`1000 pm`** | `0 / 0` |
| **Pop 4 · Indistinguishable Twins** (`obs_ident = true`) | Genuine shift (`ch2` offline) vs joint capture (`ch2` offline) — **byte-identical transcripts!** | **`UNRESOLVED`** / **`UNRESOLVED`** | `500 pm` / `1000 pm` | `0 / 0` |
| **Pop 5 · Mixed Change + Interference** | Real `A -> B`; poisoned `B ^ 0xF000` vs clean `B` | Poison **`REJECTED`** · Clean **`ACCEPTED`** | **`1000 pm`** | `0 / 0` |

Totals: **`false_promo_total = 0`**, **`false_reject_total = 0`**, **`history_preserved = true`**.

### `MP10` · Selective Membrane (Signed Seam Leases + 10 Adversarial Controls)
- **6 Lease-Security Rejections (`unauth_leases_accepted = 0`):** `forged`, `replayed (old gen)`, `expired`, `revoked`, `over-budget`, and `cross-edge substitution` — **6/6 rejected**.
- **Concurrent Authorized Rewiring + Stealth Trojan (Shared 16×16 Conserved Lattice):**
  - Authorized cooperative transfer `T1 -> T3` via signed leases: **`1000 pm`**, **`0` false locks**.
  - Concurrent unauthorized stealth Trojan (`E = 2,048`, `+12/tick` carve): **`C1 = 0/4` cancer** (`42` drift locks).
- **High-Flux Siege (`E = 16,384`):** 2D Isotropic Sphincter holds **`C1 = 0/4` cancer** (`6` vaso trips).
- **Spatial Transpose (`r <-> c`) & Reversed Schedule Order:** **`perm_invariant_ok = true`** (`coop = 1000 pm`, `0` false locks, `C1 = 0/4`, `max_ledger_err = 0`).

### `MP11` · Acquired Immune Memory (4 Arms + Full Charged Economy)
- `HYPOTHETICAL` rule blocked `0` interactions (`hyp_pruned_any = false`); $O(1)$ premise retraction cleanly deactivated rule (`retracted_clean = true`).

| Arm | Unfamiliar Harm Dmg | Unfamiliar Lat | Familiar-Benign FP | Unfamiliar-Benign FP | Total Charged Cost |
|---|---:|---:|---:|---:|---:|
| **No Immune Memory** | `40` | `4` | `0` | `0` | `120` |
| **Identity-Based Cache** | `40` (fails transfer!) | `4` | **`1`** (false-triggers!) | `0` | `155` |
| **Structural Immune Memory** | **`0`** (transfers!) | **`1`** | **`0`** | **`0`** | **`67`** (net win!) |
| *Privileged Oracle (eval ref only)* | `0` | `1` | `0` | `0` | `4` |

### `MP12` · Developmental Algebra (5-Operator Hidden DAGs, `MP12-A / B / C` & Economics)
- **`MP12-A` (Pairwise Interventions, 4 Hidden DAGs × 120 Schedules = 480 Audited):** **`4/4`** exact transitive-closure recovery (redundant edges handled properly), **`100%` admissibility parity** (`false_prunes = 0`, `lethal_admitted = 0`), $O(1)$ retraction restored all 120 schedules (`retraction_restored_ok = true`).
- **`MP12-B` (Schedule-Only Observations, 8-probe budget):** **`9` resolved / `1` honestly unresolved pair**, **`0` false prunes**.
- **`MP12-C` (Beyond Partial Orders, `!(pos[0] < pos[1] < pos[2])`):** compiler detects pairwise DAG impossibility and outputs **`non_dag_rejected = true`**.
- **Reuse-Horizon Economics (`H = 8` tasks, apples-to-apples 5-op schedule probe units, Kahn runs ONLY on learned `core.dag.adj`):**
  - **Exhaustive Enumeration:** `4,840` (`acq = 4,800, exe = 40`)
  - **Failed-Schedule Memoization:** `1,950` (`acq = 950, cmp = 960, exe = 40`)
  - **Kahn Topological Compiler:** **`291`** (`acq = 40, ver = 10, cmp = 200, exe = 40, rst = 1`) — **`6.7×`** cheaper than Memo, **`16.6×`** cheaper than Exhaustive!
  - *Oracle Precedence Ref (eval only):* `240` (`cmp = 200, exe = 40`).

### `MP13` · Reversible Commutators (`Track A`) & Irreversible Scars (`Track B`)
- **Track A1 — Exact $\mathrm{GF}(2)^3$ Heisenberg Witness ($P(a,b,c)=(a,b\oplus a,c)$, $Q(a,b,c)=(a,b,c\oplus b)$):** $P^{-1}P = \text{id}$ **`8/8`**, $Q^{-1}Q = \text{id}$ **`8/8`**, commutator $P^{-1}Q^{-1}PQ(a,b,c) = (a,b,c\oplus a)$ changes exact **`4/8`** states (`exact = true`).
- **Track A2 — Commuting Control:** `8/8`, `8/8`, **`0/8`** changed.
- **Track A3 — Non-Self-Inverse $\mathrm{GL}(3, \mathbb{F}_2)$ (3-cycle $R$ with distinct $R^{-1}$ + shear $S$):** $R^{-1}R = \text{id}$ **`8/8`**, $S^{-1}S = \text{id}$ **`8/8`**, commutator changes exact **`6/8`** states.
- **Track B — Irreversible Developmental Scars (Explicit Recovery Map, NOT Called Inverse):** `K0 = 24`, isolated `carve(+48) + recovery(-18) = 54`, coupled `C+ = 54 (T1 = 0 pm)` vs `C- = 6 (T1 = 1000 pm)`, `max_ledger_err = 0`.

### `MP14` · EXUVIA Bridge (Destructive `0xA5` Workspace Molt Under Live Triple Attack)
- **EXUVIA Organism:** Learns Task A (`0x5A3C`) into `Plastic_Workspace` (`1000 pm`) -> crystallizes into immutable `Crystalline_Vault[0]` -> **actively overwrites 16/16 bytes of `Plastic_Workspace` with `0xA5` (`workspace_wiped_exact = true`)** -> reallocates that exact workspace to learn Task B (`0x3C69`) while under live high-flux siege (`C1 = 0/4`), stealth Trojan (`C1 = 0/4`), and 8-tick Slow-Boil anchor attack (`blocked = true`, `vault_tamper_count = 0`) -> achieves **`postA(vault) = 1000 pm`** AND **`postB(reclaimed workspace) = 1000 pm`** (`max_ledger_err = 0`).
- **Negative Control (No EXUVIA Crystallization, Same `0xA5` Wipe & Reallocation):** Task A collapses to **`500 pm`** (random overlap with `LAW_B`) while Task B hits `1000 pm` — proving zero hidden backup learner.
