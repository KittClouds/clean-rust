# GF1-P0R Precommit Audit Specification · Draft

**Status:** design only; no P0R population or escrow read has occurred.  
**Auditor mode:** public-only, no truth access.

## Admitted inputs

The precommit auditor may open only:

1. The new P0R public population manifest and public row file.
2. The sealed contract, generator/source identity manifest, and public schema.
3. An opaque custodian signature/attestation containing the run ID, population root, public-manifest hash, truth-bundle commitment, acceptance time, and a statement that the declared generator quotas passed. It must contain no per-row class, support count, label, family, graph edge, or valid-action ID.
4. Public-only synthetic fixtures for its own tests.

It may not open, stat, enumerate, hash, parse, memory-map, copy, or receive a handle to any escrow directory, truth file, privileged graph, seed/counter sidecar, or label-derived audit report. Hashing an escrow path is still access and is forbidden. The original GF1-P0 escrow must not be used in P0R preparation or tests.

## Public schema and checks

The allowed public fields are exactly: `request_id`, `state_revision`, `public_state_digest`, `Current`, `Goal`, `public_question`, `inventory_complete`, `candidate_menu_id`, `candidate_order`, `candidate_occurrence_id`, `rendered_fact`, `rendered_fact_digest`, `menu_size`, and `public_surface_id`. Additional fields fail closed. `candidate_order` uses the canonical order in the signed public manifest; STOP is a distinct sentinel and not a candidate row.

The auditor verifies: exactly 32 unique requests; 36 unique candidate occurrences per request; the registered 12/24/36 nested menu views; unique row/request/state/menu/candidate identities; no duplicate rendered-input hashes inside the new panel; request/state/menu binding consistency; canonical order; schema version; UTF-8 and digest integrity; population-root and source-manifest hashes; and the signed custodian attestation's run/public-root match.

The auditor must not verify or report per-cell counts, per-family counts, valid-action support, graph consistency, goal reachability, truth joins, correctness, or any outcome-derived property. Those require postcommit evaluation. The auditor can attest structural completeness of public rows, not semantic truth of the world state.

## Forbidden-input enforcement

Before any real artifacts are considered, synthetic tests must prove:

- Reject a row containing `construction_cell`, `family_id`, `root_seed`, `state_counter`, `valid_candidate_ids`, `hidden_edges`, `gold_action`, `correctness`, `terminal_truth`, or any undeclared field.
- Reject configured paths resolving beneath `escrow`, `truth`, `oracle`, or the preserved GF1-P0 attempt tree; reject symlink/junction resolution into those roots.
- Reject API/fixture objects that expose `open_truth`, `read_escrow`, generic path callbacks, or truth-bearing properties.
- Reject path traversal and alias/case-normalized bypass attempts.
- Pass a valid synthetic public bundle with no protected artifacts present.
- Produce no truth-derived values or support table in any receipt.

These tests use new in-memory synthetic sentinel records only and must never read the existing P0 escrow. They are planned controls, not tests run by this design document.

## Audit receipt

The receipt records audit-code hash, run identity, public manifest/root hashes, rows and menu counts, duplicate counts, field allowlist version, custody attestation ID/signature result, forbidden-path test receipt IDs, process identity, and outcome. It records no secret file path, per-row truth, class support, or label-derived statistic. `PASS_PUBLIC_STRUCTURE_ONLY` is the strongest allowed precommit disposition; it must not be worded as semantic population validation or truth-integrity proof.

Any forbidden access attempt, unknown input field, invalid signature, identity mismatch, or serialization ambiguity fails closed and preserves the attempt. No automatic fallback to the historical auditor is allowed.
