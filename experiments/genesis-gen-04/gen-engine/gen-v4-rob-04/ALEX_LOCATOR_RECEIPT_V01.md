# Alex locator receipt v01 (2026-12-03)

Question: where is "Alex" (registry recognition and identity ambiguity, per the ROB-04 directive)?

Located:
- Canonical crate: `rust-native/phoenix/crates/phoenix-alex` (Cargo `phoenix-alex`, workspace version). The PHOENIX-INGEST-01 run used the `rust-native/phoenix/crates/*` ingestion crates, which is evidence that this is the active copy.
- Second copy: `rust/phoenix/crates/phoenix-alex`. Differs from the canonical copy in `Cargo.toml`, `src/lib.rs`, `src/sentence.rs`, and lacks `src/api.rs`. Not used as the reference.
- Architecture note: `experiments/phoenix-library-native-architecture-audit-20261203/02-ALEX-DYNAMIC-NER-AND-CHUNKING.md`.
- Consumers (Cargo references): `experiments/phoenix-ingest-01`, `experiments/phoenix-counterfactual-trace-01`, `experiments/phoenix-counterfactual-remediation-r1`, `experiments/phoenix-forge-lane-a-20261127`, `program-infrastructure/kammi-hybrid-runtime`, `rust/phoenix/Cargo.toml`.

What it is (from the source and architecture note): a deterministic Aho-Corasick lexicon over registered entity labels and aliases. It normalises surfaces, adds bounded short forms, and returns source-byte ranges with unique entity, ambiguous entity set, or surface source. It does not create entity records or establish canonical identity beyond the registry. It is separate from the GLiNER dynamic NER path.

Not found: a historical experiment that measures Alex as a recogniser (precision, recall or identity binding). This is recorded as an open measurement gap, not as absence of Alex.

Entries in the ROB-04 inventory and atlas that depend on Alex are marked accordingly.
