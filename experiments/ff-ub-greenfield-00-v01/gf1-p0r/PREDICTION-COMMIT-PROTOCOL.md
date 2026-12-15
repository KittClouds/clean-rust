# GF1-P0R Prediction Commit Protocol · Draft

**Status:** design only; no predictions exist and no truth release is authorized.  
**Purpose:** establish an immutable, independently verified prediction object before any postcommit truth access.

## Prediction object

The predictor emits one ordered ledger for the frozen 32-state population and three registered menu views. The fixed runtime roster is: `R_NATIVE`, `Q_NATIVE`, `R_INCIDENCE_MASKED`, `N_PUBLIC_U0`, `N_PUBLIC_U1`, `GF_C0_LEGACY`, `GF1_TYPED`, `GOAL_ENDPOINT_LEXICAL`, and `PUBLIC_TEXT_RELATIONAL`. The expected policy-output record count is therefore `32 × 3 × 9 = 864`; raw Q/N observer receipts are separately enumerated and bound in the same bundle. The privileged graph reference is excluded from the predictor ledger and generated only by the postcommit evaluator.

Each record binds the P0R run ID, population root, request ID, state revision, public-state digest, menu ID/digest/size/order, policy ID/config hash, observer receipt IDs, feature ABI hash where applicable, output status, action kind, selected candidate occurrence ID when applicable, reason code, and exact raw score/margin encodings where required. No truth, construction cell, family, seed/counter, valid-action list, graph edge, correctness, or evaluator label may appear.

Use a fixed schema and deterministic order: request ID bytes, then menu size in ascending order, then policy roster order, then output kind. Encode as UTF-8 canonical JSON Lines with a single LF terminator per record, sorted keys, compact separators, `ensure_ascii=false`, `allow_nan=false`; serialize FP32 raw score values as fixed-width IEEE-754 bit-pattern hex strings, never locale-dependent decimal text. A committed manifest binds row count, ordered key roster, byte length, payload SHA-256, schema hash, predictor/source/model/scaler/tokenizer/ABI identities, public population root, and execution identity. Reject NaN/Inf before serialization.

## Close and independent verification

After prediction finishes, close all writers and flush the file. Compute the payload SHA-256 and byte length; write a manifest to a temporary sibling, flush it, and atomically rename both into a read-only commit directory. Any change after close creates a different hash and invalidates the commit.

An independent commit verifier runs under an identity distinct from the predictor, with read-only access to public artifacts and prediction files and no escrow ACL/key. It reconstructs the expected key roster from the public manifest and frozen policy roster; checks exact cardinality, uniqueness, ordering, request/state/menu bindings, valid output enums, candidate membership, finite score encodings, no forbidden fields, source identities, byte length, and payload hash. It does not import the predictor's final pass/fail code. It signs a receipt over run ID, population root, contract root, prediction payload hash/length, schema hash, verifier-code hash, verification time, and a unique commit nonce.

The verifier signing key must be inaccessible to the predictor and evaluator; proposed implementation is Windows CNG ECDSA P-256 with a custodian-held private key and public verification key pinned in the sealed contract. Exact key custody, format, and atomic storage are unbound design decisions and must be resolved before sealing. A local signature made under the same operator identity is not accepted as independent verification.

## Custodian release rule

The custodian accepts only a valid verifier signature whose run ID, population root, contract root, payload digest, and nonce match the registered grant. It records the first successful release against that digest, then exposes truth read-only to the separately identified evaluator. No commit, invalid signature, mismatched root, stale nonce, wrong grant, or prior release means no truth access. The commit is not re-opened or replaced after release.

## Postcommit outputs and failure behavior

The evaluator binds every metric to the committed prediction digest and truth-bundle commitment. It reports native/composed decisions separately from terminal evidence, preserves the four construction cells and population-level denominators, computes preliminary action behavior and economics, and reports any privileged graph reference in a separate column. It cannot amend predictions, fit weights, or route using hidden family membership.

If verification fails, preserve the uncommitted output and deny release. If any postcommit discrepancy occurs, preserve it and stop; no second truth release under this identity. A new identity and applicable authority are required for any rerun.
