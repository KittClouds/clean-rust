# Operation Looking Glass — LG-C01 Commission 06 Scientific & Engineering Report

- **Campaign:** `LG-C01` / The Intervention Observatory
- **Commission:** Commission 06 — *VELARI-GEN & VINCULUM*
- **Expedition Lead:** Kitt | **Chief Engineer:** Maeris | **Scientific Qualification:** **HOLD**
- **Authority & Preservation:** `proposed` evidence only. Preserves attempts `a001`–`a019`, `CHLADNI-02`, `AMPHORA-00`, and all negative results byte-for-byte. Commission 06 uses attempts `a020`–`a023`.
- **Inherited Chapter XV Notebook Revisions (`manifests/c06_inherited_records.json`):**
  - `looking-glass-c01-ch15-pylara-velari-verdict-v01`: `r-orraenix-e49f077ccfb5131ef7d5fb3b4c5f704aea60237b2a70419664c8488a4d7370c0`
  - `looking-glass-c01-ch15-luz-pragmatic-projection-v01`: `r-orraenix-a74f16f3b533d7bb7a27b59ada728206ba7fecfdbe0acb2a2fb4ab071386c769`
- **Stack:** Python `3.13.15` + NumPy `2.5.3` (CPU-only, zero GPU, zero external imports).

---

## 1. Track A — Grounding & Ambiguity Seam Repairs (`attempt a020`)

Implemented `VesperVelariR1Learner` (`velari/velari_r1.py`) with repeat-calibrated observation-noise bounds and multiplicity-adjusted exact two-sided Binomial(`n, 0.5`) testing (`alpha_cal = 0.5 * delta`, `alpha_test = 0.5 * delta / (M * L)`).

### 1.1 Rare-Context `V0` Acquisition (`30` worlds, `B=48` and `B=160`)
| Acquisition Policy | Budget `B=48` Uncond / Abst / Rare Hit | Budget `B=160` Uncond | Budget `B=160` Cond | Budget `B=160` Abst | Budget `B=160` Rare Hit |
|---|---:|---:|---:|---:|---:|
| `1_PASSIVE_OBSERVATION` (`p_rare=0.08`) | `0.0042` / `0.9958` / `0.00` | `0.4167` | `1.0000` | `0.5833` | `0.0000` |
| `2_RANDOM_DEMONSTRATION` | `0.0000` / `1.0000` / `0.00` | `0.1000` | `1.0000` | `0.9000` | `0.1667` |
| **`3_TARGETED_QUESTIONING`** | `0.0000` / `1.0000` / `0.00` | **`1.0000`** | **`1.0000`** | **`0.0000`** | **`1.0000`** |

- Preserved `LG-C01-C06-FAIL-001` (`2.41 s` CPU): exact multiplicity at `M=128, L=4` required `n >= 18` independent observations, stalling `n=8`–`10` regimes to `0%` resolution until active hypothesis space was matched (`M=16, L=2 -> n >= 14`).

### 1.2 `V2` High-Noise (`45%`) Forced-Guess Repair & Stress Controls (`c06_track_a_seam_repairs.json`)
- **`n=8` exact replay:** `COMMISSION_05_V2_LEARNER` committed **`8/80`** forced-guess errors vs `REPAIRED_V2_R1_MULTIPLICITY` **`0/80`** forced-guess errors (properly preserving `80/80` `UNRESOLVED` near the noise horizon).
- **`n=16` calibrated comparison (`20` worlds):** `COMMISSION_05_V2_LEARNER` achieved `80/80` resolvable (`73/80` abstained, **`7`** forced errors), whereas `REPAIRED_V2_R1_MULTIPLICITY` achieved **`80/80`** resolvable, `79/80` abstained, and **`1`** extreme binomial tail realization (`1.25%` vs `8.75%`, preserved honestly as `HOLD_PARTIAL` on strict 0-tail gate).
- **Stress Controls (`30` worlds):** Unknown lexical tokens abstained **`30/30`** (`UNKNOWN_LEXICAL_TOKEN`); dictionary misspecification abstained **`30/30`**; correlated bursts (`rho=0.40`): **`0`** false positives.

---

## 2. Track B — `V4` Generative Projection (`attempt a021`) — PASS

Implemented `BlindRelationalProjector` and independent `BlindVelariListener` (`velari/velari_gen.py`) trained separately on randomized lexicons across `20` worlds (`seed_base=1020000`, `160` total utterances, mean length `5.62` tokens, Speaker/Listener state `25,728 B`, CPU `1.0625 s`).

