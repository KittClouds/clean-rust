# PUBLIC ANCHORED ACQUISITION ABI (`Stage P0 · FIREFLY XVII CA-1`)

- **Finite Field:** `GF(2)` exclusively, lexicographic row-major bit packing (`d=2 -> 4-bit`, `d=3 -> 9-bit`).
- **Exact Group Enumeration:** `|GL(2,2)| = 6`, `|GL(3,2)| = 168`.
- **Observation Schema:** `['authority_sequence', 'event_id', 'generation', 'input_vector', 'output_vector', 'recipient_id', 'source_id', 'transformation_id']`.
- **AcquiredBridge Schema:** `['artifact_revision', 'authority_sequence', 'encoded_transformation', 'generation', 'message_id', 'recipient_id', 'sender_id', 'supporting_evidence_ids', 'transformation_id']` (`serialized_bytes` charges full JSON metadata + IDs + generation + provenance).
- **Blocked Evaluator-Only Fields:** `['hidden_target_matrices', 'future_product_observations', 'true_standalone_query_labels', 'future_audits', 'future_authority_changes', 'correctness_classifications', 'privileged_recovery_references']`.
- **Ambiguity Contract (`P0.5`):** Commit iff compatible set `H(D)` is nonempty and all members agree identically; otherwise defer cleanly (contradiction if `H(D) == empty`).
