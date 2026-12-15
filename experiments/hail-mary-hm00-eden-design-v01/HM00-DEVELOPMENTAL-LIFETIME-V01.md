# HM00-DEVELOPMENTAL-LIFETIME-V01
## HAIL-MARY-00 · Commission 01 · Work Package D

**Campaign:** `hail-mary-hm00-eden-design-v01` (Summit Camp S0–S1)  
**Status:** `PROPOSED / DESIGN ONLY / HOLD`

---

## 1. Distributed Creature Capability Bundle $\mathcal{C}_t$

Following **FIREFLY CA-4** (`S = (e, d, m)` extraction), **CMM-01** (`alpha, beta` synchronization), **CHIASMA LE-01** (`AuthorityScope`), **Grimoire GR-04R2**, and **Chrysalis V02**, the organism's total state decomposes strictly into **five distinct capability compartments**:

$$\mathcal{C}_t = \big(\, z_t,\; W_t^{\mathrm{plastic}},\; \theta_t,\; \mathcal{L}_t,\; \mathcal{E}_t \,\big)$$

| Compartment | Nature & Representation | Mutability Law | Persistence & Storage Format |
|---|---|---|---|
| **$z_t$** (Activation / Synch) | Recurrent hidden state + Plastic CTM accumulators $(\alpha_t, \beta_t)$ | Updated every tick $t$; zeroed on context wipe | Ephemeral / volatile within an investigation or compactly wiped between tasks |
| **$W_t^{\mathrm{plastic}}$** | Fast episode-adaptive synaptic weights / projective `(e, K)` adapters | Updated inside a task & across stable lifetime tasks without modifying $\theta_t$ | Serializable float32 tensor packet (`Chrysalis` checkpoint) |
| **$\theta_t$** | Slow learned RL policy & internal world-model parameters $F_\theta, P_\phi$ | Updated during authorized `TRAIN`; **strictly frozen during `EVAL` / `TRANSFER`** | Content-hashed read-only checkpoint (`sha256` pinned) |
| **$\mathcal{L}_t$** | Grimoire acquired definitions, syntactic templates, probe utilities & CHIASMA quotient caches | Grows via `RETAIN`; pruned via `CONSOLIDATE` (`Promotion Debt` ledger) | Indexed AST + bit-plane templates (`Chrysalis` compacted + `universe_hash` metadata) |
| **$\mathcal{E}_t$** | Admitted observation receipts, `(x, pi)` witness sets $J_t$, & provenance certificates | Append-only per immutable regime; **strictly invalidated on `universe_hash` change** | `LE-01` provenance ledger (`registry_gen`, `evidence_gen`, `universe_hash`, `digest`) |

---

## 2. Boundary Admission & Survival Matrix Across Developmental Transitions

| Boundary Transition | $z_t$ | $W_t^{\mathrm{plastic}}$ | $\theta_t$ | $\mathcal{L}_t$ (Definitions & Quotient Rules) | $\mathcal{E}_t$ (Receipts & World Truths) |
|---|---|---|---|---|---|
| **Intra-Episode Step ($t \to t+1$)** | Retained | Updated cleanly | Frozen | Retained; candidate definitions active | Append new receipt $r_t$; monotonic filter $J_{t+1} \subseteq J_t$ |
| **Task Boundary within Same Regime ($e \to e+1$)** | Reset ($z_0$) or Carried (diagnostic) | Retained (tested vs wiped control) | Frozen (EVAL) / Updated (TRAIN) | **Survives** across tasks; recurring shapes testable via bounded probe | Ephemeral local $x$-state resets; static regime $\pi$-constraints carry only if $\mathcal{E}_t$ provenance says `regime_invariant` |
| **Context Destruction & Cold Restart (`HM-I06`)** | **Destroyed** ($z \leftarrow 0$) | Preserved or Destroyed (separate arms) | Preserved | Reloaded cleanly from disk bytes (Chrysalis/CA-4 parity) | Reloaded cleanly only with SHA-256 verification; raw trajectory transcripts wiped! |
| **World Shift / Transplantation ($A \to B \to C$)** | **Destroyed** | Reset **OR** transplanted (explicit `HM-05` arm!) | Preserved (`frozen`) | **Syntactic patterns (`op`-abstracted AST skeletons) MAY cross cleanly**, stripped of old `universe_hash` truth claims! | **MUST BE INVALIDATED (`WrongScope` / `StaleEvidence`).** Transferring old world receipts into a new universe is strictly forbidden! |
| **Return-to-Origin Retention Audit ($A \to B \to A'$)** | Destroyed | Snapshot A vs Post-B restored/retained | Preserved | Verify prior World-A definitions retained after World-B experience without silent corruption (SEAM-02 / CA-4 `C w = b` obligation) | Verified fresh against restored World-A `universe_hash` |

---

## 3. Provenance & Evidence Applicability Laws

1. **No Receipt Laundering Across Worlds:**
   Adapting `le01_contract.rs` (`AuthorityScope`) and `body.rs` (`Refusal::StaleEvidence | WrongScope`), every entry in $\mathcal{E}_t$ carries `{universe_hash, regime_epoch, receipt_seq}`. Any mismatch with the live EDEN environment header triggers automatic refusal **`WRONG_SCOPE`** before reading cached truth values.
2. **Distinguishing Unfamiliar Worlds vs Permuted Surfaces (`HM-05` Protocol):**
   - **Permuted Surface ($A_{\text{perm}}$):** Same relational grammar and action physics, randomized opaque tokens (`op_0 <-> op_2`). Pure syntactic skeleton in $\mathcal{L}_t$ transfers via permutation probe; $\mathcal{E}_t$ must be reacquired!
   - **Cost-Inverted World ($A_{\text{obs-expensive}} \to B_{\text{comp-expensive}}$):** Identical math, $4\times$ shifted cost vector (`OBS` vs `Compute`). Tests whether $\theta_t$ and $W_t^{\mathrm{plastic}}$ adapt investigative policy cleanly or stay rigid!
   - **Alien Grammar ($C_{\text{novel}}$):** Unseen action semantics / arities. Tests learning-to-investigate speedup between *experienced-but-context-wiped* creature ($\theta_t$ kept, $\mathcal{L}_t$ & $\mathcal{E}_t$ stripped) vs *genuinely naive randomly initialized* baseline!
3. **Preservation & Debt Accounting (`HM-I01` / `HM-I04`):**
   Every `RETAIN(def)` opens explicit maintenance/probe debt tracking cumulative overhead (`GR-04R2` lesson: keeping unused or harmful defs degrades future search up to `8.6x`!). Consolidating or retiring harmful/obsolete items cleanly via `CONSOLIDATE` is explicitly rewarded only when measured lifetime cost drops on subsequent held-out tasks!
