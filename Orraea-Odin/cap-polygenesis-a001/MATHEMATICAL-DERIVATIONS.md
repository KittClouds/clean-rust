# CAP-POLYGENESIS-a001 · Mathematical Derivations & Proofs

**Campaign:** `cap-polygenesis-a001` (Reference Scientific Branch)  
**Scientific Lead:** Luz · **Engineering Lead:** Hildi  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Arithmetic Contract:** 100% Exact Integer (`i16`/`i32`/`i64`/`u64`/`u128`), `0` floating-point types, `0` `do` keywords.

---

## 1. Atomic Conservation Law & Transactional Rollback (CAP-CUSTOS)

Let the canonical organism state be $\mathcal{S} = (F, E, \Omega, t, \text{id}_{\text{next}})$, where:
- $F = \{f_1, \dots, f_K\}$ is the set of active ternary rank-1 factors $f_k = s_k u_k v_k^\top$ with $s_k \in \mathbb{Z}_{>0}$, $u_k, v_k \in \{-1, 0, +1\}^N$,
- $E \in \mathbb{Z}^{N \times N}$ is the sparse residual map indexed over active observed keys,
- $\Omega \subseteq \{0, \dots, N-1\}^2$ is the observed domain mask, and
- $C(a,b) = P_\Omega(F + E)(a,b) = \sum_{f \in F_{\text{active}}} f(a,b) + E(a,b)$ for all $(a,b) \in \Omega$.

### Theorem 1.1 (Exact Conservation Invariant Across All Lifecycle Operators)
For any multi-factor atomic transaction applying signed factor deltas $\{(\sigma_m, f_m)\}_{m=1}^M$ ($\sigma_m = +1$ for promotion/wake, $\sigma_m = -1$ for shelter/eviction):
$$
F' = F + \sum_{m=1}^M \sigma_m f_m, \qquad E'(a,b) = E(a,b) - \sum_{m=1}^M \sigma_m f_m(a,b) \quad \forall (a,b) \in \Omega.
$$
Then on every observed coordinate $(a,b) \in \Omega$:
$$
(F' + E')(a,b) = F(a,b) + \sum_{m=1}^M \sigma_m f_m(a,b) + E(a,b) - \sum_{m=1}^M \sigma_m f_m(a,b) = (F + E)(a,b).
$$
**Derived Lifecycle Special Cases (all verified with `0` drifts in Preflight G05):**
- **Promote:** $M=1, \sigma_1 = +1$.
- **Shelter / Reverse:** $M=1, \sigma_1 = -1$.
- **Wake:** $M=1, \sigma_1 = +1$ on a previously sheltered slot.
- **Replace ($f_{\text{old}} \to f_{\text{new}}$):** $M=2, (\sigma_1, f_1) = (-1, f_{\text{old}}), (\sigma_2, f_2) = (+1, f_{\text{new}})$.
- **Split ($f \to f_1 + f_2$ on disjoint row partition $U_1 \sqcup U_2 = \text{supp}(u)$):** $M=3, (-1, f), (+1, f_1), (+1, f_2)$, preserving $f_1 + f_2 \equiv f$ pointwise with $0$ net change to $E$.
- **Merge ($f_1 + f_2 \to f_{\text{merged}}$ with equal $v, s$ and disjoint $U_1 \cap U_2 = \emptyset$):** $M=3, (-1, f_1), (-1, f_2), (+1, f_{\text{merged}})$.

### Proposition 1.2 (Transactional Atomicity & Overflow/Capacity Safety)
If any step $k \le M$ encounters integer residual overflow $|E'(a,b)| > \text{POLY\_RES\_LIMIT} = 32767$, sparse table capacity saturation $|E'| > \text{POLY\_MAX\_E}$, or an injected mid-transaction failure, `poly_tx_apply_factors` restores `(E, F, next_fac_id)` bit-for-bit from the pre-transaction snapshot `(backup_e, backup_facs, saved_next_id)` while keeping diagnostic counters (`tx_rollbacks`, `tx_overflow_refusals`, `tx_capacity_refusals`) monotonically outside rollback scope. Verified in Preflight **G06** and **G07**.

