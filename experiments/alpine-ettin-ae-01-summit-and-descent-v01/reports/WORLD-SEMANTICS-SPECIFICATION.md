# AE-01 World Semantics Specification

**Crate:** `alpine-ettin-ae01` (`src/world.rs`)  
**Schema Version:** `alpine_ettin.world_semantics/1`

## 1. World & Alphabet Model
- **Containers (`Container`):** Fixed `n_containers` slots (`handle: u8` in `0..n_containers`, typically `4` in primary splits and `6` in `AE-STRESS` distractor tasks), each carrying a `surface: String`, `role_tag: String`, and ground-truth state `val: StateVal`.
- **Ground-Truth State Alphabet (`StateVal`):**
  - `0 = Empty`
  - `1 = Alpha ("alpha")`, `2 = Beta ("beta")`, `3 = Gamma ("gamma")`, `4 = Delta ("delta")`, `5 = Sigma ("sigma")`, `6 = Omega ("omega")`
- **Observed Alphabet (`ObsVal`):**
  - `-1 = Unknown` (strictly distinct from `0 = Empty`!)
  - `0 = Empty`, `1..=6 = Alpha..Omega`

## 2. Public Primitive Operations (`PrimOp`)
All primitives operate on concrete container handles and validate bounds and operand distinctness **before** mutating state:
- `Copy(src, dst)` (`src != dst`): sets `state[dst] = state[src]`; `state[src]` unchanged.
- `Move(src, dst)` (`src != dst`): sets `state[dst] = state[src]` and `state[src] = Empty`.
- `Swap(a, b)` (`a != b`): exchanges `state[a]` and `state[b]`.
- `Clear(a)`: sets `state[a] = Empty`.

Invalid operands (`src == dst` or `handle >= n_containers`) return `WorldError::InvalidOperand` with **zero partial side effects** (`apply_prim_ops_atomic` commits scratch state only after the entire sequence succeeds).

## 3. Temporal Ordering, Conditionals, and Negation
- **Resolved Execution Order (`InstructionAst`):**
  - `"Before C1, C2"` / `"Prior to C1, C2"` / `"Ensure C2 before C1"` execute `[C2, C1]`.
  - `"After C1, C2"` / `"First C1, then C2"` execute `[C1, C2]`.
- **Execution-Point Guard Evaluation (`Condition`):**
  - `Always`, `IfEmpty { handle }`, `UnlessEmpty { handle }`, `IfHolds { handle, sym }`, `UnlessHolds { handle, sym }`.
  - Every guard is evaluated at its own clause's execution point on the current world state after all earlier clauses have completed.
  - Conditional branches (`Clause { condition, action, otherwise }`) evaluate `condition` once per clause execution; if true, `action` runs, else `otherwise` (if present) runs—never both.
- **Explicit Negation (`ActionCall.negated = true`):**
  - `"Never ..."`, `"Do not ..."`, `"Refrain from ..."` evaluate strictly as a **NO-OP** (never as an inverse operation).

## 4. Partial Observability & Tri-State Relational Queries
- `expand_partial_obs(obs)` expands up to 4 `ObsVal::Unknown` (`-1`) slots into all `7^k` concrete worlds (`StateVal::ALL`).
- `eval_relational_query(candidates, handle, sym)` returns:
  - `ENTAILED` iff `w[handle] == sym` for all consistent candidate final states `w`.
  - `CONTRADICTED` iff `w[handle] != sym` for all consistent candidate final states `w`.
  - `UNKNOWN` iff candidates disagree or `candidates` is empty.
- `eval_relational_obs(obs, handle, sym)` preserves `ObsVal::Unknown != ObsVal::Empty` (querying `(handle, 0)` on `ObsVal::Unknown` returns `UNKNOWN`, never `ENTAILED`).
