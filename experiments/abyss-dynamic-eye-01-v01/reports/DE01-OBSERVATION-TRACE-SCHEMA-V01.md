# DE-01 Observation Trace Schema

The native output emits one record per consumer-query task. Canonical fields include: `task_id`, `source_id`, `source_generation`, `consumer`, `scope`, `selected_operation`, `operation_admission`, `input_dependencies`, `acquired_dimensions`, `certificate_result`, `exact_refinement`, `stopping_reason`, `fallback_or_refusal`, `resource`, `public_transcript`, and `witness_delivery`.

The trace is a private research record. Its `public_transcript` boolean is a field-level declaration; the trace itself is not released as a modeled public transcript. It is linked to the same frozen source generation and typed candidate scope used for the exact output. All 672 records were independently checked for output parity and the final result file includes the complete machine-readable traces.

This schema does not claim to contain complete native retention, generation-publication, physical-I/O or allocator events where those were not measured.
