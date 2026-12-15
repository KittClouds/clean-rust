# ORRÆA · Functional Memory Foundation

## 1. Scope of Engineering Block I

Functional Memory establishes storage, versioning, dependency tracking, and governance contracts for native agent capabilities and operational procedures via `Family::Functional`:
- `FunctionalKind::Capability`
- `FunctionalKind::Procedure`
- `FunctionalKind::OperationContract`

Each descriptor explicitly binds:
- `operation_id` and `implementation_id` (naming explicitly admitted native Rust or host operations)
- `version`
- `input_contract` and `output_contract`
- `dependencies` (runtime prerequisites)
- `authorization_policy` (minimum principal role/scope required to invoke)
- `resource_requirements` (e.g., Job memory ceiling, read-only bounds)

Execution receipts link back to descriptors via `Family::Experiential` (`ToolInvocation` / `Outcome`) and `Family::Operational` (`Receipt`).

## 2. Explicit Security Boundary

ORRÆA Block I **forbids arbitrary uploaded executable dispatch**. Capability payloads store metadata and contracts; execution remains strictly limited to statically admitted native operations or explicitly host-supervised tools authorized per domain ACL.
