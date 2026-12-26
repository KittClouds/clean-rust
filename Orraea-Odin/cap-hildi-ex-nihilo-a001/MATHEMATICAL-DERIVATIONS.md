# CAP-HILDI-EX-NIHILO-a001 · Mathematical Derivations & Beyond-CAP Proofs

**Campaign:** `cap-hildi-ex-nihilo-a001` (Independent Open Evolutionary Branch)  
**Author:** Hildi (Open Discovery Mandate)  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Arithmetic Contract:** 100% Exact Integer (`i16`/`i32`/`i64`/`u64`/`u128`), `0` floats, `0` `do` keywords, `0` conservation drift.

---

## 1. Challenging the Rank-1 Outer-Product Assumption

Luz's reference CAP framework (`CAP-POLYGENESIS-a001`) proves strong results when target worlds decompose into sums of ternary rank-1 outer products $s u v^\top$. **CAP-HILDI-EX-NIHILO-a001** asks the open scientific question:

> *What happens when exact discrete laws are full-rank or structurally non-separable under outer products — and can an evolving multi-grammar conservative abstraction ecology ($C = G + E$) discover, certify, conserve, shelter, wake, and serialize heterogeneous algebraic law grammars strictly from online observations without false noise births?*

---

## 2. Exact Conservation Over Heterogeneous Grammar Ecologies

Define canonical state $\mathcal{S} = (G, E, \Omega, t, \text{id}_{\text{next}})$, where $G = \{g_1, \dots, g_K\}$ is a set of active conservative law atoms drawn from **six distinct integer grammars** $\mathcal{G} = \{\text{G0}, \text{G1}, \text{G2}, \text{G3}, \text{G4}, \text{G5}\}$. Each atom exposes an exact integer evaluation map $g_k: \{0,\dots,N-1\}^2 \to \mathbb{Z}$. For every promotion ($\sigma = +1$) or shelter ($\sigma = -1$):
$$
E'(a,b) = E(a,b) - \sigma g_k(a,b) \quad \forall (a,b) \in \Omega \implies P_\Omega(G' + E') \equiv P_\Omega(G + E).
$$
Conservation is **grammar-agnostic**: any deterministic integer law grammar participates seamlessly in exact atomic transactions, rollback on fault, counterfactual health monitoring, shelter/reawakening, and live `cbwa-v2` continuation serialization (`E02`, `E03`, `E04`).

---

## 3. Six Integer Law Grammars & Full-Rank Counterexamples

### G0 · Ternary Rank-1 Outer Product (`LAW_RANK1`)
$$
g_0(a,b) = s \cdot u_a v_b, \qquad u_a, v_b \in \{-1, 0, +1\}, \; s \in \mathbb{Z}_{>0}.
$$
Preserves full compatibility with CAP reference habitats (including local support morphogenesis via $G_i = 2s|h_i| - s^2 n_i$).

### G1 · Additive Separable Potential / Gauge (`LAW_ADDITIVE`)
$$
g_1(a,b) = m_a m_b (r_a + c_b), \qquad r_a, c_b \in \mathbb{Z}.
$$
**Structural obstruction for ternary rank-1:** Even though $r_a + c_b = r_a \cdot 1 + 1 \cdot c_b$ has real rank 2, its entries take arbitrary multi-level integer values $r_a + c_b \in [-12..+12]$ with non-constant row/column profiles, which ternary $\{-1,0,+1\}$ outer products cannot represent in 1 or 2 factors without substantial quantization error. `ex_propose_g1_additive` recovers $(r, c)$ directly on $\Omega_A$ via robust alternating integer gauge projection:
$$
r_a \leftarrow \operatorname{round}\!\left(\frac{1}{|\Omega_{A,a}|}\sum_{b\in\Omega_{A,a}} (E_{ab} - c_b)\right), \qquad c_b \leftarrow \operatorname{round}\!\left(\frac{1}{|\Omega_{A,\cdot b}|}\sum_{a\in\Omega_{A,\cdot b}} (E_{ab} - r_a)\right).
$$

### G2 · Full-Rank Bilinear GF(2) Walsh-Hadamard Spectral Kernel (`LAW_WALSH_GF2`)
$$
g_2(a,b) = s \cdot \sigma \cdot (-1)^{\operatorname{pop}((a \oplus \Delta_a) \land b)} \quad \text{or} \quad s \cdot \sigma \cdot (-1)^{\operatorname{pop}(a \land (b \oplus \Delta_b))}.
$$
**Theorem 3.1 (Full-Rank Obstruction to Outer Products):** The $N \times N$ Sylvester-Hadamard matrix $H_{ab} = (-1)^{\operatorname{pop}(a \land b)}$ satisfies $H H^\top = N I_N$, hence $\operatorname{rank}_{\mathbb{R}}(H) = N$ and **every singular value equals $\sqrt{N}$**. Shifting rows or columns by $\Delta$ in $\mathbb{F}_2^{\log_2 N}$ permutes rows/columns bijectively, preserving $\operatorname{rank} = N$! Consequently, **no low-rank outer-product sum can approximate `EX2_Walsh_GF2_Spectral` without $\Omega(N)$ factors**, whereas `G2` compresses the entire $N \times N$ ($32 \times 32 = 1024$ entry) matrix into **36 bits** (`w_ma`, `w_mb`, `w_sign`, `scale`, `mode`) via exact integer Walsh correlation over $\Omega_A$!

