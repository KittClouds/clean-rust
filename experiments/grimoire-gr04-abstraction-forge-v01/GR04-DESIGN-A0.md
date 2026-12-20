# GR-04 · The Abstraction Forge · Design A0

Spell Book II (Gematria). Date: 2026-12-12. Review: `ai_only`.

**Status: design for engineering authorization.** Nothing here is implemented, no terminal population exists, and no scientific result is claimed. GR-03 Addendum 01 §3 requires a separate Owner GO before GR-04 implementation.

**Sources.** The owner's GR-04 reorientation; the GR-00 kernel source; `GR03-CLOSEOUT.md` and Addenda 01 and 02; and, from ORRÆNIX Workbench R02 (Notebook domain), the GRIMOIRE Scientist 1 lifeboat (`grimoire-scientist-1-lifeboat`, revision `r-grimoire-scientist-1-v2`, a private capsule, which holds summaries of mathematics passes I to III) and the cross-laboratory note `nb-note_48cbd0f78f334145`. The passes are personal working derivations, not measurements, and the lifeboat asks that they be rechecked. §12 records what was rechecked and what this design changed because of them.

## 0. The question, and five claims kept apart

Can a learner acquire parameterized, typed, executable definitions from existing K0 programs, and use them to solve unfamiliar tasks with less search?

| Claim | Established by | Not established by |
|---|---|---|
| **V** definition validity | every application expands to the canonical program it replaced, accepted by K0 | anything about meaning or usefulness |
| **S** historical saving | shorter total description of the history under a declared decodable code | faster future search |
| **U** synthesis utility | fewer candidates and K0 steps on held-out tasks, net of recruitment, paired per task | compression |
| **A** applicability | K0 evaluation of the expansion in a given context; `UNKNOWN` stays `UNKNOWN` | the definition itself, which has no truth value |
| **E** evidence for an interpretation | a later program or task outcome that separates the alternatives | reconstruction of the demonstrations |

## 1. Three facts from the frozen kernel that shape the design

Checked against `grimoire-k0` from a scratch crate; the kernel was not modified.

1. **Evaluation cost is static.** `AND`/`OR` do not short-circuit and quantifiers visit every member. Steps are `σ(atom)=1`, `σ(not q)=1+σ(q)`, `σ(and|or)=1+Σσ`, `σ(Q D q)=1+|D|(1+σ(q))`, independent of the evidence. So a conservatively expanded definition costs exactly what the inline program costs. **Abstraction cannot reduce K0 evaluation cost.** It can only shorten representations and reorder search. Caching results would be a different mechanism and is excluded.
2. **Normalization is flatten, sort, deduplicate.** `(and p p)` becomes `p`. `(and (and p q) (and q r))` and `(and p q r)` have the same canonical form and step count.
3. **Operand order depends on the constants.** Changing an argument can move an operand, so demonstrations cannot be aligned by position.

Consequence: the algebra is anti-unification and matching modulo associativity, commutativity and idempotence (ACI) under `AND`/`OR`, not commutativity alone.

## 2. Representation

**Program.** A closed K0 proposition in normalized form, with its registry generation and context. `FIND` queries are out of scope for A0.

**Definition.** `d = (τ₁…τ_k, T, deps)`: parameter types from K0's five types, a template `T`, and the ids of definitions `T` applies. `T` is a proposition whose term positions may hold `Param(i)`. Connectives, predicates, roles, domains and concepts are fixed. `T` is closed with respect to binders: a variable bound outside the abstracted subtree must enter as a parameter. `k ≤ 8`.

**Application.** `(d, a₁…a_k)` at a program site. Each argument is a term in scope at that site: `Ref`, `Lit` or an enclosing variable.

**Expansion.** Substitute each `Param(i)` found at binder depth `δ` inside `T` by `aᵢ`; a variable argument `Var(j)` becomes `Var(j+δ)`. With de Bruijn indices this cannot capture. Then normalize.

**Identity.** `def_id = SHA-256("grimoire.gr04.def.v1", parameter types, canonical template, referenced signature digests, dependency ids)`. The canonical template is the least encoding over parameter renamings, with operands sorted after renaming. Definitions are immutable; a changed template is a new id. Content hashing makes the dependency graph acyclic.