---

## 2. Exact Cooperative Interaction Identity & 4-State Coupled Optimization (CAP-POLY)

Let $E \in \mathbb{Z}^{N \times N}$ be the current residual on $\Omega_S$ ($S \in \{A, B\}$). Define the single-factor squared-error reduction:
$$
\Delta_2(A) = \sum_{(i,j)\in\Omega_S} \left( E_{ij}^2 - (E_{ij} - A_{ij})^2 \right) = 2\langle E, A\rangle_{\Omega_S} - \|A\|_{\Omega_S}^2.
$$

### Theorem 2.1 (Exact Pairwise Interaction Identity)
For any two candidate factors $A, B$:
$$
\begin{aligned}
\Delta_2(A + B) &= 2\langle E, A + B\rangle_{\Omega_S} - \|A + B\|_{\Omega_S}^2 \\
&= \left(2\langle E, A\rangle_{\Omega_S} - \|A\|_{\Omega_S}^2\right) + \left(2\langle E, B\rangle_{\Omega_S} - \|B\|_{\Omega_S}^2\right) - 2\langle A, B\rangle_{\Omega_S} \\
&= \Delta_2(A) + \Delta_2(B) - 2\langle A, B\rangle_{\Omega_S}.
\end{aligned}
$$
**Scientific Consequence (Super-Additive Opposing Coalitions):** When $\langle A, B\rangle_{\Omega_S} < 0$, the cross-term $-2\langle A, B\rangle_{\Omega_S} > 0$ creates genuine **super-additive synergy** where $\Delta_2(A+B) > \Delta_2(A) + \Delta_2(B)$.

### Theorem 2.2 (Counterexample Habitat `H19_Opposing_Cancel` Paralyzing Single-Factor Greedy)
Let $f_0 = s u_0 v_0^\top$ and $f_1 = s u_1 v_1^\top$ on $\{0,\dots,15\}^2$ with $u_1$ equal to $-u_0$ on rows $0..7$ and $+u_0$ on rows $8..15$, and $v_1$ equal to $-v_0$ on columns $0..7$ and $+v_0$ on columns $8..15$. Then:
- On $(0..7)\times(0..7)$ and $(8..15)\times(8..15)$ ($128$ cells): $(f_0 + f_1)_{ij} = 2s\,u_{0,i} v_{0,j} = \pm 2s$.
- On $(0..7)\times(8..15)$ and $(8..15)\times(0..7)$ ($128$ cells): $(f_0 + f_1)_{ij} = 0$ (exact cancellation).

For **any** single full-support rank-1 factor $L = s' u v^\top$ ($s' > 0$):
- On the $128$ nonzero cells, $\Delta_1(L) \le 128 s'$.
- On the $128$ zero cells, $|0 - L_{ij}| = s'$, so $\Delta_1(L)$ decreases by $128 s'$.
- Thus $\Delta_1(L) \le 128 s' - 128 s' = 0$: **every single full-support factor has non-positive L1 gain and fails out-of-sample sign coherence ($\le 50\%$)**, completely paralyzing greedy single-factor extraction (`G11`: `greedy_un = 200`, `0` births).

