# GF1-P0R Execution Identity Specification · Draft v02

**Status:** design only. No P0R attempt has started.  
**Proposed run identity:** `GF1-P0R-FIRST-LIGHT-RECOVERY-20261204-01`  
**Qualification:** HOLD

## Identity rules

1. P0R is a new run, contract, namespace, and output root. It is never a retry of `GF1-P0-FIRST-LIGHT-20261203-01`.
2. The prior P0 attempt-01 stays immutable, including the original seal, stop receipts, corrected truth-boundary incident, generated population, and Library registration references.
3. A run identity binds campaign, stage, version, UTC creation time, contract root, input artifact hashes, source tree identity, population namespace, phase grants, resource contract, and custodian/commit-verifier identities.
4. Each phase has a distinct phase/attempt ID and receipt chain. Failed phases are terminal for that phase identity and require a new versioned identity for any later attempt.
5. Design drafts use null roots and `DESIGN_ONLY_NOT_AUTHORIZED`; they are not seals, grants, or evidence that a run occurred.

## Required identity record fields

Before contract sealing, the record must contain the proposed run ID; parent GF0-A and GF1-P0 evidence roots; new P0R contract/source-map/resource-contract hashes; repository worktree path; Git HEAD; dirty-tree status and digest of changed paths; exact checkpoint/head/scaler/tokenizer/runtime/extractor hashes; generator/public-auditor/predictor/commit-verifier/evaluator source hashes; new population namespace and deterministic serialization; custodian service identity/SID and ACL-test receipt; commit-verifier identity and key fingerprint; and stop/retention rules.

At execution, append immutable fields for explicit OWNER:GO grant ID and authorized phases; actual start/stop times; live host measurements; process identities; physical GPU UUID and lease/allocation ID; driver/CUDA/PyTorch versions; row/batch/forward counts; all artifact hashes/lengths; custody receipt and commit root; truth-release receipt if authorized; and terminal disposition. Never replace planned values with observed values in place; keep both with provenance.

## State machine

`DESIGN_ONLY_NOT_AUTHORIZED` → `CONTRACT_REVIEWED_UNSEALED` → `SEALED_AWAITING_OWNER_GO` → `AUTHORIZED_NOT_STARTED` → phase-specific `RUNNING` → phase-specific `PASS` or `PRESERVED_STOP` → `CLOSED_DEVELOPMENTAL`.

Only the owner may issue the transition into `AUTHORIZED_NOT_STARTED`. A contract seal alone does not authorize execution. Population generation and model/predictor execution require the phase grants specified in the sealed contract. Postcommit truth release requires both its explicit grant and a valid independent commit-verification receipt.

## Current P0R design record

| Field | Proposed/current value |
|---|---|
| Run ID | `GF1-P0R-FIRST-LIGHT-RECOVERY-20261204-01` |
| Stage | `GF1-P0R-FIRST-LIGHT-RECOVERY` |
| Status | `DESIGN_ONLY_NOT_AUTHORIZED` |
| Contract seal root | null; not sealed |
| OWNER:GO grant | null; not authorized |
| Worktree | `C:\code land\clean-rust` |
| New population root | `FFGF1-P0R-ROOT-v01`; unmaterialized |
| Truth access | none in this preparation; future access remains closed |
| Tokenizer/model/CUDA contact | none in this preparation |
| GPU allocation / physical UUID | unbound |
| Current resource admission | not measured; must be freshly measured under any future grant |
| Terminal status | none |

The accompanying `EXECUTION-IDENTITY-DRAFT-v02.json` is a proposed record, not an execution receipt. No claim of current source cleanliness, current host capacity, current GPU ownership, or custodian readiness is made here.
