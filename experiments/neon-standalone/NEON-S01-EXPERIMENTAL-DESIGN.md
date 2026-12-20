# NEON-S01 — Proposed Experimental Design: Constraint Release & Retrieval Ceiling (DESIGN ONLY)

**Status:** `NEON_STANDALONE_S01_DESIGN_ONLY` (**NOT sealed or executed in S00; awaiting independent scientific review of S00 deliverables**)  
**Authorization Rule:** Do NOT run, seal, or optimize S01 until S00 ancestry, parity, and design ambiguities are reviewed. Zero protected `held_out` or `WITNESS` partitions may be contacted.

---

## 1. Core Research Questions

1. How much of Neon's observed limitation on non-Quora and technical queries stemmed from Phoenix-specific product constraints (`k_lock=8`, `scale=0.50`, `T4`) versus intrinsic candidate-generation or scoring limits?
2. How much relevant information $R(q)$ already enters Neon's generated candidate inventory $C(q)$ (`Recall_pool(q)`)?
3. How much capability is lost between $C(q)$ availability and top-$k$ ranking ($G_{\text{rank}}(q) = U_k(q) - \text{DCG}@k_{\text{Neon}}(q)$)?
4. Which relevant information never enters $C(q)$ under existing literal + deterministic alternate-query generation (`A123_Combined_CPU`)?
5. Which constraints suppress beneficial ranking edits vs. prevent harmful distractor intrusion?

---

## 2. Diagnostic Arms (`A`–`G`)

All new unrestricted descendants (`C`, `D`, `E`) MUST be separate standalone configurations leaving frozen `It3_RevC` (`Arm B`) untouched. Where the same candidate pool $C(q)$ can be supplied to multiple ranking arms, pass the exact deduplicated candidate union so **candidate discovery** and **ranking/selection** effects are cleanly separated.

| Arm | Configuration | Preserved Mechanism / Constraint | Varied Intervention | Scientific Purpose |
| :--- | :--- | :--- | :--- | :--- |
| **A** | Incumbent Lexical Reference (`L0_literal` / standalone substrate) | `phoenix-lexical-qps` V2.01 BM25F behavior | None | Establish the literal lexical floor |
| **B** | Frozen `It3_RevC` (`k_lock=8, scale=0.50, T4`) | Exact `A123`, `T4`, `RevC` guard, `M1_LockTopP` | None | Exact baseline against Phoenix-constrained Neon (`S00` parity verified) |
| **C** | Unrestricted Top-$k$ Descendant (`no k_lock`) | Identical `T4` trigger, identical `A123`, identical `RevC` guard, same $C(q)$ | Lift `k_lock=8` verbatim lock & `0.50` alternate penalty (allow score-sorted merge across ranks `1..100` using calibrated/unpenalized alternate scale `s in {0.50, 0.75, 1.00}` reported separately) | Isolate **ranking protection suppression** while holding candidate availability fixed |
| **D** | Untriggered Descendant (`no T4`, keep `M1_LockTopP`) | Exact `k_lock=8, scale=0.50`, identical `A123` + `RevC` guard | Force alternate-query expansion + candidate union across `100%` of queries (`trigger = Always`) | Isolate **`T4` eligibility loss** (especially where `|L0| >= 10` high-DF noise suppressed useful alternate recovery) |
| **E** | Fully Constraint-Released Descendant (`no k_lock`, `no T4`, fixed pool/eval) | Identical `A123` generator + `RevC` safety guard (optional ablation with `RevC` guard off logged separately) | Remove **both** `k_lock` top-8 lock and `T4` gating | Measure the full unrestricted capability of existing deterministic Neon (`A123` + BM25F) |
| **F** | Candidate-Union Ranking Oracle | Bounded strictly to candidates present in $C_E(q) = C_{L0}(q) \cup C_{A123}(q)$ (plus optional `top-1000` depth check) | Upper bound $\pi^* \in \text{Perm}(C_E(q))$ maximizing $\text{DCG}@k$ using truth/independent semantic labels | Quantify **ranking & selection headroom** $G_{\text{rank}}(q) = U_k(q) - \text{DCG}@k_{\text{Arm}}(q)$ already reachable inside $C(q)$ |
| **G** | Exhaustively Judged Small-Corpus Oracle | Exhaustive semantic judgment over full small corpus $D_{\text{small}}$ | Upper bound $\pi^*_{\text{corpus}} \in \text{Perm}(D_{\text{small}})$ | Quantify **true candidate-discovery headroom** ($\text{Oracle}_G - \text{Oracle}_F$) missed completely by lexical + deterministic channels |

*Explicit oracle rule:* Oracle arms **F** and **G** are strictly analytical upper bounds; oracle signals must never enter executable retrieval arms (`A`–`E`).

---

## 3. Formal Ceiling Decomposition & Evaluation Accounting

Let $C(q)$ denote the deduplicated candidate pool generated for query $q$ (with explicit pool depth logged, e.g., union of top-`100` or top-`1000` per route) and $R(q)$ the relevant set under independent semantic labels:

