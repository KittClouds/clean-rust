# HM00-EPISTEMIC-COMPUTATIONAL-SEAM-V01
## HAIL-MARY-00 · Commission 01 · Work Package B

**Campaign:** `hail-mary-hm00-eden-design-v01` (Summit Camp S0–S1)  
**Status:** `PROPOSED / DESIGN ONLY / HOLD`

---

## 1. Fundamental Semiotic Separation: Belnap–Dunn $\mathbf{4}$ vs. CHIASMA Feasibility

Grimoire (`SISA-K0` and `GR-04R2 body.rs`) evaluates quantifier-free propositions per world using **Belnap–Dunn four-valued bit-planes**:
$$\text{Planes} = (p_\varphi, q_\varphi) \in \{0,1\}^W \times \{0,1\}^W, \quad \text{val}_x(\varphi) = (p_\varphi[x], q_\varphi[x]) \in \mathbf{4}$$
with $\mathbf{t}=(1,0)$, $\mathbf{f}=(0,1)$, $\bot=\text{Neither}=(0,0)$, $\top=\text{Both}=(1,1)$, negation $\neg(p,q)=(q,p)$, conjunction $(p_1\land p_2,\, q_1\lor q_2)$, disjunction $(p_1\lor p_2,\, q_1\land q_2)$.

CHIASMA (`BCI-01`) tracks **epistemic feasibility cells** $H_t \subseteq \mathcal{X}$ updated via deterministic observation transitions:
$$P_{(a,r)}(H) = \{\, T_a(x) \mid x \in H \text{ and } R_a(x) = r \,\}$$

### Why These Two Calculi Cannot Be Equated Syntactically
1. **Intra-world Gap $\bot$ $\neq$ Inter-world `UNKNOWN`:** Inside a fixed world $x$, $\text{val}_x(\varphi)=(0,0)$ means internal evidence in $x$ neither supports nor opposes $\varphi$. Inter-world `UNKNOWN` means $|H_t|\ge 2$ contains concrete worlds $x_1, x_2 \in H_t$ whose verdicts disagree ($g(x_1) \neq g(x_2)$).
2. **Paraconsistent Conflict $\top$ $\neq$ Empty Cell `INVALID`:** Inside a non-empty world $x$, $\text{val}_x(\varphi)=(1,1)$ evaluates normally in four-valued logic (`grimoire-forge/src/body.rs:94-95`). In `scratch/verify_hm00_math.py`, we directly verify:
   $$\top \land_{\text{BD}} \bot = (1,1)\land(0,0) = (0,1) = \mathbf{f}, \qquad \top \lor_{\text{BD}} \bot = (1,1)\lor(0,0) = (1,0) = \mathbf{t}$$
   Equating $\top$ with CHIASMA `INVALID` ($H_t = \emptyset$) and $\bot$ with `UNKNOWN` would make "empty-cell contradiction $\land$ uncertainty = logically FALSE" and "$\lor$ uncertainty = logically TRUE" — a catastrophic logical soundness failure!

**Contract Rule B.1 (Orthogonal Typing):** Every candidate evaluation returns a **typed product state** $(\text{epistemic\_status}(H_t, g),\; \Pi_{H_t}(\varphi))$, never collapsing $(p,q)$ planes into CHIASMA feasibility or vice versa:
- $H_t = \emptyset \implies$ strictly CHIASMA **`INVALID`** (no further logical valuation permitted on empty world set).
- $H_t \neq \emptyset \implies$ partition $H_t$ by $\text{val}_x(\varphi) \in \{\mathbf{t}, \mathbf{f}, \bot, \top\}$:
  - **`ESTABLISHED(v)`:** All $x \in H_t$ share identical classical/Belnap value $v \in \{\mathbf{t}, \mathbf{f}\}$.
  - **`ESTABLISHED_PARACONSISTENT` / `INTERNAL_GAP`:** All $x \in H_t$ agree on $\top$ or agree on $\bot$ (distinct diagnostic flags).
  - **`UNKNOWN` (Ambiguous):** $\exists x, x' \in H_t$ with distinct values $\text{val}_x(\varphi) \neq \text{val}_{x'}(\varphi)$ (triggers optional `NEEDS_ACQUISITION` if an observation action $a \in \mathcal{A}_{\text{ocular}}$ splits $\{x \in H_t\}$!).

---

## 2. Exact Finite Joint World–Program Feasibility ($J_t$)

When both latent initial/current world state $x \in \mathcal{X}$ AND hidden relational semantics / primitive bijection $\pi \in \mathcal{P}_{\text{prog}}$ are unknown simultaneously, separate CHIASMA world tracking and separate Grimoire version-space tracking **lose joint coupling**.

Define the **Joint Epistemic–Computational State**:
$$J_t \subseteq \mathcal{X} \times \mathcal{P}_{\text{prog}}$$
Upon executing observation or computational test $(a, \text{args})$ and receiving public receipt $r_t = R_a(x, \pi)$, both components advance jointly:
$$J_{t+1} = \big\{\, (T_a(x, \pi),\, \pi) \;\big|\; (x, \pi) \in J_t \;\text{ and }\; R_a(x, \pi) = r_t \,\big\}$$
(assuming episodic laws $\pi$ are stationary intra-episode; regime transitions $\mathcal{T}_{\text{env}}$ across tasks are modeled separately in Work Package D).