**Admissible application (non-degenerate).** Normalization must not remove or merge any operand of the substituted template. Without this rule `(and (P $x) (P $y))` also "matches" the single atom `(P a)`, alignment stops being a bijection, and expansion size depends on the arguments.

**Explicit rejections.** Proposition, predicate, domain or concept parameters; an argument that would refer to a binder inside `T`; arity above 8; degenerate instantiation; unresolved or cyclic dependency; any expansion over a K0 limit.

**Resource accounting.** Computed on the dependency graph with saturating arithmetic **before** building anything: source nodes (≤ 4096), depth (≤ 128), binder depth (≤ 32), canonical bytes (≤ 65,536) and `σ` (≤ the step budget). Acyclicity alone does not bound size: `d_k(x) = (forall $v D (and d_{k-1}($v) (not d_{k-1}(x))))` doubles per level and passes 4,096 nodes at level 11.

**Verification path.** Expansion is emitted as K0 source with named binders and passed to `validate_closed`; its canonical string must equal the original's. No new K0 instruction and no second semantics.

## 3. Acquisition

### 3.1 Anti-unification under one alignment

Take subtrees with the same skeleton (terms erased, term types kept) and a bijection between their `AND`/`OR` operands. Each term position gives a column of one term per program, with outer variable indices measured from the template root.

| Column | Result |
|---|---|
| same inner-bound variable everywhere | part of the template |
| mixes an inner-bound variable with anything else | no generalization under this alignment (it would capture) |
| same `Ref` or `Lit` everywhere | constant |
| anything else, including an outer variable | parameter; identical columns share one |

This is the unique minimum-parameter template for that alignment (positions can share only if their columns are equal).

Alignment is searched over all skeleton-compatible operand bijections, bounded at 8 operands per node and 10⁵ alignments per group; beyond that the outcome is `INCOMPLETE`. Different alignments can give incomparable templates; all are candidates.

### 3.2 What history cannot decide

For `k` positions holding one constant, the patterns (keep it, or parameterize some of them with any sharing) number **Bell(k+1)**: 2, 5, 15, 52, 203. For `k` positions with one identical varying column they number Bell(k). All of them reconstruct every demonstration, so **no evidence world separates them**. They are reported as a version set bounded below by the most specific template and are never enumerated into the answer. Separating them needs a new program or a task outcome.

### 3.3 A consequence for compression

Under any code where a constant costs more than a parameter reference, description length on the history always takes maximal sharing, and it parameterizes a constant column **only by code arithmetic**: when the constant occurs often enough in one body to repay passing it at every use (with 8 entities, 6 occurrences and 2 uses pays; 4 occurrences does not). It never does so because variation was observed, since none was. **A purely history-optimal library therefore tends not to offer the parameter a novel task needs.** This is the main scientific tension of GR-04, and it is why lifting is a separate, declared condition (decision D2).

### 3.4 Candidate set

All subtrees of the history, plus operand sub-multisets of size ≥ 2 under `AND`/`OR`. Group by skeleton, anti-unify pairs over alignments, and close the result under anti-unification with further sites. The learner proposes these closed generalizations (plus lifted variants in the lifted condition).

## 4. Selection

### 4.1 Description code

Prefix-free and round-trip tested. Library size in Elias gamma; per definition its arity and parameter types, then its body, in dependency order. Node tags: 4 bits. Predicate, domain, concept, entity and definition indices: fixed width over the declared table. Term kind: 2 bits plus index or literal. `AND`/`OR` operand count: gamma. Symbol tables are common to all methods and excluded.

`J(L) = bits(L) + Σ_p min_rewrite_bits(p, L)`.

Discovery expenditure (alignments, candidates, rewrite states, time) and replacement expenditure are **separate ledgers** in their own units. They are not added to bits. Lifecycle economics is reported as a break-even task count: acquisition cost divided by saved candidate evaluations per task, or "never" when the saving is not positive.

### 4.2 Optimal rewriting with a fixed library

