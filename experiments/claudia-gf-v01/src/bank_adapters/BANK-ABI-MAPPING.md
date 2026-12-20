# BANK-ABI-MAPPING · Unified Typed World-State & Bounded-Inquiry ABI (`BANK-v4` + `BANK-v5`)

> **Campaign:** `CLAUDIA-GF` (`Expedition D` & `Expedition E` preparation)  
> **Audit Source:** [audit_bank_schemas.py](file:///C:/code%20land/clean-rust/experiments/claudia-gf-v01/src/bank_adapters/audit_bank_schemas.py)  
> **Cached Audit Artifact:** `D:\codex-runs\claudia-gf-v01\cache\bank_schema_audit_v4_v5.json` (`sha256: ca6b742598825e5085530d203a0dcf47ef164c1d2981e680dc05ab3ff1991221`)  
> **Execution Discipline:** CPU-only audit; `TRAIN` & `DEV` splits only; `TRANSFER`, `IID_AUDIT`, `MECHANISM_TRANSFER`, `JOINT_TRANSFER`, and `JOINT_TRANSFER_FAMILIAR` untouched; zero pretrained LM backbones; `ff-s15-bank-04/` & `ff-s15-bank-05/` 100% read-only.

---

## 1. Audited Corpus Inventory & Firewall Verification

### 1.1 Exact Corpus Counts (`TRAIN` & `DEV`)

| Bank | Split | Lanes | Families/Lane | Total Families | Total Roots | Full / Partial Roots | Total Renderings (`v0+v1`) | V5 Diagnostics Rows |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `BANK-v4` | `TRAIN` | 7 | 1,024 | 7,168 | 28,672 | 14,336 / 14,336 | 57,344 | — |
| `BANK-v4` | `DEV` | 7 | 128 | 896 | 3,584 | 1,792 / 1,792 | 7,168 | — |
| `BANK-v5` | `TRAIN` | 10 | 2,048 | 20,480 | 81,920 | 40,960 / 40,960 | 163,840 | 81,920 |
| `BANK-v5` | `DEV` | 10 | 256 | 2,560 | 10,240 | 5,120 / 5,120 | 20,480 | 10,240 |
| **Combined** | **T+D** | **7+10** | — | **31,104** | **124,416** | **62,208 / 62,208** | **248,832** | **92,160** |

Per-lane dimensions observed across `TRAIN` + `DEV` (with `0` schema drift between `TRAIN` and `DEV`):

#### `BANK-v4` (7 Lanes; `schema_profile` & `convention` implicit)
| Lane | Slots | Domain Sizes (Vals) | Actions (Offered) | Pre / Perm / Eff | Goal | Unk Slots | Optional Descriptors |
|---|---:|---|---:|---|---:|---|---|
| `api_binding` | 4 | `2` (`0..1`) | `10` (`8`) | `0..1 / 0..1 / 0..1` | 1 | `{0, 1}` | `api_schema`, action `binding` |
| `graph` | 1 | `5..7` (`0..6`) | `6..15` (`6..8`) | `0..1 / 0 / 0..1` | 1 | `{0, 1}` | `graph_edges` |
| `household` | 7 | `2..3` (`0..2`) | `9` (`8`) | `0..4 / 0 / 0..1` | 1 | `{0, 1}` | `clock`, `scheduled` |
| `planning` | 6 | `2..3` (`0..2`) | `10` (`8`) | `0..2 / 0..1 / 0..2` | 1 | `{0, 1}` | — |
| `policy_tools` | 5 | `2` (`0..1`) | `8` (`8`) | `0..4 / 0..2 / 0..1` | 1 | `{0, 1}` | — |
| `sokoban` | 2 | `15` (`0..15`) | `65..73` (`8`) | `0..2 / 0 / 0..2` | 1 | `{0, 1}` | `validity='distinct'`, `geometry` |
| `sudoku` | 16 | `1..5` (`0..4`) | `13` (`8`) | `0..8 / 0 / 0..1` | 3 | `{0, 1}` | `validity='sudoku4'` |

#### `BANK-v5` (10 Lanes; `schema_profile='BANK_V5_INQUIRY_V1'`, `convention='CANONICAL_TYPED_V1'` in T/D)
| Lane | Slots | Domain Sizes (Vals) | Actions (Off) | Reqs (Kinds) | Req Perm>0 (T/D) | Budget | Depth | Comp | Optional Descriptors |
|---|---:|---|---:|---|---|---|---:|---:|---|
| `api_binding` | 5 | `2` (`0..1`) | `10` (`8`) | `4` (`slot_value`, `predicate`) | `0 / 0` | `0..3` | 2 | `1..4` | `api_schema`, action `binding` |
| `evidence_authorization` | 7 | `2..3` (`0..2`) | `8` (`8`) | `3..4` (`slot_value`, `slot_map`, `predicate`) | `2,732 / 340` | `0..3` | 2 | `1..8` | — |
| `graph` | 4 | `2..7` (`0..6`) | `9..19` (`8`) | `4` (`slot_value`, `predicate`) | `0 / 0` | `0..3` | 2 | `1..4` | `graph_edges` |
| `household` | 8 | `2..4` (`0..3`) | `10` (`8`) | `4` (`slot_value`, `predicate`) | `0 / 0` | `0..3` | 2 | `1..12` | `clock`, `scheduled` |
| `inspection_routing` | 6 | `2..4` (`0..3`) | `8` (`5..6`) | `3..4` (`slot_value`, `slot_map`) | `2,728 / 340` | `0..3` | 2 | `1..6` | — |
| `planning` | 8 | `2..3` (`0..2`) | `10` (`8`) | `3` (`slot_value`) | `0 / 0` | `0..2` | 2 | `1..6` | — |
| `policy_tools` | 6 | `2` (`0..1`) | `8` (`8`) | `4` (`slot_value`, `predicate`) | `2,728 / 340` | `0..3` | 2 | `1..8` | — |
| `resource_scheduling` | 8 | `2..6` (`0..5`) | `9` (`8`) | `3` (`slot_value`, `predicate`) | `2,728 / 340` | `0..3` | 2 | `1..4` | `clock`, `scheduled` |
| `sokoban` | 4 | `2..15` (`0..15`) | `71..75` (`6..8`) | `2..4` (`slot_value`, `slot_map`, `predicate`) | `0 / 0` | `0,1,3` | 2 | `1..28` | `validity='distinct_01'`, `geometry` |
| `sudoku` | 16 | `1..5` (`0..4`) | `13` (`7`) | `3` (`slot_value`, `slot_map`) | `0 / 0` | `0..3` | 2 | `1..5` | `validity='sudoku4'` |

> **Contract headroom vs TRAIN/DEV observed bounds:** While TRAIN/DEV exhibit `<= 16` slots and domain values `0..15`, the BANK-v5 contract (`CONTRACT-v01.json` / `src/schema.rs`) allows up to `24` slots, `0..255` integer values (`<= 25` active cells in `5x5` Sokoban), and `case_table` request bindings (`golden.py`). The ABI below must avoid hardcoding TRAIN/DEV ceilings (`16` slots / `16` values) as fixed truncation limits.

---

### 1.2 Section 5 Public-Input Equivalence & Target Derivability Findings

Across **100% of `TRAIN` and `DEV` (`124,416` roots / `248,832` renderings)**:
1. **Lossless Dual-View Equivalence:** `frame(view=0) == frame(view=1)` with **`0`** mismatches across all `124,416` roots.
2. **Exact Public Target Determinism:**
   - Every partial sibling pair shares an identical canonical public `frame`: **`7,168`** multi-root classes in V4 `TRAIN`, **`896`** in V4 `DEV`, **`20,480`** in V5 `TRAIN`, **`2,560`** in V5 `DEV` (`0` full-observation multi-root classes).
   - Across ALL **`31,104`** identical-public-`frame` equivalence classes:
     - Differing `grounded_observation`: **`0`**
     - Differing `goal_clauses`: **`0`**
     - Differing `grounding`: **`0`**
     - Differing `decision`: **`0`**
     - Differing `supervision_masks`: **`0`**
3. **Latent Non-Derivability on Partial Observations:**
   - Across the exact same **`31,104`** identical-public-`frame` partial classes:
     - Differing `canonical_consequences`: **`7,168/7,168` (`100%`)** in V4 `TRAIN`, **`896/896` (`100%`)** in V4 `DEV`, **`20,480/20,480` (`100%`)** in V5 `TRAIN`, **`2,560/2,560` (`100%`)** in V5 `DEV`.
     - Differing `canonical_optimal_actions`: **`5,625/7,168` (`78.47%`)** in V4 `TRAIN`, **`720/896` (`80.36%`)** in V4 `DEV`, **`14,859/20,480` (`72.55%`)** in V5 `TRAIN`, **`1,884/2,560` (`73.59%`)** in V5 `DEV`.
     - Differing `pairwise_consequence_coordinates`: **`100%`** in V4 (`TRAIN` & `DEV`), **`18,129/20,480` (`88.52%`)** in V5 `TRAIN`, **`2,286/2,560` (`89.30%`)** in V5 `DEV`.
4. **Set-Valued Policy Supervision & Multi-Hop Uncertainty:**
   - **Tied optimal actions (`ACT`):** `22.81%` in V4 `TRAIN` (`3,803/16,675`), `21.73%` in V4 `DEV` (`449/2,066`), `17.18%` in V5 `TRAIN` (`7,578/44,112`), `17.71%` in V5 `DEV` (`977/5,518`).
   - **Tied optimal first requests (`ASK` in V5):** `47.27%` in V5 `TRAIN` (`8,022/16,972`), `46.62%` in V5 `DEV` (`980/2,102`).
   - **Critical V5 discovery (`unresolved=False` partial rows):** In V4, `100%` of partial roots contain at least one `UNRESOLVED` grounding entry (`0` exceptions). In V5, **`4,504 / 40,960` (`11.00%`)** of `TRAIN` partial roots and **`512 / 5,120` (`10.00%`)** of `DEV` partial roots have **zero `UNRESOLVED` candidate grounding** (`1,878` `TRAIN` / `188` `DEV` still require `ASK`, and `2,320` `TRAIN` / `284` `DEV` yield `ACT`!). Thus, 1-step candidate grounding alone is **insufficient** to determine `ASK` vs `ACT` in V5; architectures must propagate multi-hop reachability/cost over the transition graph and completion space.
5. **`supervision_masks` & `loader.py` Visibility:**
   - `grounding` and `observable_decision` are `True` on `100%` of roots (`allow_diagnostic=False` and `True`).
   - `canonical_consequences`, `canonical_optimal_actions`, and `pairwise_consequence_coordinates` are `True` on `100%` of `full` roots (`50%` of total) and `False` on `100%` of `partial` roots (`50%` of total) when `allow_diagnostic=False`; `allow_diagnostic=True` exposes all `100%`.
   - V5 `belief_state_to_request_policy` raises `PermissionError('BELIEF_STATE_TO_REQUEST_POLICY_IS_DIAGNOSTIC_ONLY')` under `allow_diagnostic=False`.

---

## 2. Public-Input Firewall & Loader Contract

Every adapter (`v4_adapter.py`, `v5_adapter.py`, or unified `bank_adapter.py`) MUST consume ONLY frames emitted by `loader.py`'s public parser (`teacher.parse` for V4; `reference.parse_public_frame` for V5):

1. **Allowed Public Frame Keys:**
   - **Required (normalized across V4 & V5):** `lane`, `slots`, `domains`, `goal`, `actions`, `observation`, `complete_slots`, `offered_actions`.
   - **V5 Inquiry Keys (synthesized deterministically for `BANK_V4_COMPAT_V1` when running unified V4+V5):** `schema_profile`, `convention`, `requests`, `budget`, `depth_cap`.
     - *V4 -> V5-compat normalization (optional unified view, matching `ff-s15-bank-05/golden.py` only when explicitly requested as a unified decision head):* `schema_profile = 'BANK_V4_COMPAT_V1'`, `requests = []` (or unit-cost `slot_value` on missing slots if unified under `BANK_V5_INQUIRY_V1` — note V4 `ABSTAIN` reason strings differ slightly), `budget = 1`, `depth_cap = 1`. Keep `schema_profile` explicit so V4 vs V5 heads never conflate semantics.
   - **Optional Public Physics Descriptors:** `validity`, `clock`, `scheduled`, `api_schema`, `geometry`, `graph_edges`.
2. **Forbidden Inputs (Hard Assertion `test_inputs_independent_of_targets`):**
   - Never pass `targets.jsonl` fields (`grounded_observation`, `goal_clauses`, `grounding`, `decision`, `canonical_consequences`, `canonical_optimal_actions`, `pairwise_consequence_coordinates`, `supervision_masks`), `diagnostics.jsonl` (`inquiry_proof`, `evidence`), or `construction.jsonl` (`sibling_states`, `hidden_slots`, `causal_slot`) into frame tokenization.
   - Any model training/evaluation run setting `allow_diagnostic=True` (either for partial `canonical_consequences` or `belief_state_to_request_policy`) MUST be tagged **`DIAGNOSTIC_GOLD_SUBSTITUTION`** and excluded from `QUALIFIED_DEV` promotion.
3. **Lossless Convention Normalization (`CANONICAL_TYPED_V1` vs `WITHHELD_TYPED_V1`):**
   - `parse_public_frame` decodes `WITHHELD_TYPED_V1` (`symbol_table` + `declarations`) into the canonical frame dict before tokenization.
   - To guarantee strict structural equivariance across both conventions (and prevent slot-name/ID memorization), the neural ABI MUST NOT embed raw slot name strings (`"door_open"`), raw action ID strings (`"MOVE_VIA_A:0:1"`), or raw request ID strings (`"check_permit"`).

---

## 3. Unified Typed Pointer & World-Token ABI (`claudia-gf.bank_abi.v1`)

### 3.1 Pointer Universe (`make_ids` over Active World Entities)

In `BANK-v3-expanded` (`Claudia/source/data.py`), world elements were `<= 40` entity pointers (`e0..e39`) receiving fresh per-root random orthonormal ID vectors (`make_ids`, `D_ID = 64`).  
In `BANK-v4` / `BANK-v5`, a world is a **factored finite-domain state space** `(slots, domains, actions, requests)`. To preserve full entity/slot permutation equivariance without lexical ID leakage, each root constructs a dynamic pointer universe `U` of size `N_ENT = S + V + K_api`:

1. **Slot Pointers `[0 .. S-1]`** (`S = len(frame['slots']) <= 24`):
   - One pointer node per state variable `s_i`.
   - Receives a fresh per-root random orthonormal vector `u_slot[i]` (`make_ids`).
   - Node type flag `ent_kind = ENT_SLOT (0)`.
   - **Why random orthonormal?** Slot order is arbitrary under `WITHHELD_TYPED_V1` permutation and synthetic slot-permutation equivariance tests (`test_slot_relabelling_equivariance`).
2. **Domain-Value Pointers `[S .. S + V - 1]`** (`V = len(active_values)` where `active_values = sorted(set().union(*domains) | reply_values | clause_values)`):
   - One pointer node per distinct integer value `v` appearing in `domains`, `observation`, `goal`, `actions`, `scheduled`, or `requests`. (Across all TRAIN/DEV lanes `V <= 16`; `<= 25` in `5x5` Sokoban transfer; well within `D_ID = 96` or `128`!).
   - Receives a fresh per-root random orthonormal vector `u_val[v]` (`ent_kind = ENT_VAL (1)`).
   - **Why shared value identity space?** In `graph`, `sokoban`, and `sudoku`, multiple slots (`player`, `crate`, `cell_0..15`) and descriptors (`graph_edges`, `geometry`) refer to the *same* underlying value universe `v`, and `eq`/`ne` comparisons + `distinct` validity test value equality directly via inner products `u_val[v1] . u_val[v2]`!
   - **Numeric Auxiliary Features on Value Nodes:** Because `clock` (`tick + 1 <= max`) and `sudoku4` (`val == 0` empty marker) carry ordered/distinguished integer semantics (which are NOT relabeled in `WITHHELD_TYPED_V1`), each Value Node carries a compact numeric feature vector `[is_zero, v / max(1, V_max), x_coord_norm, y_coord_norm, is_wall]` (`0` when `geometry` absent).
3. **API Schema Key & String-Value Pointers `[S + V .. S + V + K_api - 1]`** (nonzero ONLY when `api_schema` is present):
   - One pointer per distinct argument key string (`required.keys() ∪ action.binding.arguments.keys()`) with `ent_kind = ENT_API_KEY (2)`.
   - One pointer per distinct string/enum literal (including `method` names and `enum` strings) with `ent_kind = ENT_API_VAL (3)`.
   - Each receives a fresh per-root random orthonormal vector! Thus even unseen method/key/enum strings (`'enterprise'`, `'trial'`, role-reversal swaps like `tier='writer', role='basic'`) are handled cleanly via structural pointer equality without string vocabularies or pretrained LMs!

Let `N_MAX_ENT = 96` (or dynamic per-batch `max_ent` with `D_ID = 128`, well above `24 slots + 25 values + ~16 API symbols = 65`!).

---

### 3.2 Typed World Tokens (`tok`: Set of Fixed-Schema Tuples)

Following `Claudia/source/data.py`, every public fact/descriptor in `frame` is serialized as an **unordered set** of typed tokens `(kind, sub_kind, op_aux, ptr0, ptr1, ptr2, ptr3, num0, num1, num2)` (with `-1` for unused pointer slots, padded with `tok_mask=False`):

| `tok_kind` | `sub_kind` / Channel | `op_aux` | Pointers `(p0, p1, p2, p3)` | Numeric `(n0, n1, n2)` | Public Frame Source & Meaning |
|---|---|---|---|---|---|
| `OBS_FACT` | `OBS_ASSIGN` | `0` | `(slot_s, val_v, -1, -1)` | `(0, 0, 0)` | `observation[str(s)] = v`. Observed slot assignment. |
| `SLOT_DECL` | `COMPLETE_SLOT` | `0` | `(slot_s, -1, -1, -1)` | `(len(domains[s])/16, 0, 0)` | `s in complete_slots`. Explicit completeness marker (independent of `OBS_FACT` for `deletion-A`/`B` counterfactuals!). |
| `DOMAIN_MEM` | `IN_DOMAIN` | `0` | `(slot_s, val_v, -1, -1)` | `(1.0/len(domains[s]), 0, 0)` | `v in domains[s]`. Allows reasoning about impossible clauses (`v not in domains[s]`) & restricted fixed cells (`|dom|==1`) on unobserved slots! |
| `GOAL_CLAUSE` | `GOAL_EQ` / `GOAL_NE` | `eq=0, ne=1` | `(slot_s, val_v, -1, -1)` | `(0, 0, 0)` | `[s, op, v] in frame['goal']`. |
| `VALIDITY` | `DISTINCT` / `SUDOKU4_PEER` / `SUDOKU4_NONZERO` | `0` | `(slot_a, slot_b, -1, -1)` or `(slot_i, val_0, -1, -1)` | `(0, 0, 0)` | From `frame['validity']`: `distinct`/`distinct_01` -> `(slot_0, slot_1)`; `sudoku4` -> peer edges `(cell_i, cell_j)` for shared row/col/2x2-box + nonzero valid marker. |
| `GRAPH_EDGE` | `DIRECTED_EDGE` | `0` | `(val_u, val_v, -1, -1)` | `(0, 0, 0)` | `[u, v] in frame['graph_edges']`. |
| `GEOMETRY` | `GRID_ADJ` / `CELL_WALL` | `dir_or_wall` | `(val_u, val_v, -1, -1)` or `(val_w, -1, -1, -1)` | `(x/side, y/side, side/8)` | From `frame['geometry']`: 4-neighbor adjacency among non-wall cells & wall flags. |
| `CLOCK` | `CLOCK_SLOT` | `0` | `(slot_c, -1, -1, -1)` | `(maximum/8, 0, 0)` | `frame['clock']`: identifies tick slot and clamp ceiling. |
| `SCHED_COND` | `SCHED_WHEN` | `eq=0, ne=1` | `(sched_id, slot_s, val_v, -1)` | `(at/8, 0, 0)` | Reified scheduled event `e_idx`: firing trigger `tick >= at` and condition `[s, op, v]`. |
| `SCHED_EFF` | `SCHED_SET` | `0` | `(sched_id, slot_s, val_v, -1)` | `(at/8, 0, 0)` | Scheduled effect `[s, v]` when `e_idx` fires. |
| `API_SCHEMA_REQ` | `SCHEMA_METHOD` / `SCHEMA_REQ_KEY` | `type_code` | `(key_ptr, enum_val_ptr, method_ptr, -1)` | `(addl_props_bit, has_enum_bit, 0)` | Public `api_schema`: expected `method`, required argument keys, expected `type` (`none/bool/str/int`), and allowed `enum` literals. |
| `INQUIRY_CTX` | `BUDGET_DEPTH` | `0` | `(-1, -1, -1, -1)` | `(budget/8, depth_cap/4, n_unk/4)` | V5 inquiry budget, depth cap, and unknown count (`0` defaults in V4 compat). |

> **Why keep `SLOT_DECL` separate from `OBS_FACT`?** Directly preserves the `Claudia` declared-completeness separation (`deletion-A` vs `deletion-B`). Even though `complete_slots == sorted(observation, key=int)` holds identically across BANK-v4/v5 corpus files, synthetic counterfactual probes (`drop_slot=False` vs `drop_slot=True`) rely on `SLOT_DECL` being a distinct token channel.

---

### 3.3 Action & Candidate Tokenization (Handling Full World `actions` vs `offered_actions`)

A crucial architectural requirement uncovered by the audit:
- `frame['actions']` contains up to **75** domain operators (`actions`), whereas `frame['offered_actions']` selects **5–8** candidates (`<= 8`) for scoring.
- Multi-hop transition targets (`distance`, `next_distance`, `ASK` vs `ACT` when `unresolved=False`) depend on **non-offered actions** in `frame['actions']` (e.g., `DELIVER` in `planning`, remote `MOVE`/`PUSH` in `sokoban`, intermediate `EDGE`s in `graph`).
- **CRITICAL 3-ary Binding Rule:** Never flatten an action's preconditions `[(s1, op1, v1), (s2, op2, v2)]` into separate bags `(a -> s)` and `(a -> v)`. Always keep **clause/effect tuple atoms** bound together via either **Clause/Effect Tokens** (with an action-instance pointer `act_ptr`) or **Reified Clause Nodes** in R-GCN / **Factored 3-ary Tensor Products** in TP!

#### Representation of Each Action `a_idx in 0 .. len(actions)-1`
Assign each action in `frame['actions']` an internal action index `a_idx` (permuted/order-invariant via set operations + random orthonormal action IDs `u_act[a_idx]` or node rows `MAX_ENT + a_idx` in R-GCN!):
1. **Action Descriptor (`act_meta[a_idx]`):**
   - `type_id`: integer index into action-type vocabulary (`47` distinct types in V5 TRAIN/DEV, `23` in V4, plus `<UNK_TYPE>` fallback; note `action['type']` IS preserved under `WITHHELD_TYPED_V1`).
   - `is_offered`: binary `{0, 1}` (`1` iff `a['id'] in offered_actions`).
   - `num`: `(environment_cost / 8.0, policy_cost / 8.0, len(preconditions) / 8.0, len(permission) / 4.0, len(effects) / 4.0, has_binding)`.
2. **Action Clause / Effect Tuples (`act_clauses`, preserving `(action, slot, op, value)` binding):**
   - `ACT_PRECOND`: `(a_idx, op in {eq, ne}, slot_s, val_v)`
   - `ACT_PERM`: `(a_idx, op in {eq, ne}, slot_s, val_v)`
   - `ACT_EFFECT`: `(a_idx, slot_s, val_v)`
3. **Action API Binding Tuples (`act_bindings`, when `a['binding'] is not None`):**
   - `BIND_METHOD`: `(a_idx, method_ptr)`
   - `BIND_ARG`: `(a_idx, key_ptr, val_ptr_or_-1, runtime_type_code)` where `runtime_type_code in {bool=1, str=2, int=3, other=4}` (`type(val) is bool` checked strictly before `int`!).
   - *Design choice note:* Notice `BIND_METHOD` + `BIND_ARG` + `API_SCHEMA_REQ` gives neural models 100% of the structural signal needed to learn `binding_valid`, while `reference.binding_ok` remains available as an exact deterministic verifier / `B_det` baseline (analogous to `compose_legality` in `Claudia`).
4. **Offered Candidate Index Map (`cand_act_idx[0 .. C-1]`):**
   - Lists indices `a_idx` of `frame['offered_actions']` (`C <= 8`).
   - `grounding`, `canonical_consequences`, and `ACT` selection heads are evaluated ONLY over `c in 0 .. C-1`, strictly equivariant to permuting `offered_actions`!

---

### 3.4 Request Catalogue Tokenization (`BANK-v5` Bounded Inquiry)

Each request `r_idx in 0 .. len(requests)-1` (`R <= 4`) is tokenized cleanly without lexical IDs:
1. **Request Descriptor (`req_meta[r_idx]`):**
   - `binding_kind`: `{slot_value=0, slot_map=1, predicate=2, case_table=3}`.
   - `num`: `(cost / 4.0, len(reply_domain) / 8.0, len(permission) / 4.0, cost <= budget, depth_cap >= 1)`.
2. **Request Permission Clauses (`req_perms`):**
   - `(r_idx, op in {eq, ne}, slot_s, val_v)` for each clause in `req['permission']`.
3. **Request Semantics Tuples (`req_clauses` / `req_maps`):**
   - **`slot_value`:** `(r_idx, slot_s, -1, -1)` — directly reveals `slot_s`.
   - **`slot_map`:** for each `(k_str, reply_v)` in `binding['mapping']`: `(r_idx, slot_s, val_int(k_str), reply_val_v)` — preserves exact coarse equivalence classes (e.g., proxy `{0->0, 1->1, 2->1}`)!
   - **`predicate`:** for each `[s, op, v]` in `binding['clauses']`: `(r_idx, op, slot_s, val_v)` — reply is `1` iff conjunction holds!
   - **`case_table`:** for each row `(in_tuple, reply_v)` and position `j`: `(r_idx, row_id, binding['slots'][j], in_tuple[j], reply_v)` — fully covers future/transfer `case_table` requests without schema changes!
4. **Request Reply Domain (`req_replies`):**
   - `(r_idx, reply_val_v)` for `reply_val_v in req['reply_domain']`.

---

## 4. Target Heads, Loss Masking & Entry-Point Mapping

| Stage / `loader.py` Entry | Tensor Target | Shape / Type | Mask / Gating Rule | Notes / Invariants |
|---|---|---|---|---|
| **Stage 1: Grounding** (`observation_to_grounding`, `integrated`) | `y_obs_status` | `[B, S]` in `{0=OBS, 1=UNK}` | Always unmasked | Auxiliary slot completeness check |
| | `y_goal_clause` | `[B, G]` in `{0=SAT, 1=VIO, 2=UNK}` | Masked by `g_mask` (`G <= 3`) | 3-way Kleene over completions |
| | `y_pre_clause` | `[B, C, P_max]` in `{0=SAT, 1=VIO, 2=UNK}` | Masked by `pre_mask` (`P_max <= 8`) | Per-precondition dense clause status |
| | `y_perm_clause` | `[B, C, Q_max]` in `{0=SAT, 1=VIO, 2=UNK}` | Masked by `perm_mask` (`Q_max <= 3`) | Per-permission dense clause status |
| | `y_bind_valid` | `[B, C]` in `{0, 1}` | Always unmasked (`1` if no `binding`) | Strict schema/type/enum match |
| | `y_cand_perm` | `[B, C]` in `{0, 1, 2}` | Always unmasked | `{CERTAIN_LEGAL, CERTAIN_ILLEGAL, UNRESOLVED}` |
| | `y_cand_legality` | `[B, C]` in `{0, 1, 2}` | Deterministic `compose_legality` OR aux loss | Must compose `y_pre_clause` + `y_bind_valid` deterministically (`0` violation dominates `2` unk) |
| **Stage 2: Consequences** (`gold_grounding_to_consequence`, `integrated`) | `y_legal`, `y_permitted` | `[B, C]` in `{0, 1}` | **`mask = supervision_masks['canonical_consequences']`** (`full` only unless `DIAGNOSTIC_GOLD_SUBSTITUTION`) | Never compute non-diagnostic loss/eval on `partial` rows! |
| | `y_next_state` | `[B, C, S]` value idx | Same mask `& y_legal` | Predicts successor slot values (incl. `clock` & `scheduled` side effects!) |
| | `y_goal_delta` | `[B, C]` int (`-G..+G`) | Same mask `& y_legal` | Goal clause count change |
| | `y_dist_status`, `y_next_dist_status` | `[B]` / `[B, C]` in `{REACHABLE, UNREACHABLE, INAPPLICABLE}` | Same mask | Separates `UNREACHABLE` from `0` |
| | `y_dist`, `y_next_dist`, `y_env_cost`, `y_pol_cost` | `[B, C]` int/float | Same mask `& reachable` | Separate step distance vs env cost vs policy cost |
| | `y_pairwise` | `[B, C, C, 5]` in `{0..3}` | `supervision_masks['pairwise_consequence_coordinates']` | 5 coordinates x `{UNDEFINED, EQUAL, LEFT_GT, RIGHT_GT}` |
| **Stage 3: Policy / Inquiry** (`integrated`) | `y_mode` | `[B]` in `{0=ACT, 1=ASK, 2=ABSTAIN}` | **`supervision_masks['observable_decision']`** (always `True`) | Core observable policy head |
| | `y_opt_actions` | `[B, C]` multi-hot `{0, 1}` | `y_mode == ACT` | **Set-valued BCE** (22.8% V4 / 17.2% V5 `ACT` roots have >=2 ties!) |
| | `y_req_slot` (V4) | `[B]` in `0..S-1` | `(bank == v4) & (y_mode == ASK)` | Pointer over Slot Nodes `0..S-1` |
| | `y_opt_requests` (V5) | `[B, R]` multi-hot `{0, 1}` | `(bank == v5) & (y_mode == ASK)` | **Set-valued BCE** (~47.3% V5 `ASK` roots have >=2 ties!) |
| | `y_wc_cost`, `y_wc_depth` (V5) | `[B]` int | `(bank == v5) & (y_mode in {ACT, ASK})` | `(0, 0)` on `ACT`; `(>=1, >=1)` on `ASK` |
| | `y_reason` | `[B]` enum | Always unmasked | 4 reasons in V4, 8 observed / 11 contract reasons in V5 |
| **Diagnostic Stage** (`belief_state_to_request_policy`) | `pareto_frontier`, `per_completion_optima` | List of `(cost, depth)` & completions | **`allow_diagnostic=True` ONLY (`DIAGNOSTIC_GOLD_SUBSTITUTION`)** | Reads `diagnostics.jsonl`; strictly prohibited in standard qualification |

---

## 5. Expedition E (`E1–E4`) Integration Notes for `TP` and `R-GCN`

1. **Encode-Once World State + Query-Light Scoring (Preserving `Claudia` Speed Advantage):**
   - Encode the public world (`OBS_FACT`, `SLOT_DECL`, `DOMAIN_MEM`, `GOAL_CLAUSE`, `VALIDITY`, `GRAPH_EDGE`, `GEOMETRY`, `CLOCK`, `SCHED_*`, `API_SCHEMA_REQ`, and all `actions`) **once per root** into world memory `(M2, M1, action_mem)` (`TP`) or node states `H^(R)` (`R-GCN`).
   - Score offered candidates (`<= 8`) and offered requests (`<= 4`) by pointer readout over their bound `(slot, val, action/request)` vectors — avoiding `O(|actions|)` re-encoding (`recurrent-cond`).
2. **TP (`TensorProduct`) Extension for BANK-v4/v5:**
   - Binary tensor `M2[B, T_bin, D_ID, D_ID]` binds `(slot_s ⊗ val_v)` for `OBS_ASSIGN`, `IN_DOMAIN`, `GOAL_EQ`, `GOAL_NE`, and `(val_u ⊗ val_v)` for `GRAPH_EDGE` / `GRID_ADJ` / `(slot_a ⊗ slot_b)` for `VALIDITY_DISTINCT` / `SUDOKU4_PEER`.
   - Unary tensor `M1[B, T_un, D_ID]` binds `COMPLETE_SLOT(u_slot[s])` and `CLOCK_SLOT(u_slot[c])`.
   - Candidate clause readout directly unbinds each precondition/permission `[s, op, v]` via `u_slot[s]^T M2 u_val[v]` and `u_slot[s]^T M1` — generalizing `Claudia/tp.py` to arbitrary clause counts without hardcoded 27-clause templates!
   - Multi-hop / transition reasoning (`E1–E4`): compose `TP` role-binding tensors with recurrent relational propagation over the `Action` + `Slot` + `Value` bipartite graph (`RecurrentGraph` with `R` rounds) so multi-step reachability, `clock` + `scheduled` triggers, and `unresolved=False` V5 `ASK` decisions are reachable!
3. **R-GCN (`GraphWorld` / `RecurrentGraph`) Extension & `deletion-A` Fix:**
   - Nodes: `Slot Nodes [0..S-1]` + `Value Nodes [S..S+V-1]` + `Action Nodes` + `Request Nodes` + **Reified Clause/Effect/Schedule Nodes** (preventing multi-clause cross-talk, identical to `Claudia/graph.py` gate reification!).
   - **Addressing Historical `graph` Gaps:**
     1. Explicitly feed `COMPLETE_SLOT(s)` as a dedicated node feature AND include `IN_DOMAIN(s, v)` edges (`SLOT_DECL` vs `OBS_FACT` contrast trained with `deletion-A`/`deletion-B` synthetic probes so `graph` does not collapse to a fact-presence shortcut!).
     2. Enforce `CPU` vs `GPU` deterministic scatter/reduction discipline (historical `recurrent-cond` had duplicate-index scatter nondeterminism on CUDA; use explicit unique reified clause nodes or deterministic `index_add` normalization verified by `test_padding_and_batch_invariance`).
4. **Mandatory Unit & Invariance Gates Before Any Training Contact:**
   - `test_inputs_independent_of_targets` (including `diagnostics.jsonl` & `allow_diagnostic=True` fields)
   - `test_slot_and_value_relabelling_equivariance` (permuting slot indices + value IDs with `make_ids`)
   - `test_token_permutation_invariance`
   - `test_candidate_and_request_permutation_equivariance`
   - `test_padding_and_batch_invariance`
   - `test_deterministic_legality_composition` (`compose_legality` over variable-length candidate clauses)
