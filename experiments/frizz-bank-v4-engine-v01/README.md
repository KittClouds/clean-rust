# Frizz BANK-v4 computational engine

Independent engineering workspace. No BANK-v3 campaign, autopsy, checkpoint or training queue is modified. No neural model is required for BANK-v4's explicit public DSL.

## Run

PowerShell, from this directory:

```powershell
cargo build --release --locked --target-dir D:/cargo-targets/frizz-bank-v4-engine-v01
cargo test --locked --target-dir D:/cargo-targets/frizz-bank-v4-engine-v01
cargo clippy --locked --all-targets --target-dir D:/cargo-targets/frizz-bank-v4-engine-v01 -- -D warnings
$frizzExe = 'C:/phoenix-target-overgraph/frizz-bank-v4-engine-20261009-v01/bin/frizz-bank-v4-engine.exe'
& $frizzExe batch 'C:/phoenix-data/banks/BANK-v4-20261003-v01/corpus/DEV/household/inputs.jsonl' './new-household-results.jsonl'
& $frizzExe row 'C:/phoenix-target-overgraph/frizz-bank-v4-engine-20261009-v01/checks-v02/household-public-row.json'
```

Build artifacts live on D: (the lab's G shorthand); the runnable C: binary is a byte-verified copy. Windows denied the symbolic link without administrator privilege. After rebuilding, copy the new executable to a fresh path, or explicitly update your own deployment copy after all users of it exit. Historical binaries are preserved in the package.

Batch output must be a **new** path. A failed batch preserves its completed output prefix; do not treat that prefix as a completed run. Engine errors are nonzero exits with root/view context, never synthetic ABSTAINs or fake unreachable states. The caller must withhold action authority on error. No external action is executed by this program.

Single-frame CLI: `solve 0 FRAME.json` for canonical JSON, or `solve 1 FRAME.txt` for typed lines (`key<TAB>JSON(value)`). `row ROW.json` accepts a corpus input envelope. `bench ROW.json 100000` checks zero allocations in the transition/permission kernel.

## Public input ABI

Input envelopes contain only `root_id`, `view`, `input_text`. Root IDs are routing identities and do not influence inference. `view` is 0 or 1.

The public frame contains `lane`, `slots`, integer-valued `domains`, `observation`, `complete_slots`, `goal`, `actions`, and ordered `offered_actions`. Optional public fields: `validity`, `clock`, `scheduled`, `api_schema`, `geometry`, `graph_edges`.

Clauses are `[slot, "eq"|"ne", literal]`; assignments are `[slot, literal]`. Action fields are `id`, `type`, `preconditions`, `permission`, `effects`, `environment_cost`, `policy_cost`, and explicitly nullable `binding`. API argument values retain JSON types: boolean true is not string "true". Slot numbers and literal values retain their meaning; a negative guard may reference a value absent from that slot's domain.

Unknown fields, duplicate keys, malformed masks, missing binding fields, invalid IDs/domains, unsupported validity/schema rules and unknown renderers are rejected. `initial`, labels and serialized targets are not accepted by the executable. Supplied geometry and graph descriptors are validated but descriptive: explicit public operators define transition mechanics.

Current BANK-v4 scope: 1–16 slots, integer literals 0–255, positive environmental costs, nonnegative policy costs, strict bool/enum API schema, distinct-two-slot or 4x4 Sudoku validity. This is not an arbitrary natural-language parser or general schema interpreter.

## Output ABI: `FRIZZ_BANK_V4_DECISION_V1`

- `decision`: mode ACT/ASK/ABSTAIN; sorted **set** `optimal_actions`; `selected_action` only for a singleton; bank-compatible reason and `requested_slot`.
- `grounded_observation`, `goal_clauses`, `grounding`: preserved public values, observed/missing status, SATISFIED/VIOLATED/UNKNOWN clause status, binding, physical legality and independent policy permission. Bank legality labels are CERTAIN_LEGAL/CERTAIN_ILLEGAL/UNRESOLVED.
- `consequences`: exact candidate effects, successor states, goal delta, distances, environmental/policy future costs, and separate immediate costs for a full observation. Invalid successors are explicitly INAPPLICABLE, not empty valid transitions. Operator assignments differ from actual changed slots; clock and scheduled changes are retained, including WAIT.
- `partial_consequence_cases`: completion-conditioned consequence variants and supports for a partial observation. No hidden canonical state is selected. Supports count admissible possibilities, **not probabilities**. KNOWN means all admissible possibilities give the same complete record; UNKNOWN means multiple records. Individual invalid variants remain explicitly inapplicable.
- `evidence`: frozen producer order, missing slots, admissible states with optimal action sets and policy action values, graph size, state cap and final authority provenance.

Zero means a known zero; null means missing, unreachable or inapplicable according to its companion status. Clause status is not replaced by applicability: public clauses can still be satisfied on an illegal action. Full results and partial alternatives are intentionally separate fields.

## Computation and authority

Visible values are never filled from construction truth. Missing slots are enumerated over public domains and public validity constraints. The physical successor closure is capped at 4,096 states. Reverse CSR plus Dijkstra computes step distance, environmental distance, and permission-respecting environmental-plus-policy cost. Permission is evaluated at the predecessor state. The goal is terminal for action selection.

The engine returns ACT only for offered candidate IDs optimal in **every** admissible completion. Ties remain sets. ASK requires different completion-optimal sets with no common action; it requests the single missing slot in BANK-v4. Otherwise the bank's ABSTAIN semantics apply. Multi-missing-slot planning can be bounded, but a multi-slot ASK is outside this ABI and fails explicitly. Completion-product work is additionally capped at 1,000,000 and admissible states at 4,096.

Memory layout: copyable 16-byte states, compact clauses, domain bitsets, dense state IDs, hashbrown state lookup, first-clause action indexing, contiguous reverse adjacency, no per-transition allocation, read-only MMap2 corpus input, SIMD-dispatched memchr newline scanning, buffered output. No locks or GPU calls in inference.

## Qualification and reproduction

```powershell
python qualification.py smoke --attempt my-smoke
python qualification.py evaluate --attempt my-evaluation --splits DEV TRAIN TRANSFER
python qualification.py replay --attempt my-replay --evaluation my-evaluation
python checks.py --attempt my-checks
```

All attempt names must be new. Qualification uses BANK-v4's existing **safe loader**, integrated entry, no diagnostic opt-in. Evaluation labels stay in the Python scorer; the Rust child receives only `inputs.jsonl`. Partial canonical effects/optimal labels are not scored. The safe loader internally deserializes complete target rows; masked fields are not used as inference evidence or scoring targets. Metadata is used only for identity, grouping and strata.

Four roots and two views per family are dependent. Results are finite-corpus engineering census results, not independent-view statistical evidence. TRANSFER construction truth was historically exposed and its results are **engineering qualification, not untouched confirmation**. No protected evaluation is opened. Python bytecode writing is disabled when importing frozen factory sources.

Artifacts and detailed reports: `C:/phoenix-target-overgraph/frizz-bank-v4-engine-20261009-v01`. `REPORT.md`, `EVALUATION-SUMMARY.json`, `PERFORMANCE.json`, `SEALED.json`, and `SEAL-REPLAY.json` are the main entry points. `audit-v01/AUDIT.json` contains representative examples, structure strata, action-set regret checks and public-only metamorphic tests. Full original outputs and fresh-process replay outputs are retained.