Bottom-up over the program tree. At each node: keep it, or apply a definition whose template matches the whole subtree (terms bound at first occurrence, repeats must agree).

Under `AND`/`OR` a definition may also cover a **subset** of the operands, and because K0 deduplicates, covers may **overlap**. The node is then a minimum-cost set cover, not a partition. Exact by bitmask dynamic programming for ≤ 16 operands. In the toy model two overlapping definitions write a six-atom conjunction in 15 bits against 44 for the best disjoint cover.

So the inherited "exact optimal subtree replacement" holds for whole subtrees; on flattened connectives it needs the cover step, which pass I already identifies as minimum set cover (NP-hard, exact by subset dynamic programming).

### 4.3 Methods compared

| Id | Method |
|---|---|
| B0 | no library |
| B1 | exact reuse: repeated subtrees, zero parameters |
| B2 | greedy: add the definition with the largest reduction of `J` until none helps |
| B3 | bounded optimum: least `J` over subsets of the candidate set with `|L| ≤ K` |
| B4 | acquisition-aware: least `J_search(L) = Σ_p log₂ N_L(ℓ_L(p))` |
| P | placebo: a random admissible library of the same size and arities |
| O | oracle recruitment (upper bound on headroom, labelled as such) |

`ℓ_L(p)` is the component cost of `p` under `L` (§5.2), and `N_L(c)` the number of candidate encodings of cost at most `c`, counted exactly. B4 is computed leave-one-program-out (definitions are induced without `p`), so memorising one program earns nothing. B4 sees only history.

B3 is optimal over its candidate set and `K`, not over all libraries. Greedy is not optimal: the toy search found 282 bits against an optimum of 248 (`K = 2`).

## 5. Computational transfer

### 5.1 Task

A task is: a fresh registry generation with entity names absent from the history; `n` evidence worlds; the four-valued status in each world of one hidden closed proposition; grammar bounds; a budget. The learner never sees the hidden program or its family.

### 5.2 Search

Because expansion is conservative, a library adds **no expressive power**: every arm searches the same set of canonical programs and differs only in order. Enumerate by increasing **component cost** (each kernel node and each application costs 1; uniform tie order) under the arm's library, the model the mathematics passes solve exactly; deduplicate by canonical identity, evaluate with `ask` and reject at the first mismatching world. Finish the whole cost level that contains the first consistent program.

| Outcome | Meaning |
|---|---|
| `SOLVED` | the survivors of that level are all equivalent |
| `AMBIGUOUS` | survivors differ; all are reported, with a pair that no supplied world separates |
| `INCOMPLETE` | budget reached |
| `EXHAUSTED` | nothing in the bounded grammar is consistent |

A library can change **which** consistent program is found first. So correctness (against the hidden program, by an independent checker) is scored separately from effort, and a faster wrong answer counts as harm.

### 5.3 Recruitment

`recruit(task view, library) -> definitions`, where the view holds registry symbols, worlds and statuses only. Policies: all, none, predicate-filtered, and oracle (O). These are fixed baselines; learned contextual recruitment belongs to GR-05. Recruitment only adds applications, so every arm keeps the complete inline grammar as its fallback. Recruitment cost is measured and charged. For one definition, the expected value of recruiting it is `p·β·S − (1−p)·α·L − c_g`: reuse probability `p`, saving `S`, loss `L`, the fractions `α`, `β` of each actually incurred, and the gate cost `c_g` (pass I).

### 5.4 Measures

Per task and paired across arms: candidates generated, candidates evaluated, K0 steps, recruitment cost, wall time (never summed into one number); outcome and correctness; the distribution, not only the mean.

### 5.5 Redundant worlds and information

Worlds partition candidate programs by status vector. A world adds nothing only when the **joint** partition of the other worlds already refines it; pairwise comparison misses higher-order redundancy. The reference uses the joint partition to build and check the ambiguous class. No information-gain score is used to choose libraries or worlds: information and decision utility are different quantities, worlds are given (no active acquisition), and a library is judged by task effort and correctness.

### 5.6 Task classes

