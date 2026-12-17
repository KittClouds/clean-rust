# Chimera inheritance map v01

| Capability or artifact | Inheritance | Current use | Boundary |
|---|---|---|---|
| G-reasoner 34M | Pinned public checkpoint + GFM-RAG source | Direct frozen graph forward call | Original weights untouched; portable PyG propagation used; fused RSPMM parity pending |
| Qwen3-Embedding 0.6B | Pinned public checkpoint | Query/entity/relation text features | Transformers compatibility adapter; upstream vLLM parity pending |
| GLiNER2.5 Small | Existing pinned checkpoint | JointIE relations and constrained request classification | Raw scores retained; not calibrated; no truth labels |
| GLiNER Rust ONNX runner | Existing `gliner25-fast-runner::FastBoundaryEngine` crate via path dependency | Typed occurrence adapter + CLI written | Not compiled yet because G: has 245,760 bytes free |
| Rust typed state | New `chimera-core` crate | Occurrences, evidence, identity candidates, relation claims, direct/inverse graph projection | Source and unit tests written; compile/test pending G: space |
| Greenfield I | Frozen predecessor artifacts and pause record | Boundary reconciliation only | Remains paused; partial cache not reused |
| Kestrel/FPI/FIREFLY/CLAUDIA/other organ bank | Not consumed in this first-light slice | Deferred | No inferred capability transfer |

No production crate or predecessor campaign was modified. The current executable vertical slice is Python because the mandated Rust target volume is full. It consumes only a hand-authored synthetic example and locally pinned founding specimens.