### G3 · Full-Rank Shift-Invariant Toeplitz & Hankel Band (`LAW_SHIFT_BAND`)
$$
g_3^{\text{Toep}}(a,b) = f((a - b) \bmod N), \qquad g_3^{\text{Hank}}(a,b) = f((a + b) \bmod N).
$$
**Theorem 3.2 (Full-Rank Circulant Obstruction):** A banded circulant Toeplitz matrix with sparse nonzero diagonal offsets $\{d_1, \dots, d_k\}$ has eigenvalues $\lambda_m = \sum_{j=1}^k f(d_j) \omega^{m d_j}$ ($\omega = e^{2\pi i / N}$), which are generically all nonzero ($\operatorname{rank} = N$). Outer products cannot represent diagonal shift invariance (`EX3_Toeplitz_Shift`, `EX4_Hankel_Antidiag`) without $N$ localized factors; `G3` compresses it into $k$ exact integer band values (`10k + 24` bits) by extracting sign-coherent diagonals on $\Omega_A$.

### G4 · Atomic Coupled Bipartite Coalition Molecule (`LAW_COUPLED_PAIR`)
$$
g_4(a,b) = s_A u_{A,a} v_{A,b} + s_B u_{B,a} v_{B,b}.
$$
Stored and maintained as **one indivisible conservative atom**:
- Discovered via 3-pass bipartite nonzero closure + exact 4-state joint $(u_A, u_B) \leftrightarrow (v_A, v_B)$ optimization on $\Omega_A$.
- **Architectural Advantage over Uncoupled Pairs:** Under regime switching (`EX5_Coupled_Switch`), counterfactual health evaluates $g_4$ as a coherent unit, shelving and waking the **entire opposing coalition atomically** in a single transaction instead of risking asymmetric tearing of one partner before the other!

### G5 · Hierarchical Modulated Meta-Law (`LAW_MOD_GATE`)
$$
g_5(a,b) = \left(s \cdot u_a v_b\right) \cdot \mathbf{1}\!\left[\operatorname{pop}((a \land m_a) \oplus (b \land m_b)) \equiv p \pmod 2\right].
$$
Composes a ternary rank-1 carrier with an exact $\mathbb{F}_2$ spectral parity gate. Because the gate zeros out half of all entries in a noncontiguous GF(2) checkerboard, single full-support rank-1 factors suffer 50% zero-region cancellation (`EX6_Modulated_Gate`). `ex_propose_g5_modgate` discovers $(m_a, m_b, p)$ via exact Walsh correlation on the nonzero support indicator $\mathbf{1}[E_{ab}\neq 0]$ over $\Omega_A$, then solves the rank-1 carrier strictly inside the active parity gate.

---

## 4. Competitive Multi-Grammar MDL Tournament & Evolved Discovery Genomes

Rather than hardcoding grammar selection, all enabled grammars compete head-to-head on identical $(\Omega_A, \Omega_B)$ evidence:
1. Every candidate from every grammar MUST pass the **identical out-of-sample binomial coherence gate** `ex_coherence_gate_b` ($d^2 \ge 16\,\text{tot}_B$ or exact pure small-support tail, plus $4\Delta_{1,B} \ge \sum_{\Omega_B} |g(a,b)|$) — guaranteeing **zero false births across all 6 grammars** on `S2`, `H23`, and heavy-tailed `EX8_Adv_MultiNoise`!
2. Surviving candidates compete by unified net MDL score:
$$
\operatorname{Score}(g; \theta) = 8(\Delta_{1,A} + \Delta_{1,B}) - 2\,\operatorname{MDL\_bits}(g) + 4\,\beta_{\text{grammar}(g)}(\theta),
$$
where the **Discovery Genome** $\theta = (\text{mask}, \beta_0..\beta_5, \text{mdl\_margin}, \text{trim}, \text{max\_active}, \text{cryst\_interval})$ itself evolves via elitist selection, uniform crossover, and integer mutation across generations strictly on DEV habitats (`500e9..799e9`), then freezes top-8 genomes for blind holdout (`950e9..999e9`) paired head-to-head against Rank-1 Only (`G0`) and Direct Sparse!