| Class | Construction | What it tests |
|---|---|---|
| beneficial | a history template with new entities and a new argument combination, optionally inside one extra connective | U |
| irrelevant | predicates and skeletons absent from the history | overhead |
| harmful | near miss of a retained template (one polarity or connective differs), or a target shorter than a definition application | search delay, wrong-answer pull |
| ambiguous | worlds chosen so two sharing patterns cannot differ | preserved ambiguity |

Why harm is expected (pass I, reproduced in `design-checks/`): 16 atoms, targets that are conjunctions of four, one retained pair definition. Expected rank is 1606.5 without it, 469 when the target uses the pair and 1834 when it does not, so it pays only above a reuse probability of 1/6. If targets are uniform over all 1,820 four-atom sets, reuse is 0.05 and the definition **raises** expected search cost by 9.91%, although it shortens the history. Two such definitions cost `1310.75 + 1131q` when both are reused with probability `q` and each with 0.25, against 1492.75 for one.

## 6. Exact reference

A separate crate that does not import the learner:

1. **Reconstruction:** expansion through `validate_closed`, canonical equality.
2. **Candidates:** brute force every generalization of every subtree on small histories; check the learner's best `J` equals the brute-force best.
3. **Rewrite:** enumerate every application forest and cover.
4. **Library:** every subset up to `K` (about 40 candidates, `K ≤ 4`: ~10⁵ subsets).
5. **Search:** exhaustive enumeration for the true rank of the target's equivalence class under each code.
6. **Equivalence:** all four-valued assignments to the relevant ground atoms (exact up to 10 atoms, 4¹⁰ ≈ 10⁶); above that, fresh sampled worlds, labelled as sampled.
7. **Steps:** the static formula against `AskReport.steps`.

## 7. Implementation plan

`experiments/grimoire-gr04-abstraction-forge-v01/`: crates `grimoire-abstraction` (learner) and `grimoire-abstraction-ref` (oracle and checker), depending on `grimoire-k0` only, plus `sha2`, `serde`, `serde_json`; `#![forbid(unsafe_code)]`. Admitting evidence stays in the reference crate, so the learner cannot write worlds. GR-00 to GR-03 are not modified.

| Stage | Content | Exit condition |
|---|---|---|
| A engine | definitions, identity, expansion, accounting, rejection, anti-unification | fixtures pass; reconstruction equals the original on every generated case; controls below detected |
| B learner | code, rewriting, candidates, B1–B4, P | rewrite and selection equal the reference on every small instance |
| C transfer | tasks, search, recruitment, scoring | reference ranks reproduced; development report; thresholds proposed **before** freeze |

**Defect controls.** (1) no index shift under binders; (2) degenerate instance admitted; (3) alignment by canonical order only; (4) identical columns not shared; (5) constant silently lifted; (6) size checked after expansion; (7) definition redefined under one id; (8) disjoint cover reported as optimal; (9) greedy reported as optimum; (10) hidden program visible to recruitment; (11) task entities present in history; (12) ambiguous task reported solved.

**Conformance criteria (proposed, all exact):** reconstruction 100%; no captured or degenerate application admitted; expansion `σ` equals the original's; rewrite and selection equal the reference on the small population; no world or registry digest change; every control detected. Utility figures are experimental, not conformance.

## 8. Initial development workloads

Development seeds only. No terminal population.

| Id | Workload | Purpose |
|---|---|---|
| W0 | hand fixtures: capture, degeneracy, operand reordering, overlapping cover, sharing patterns, expansion bomb | engine |
| W1 | 24 ground programs from 4 hidden two-parameter templates; 4 binary predicates, 6 entities | reconstruction, B1–B3 |
| W2 | paired histories differing only in whether columns vary together; and in the share `q` of sites whose constant differs (narrow against broad definition) | sharing and lifting |
| W3 | templates with one quantifier and outer-variable arguments | scope safety |
| W4 | 32 tasks per class of §5.6; targets of ≤ 3 atoms, ≤ 1 quantifier | U and harm |
| W5 | many near-identical definitions | compression against search |
| W6 | library size 0, 1, 2, 4, 8, 16 | lifecycle curve |

