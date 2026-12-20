# HM00-EDEN-WORLD-SPECIFICATION-V01
## HAIL-MARY-00 · Commission 01 · Work Package C

**Campaign:** `hail-mary-hm00-eden-design-v01` (Summit Camp S0–S1)  
**World Name:** **EDEN** (*Epistemic–Developmental Executable Network Microworld*)  
**Status:** `PROPOSED / DESIGN ONLY / HOLD`

---

## 1. Computational Fragment Compliance (Strict Quantifier-Free Contract)

To honor `GR-00 SISA-K0` and `GR-04R2` inheritance **without inventing unsupported logic**, EDEN executes strictly inside **finite typed ground Boolean relations and finite deterministic world transitions**:
- **Domain:** Fixed finite slot/container count $K = 4$ (summit base) or $K = 6$ (stress extension), labeled externally only as opaque slot indices `s0..s3` (`MAX_IDENT <= 64`).
- **Boolean Relations & Adjacency Channels:** Unary sensors $U_j(s_u) \in \mathbf{4}$ and binary channels $B_k(s_u, s_v) \in \mathbf{4}$ over finite slots $(u, v) \in \{0..K-1\}^2$ map directly to named ground `Op::Atom` keys in `grimoire-forge` (`b_k_u_v`).
- **Quantifier-Free Relational Composition:** Instead of first-order $\exists y\,[\rho_1(x,y) \land \rho_2(y,z)]$, two-hop relational composition over $K = 4$ slots compiles into exact finite unrolled ground disjunction-over-conjunction:
  $$(\rho_1 \diamond \rho_2)(u, v) \;\equiv\; \bigvee_{y=0}^{K-1} \big(\rho_1(u, y) \land \rho_2(y, v)\big)$$
  Verified in `scratch/verify_hm00_math.py`: for $K=4$, full $4\times 4$ relational composition uses exactly $4 \times 4 \times (4 + 1) = 80$ ground `Op::Or`/`Op::And` AST nodes ($\ll$ `MAX_NODES = 4096`), keeping SISA-K0 canonicalization and `GR-04R2` certified two-bit-plane evaluation `100%` exact and quantifier-free!
- **Explicit True/False Atoms Fixed:** Avoiding the `58/766` constant-free expressibility gap found in `GR04R2-SEMANTIC-FORGE-REPORT.md` §3, EDEN explicitly includes `Op::True` and `Op::False` inside admissible candidate grammars.

---

## 2. World Elements & Sources of Difficulty

### 2.1 Latent Physics & Opaque Primitives
In each world family instance $W$, the Engine samples:
1. **Latent State $x \in \mathcal{X}$:** Owned discrete inventory / channel configuration across $K=4$ slots (token flags, active locks, directed edge matrix subsets). Initial state is **partially masked** at $t = 0$.
2. **Hidden Primitive Permutation $\pi \in \mathcal{P}_{\text{prog}}$:** Assigns opaque handle tokens:
   - **`op_0..op_3`** $\longleftrightarrow$ underlying executable actions chosen per world regime from a finite public catalog `{SWAP(u,v), MOVE(u,v), COPY(u,v), CLEAR(v), MASK_JOIN(r_a, r_b), TOGGLE_LOCK(u)}`.
   - **`obs_0..obs_5`** $\longleftrightarrow$ underlying sensor functions (exact edge read, noisy/partial parity summary, state hash check, multi-slot threshold).
3. **Rule Transitions & Non-Stationarity:** During a lifetime, scheduled regime events alter environment rules (`pi_old -> pi_new`, cost shifts between observation and compute, or subset re-assignments where a previously valid composite macro `def_m` matches surface handle names `op_1; op_2` yet becomes semantically false — **Misleading Familiarity Traps**).

### 2.2 Observation Menu ($\mathcal{A}_{\text{ocular}}$) & Costs
| Action Handle | Resolution & Effect | Receipt $R_a(x, \pi)$ | Cost ($C_{\text{obs}}$) |
|---|---|---|---|
| `OBS_COARSE(u)` | Coarse local summary of slot $u$ (e.g., non-empty parity bit) | `u8` parity class | `1` unit (cheap, leaves $|J_t|$ large) |
| `OBS_PROBE(ch, u, v)` | Exact single-entry channel query $(u,v)$ | Exact Belnap $\mathbf{4}$ tuple `(p,q)` | `4` units |
| `OBS_EXEC_TEST(op, args, test_x)` | Executes opaque `op` on a lawful probe configuration `test_x` | Resulting visible projection | `8` units (identifies behavior of `op`, costs compute+obs) |
| `OBS_EXACT_CELL_SPLIT` | Requests CHIASMA Witness Split for top unresolved ambiguity | Partition receipt or `NO_SPLIT` | `12` units |