1. **Candidate Pool Recall:**
   $$\operatorname{Recall}_{\mathrm{pool}}(q) = \frac{|C(q) \cap R(q)|}{|R(q)|}$$
2. **Pool-Bounded Ranking Ceiling:**
   $$U_k(q) = \max_{\pi \in \operatorname{Perm}(C(q))} \operatorname{DCG}@k(\pi)$$
3. **Intrinsic Headroom Decomposition:**
   - **Realized Fraction:** $\text{DCG}@k(\text{Arm}) / \text{DCG}@k(\text{Oracle}_G)$
   - **Constraint Suppression Gain:** $\text{DCG}@k(\text{Arm } E) - \text{DCG}@k(\text{Arm } B)$ (decomposed into top-$k$ release `C-B` and trigger release `D-B`)
   - **Ranking/Selection Headroom:** $G_{\text{rank}}(q) = U_k(q) - \text{DCG}@k(\text{Arm } E)$
   - **Candidate Discovery Headroom (on exhaustively judged subcorpus):** $\text{DCG}@k(\text{Oracle}_G) - U_k(q)$

### Mandatory Diagnostic Slices (Never Collapsed into One Score)
Report every arm (`A`–`G`) across **non-aggregated diagnostic slices**:
1. Opened BEIR DEV (`10,363` queries separated by corpus: `arguana` `831`, `scidocs` `618`, `trec-covid` `30`, `quora` `8,884`) — specifically illuminating why `arguana` scored `+0` under `M1_LockTopP`!
2. Small **exhaustively judged development corpus** (`~150–300` docs, e.g., a curated slice of genuine workspace docs + opened Phoenix/adversarial scenarios where **every** doc–query pair is judged by independent blinded human/LLM-free-of-arm review or audited rubric so unjudged items never silently count as `grade=0`!)
3. Stratified failure probes (never merged into aggregate):
   - **Low/zero lexical overlap relevant pairs** (e.g., `detach gradient <-> stop backpropagation`)
   - **High lexical overlap distractors**
   - **Reversed predicate roles** (`A depends on B` vs. `B depends on A`)
   - **Polarity & modality flips** (`must / may`, `permit / prohibit`, `untested / failed`)
   - **Protected technical identifiers & cross-notation** (`checkpoint-seal-v3`, `v1.4`, `VRAM`)
   - **Multi-evidence / complementary dependencies** (documented as baseline insufficiency check for future `S05`).

### Resource Telemetry Reported Alongside Quality
- Query end-to-end latency (`p50 / p95 / p99 / mean`), candidate-generation latency, scoring/merge latency, `|C(q)|` candidates inspected per query, index RAM/storage, and matched-budget vs. unrestricted comparisons.

---

## 4. Branch Opening Criteria (Conditional Follow-On from S01)

- Open **`S02-A` (Discovery)** only if `Oracle_G - Oracle_F` discovery headroom dominates (relevant documents fail to enter $C(q)$).
- Open **`S02-B` (Selection)** only if $U_k(q) - \text{DCG}@k(\text{Arm } E)$ ranking headroom inside $C(q)$ dominates (`|C(q) ∩ R(q)|` is high, but bad scores bury $R(q)$).
- Open **`S02-C` (Structure)** only if missed documents require multi-chunk/heading/reference linking.
- Open **`S02-D` (Discrimination)** only if relevant hits and distractors tie semantically inside $C(q)$ due to polarity/role/modality confusion.
- Do **not** launch concurrent branches without an empirical S01 trigger.

---

## 5. Remaining Ambiguities Requiring Scientific Resolution Before Sealing S01

1. **Candidate Pool Depth Definition for `Arm F` ($C(q)$):** Should `Arm F` optimize over ONLY top-`100` union from each route (`L0[:100] ∪ A123[:100]`, matching `It3_RevC`'s merge input) OR full candidate postings union (`top-1000` / full scoring buffer)? *(Proposal: report BOTH `F_100` and `F_all` separately so `merge cutoff` vs. `alternate generation recall` aren't conflated.)*
2. **Score Normalization for Unpenalized Merge (`Arm C` / `Arm E`):** Removing `k_lock=8` also exposes `scale=0.50`! Because `QpsBuilder` fields weight `title=2.0, body=1.0`, what alternate-query weight relative to `L0` (`scale=0.50` vs. `scale=1.0` vs. Z-normalized / reciprocal-rank merge) defines the cleanest unrestricted reference without cross-corpus calibration leakage?
3. **Opened Exhaustively Judged Small Corpus Construction (`Arm G`):** Existing BEIR DEV `qrels` are sparse/incomplete (`unjudged != irrelevant`!). Constructing an exhaustively judged subcorpus (`~150` docs x `40–60` queries across zero-overlap, high-overlap distractor, role-reversal, and negation strata) requires fixing its exact annotation protocol before opening any S01 execution.
4. **BEIR DEV Relevance Grade Granularity:** Sparse BEIR `arguana`/`scidocs`/`quora` `qrels` are binary (`1`) vs `trec-covid` (`0/1/2`); `U_k(q)` and unjudged-candidate bounds (`optimistic` vs `pessimistic` DCG bounds) must be explicitly reported wherever corpus labeling is incomplete.