### Algorithm 2.3 (Exact 4-State Coupled Alternating Optimization + Integer 2×2 Cramer Scale Solve)
In `poly_joint_pair_opt_omega_a`, for a pair coalition $(A, B)$ strictly on $\Omega_A$:
1. **Row Sweep:** For each row $a \in \{0,\dots,N-1\}$, exhaustively evaluate all $4$ joint sign states $(u_A[a], u_B[a]) \in \{-1,+1\}^2$ against the exact objective loss over $b \in \Omega_{A,a}$. This finds the exact row-wise global joint minimum, completely bypassing opposing-cancellation saddle points.
2. **Column Sweep:** Symmetrically evaluate all $4$ joint sign states $(v_A[b], v_B[b]) \in \{-1,+1\}^2$ for each column $b$.
3. **Exact Integer 2×2 Joint Scale Solve (Zero Floats):** Let $p_A(a,b) = u_A[a]v_A[b]$, $p_B(a,b) = u_B[a]v_B[b]$, $G_{00} = \langle p_A, p_A\rangle_{\Omega_A}$, $G_{01} = \langle p_A, p_B\rangle_{\Omega_A}$, $G_{11} = \langle p_B, p_B\rangle_{\Omega_A}$, $r_0 = \langle E, p_A\rangle_{\Omega_A}$, $r_1 = \langle E, p_B\rangle_{\Omega_A}$, and $D = G_{00} G_{11} - G_{01}^2$. Whenever $D > 0$:
$$
s_A^* = \operatorname{round}\!\left(\frac{G_{11} r_0 - G_{01} r_1}{D}\right), \qquad s_B^* = \operatorname{round}\!\left(\frac{G_{00} r_1 - G_{01} r_0}{D}\right).
$$
Combined with 3-pass bipartite nonzero closure seeding (`poly_seed_complementary_pair`), this collapses `H19` unseen error from `200` to `16` on preflight **G11** (`coal_births = 1`, `id_exact = true`).

---

## 3. Exact Support-Relative Morphogenesis Gain (CAP-TOPO)

For a ternary factor $L = s u v^\top$ with $u_i \in \{-1, 0, +1\}$, fixing $v$ and $s$, let the observed row projection and active support count on row $i$ be:
$$
h_i = \sum_{j \in \Omega_i} E_{ij} v_j, \qquad n_i = \sum_{j \in \Omega_i} v_j^2.
$$
Comparing $u_i = \operatorname{sgn}(h_i) \in \{-1,+1\}$ against $u_i = 0$ on row $i$ changes squared error by:
$$
G_i = \sum_{j \in \Omega_i} \left[ E_{ij}^2 - (E_{ij} - s u_i v_j)^2 \right] = 2 s |h_i| - s^2 n_i.
$$
Row $i$ is activated ($u_i = \operatorname{sgn}(h_i)$) iff $G_i > \lambda$ and retracted ($u_i = 0$) otherwise; column $j$ obeys the symmetric law $G_j = 2 s |h_j| - s^2 n_j > \lambda$.
- **Why this defeats inherited global thresholds (`cap-frozen`):** A weak local $8 \times 8$ block of scale $s = 2$ inside $N = 32$ has $G_i = 2(2)(2 n_i) - 4 n_i = 4 n_i > 0$ on its $8$ active rows and $G_i = -4 n_i < 0$ on the $24$ zero rows, so CAP-TOPO isolates the exact $8 \times 8$ support (even when noncontiguous, as in `H15`) without global dilution (`G12`: `topo_un = 0, hits = 2` vs `glob_un = 36, hits = 1`).

---

## 4. Exact Out-of-Sample Binomial Coherence Gate & Inherited Split-Hash Repair

### 4.1 Discovery of Inherited Column-Blinding Split Aliasing (`poly_split_half`)
Preflight inspection of the inherited 1-multiply split hash `(((a << 7) | b) ^ 0xA55A) * 0x9E3779B97F4A7C15 >> 63` revealed a severe structural defect:
- Rows `0..3` produced identical 16-bit masks (`0111100010100101`), and rows `4..7` produced identical masks (`0101101010101101`).
- Columns `b = 3, 10, 15` evaluated to `1` (`Omega_B`) on **all 16 rows (`0/16` in `Omega_A`)**, blinding discovery completely on 3/16 of columns!
Replacing this with a full 3-step SplitMix64 avalanche hash (`poly_split_half`) restored balanced ~50/50 row and column coverage across `N = 16..128` immediately.

