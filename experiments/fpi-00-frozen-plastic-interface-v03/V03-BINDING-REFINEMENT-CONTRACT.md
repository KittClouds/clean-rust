# V03-BINDING-REFINEMENT-CONTRACT · `fpi-00-frozen-plastic-interface-v03` (`Stage 0A.2R`)

- **Authorization:** `OWNER:GO · Stage 0A.2R — The Anatomy of Semantic Binding` (`Qualification = HOLD`)
- **Preserved Precedents:** `v01`, `v02` (including `RoleSwap = 0.5000` on retired `DEV_SENSOR_TEST`, clean-host CPU replay `task-1899`), and `v03` Gate `00` (`PASS_ENGINEERING_PREREQUISITE_ONLY`, `1,094.35 MiB` tree inc RSS, `0.0` parity) remain 100% unmodified.

---

## 1. Explicit Causal Hypotheses (Unproven Until Tested in Expeditions 02–05)

1. **H1 (`Observation-Span Exclusion`):** `L14Q + L15Q` pools strictly over the `{query}` span; including explicit public `{observation}` span representations (`L14O`, `L15O`) separates `MATCH`, `SWAP`, and `MISMATCH` without relying on downstream query-token spillover.
2. **H2 (`Syntax Narrowing`):** Training purely on prose templates (`[0, 1]`) causes linear probes to overfit prepositional surface cues rather than cross-syntax correspondence.
3. **H3 (`Lexicon/Syntax Confounding`):** In `v02`, `Template 3` (slash) was confounded exclusively with `DEV_SENSOR_TEST` lexemes. Factorial orthogonalization of `Vocabulary × Syntax × Role` in `DEV_R` removes that confound.
4. **H4 (`Multiplicative / Difference Correspondence vs Concatenation`):** On `[z_O ; z_Q]` linear concatenation, comparing two unseen entity/context embeddings requires bilinear comparison (`|z_O - z_Q|` or `z_O * z_Q`) rather than independent linear projections `w_O·z_O + w_Q·z_Q`.

---

## 2. Public Information Contract, Ontologies & Gates

- **Public Delimiter Span Rule (Zero Oracle Cues):**
  - Input format: `Observation: {obs}\nQuery: {qry}\nCandidates: {c0}, {c1}, {c2}.` (or `Observation: None.\n...`).
  - `obs_span`: spans strictly `{obs}` inside `"Observation: {obs}\n"` when `observation is not None`; set deterministically to zero vector `0` when `observation is None` (explicitly paired with `observed_presence`, never treating `"None."` text as a role-bearing statement).
  - `qry_span`: spans strictly `{qry}` inside `"Query: {qry}\n"`.
- **Two Separate Diagnostic Tiers:**
  - **Frozen Neural E0 Tier:** Evaluated strictly over `LFM3` representations (`L14Q+L15Q`, `L14O`, `L15O`, `L14Q`, `L15Q`, `L14O+L14Q`, `L15O+L15Q`, `L14O+L15Q`, optional `6144`-dim `L14O+L15O+L15Q`), duplicate-width controls, plus `[|z_O - z_Q|, z_O * z_Q]` correspondence observers.
  - **Deterministic Symbolic Public-Grammar Tier (Separate Comparator):** Rule-based regex/parser operating directly on public raw strings (`Observation:` + `Query:` syntax parsing), benchmarked independently without claiming neural E0 equivalence.
- **Role Ontologies Preserved Separately:**
  1. `bin_role_swap` (`2`-class): `0 = MATCH` vs `1 = SWAP` (exact token-multiset minimal pairs matching `v02` binary contrast).
  2. `correspondence_3cls` (`3`-class): `0 = MATCH`, `1 = SWAP`, `2 = MISMATCH` (`BALANCED` accuracy & strict tie-aware accuracy).
- **Locked Gates (`DEV_R_CONFIRM`, single evaluation, no post-hoc revision):**
  - Role binding (`bin_role_swap` and `correspondence_3cls`): **`>= 0.60` BA min (`>= 0.75` target)**
  - `NC_06` Query-Only Leakage (Linear & MLP): **`<= 0.40` forced-choice BA (`upper 95% CI <= 0.45`)**
  - `NC_07` Duplicate-Width Regularization Parity: **`<= 1e-4`**
  - Single-event semantic acquisition: `observed_value >= 0.90`, `relation_role >= 0.90`, `same_context / same_entity / same_address_key >= 0.60` (`>= 0.75` target).
- **Resource & Lifecycle Lock (`R01`–`R04`):** `RTX 3080` (`<= 600` unique forward passes total including pilot & controls, `<= 120 s` GPU initial review, `batch_size=1`, offline, `<= 10 GiB` reserved / `>= 1 GiB` free), CPU (`2` threads, `0x4000`, `CUDA_VISIBLE_DEVICES="-1"`, `<= 2,048 MiB` simultaneous tree inc RSS, `<= 7,200 s` cumulative CPU, `<= 1,800 s` wall/phase).
