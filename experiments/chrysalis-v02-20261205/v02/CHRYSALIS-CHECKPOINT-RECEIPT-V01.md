# CHRYSALIS-CHECKPOINT-RECEIPT-V01

Finding addressed: **F1** (split capture loses a mutation). Directive section: CH-01.

## Defect in V01

`persisted_fst_as_bytes()` and `buffers_snapshot()` take two separate read locks. A rebuild between
them yields a base without the new key and a buffer that no longer holds it. Restoring the pair
loses the mutation. Reproduced by V01 negative control NC1 (`CH-00` audit, section 6).

## V02 design

`IncrementalFstSet::checkpoint()` and `IncrementalFstMap::checkpoint()` take **one** read lock and
capture:

| Field | Source | Copy cost |
|---|---|---|
| base handle | `Fst<FstBytes>` clone | `Arc` clone, no byte copy |
| buffer | `B::clone()` | O(buffer), bounded by rebuild thresholds |
| generation | rebuild counter | scalar |
| revision | change counter | scalar |

`Checkpoint<B>` is immutable and holds no lock. `SetCheckpoint` and `MapCheckpoint` are aliases.
Restore is `from_checkpoint(checkpoint, options)`. Options must not carry an initial buffer, because
the checkpoint supplies one. Violating this returns `MalformedBuffer`.

`base_bytes()` returns the persisted FST bytes, loadable with `fst::Set::new` / `fst::Map::new`
(checked by `checkpoint_base_bytes_load_as_a_plain_fst`).

## Revision and generation semantics

- `revision` strictly increases on every change to the buffer or the base. A rebuild that follows a
  mutation increments it again, so the value counts changes, not calls.
- `generation` increments on each successful rebuild.
- A restored container starts both at zero (residual R7).

## Evidence

| Test | Shows |
|---|---|
| `nc1_checkpoint_keeps_a_mutation_across_a_rebuild` | the V01 NC1 scenario now keeps the key |
| `checkpoint_identifies_its_generation_and_revision` | generation 0 → 1 across a rebuild; revision increases |
| `empty_checkpoint_round_trips` | empty container round trip |
| `restore_from_checkpoint_refuses_an_initial_buffer_in_options` | conflicting options refused |
| `set_matches_btreeset...` / `map_matches_btreemap...` | checkpoint round trips inside random traces |

## Residual

The legacy split pair remains in the API, marked superseded in its doc comments. It can still lose a
mutation if used for persistence. Removing it would be a breaking change and was not done here.