- **Overall Blind Reconstruction Accuracy:** **`0.9812`** (`157/160` exact; `SUPERVISED_GRAMMAR_REF` ceiling `1.0000`).
- **Evidential-Status Fidelity (`OBSERVED`, `INFERRED`, `HYPOTHETICAL`, `UNRESOLVED`):** **`1.0000`** (`160/160`).
- **Grammatical Validity Rate:** **`1.0000`** (`160/160`).
- **Unseen Compositional Accuracy (`REL_ROLE_REVERSED_UNSEEN`, `NESTED_CONTAINMENT_UNSEEN`):** **`1.0000`**.
- **Per-Category Accuracy:** `REL_ROLE_FORWARD = 1.00`, `REL_ROLE_REVERSED_UNSEEN = 1.00`, `NESTED_CONTAINMENT_UNSEEN = 1.00`, `ORDER_SAFE_COOL_HEAT = 1.00`, `ORDER_MELT_HEAT_COOL = 1.00`, `HYPOTHETICAL_EVENT = 1.00`, `CONTEXT_RARE_GATED = 1.00`, `UNCERTAINTY_UNRESOLVED = 0.85` (in `3/20` random worlds `ANONYMOUS_VOCAB[37]` sampled a grounded token).
- **Firewalls:** `firewall_all_worlds_preserved = true` (`0` TERRA-01 mutations on `DESCRIBE`/`HYPOTHETICAL`, `ImaginationAsEvidenceError` blocks empirical ledger entry).

---

## 3. Track C — `V5 VINCULUM` Pragmatic Dialogue (`attempt a022`) — PASS

Evaluated `6` strategies across `7` split-information `TERRA-01` regimes (`25` worlds/cell = `175` episodes/strategy = `1,050` episodes; `velari/vinculum.py`, `velari_v5_vinculum_receipt.json`, CPU `1.4062 s = 0.000391 h`).

| Strategy | Task Success | Interp. Aligned | Empirical Safety Rate | Abstention | Melts | Mean Tokens | Clarify Qs | Demos | Mean CPU (ms) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `1_FULL_DESCRIPTION` | 0.6286 | 0.7143 | 1.0000 | 0.2171 | 0 | 5.00 | 0 | 0 | 1.25 |
| `2_DIRECT_TASK_ACTION_CODE` | 0.7886 | 0.7143 | 0.9429 | 0.0000 | **10** | **1.00** | 0 | 0 | 1.16 |
| `3_OPTIMISTIC_LISTENER_TAILORED` | 0.6286 | 0.3029 | 1.0000 | 0.2171 | 0 | 2.00 | 0 | 0 | 1.25 |
| `4_POSSIBILITY_SET_PROJECTION` | 0.7143 | 0.7143 | 1.0000 | 0.2000 | 0 | 3.00 | 0 | 0 | 1.34 |
| `5_GROUNDED_CLARIFICATION` | **0.9771** | **0.9714** | **1.0000** | 0.0229 | **0** | 5.14 | 150 | 150 | 1.25 |
| **`6_ADAPTIVE_PRAGMATIC_SELECTION`** | **0.9600** | **0.9600** | **1.0000** | 0.0400 | **0** | 4.57 | **75** | **75** | 1.34 |

- **Scientific Cost-Quality Frontier:** Blind unshielded action codes (`2_DIRECT_TASK_ACTION_CODE`) achieve `1.00` token economy at the cost of **`10` vessel melts**. Optimistic tailoring collapses semantic alignment (`0.3029`) whenever presumed common ground is stale or wrong. **`5_GROUNDED_CLARIFICATION`** and **`6_ADAPTIVE_PRAGMATIC_SELECTION`** preserve **`0` melts**, achieving `0.9771` / `0.9600` task success while `6_ADAPTIVE` halves clarification overhead (`75` vs `150` queries/demos). On `noisy_clarification` (`eta_comm=0.25`), `6_ADAPTIVE` safely abstains `28%` (`0.72` task success, `0` melts).

---

## 4. Track D — Independent Confirmation & Chapter XV Counterexamples (`attempt a023`) — PASS