### Constructive Counterexample Proving Marginal Projection Loss ($J_t \subsetneq H_t \times V_t$)
Verified in `scratch/verify_hm00_math.py`:
- Let $\mathcal{X} = \{x_0, x_1\}$, $\mathcal{P} = \{\pi_0, \pi_1\}$.
- Define receipt function $R_a(x, \pi) = 1$ on $(x_0, \pi_0)$ and $(x_1, \pi_1)$, and $0$ on $(x_0, \pi_1)$ and $(x_1, \pi_0)$.
- Target objective verdict: $g(x, \pi) = 1$ iff $(x_0, \pi_0)$ or $(x_1, \pi_1)$.
- After observing $r_a = 1$:
  - **Exact Joint State:** $J_t = \{(x_0, \pi_0),\, (x_1, \pi_1)\}$. Every $(x,\pi) \in J_t$ yields $g(x,\pi) = 1 \implies$ Verdict is **`ESTABLISHED(1)`**!
  - **Separate Marginal Projections:** CHIASMA alone keeps $H_t = \text{proj}_{\mathcal{X}}(J_t) = \{x_0, x_1\}$; Grimoire alone keeps $V_t = \text{proj}_{\mathcal{P}}(J_t) = \{\pi_0, \pi_1\}$. Recombining $H_t \times V_t = \{(x_0,\pi_0),(x_0,\pi_1),(x_1,\pi_0),(x_1,\pi_1)\}$ re-introduces spurious cross-pairs $\{(x_0,\pi_1), (x_1,\pi_0)\}$ evaluating $g = 0$, falsely degrading **`ESTABLISHED(1)`** to **`UNKNOWN`**!

```mermaid
flowchart LR
  Obs["Observation Receipt r_t"] --> Joint["Joint State J_t <= X x P"]
  Joint -->|"Exact Coupling"| Eval["Evaluates target g(x, pi) cleanly"]
  Joint -->|"Projection"| H["H_t = proj_X(J_t)"]
  Joint -->|"Projection"| V["V_t = proj_P(J_t)"]
  H --> Cart["H_t x V_t re-injects spurious cross-pairs (Unsound!)"]
  V --> Cart
```

---

## 3. Sparse Representation, Continuation Sufficiency & Incomplete Synthesis

Because naive explicit storage of $J_t$ scales as $O(|\mathcal{X}| \cdot |\mathcal{P}|)$ and eager `CoupledEye` bloated snapshots to `16.41 MB` on sparse graphs, the HM-00 Seam uses three bounded representations:

1. **Bit-Sliced Product Representation (for tractable $\le 64$-pair blocks, reusing `GR-04R2` `u64` / `u128` words):**
   When $|J_0| \le 64$ (or partitioned into $M$ factorized blocks of size $\le 64$), feasibility is a bitmask $J_{\text{mask}} \in [0, 2^{64}-1]$ and every candidate Grimoire program $\varphi$ evaluates via **two bit-planes** `Planes { pos: u64, neg: u64 }` in single-cycle bitwise ops. Extending beyond `64` pairs uses fixed-capacity `Vec<u64>` blocks guarded by hard `RESOURCE_LIMIT` caps (recommended `|J_max| = 4096`, `64` `u64` words = `512 B` per vector!).
2. **GR-04R2 `Interval` & Epistemic Splitting Queries (`interval.rs` Bridge):**
   Over literal set $S$ and feasible pairs $J_t$:
   - Positive/negative observed constraints define the monotone interval $[f_{\text{low}}, f_{\text{high}}]$.
   - `Interval.query: Option<Lits>` yields an input signature splitting surviving programs in $V_t$.
   - The **Eye–Grimoire Seam translates `Interval.query` into a CHIASMA observation request (`NEEDS_ACQUISITION`)**: find observation $a^* \in \mathcal{A}_{\text{ocular}}$ whose partition $\{R_a(x,\pi) \mid (x,\pi) \in J_t\}$ maximizes disagreement split over unresolved $\text{open}(J_t)$ targets per unit cost $C_{\text{obs}}(a)$!
3. **Continuation Sufficiency over $(x, \pi)$ Quotient:**
   Two joint hypotheses $(x_1, \pi_1), (x_2, \pi_2) \in J_t$ can be merged into one quotient cell ONLY when:
   $$\forall \text{future } (a, r), \quad \text{Verdict}(T_a(x_1,\pi_1)) = \text{Verdict}(T_a(x_2,\pi_2)) \;\land\; R_a(x_1,\pi_1) = R_a(x_2,\pi_2)$$
   **Without an independently checked continuation congruence**, any merged cell can answer the *present* verdict (`Preservation Level 2`) yet fail `Level 3` after one action step!
4. **Incomplete Synthesis Frontiers:**
   When Grimoire exceeds `DEFAULT_BUDGET` (`1,000,000` steps) or literal cover depth `B`:
   - `interval::obstruction` detects impossible exact fits within the literal vocabulary ($a \in \text{ones}, b \in \text{zeros}, a \subseteq b$).
   - `bounded_core` extracts a minimal conflicting point subset if no program fits within depth $B$.
   - The Seam **forbids** silently returning `UNKNOWN` as "no solution exists" or collapsing a resource cutoff (`RESOURCE_LIMIT` / `Budget`) into `UNSAT`. Instead it emits `SYNTHESIS_INCOMPLETE(explored_depth=B, surviving_interval=[low, high])`.

---

## 4. Verification Contract (Dual Non-Identical Checkers)

Before any compiled Seam transition packet or acquired Grimoire definition is admitted to $\mathcal{L}_t$:
1. **Structural & Semantic Binding (`body.rs` + `le01_contract.rs`):** Bind `{universe_hash, registry_gen, evidence_gens, ast_canon_sha256, j_mask_digest}`. Refuse on `StaleEvidence` or `WrongScope`.
2. **Independent Exact Set Reference:** On bounded fixtures ($|J_0| \le 4096$), an unoptimized Python/Rust explicit set-semantics evaluator independently recomputes $J_{t+1}$, Belnap–Dunn verdict counts over $J_t$, and continuation language equality; mismatch triggers fail-closed `REJECTED`.