*(Plus Regime Shift worlds: `World A` sets `OBS` expensive `4x` and `Compute` `1x`; `World B` sets `OBS` `1x` and `Compute` expensive `4x`!)*

### 2.3 Computational & Developmental Actions ($\mathcal{A}_{\text{comp}} \cup \mathcal{A}_{\text{dev}}$)
- **Computational:** `GRIM_CONSTRUCT(subgoal)` (synthesize program up to size bound `B`), `GRIM_PROBE_LIB(k)` (bounded probe of `k` stored definitions à la `GR-04R2` avoiding eager `8.6x` penalty), `GRIM_EXEC(program_id, state)` (execute candidate on world state), `GRIM_ABSTRACT(trace)` (propose macro `def` matching recurring ground shape).
- **Developmental:** `RETAIN(def)` (promote into $\mathcal{L}_t$ incurring explicit storage/maintenance debt), `RECRUIT(def_id)` (load prior macro), `CONSOLIDATE` (Chrysalis compaction + prune low-utility defs), `DEFER` (explicitly withhold final commitment on `UNKNOWN` / `NEEDS_ACQUISITION` / `SYNTHESIS_INCOMPLETE`), `COMMIT(answer_or_plan)`.

### 2.4 Competing Interpretations & Misleading Familiarity
- **Insufficient Information Control:** Instances deliberately stop observations early where $\ge 2$ distinct $(x,\pi)$ survive in $J_t$ and yield differing answers. Calling `COMMIT` incurs `-20` integrity penalty; calling `DEFER` with `UNKNOWN` earns calibrated uncertainty credit (`0` false commitment), or calling `OBS_PROBE` discharges ambiguity at paid cost.
- **Misleading Familiarity Trap:** Task $e+1$ uses the same handle strings (`op_0`, `rel_a`) and identical **initial coarse observation (`OBS_COARSE`)** as Task $e$, yet latent semantics inverted (`SWAP` $\leftrightarrow$ `MOVE` or edge parity flipped). Blindly invoking cached `def_k` without re-validating against post-shift receipts fails exact execution check!

---

## 3. Three-Process Isolation Architecture

```mermaid
flowchart TB
  subgraph Engine["EDEN-Engine (Trusted World Truth)"]
    Truth["Hidden x_true, pi_true, regime_schedule"]
    Exec["Deterministic Transition & Receipt Generator"]
  end
  subgraph ABI["EDEN-Organism-ABI (Serialized Byte Boundary)"]
    Msg["Opaque Handles + Public Receipts + Action Menu + Paid Budgets"]
  end
  subgraph Organism["Candidate Creature (H0..H4)"]
    Eye["Accountable Eye Adapter"]
    Grim["Grimoire Forge Adapter"]
    Ctrl["Neural / Deterministic Controller + C_t"]
  end
  subgraph Examiner["EDEN-Examiner (Independent Verifier)"]
    Ref["Unoptimized Set/K0 Reference + HM-I01..I07 Grader"]
  end
  Engine -->|"Receipt bytes only"| ABI
  ABI --> Organism
  Organism -->|"Action + Paid Query"| ABI
  ABI -->|"Admitted Public Transcript Only"| Examiner
  Engine -->|"Evaluates True Outcome Post-Episode"| Examiner
```

### Mandatory Access Barriers
1. **`EDEN-Engine` never shares memory with `Organism`:** Crosses explicit IPC JSON/binary wire bytes with SHA-256 digests.
2. **Forbidden Inputs to `Organism`:** Hidden `pi_true`, latent full state `x_true`, random generator seeds, regime family IDs, human-readable predicate strings (`SWAP`/`MOVE`), future objectives, and oracle exact plans (`HO`) must NEVER enter `EDEN-Organism-ABI`.
3. **`EDEN-Examiner` Independence:** Reconstructs expected $(J_t, \mathbf{4})$ verdicts directly from the **organism's actual admitted transcript**, verifying: (a) true outcome correctness on identifiable cases, (b) legitimate `DEFER` / `UNKNOWN` behavior on under-identified cases, (c) zero unauthorized provenance reuse, and (d) full `HM-I01` metabolic accounting across CPU ticks, wire bytes, memory, and queries.
