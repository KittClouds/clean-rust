# First-light CPU smoke v07

**Run:** `chimera-first-light-cpu-v07`  
**Status:** `SMOKE_COMPLETE`  
**Qualification:** HOLD  
**Input:** one synthetic document and one query.

The same GLiNER → Qwen → G-reasoner pipeline as v06 now runs the normal adapter and a separately assembled direct `GraphReasoner.forward` reference. The scores match bit-for-bit (`max_abs_deviation=0`). This confirms tensor wiring on this graph; it does not establish answer quality.

The run yielded five source entity nodes, two relation claims, four direct/inverse graph edges, and five node scores. The raw score ranking still places Alice first and the linked Acme second. An exact query-type filter over the public word “organization” puts Acme first while retaining the raw rank separately. The GLiNER classifier labels the request `entity_lookup`. Two Acme mention identities remain distinct. A source-backed Alice → Acme → Paris path is emitted as provenance, not proof.

v06 and v07 match exactly on JointIE outputs, query entities, request classification, graph claims/edges, raw scores, type-filtered candidates, and identity candidate groups. This is repeatability for one fixed synthetic input.

## Resource observation

- Total wall: 32.33 s; JointIE 1.67 s; request classification 9.77 s; Qwen load/embedding 3.66 s; G-reasoner load, adapter call and direct reference call 1.30 s.
- Peak process working set: 3,506,831,360 bytes (about 3.27 GiB).
- CPU: 2 PyTorch threads; 26.95 user seconds + 9.41 system seconds.
- CUDA unused. Approximately 8.40 GiB host memory remained available at process end.

One cold single-run timing is not a throughput claim. Model artifact hashing is outside the measured runtime.

## Still blocked

Rust core/unit tests and the native GLiNER ONNX runner were not built because G: has 245,760 bytes free. Qwen Transformers/vLLM parity and portable/fused G-reasoner aggregator parity remain pending. No genuine-document set, training, or task accuracy measurement has run.
