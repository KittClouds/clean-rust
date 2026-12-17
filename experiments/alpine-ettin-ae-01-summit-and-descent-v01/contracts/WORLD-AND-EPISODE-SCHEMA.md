# A0 World, Language, and Episode JSON Schema Contract

This specification locks the shared schema produced by the Rust `ae01_world_cli` generator and consumed identically by `AE01-S0..S4`, D1..D7 descent harnesses, and the independent Rust verifier.

## 1. World & Container Model
- **Alphabet (`val`):** `u8` in `0..=6` where `0 = EMPTY`, `1..=6 = {alpha, beta, gamma, delta, sigma, omega}`.
- **Observed Alphabet (`obs_val`):** `i8` in `-1..=6` where `-1 = UNKNOWN` (distinct from `0 = EMPTY`!).
- **Container (`Container`):**
  - `handle: u8` (`0..n_containers-1`)
  - `surface: String` (e.g. `"Mara"`, `"Elara"`, `"Vorn"`, `"Kestrel"`, or colliding `"Oak"`/`"Oak"`)
  - `role_tag: String` (e.g. `"primary"`, `"other"`, `"upper"`, `"lower"`)
  - `val: u8` (ground truth in world state)

## 2. Public Primitive Operations (`PrimOp`)
- `COPY(src: u8, dst: u8)` (`src != dst`)
- `MOVE(src: u8, dst: u8)` (`src != dst`)
- `SWAP(a: u8, b: u8)` (`a != b`)
- `CLEAR(a: u8)`
- Invalid operand (`src == dst` or out-of-range handle) returns `InvalidOperand` with **zero partial side effects**.

## 3. Typed AST & Conditionals (`Clause`)
- `Condition`:
  - `Always`
  - `IfEmpty { handle: u8 }`
  - `UnlessEmpty { handle: u8 }`
  - `IfHolds { handle: u8, sym: u8 }`
- `ActionCall`:
  - `verb: String` (nonce verb or composite name)
  - `args: Vec<u8>` (operand handles)
  - `negated: bool` (`do not ...` -> NO-OP when true, NEVER inverse)
- `InstructionAst`:
  - `clauses: Vec<(Condition, ActionCall)>` (already in **resolved execution order**, handling `Before X, Y` -> `[X_first? no, "Before B, A" executes A after B? Wait: "Before velking M into E, swap..." -> swap executes FIRST, then velk!]`)
  - Exact temporal rule locked:
    - `"Before C1, C2"` -> executes `[C2, C1]`
    - `"After C1, C2"` -> executes `[C1, C2]`
    - `"First C1, then C2"` -> executes `[C1, C2]`
  - Every `Condition` is evaluated at its own clause's execution point using the **current world state after prior clauses**.

## 4. Support Events, Delayed Credit & Queries
- **Episode JSON (`Episode`):**
  - `episode_id: String`
  - `split: "AE-TRAIN" | "AE-DEV" | "AE-SELECT" | "AE-CONFIRM" | "AE-STRESS"`
  - `level: "L0" | "L1" | "L2"`
  - `stratum: String` (e.g. `"standard"`, `"heldout_mappings"`, `"heldout_templates"`, `"heldout_compositions"`, `"heldout_role_competition"`, `"heldout_partial_obs"`, `"stress_depth5_8"`, `"stress_distractor_n6"`, `"stress_noisy"`)
  - `template_family: String`
  - `skeleton_id: String`
  - `vocab_signature: String`
  - `n_containers: u8`
  - `containers_meta: Vec<{ handle, surface, role_tag }>`
  - `nonce_verbs: Vec<String>` (public list of unfamiliar verbs in this episode)
  - `support_events: Vec<SupportEvent>`:
    - `event_id: String` (`<episode_id>:ev<k>:v1`)
    - `seq_idx: usize`
    - `source_authority: "LAWFUL_OBSERVED" | "NOISY_OBS" | "WITHHELD" | "CONFLICT" | "SHAM"`
    - `prompt_text: String`
    - `initial_obs: Vec<i8>` (observed state before instruction; `Unknown = -1` allowed)
    - `final_obs: Option<Vec<i8>>` (present if `feedback_available` & `feedback_delay == 0`, else delivered via `feedback_events`)
    - `feedback_delay: u8` (`0` = immediate, `1,2,4,8` = delayed)
    - `parsed_hint_d1_spans: Vec<[usize; 2]>` (evaluator-diagnostic D1 only!)
    - `parsed_hint_d2_handles: Vec<u8>` (evaluator-diagnostic D2 only!)
    - `parsed_hint_d3_ast: serde_json::Value` (evaluator-diagnostic D3 ast with nonce verbs!)
  - `query: QueryItem`:
    - `query_id: String`
    - `query_kind: "EXECUTION" | "RELATIONAL"`
    - `prompt_text: String`
    - `initial_obs: Vec<i8>` (full known or partial obs)
    - `target_relation: Option<{ handle: u8, sym: u8 }>` (for `RELATIONAL`)
    - `parsed_hint_d1_spans`, `parsed_hint_d2_handles`, `parsed_hint_d3_ast` (diagnostic D1..D3 only!)
  - `evaluator_only`:
    - `hidden_mapping: HashMap<String, String>` (NEVER readable by operational specimens!)
    - `hidden_composite_def: Option<serde_json::Value>` (L1 hidden AST)
    - `expected_world_states: Vec<Vec<u8>>` (denotation set of all valid outcomes under consistent hypotheses; length 1 if identified, `>1` if underidentified, `0` if inconsistent!)
    - `expected_relational_label: Option<"ENTAILED" | "CONTRADICTED" | "UNKNOWN">`
    - `is_identifiable: bool`
    - `is_ambiguous_reference: bool`
    - `multiworld_probes: Vec<{ initial_state: Vec<u8>, expected_world: Vec<u8> }>` (tests semantic generalization across unseen initial states!)
