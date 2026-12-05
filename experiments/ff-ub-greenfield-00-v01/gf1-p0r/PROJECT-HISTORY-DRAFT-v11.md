# Frozen Fabrique Project History · Draft v11

**Status:** append-only draft for owner review; not sealed.  
**Date:** 2026-12-04  
**Campaign:** `ff-ub-greenfield-00-v01`

This draft preserves the preceding project history in `../PROJECT-HISTORY-v10.md`; it does not edit or supersede that immutable file. GF0-A remains accepted as `PASS_SYNTHETIC_COMPOSITION`, with no claim of relational capability or task performance.

## GF1-P0 First Light · preserved stop

GF1-P0 attempt-01 remains stopped and must not be resumed. Its contract seal root is `c7f5756b42474481f6e1e5cc2abf18d88e532d6c2583a969d7b2f3be1f3f7d0a`. The old resource preflight measured `GlobalMemoryStatusEx.ullTotalPhys = 34,239,672,320` bytes against the old 34,359,738,368-byte floor, a shortfall of 120,066,048 bytes. This is a preserved failure under the old contract. No tokenizer, model weights, CUDA context, parity extraction, prediction commit, or scoring occurred.

The later boundary correction confirmed that `prepare_population()` and `audit_population()` read `DEV-A-TRUTH.jsonl` before a prediction commit. No truth was passed into runtime policy outputs, but the sealed ordering rule was violated. Preserve this as a preparation/boundary failure; it is not erased by the resource stop or by subsequent design changes. Correction receipt: `gf1-p0/attempt-01/GF1-P0-BOUNDARY-INCIDENT-CORRECTION-v01.json`, SHA-256 `24abf56d9f6054b692bd5fdaab20e0b0c6433cb985fcffbc527ac052a53ec332`.

## GF1-P0R First Light Recovery · design proposal

A new design-only successor is prepared under `gf1-p0r/`, proposed run identity `GF1-P0R-FIRST-LIGHT-RECOVERY-20261204-01`. It separates population construction, truth custody, public-only audit, prediction, independent commit verification, and postcommit evaluation. It proposes an OS-enforced custodian identity and ACL; if that boundary cannot be independently demonstrated, an owner-appointed external custodian is required. No such custodian or access boundary is claimed to exist yet.

The proposed host-memory contract lowers the future OS-visible total physical-memory floor to 31.5 GiB while retaining a separate 8 GiB `ullAvailPhys` admission requirement and the existing 8 GiB process working-set ceiling. This is prospective only: the old P0 failure remains unchanged, and the P0R host must be freshly measured under a new grant. The physical GPU UUID, lease/allocation ID, driver/runtime versions, and owner-approved interval are still unbound.

No P0R population has been generated. During preparation, a broad recursive text search rooted at the campaign directory included the preserved P0 attempt tree and may have traversed its escrow file. The returned excerpt does not establish whether truth rows were surfaced; exact access extent is unknown. This is preserved in `GF1-P0R-PREPARATION-BOUNDARY-INCIDENT-v01.json` and was not investigated by reopening escrow.

## P0R-CF01 custody feasibility · 2026-12-04

The owner authorized only bounded feasibility checks. The exact allowlist was recorded; no further recursive campaign/repository search or historical escrow access occurred. Current process identity was recorded. The synthetic ACL test was rejected by the execution policy before launch, so denied read/search/hash behavior remains unverified and no test ACLs were changed. Windows CNG's ephemeral ECDSA P-256 signature primitive passed a synthetic sign/verify and mutation-rejection check, but no independent verifier or release service is installed or operational.

GlobalMemoryStatusEx reported 34,239,672,320 bytes total physical memory in both snapshots, above the proposed 31.5-GiB floor. Available physical memory was 8,305,831,936 and 8,299,237,376 bytes, below the separate 8-GiB admission floor in both snapshots; current host admission therefore fails. A read-only GPU snapshot found an RTX 3080 with 12,288 MiB total and 7,481 MiB free, but no lease/allocation reservation was available and multiple compute PIDs were present. No model, tokenizer, or CUDA runtime was contacted.

CF01 receipt: `P0R-CF01-FEASIBILITY-RECEIPT-v01.json`, SHA-256 `974279e2a85d4ef9fa24e976f405b26504c0d5197aa01b65285ab084cb778b8c`. Smallest missing dependency is an owner-designated independent custodian service with a distinct Windows service SID, enforced escrow ACL/key custody, and a minimal verified-commit release endpoint. P0R remains unsealed and execution-closed; qualification remains HOLD.