Four binary predicates over 6 entities give 144 atoms, so three-operand conjunctions of atoms and their negations already number about 4 million. W4's bounds are to be tuned in development, with search time and peak memory measured (GR-02 and GR-03 peaked at 3.69 GiB and 0.91 GiB for whole processes).

## 9. Carried over from GR-00 to GR-03

Frozen dependencies with their qualifications and errata unchanged; GR-04 needs only the kernel. Two lessons apply: observationally indistinguishable hypotheses stay indistinguishable however many passive worlds are added (GR-03's mimics), and reported counts must name their unit (GR-03 Addendum 02 corrected "33 families" to 33 trials over 5 families).

## 10. Decisions for authorization

| Id | Decision | Recommendation | Why it is open |
|---|---|---|---|
| D1 | What counts as success for U | paired candidates-evaluated ratio against B0 on the beneficial class, with harmful-class effort and wrong answers beside it, and P as control; numeric threshold set after development, before freeze | no prior data to set a number |
| D2 | Lifting constants that never varied | run **minimal** (primary) and **lifted** (declared prior) as separate conditions | §3.3: history alone will not do it; lifting is a supplied bias, as `Property` was in GR-03 P0 |
| D3 | Degenerate instantiation | reject | allowing it is sound K0 but gives a far larger, less regular matching problem |
| D4 | Covering operand subsets across flattened `AND`/`OR` | include | needed for exact rewriting; costs a bounded set cover |
| D5 | Definitions built on definitions | represent and account for them now; acquire flat ones only in the first run | hierarchy multiplies the candidate set and confounds the first comparison |
| D6 | Form of a transfer task | hidden closed proposition identified by statuses over worlds | parametric or `FIND` tasks are richer but need a second task contract |
| D7 | Code and search order | component-cost order for search (as in passes I to III); fixed-width bit code for the history-saving claim only; bit-length order as a secondary ablation | under an optimal probability order, pure renaming gives no gain (pass I), so part of any measured gain can be a correction of the base order; a learned frequency order would confound abstraction with guidance |
| D8 | Whether the lifeboat summaries of the passes are authoritative | treat them as derivations to recheck against the exact reference, not as fixed contract | only summaries were available, and some figures in pass II depend on a code that the summary does not record |

## 11. Out of scope

Four-valued numerical relational algebra, Chromatic and Continuation Quotients, acquired operational ontology, natural-language recognition, the GR-01 carrier, active acquisition, probabilistic guidance, and any integration with ORRÆA, Orbital, Transit, Constellation or other sibling work.

## Prior work to check against (recalled, not verified here)

Plotkin and Reynolds (least general generalization); Cerna and Kutsia (idempotent anti-unification); DreamCoder (Ellis et al.), Stitch (Bowers et al.) and babble (Cao et al.) for library learning. GR-04's distinct constraints are the four-valued kernel, static evaluation cost, exact small-instance references and preserved ambiguity.

## 12. Reconciliation with mathematics passes I to III

| Inherited result | Status here |
|---|---|
| Pass I ranks 1606.5 / 469 / 1834, threshold 1/6, two-definition cost `1310.75 + 1131q`, recruitment values 455 and 568.75 | reproduced exactly |
| Pass II stationary counterexample (+9.91% enumeration cost) | enumeration figure reproduced; the 720-bit saving depends on a code not recorded in the summary, not checked |
| Pass II minimal parameter classes, Bell splits, de Bruijn extraction and lifting | same rules as §2 and §3; class and Bell counts checked |
| Passes I and II: transparent abstraction keeps kernel steps and observation information; cannot resolve mimics | agrees with §1 fact 1 and §3.2 |
| Pass II greedy 42 against 52, narrow-against-broad `q > 0.2`, expansion `3·2^k − 2` | not rechecked (their codes are not in the summary); this design has its own counterexamples |
| Pass III joint partitions, task-distinct pair cover, impossibility witness | used in §5.2 and §5.5 |
| Pass III adaptive observation choice and value of experience | out of scope: GR-04 has no active acquisition |
| Not covered by the summaries | that kernel normalization makes matching ACI, the non-degeneracy rule (§2) and overlapping covers (§4.2) |

