# ORRÆA Governance, Authority, and Isolation Contract

## 1. Principals, Domains, and Access Tiers

- **Domain Kinds (`DomainKind`):** `scientific_library`, `scientist_notebook`, `foxglove`, `agent_memory`, `generic`.
- **Isolation Modes (`IsolationMode`):**
  - `shared_database`: multiple non-dedicated domains may coexist in one SQLite database, strictly partitioned by `domain_id` and ACL checks.
  - `dedicated_database`: a `dedicated_database` domain refuses sharing a database file with any other domain (`create_domain` fails if another domain is present).
- **Principals (`PrincipalKind`):** `human`, `agent`, `service`, `custodian`.
- **Roles (`MemberRole`):** `owner`, `custodian`, `editor`, `reader`, `agent`. Every membership change is recorded append-only in `membership_event`; revoking the last active `owner` is forbidden.
- **Scopes:** Fine-grained read/write scopes per domain kind (`library:read`, `library:write`, `notebook:read`, `notebook:write`, `foxglove:read`, `foxglove:write`, `agent:read`, `agent:write`, `record:read`, `record:write`, `*`).
- **Access Tiers (`AccessTier`):**
  - `private`: readable strictly by `owner_principal_id` inside the owning domain.
  - `domain_shared`: readable by active authorized members of the domain (or cross-domain callers holding an active `ReadContent` grant).
  - `sealed`: readable and writable strictly by an active domain `Custodian`; in `DomainKind::Foxglove`, `Sealed` additionally requires `IsolationMode::DedicatedDatabase`.

## 2. Authority Separation

1. **Observations Are Never Governing Truth:** Extracted observations, agent memories, working hypotheses, narrative claims, and Chat Capsules (`Family::Continuity`) cannot self-promote. `validate_record` explicitly rejects `Lifecycle::Verified | Lifecycle::Governing` on `Family::Continuity`.
2. **Custodian-Gated Promotion:** Transitioning any record into or out of `Lifecycle::Verified` or `Lifecycle::Governing` requires `MemberRole::Custodian`, an existing `authority_evidence: Some(RecordRef)`, and a non-empty `authority_rationale`. All transitions are logged immutably in `authority_history`.
3. **Digest != Truth:** A SHA-256 `payload_digest` verifies byte immutability and tamper absence; it never grants authority or bypasses ACLs.
4. **Graph Links != Permission:** A `memory_relation` or `source_binding` does not confer read access to its endpoints. Reads (`relations_from_record`, `relations_to_record`, `load_visible_bindings`, `read_source_span`) independently authorize both endpoints and suppress unpermitted targets without leaking metadata.

## 3. Historical & Current Revocation Invariant

Every read (`read_record`, `read_current`, `inspect_record`, `read_source_span`, `capsule_read`) invokes `authorize_read_for_key` against **both**:
1. The resource's **current** revision (`access_tier`, `owner_principal_id`), and
2. The **requested historical** revision.

Unsharing a note or retracting an access tier in `r(n+1)` immediately revokes peer access to `r(n)` as well as `r(n+1)`. Similarly, disabling a `cross_domain_grant_event` (`active = false`) or appending `ExternalReferenceState::Revoked` cuts off cross-domain visibility immediately without mutating historical rows.

## 4. Zero-Leak Enumeration & Cross-Domain Boundaries

- `list_records`, `capsule_list`, `narrative_as_of`, and `foxglove_perspective` check caller membership and domain match **before** querying or returning counts, denying non-members and ungranted cross-domain callers with `DatabaseError::PermissionDenied`.
- Cross-domain grants never authorize `list_records` or `capsule_list` on the target domain.
- External references to physically separate databases (`external_reference`) store only remote identifiers plus a custodian-signed local `authorization_receipt` and digest; the foundation engine never fetches remote bytes or treats a digest as permission.
