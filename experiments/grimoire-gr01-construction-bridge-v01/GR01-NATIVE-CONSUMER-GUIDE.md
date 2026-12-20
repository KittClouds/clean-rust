# GR-01 · Native consumer guide

Crate `grimoire-construction` (path dependency on the frozen `grimoire-k0`). Experimental scope; no production use.

```rust
let set = ConstructionSet::from_json(&registry_json)?;          // immutable generation
let envelope = Envelope::load(&envelope_json)?;                 // rejects unknown fields
let report = transduce(&envelope, &set, snapshot, &environment, Limits::default())?;
```

- `environment` names the context, the K0 and construction generations, the concept-to-domain map, each predicate's subject and object roles, and the query domain.
- `report.outcome` is one of the seven outcomes. `report.programs()` is the set of distinct valid `(act, canonical)` programs.
- Each candidate keeps its program text, role assignments, unresolved references, rejections and derivation with source spans.
- Under `INCOMPLETE`, listed programs are partial. Do not read them as an interpretation.
- The transducer proposes assertions. It cannot record or admit evidence.
- New constructions: `set.publish(vec![...])` returns a new generation. A published `(id, version)` cannot change.

## Demonstration and reproduction

From `grimoire-construction/`:

```text
cargo test --release
cargo run --release --example terminal -- run ../runs/terminal-a001/data/terminal.cases.jsonl ../runs/dev-a5-rehearsal/data ../GR01-CONSTRUCTION-REGISTRY.json out.jsonl
cargo run --release --example terminal -- gold ../runs/terminal-a001/data/terminal.gold.jsonl gold.jsonl
python -I ../scripts/score.py gold.jsonl out.jsonl receipt.json
cargo run --release --example perf -- ../runs/terminal-a001/data/terminal.cases.jsonl ../GR01-CONSTRUCTION-REGISTRY.json
```

A rerun of the terminal population is a replay, not new unseen evidence.