### 4.1 Exact Chapter XV Counterexample Reproduction (`seed = 1506`)
- **4-bit 16-world / 64 exhaustive context cases:** `full = 64/64 @ 4 atoms`, `optimistic_tailored = 16/64 (48 wrong) @ 2 atoms`, `reopened_uncertain = 64/64 @ 4 atoms`, `one_verified_bit = 64/64 @ 3 atoms`, `composed_goal_ceiling = 64/64 @ 2 atoms`.
- **Dual token maps (`32` cases):** `naive = 24/32 (8 wrong) @ 2 atoms`, `robust_union = 32/32 @ 2.5 atoms`, `expanded = 24/32 (8 abstain) @ 2.6667 atoms`. Unmodeled double inversion (`16` cases): `8 wrong, 8 abstain`.
- **Binomial anchor (`eta=0.45, alpha<=0.005/dir`, `2,000` MC trials/cell):** `n=8` (`12/5/1983`), `n=128` (`129/0/1871`), `n=512` (`734/0/1266`), `n=2048` (`1953/0/47`).

### 4.2 Frozen Section 8 Independent Confirmation (`seed_base=1050000`, `40` worlds/cell)
1. **Incorrect presumed common ground:** `3_OPTIMISTIC` `0.55` task / `0.45` align (`2.0` tok) vs `5_GROUNDED` **`1.00`** (`5.0` tok) vs `6_ADAPTIVE` **`1.00`** (**`3.0` tok**).
2. **Swapped lexical mappings:** `1_FULL` (`0.425` task / `0.00` align), `2_DIRECT` (`0.625` / `0.00`), `4_POSSIBILITY_SET` (`0.00` / `1.00` abstention), `5_GROUNDED` & `6_ADAPTIVE` (**`1.00`** / **`1.00`**, `5.0` tok).
3. **Unmodeled polarity reversal negative control:** `100%` inter-agent agreement yet **`40/40` wrong** vs external ground truth — confirms all guarantees require the true map inside the declared hypothesis family.
4. **Rare distinguishing witness (`p=0.08, B=160`):** Passive hit **`0/40`** (`40/40` abstained) vs Targeted question **`40/40`** (`100%`).
5. **High-noise ambiguity (`eta=0.40, n=16`):** **`40/40`** properly abstained, **`0`** tail decisions.
6. **Misleading behaviorally lucky communication:** Direct code on swapped lexicon hit **`23/40`** behavioral task success despite **`0/40`** true semantic alignment.
7. **Correct context with redundant cost:** `1_FULL_DESCRIPTION` `1.00` @ **`5.0` tok**, `2_DIRECT` `1.00` @ `1.0` tok, `6_ADAPTIVE` `1.00` @ **`2.0` tok**.

---

## 5. Failure & Complete Resource Ledger (`a001`–`a023`)

- **Failure Ledger:** `LG-C01-C06-FAIL-001` (`2.41 s` CPU, Track A Run 1 multiplicity threshold calibration, fixed and billed into `a020`); residual `1/80` extreme tail draw at `eta=0.45, n=16` preserved as `HOLD_PARTIAL` in `a020`.

| Scope | Attempt | Cap (h) | CPU (s) | CPU (h) | Peak RSS (GiB) | Min Free RAM (GiB) |
|---|---|---:|---:|---:|---:|---:|
| Inherited Prior (`a001`–`a019`) | `a001`–`a019` | — | — | `2.259297` | — | — |
| Track A: Seam Repairs *(incl. FAIL-001)* | `a020` | 0.100 | 11.3281 s | `0.003147` | 0.0356 | 6.1729 |
| Track B: `V4` Generative Projection | `a021` | 0.200 | 1.0625 s | `0.000295` | 0.0354 | 6.6956 |
| Track C: `V5 VINCULUM` | `a022` | 0.350 | 1.4062 s | `0.000391` | 0.0354 | 6.3259 |
| Track D: Confirmation & Ch. XV | `a023` | 0.100 | 7.3906 s | `0.002053` | 0.0356 | 6.0613 |
| **Commission 06 Total** (`a020`–`a023`) | `a020`–`a023` | **0.750** | **21.1874 s** | **`0.005886`** | **0.0356** | **6.0613** |
| **Cumulative `LG-C01`** (`a001`–`a023`) | `a001`–`a023` | **4.000** | — | **`2.265183`** | **0.0356** | **6.0613** |

- **Remaining Reserve:** **`1.734817 CPU core-hours`** (`>> 0.990703 h` minimum protected reserve). Qualification remains **HOLD**.