### 4.2 Scale-Invariant Out-of-Sample Binomial Tail Gate (`poly_coherence_gate_b`)
Let $\text{tot}_B$ be the count of all $\Omega_B$ entries where the candidate predicts a nonzero value ($L(a,b) \neq 0$, so predicting nonzero on $E=0$ counts as a mismatch!), and $\text{agree}_B$ the count where $\operatorname{sgn}(L) = \operatorname{sgn}(E) \neq 0$. Under pure zero-mean random noise ($p_{\text{match}} \le 1/2$, and $p_{\text{match}} = 4/9$ on S2 uniform $[-4..+4]$), let $d = 2\text{agree}_B - \text{tot}_B$. Admission requires:
1. $\text{tot}_B \ge 8$, $\text{agree}_B / \text{tot}_B \ge 13/20 = 65\%$,
2. Either $d^2 \ge 15\,\text{tot}_B$ ($z \ge \sqrt{15} \approx 3.87\sigma$ vs $p=1/2$, and $\ge 4.5\sigma$ on S2), OR exact small-support binomial tail ($\text{tot}_B \ge 11$ with $0$ mismatches: $p \le 2^{-11} = 4.9\times 10^{-4}$; or $\text{tot}_B \ge 14$ with $\le 1$ mismatch: $p \le 15 \cdot 2^{-14} = 9.2\times 10^{-4}$),
3. Scale-invariant L1 floor $4\Delta_{1,B} \ge s\,\text{tot}_B$ and integer MDL net bit gain $> \text{mdl\_margin\_bits}$.

Both single factors (`poly_admits_single`) and cooperative coalitions (`poly_try_cooperative_coalition`) must pass this exact out-of-sample gate, yielding **0/8** false births on S2 and **0/8** on H23 in Preflight **G10** while admitting true $8 \times 8$ local blocks (`G12`).

---

## 5. Gauge-Invariant Perturbation Susceptibility (CAP-SUSCEPT)

Define the abstraction operator $\mathcal{A}(E) = P_\Omega(F(E))$ mapping residual state $E$ to canonical factor predictions. Because $F = \{s_k u_k v_k^\top\}$ is invariant under factor permutation and simultaneous sign flips $(-u_k, -v_k)$, measuring susceptibility in canonical prediction space:
$$
\Delta_{ij}(\delta) = \sum_{(a,b) \neq (i,j)} \left| \mathcal{A}(E + \delta e_i e_j^\top)_{ab} - \mathcal{A}(E)_{ab} \right|
$$
is **strictly gauge-invariant**! Contrast against a coherent rank-1 perturbation $\delta u_{\text{coh}} v_{\text{coh}}^\top$ yields the dimensionless selectivity ratio (scaled $\times 100$):
$$
S(\delta) = \frac{100 \cdot \|\mathcal{A}(E + \delta u_{\text{coh}} v_{\text{coh}}^\top) - \mathcal{A}(E)\|_1}{\max(1, \Delta_{\text{iso}}(\delta))}.
$$
Preflight **G13** verified `iso_l1 = 0`, `coh_l1 = 576`, `selectivity_x100 = 57600`.

---

## 6. Consistent-Support Objectives & Causal CAP-METRON (Section 3.5)

All 5 objectives (`L1`, `L2`, `Trimmed_L2`, `Clipped_Huber`, `Hybrid_Robust`) evaluate **every single observed point in the exact same support $\Omega_S$** (`G14`: `active_obs_equal = true`). Outlier-robust objectives Winsorize per-point penalty at a constant ceiling (`min(|r|, trim)^2`) rather than dropping points from the denominator. In `OBJ_ADAPTIVE_AUTO`, `poly_select_causal_objective` inspects strictly the observed $\Omega_A$ residual tail ratio (`max_abs / mean_abs` and extreme spike fraction $> 2.5\,\overline{|E|}$) to adapt both the effective trim scale (preserving large true scales such as `H14` scale `37`) and the objective class (`L2` / `Trimmed_L2` / `L1`) with zero privileged corruption labels.
