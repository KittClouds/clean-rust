# HM00-OPEN-PROBLEMS-AND-COUNTEREXAMPLES-V01
## HAIL-MARY-00 · Commission 01 · Deliverable 6

**Campaign:** `hail-mary-hm00-eden-design-v01` (Summit Camp S0–S1)  
**Scientist:** Rai | **Research Engineer:** Hildi  
**Status:** `PROPOSED / DESIGN ONLY / HOLD`

---

## 1. Proven Pre-Execution Seam Counterexamples (Smallest Concrete Witnesses)

These six minimal counterexamples are already established analytically / via donor inspection prior to any Summit implementation and directly shape EDEN's contracts:

| ID | Minimal Counterexample | What It Falsifies | Mandatory Contract Fix |
|---|---|---|---|
| **CX-01** | **Belnap $\top \land \bot = \mathbf{f}$ & $\top \lor \bot = \mathbf{t}$** (`body.rs:94-95`, verified in `verify_hm00_math.py`) | Mapping CHIASMA `INVALID` ($H_t=\emptyset$) $\to \top$ `(1,1)` and `UNKNOWN` $\to \bot$ `(0,0)` | Keep epistemic world-cell emptiness & verdict spread orthogonal to intra-world Belnap `(pos, neg)` truth planes (`Rule B.1`). |
| **CX-02** | **2-World $\times$ 2-Program Cross-Term** ($J_t = \{(x_0,\pi_0), (x_1,\pi_1)\}$ vs $H_t \times V_t$, verified in `verify_hm00_math.py`) | Tracking CHIASMA world cell $H_t$ separately from Grimoire version space $V_t$ | Maintain coupled joint feasibility $J_t \subseteq \mathcal{X} \times \mathcal{P}_{\text{prog}}$; forbid independent marginal Cartesian recombination. |
| **CX-03** | **Level-2 Present Equivalence / Level-3 Continuation Divergence** (`ABYSS BCI-01` 4-world cover loss: `AC --b/1--> C --b/1--> EMPTY`) | Merging states that agree only on current verdict $g(x)$ without checking next-step transition language | Quotient compression over $J_t$ requires independent **Level-3 continuation congruence** checks before admission. |
| **CX-04** | **Constant-Free Expressibility Hole** (`GR04R2` report §3: `58/766` sets satisfiable only by constants `True`/`False`) | Omitting `Op::True`/`Op::False` in candidate synthesis grammars | EDEN grammar explicitly includes `Op::True` and `Op::False` inside `Grimoire` synthesis search. |
| **CX-05** | **Eager Recruitment & Eager Anchor Bloat** (`GR04R2` eager 4-def `8.6x` slowdown + Cross `1.24x` loss; `LE-05` `CoupledEye` `16.41 MB` eager row bloat) | Assuming every retained capability or full-support sensor speeds up future solving | Require bounded selectivity probes (`GR-04R2` probe), strict `RESOURCE_LIMIT` memory caps, and lazy $J_t$ expansion; preserve `H0` strong baseline. |
| **CX-06** | **Query-Identical / Developmental-Divergent Twins** (`CA-4` P4 & `CMM-01` $(e, K)$ witness: $0.0$ pre-update query diff, `1.0637` post-update divergence) | Inferring compatibility or developmental equivalence from static input–output queries alone | Developmental transplantation (`HM-05`) and calibration (`HM-06`) must verify post-update dynamical response, not query behavior alone. |

---

## 2. Anticipated Failure Archetypes During Summit `S4` (Prepared Descent Triggers)

If Summit Camp (`H3`) executes under future authorization, these exact failure signatures map directly to the lower Camps:
1. **Self-Reinforcing Epistemic Bias Loop (`Oculus <-> Logos` Corruption):** Controller prefers cheap/biased observations (`OBS_COARSE`) that leave $|J_t|$ unresolved while recruiting familiar cross-regime macros (`def_k`), producing fast wrong answers unless external `Examiner` penalizes uncertified commits $\to$ **Triggers descent to `HM-07 Synapse` & `HM-02 Oculus`**.
2. **RL Overhead Inversion:** Controller reduces `Grimoire` search steps by `30%`, yet dense $d_{\text{model}}^2$ `Plastic CTM` ticks + world-model passes cost `3x` total CPU time over `H0` $\to$ **Triggers descent to `HM-04 Instinct` (`GRU` vs sparse-sync `CTM` vs `H0`)**.
3. **Matched-Information Neural Null (`AE-04R R05` Echo):** `H3` shows no gain over `H4` (budget-matched neural-only) OR no gain over `H0` (deterministic `Interval::query` + bounded probe coordinator) $\to$ **Preserved honestly via `HM-07` $J_{\text{interaction}}$ and `H0`/`H4` parity gates**.

---

## 3. Unresolved Mathematical & Architectural Questions for Rai's Adjudication

Before **S2 (`Organism specification`)** and **S3 (`Feasibility fixtures`)** are commissioned, five concrete design questions require Scientist disposition:

1. **Question Q1 (Factorized Joint State Representation Beyond $|J_t| \le 64$):**  
   When scaling EDEN from single-word ($|J_0| \le 64$) to `4,096`-pair joint worlds, should factorized representation prioritize **explicit symmetric orbit quotients** (`AE-04R` relabeling classes), **conjunctive ZDD blocks** (`GR-04R2 family.rs`), or **symbolic affine sets** (requiring separate recovery/implementation of CHIASMA Symbolic/Geometric studies)?
2. **Question Q2 (Granularity of Cross-Lifetime Continuity in $\mathcal{E}_t$ vs $\mathcal{L}_t$):**  
   When a task $e \to e+1$ occurs inside *the same* latent $\pi$ regime (`STATIONARY_WORLD`), should the organism be allowed to retain $\pi$-identification receipts across tasks (`cumulative investigation` within a lifetime), or should each task wipe $\pi$-beliefs while preserving only $\mathcal{L}_t$ syntactic definitions (making intra-lifetime adaptation purely `HM-06` library growth)? *Both regimes answer distinct questions — which is primary for `HM-00`?*
3. **Question Q3 (Plastic CTM Parity Deviation Governance):**  
   Because `cmm-01` explicitly flags `numerical_parity_established = false` and local PyTorch `2.11` differs from upstream `2.6/2.9`, should `H3` implement a clean-room self-contained **Plastic-Sync RL Cell** calibrated directly against fixed seed fixtures in `HM-00` (disclosing non-identity with upstream `plastic-rnns`), or must `cmm-01` cross-version parity close first?
4. **Question Q4 (Fair Neural-Only Parity Baseline `H4`):**  
   In `H4` (no CHIASMA/Grimoire organs), should the action space flatten down to atomic environment queries + raw program string emission, OR allow `H4` to call the exact `GRIM_EXEC` evaluator oracle directly on candidate ASTs (testing specifically whether *CHIASMA uncertainty tracking + Grimoire bit-plane search/acquisition* beats trial-and-error RL)?
5. **Question Q5 (Stopping Rules & Sparse Reward Shaping in `Joint RL`):**  
   Should `H1`–`H3` initially receive dense intermediate metabolic feedback ($C_{\text{obs}}, C_{\text{compute}}$) plus verified organ deltas ($-\Delta \log |J_t|$, search-step reductions) as shaping signals (`L_pred + L_cons`) alongside sparse end-of-task verification reward, or strictly sparse verification rewards to prevent short-horizon query minimization loops?
