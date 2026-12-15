# ORRÆNIX · THE FOUNDRY — Authorization & Traversal Control Matrix (`AUTHORIZATION-MATRIX-V01`)

**Commission:** `orraenix-foundry-fdr06-c07-c08-v01`  
**Receipt:** [AUTHORIZATION-CONTROLS-V01.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-c07-c08-v01/receipts/AUTHORIZATION-CONTROLS-V01.json)  
**Test Suite:** [c078_qualification.rs](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-c07-c08-v01/crates/foundry-reactive-pub/tests/c078_qualification.rs)

---

## 1. Six Mandatory Checkpoints Enforced per Request

| Checkpoint | Stage | Enforcement Mechanism |
|---:|---|---|
| **1** | Before source enumeration | Live `GovernedCatalogObserver::check_live_authorization` / ACL filter on definition seeds |
| **2** | Before graph seed acquisition | Endpoint worktree check on source & target (`AccessDenied`/`AccessRevoked` fails closed) |
| **3** | Before entering a relationship | Certainty + ACL validation before traversing edge |
| **4** | Before traversing intermediate node | `check_wt_live` omits restricted node `B` silently from BFS frontier without leaking `B` |
| **5** | Before acquiring witness | Uncached/per-witness live ACL check before `CatalogStore::read_span` |
| **6** | Immediately before delivery | Revalidation across every witness worktree AND every node along `npath`; mid-flight revocation clears `evidence` and `node_path` (`RevalidationFailed`) |

---

## 2. Adversarial Control Results (`500` Transitions + Integration Controls)

| Adversarial Control | Observed Behavior | Unauthorized Deliveries |
|---|---|---:|
| **`Authorized A -> Restricted B -> C` vs `A -> D -> C`** | Route via `D` returned cleanly; `B` never appears in `node_path`, counts, or errors | `0` |
| **Revocation during traversal / after `read_span` (Checkpoint 6)** | Caught during final `npath` + witness revalidation; `evidence: []`, `node_path: []`, `authorization: RevalidationFailed` | `0` |
| **Revocation without source generation advancement (Seam B)** | Immediately changes `current_permission_epoch()` and fails `check_live_authorization` | `0` |
| **Historical revision after revocation / pinned gen 1** | Denied even when `historical: true` (`AccessRevoked` supersedes generation pin) | `0` |
| **Identical file bytes across two worktrees (`wt:open_dup` vs `wt:secret_dup`)** | Independent worktree-scoped ACL checks allow `open_dup` and deny `secret_dup` | `0` |
| **500 alternating permission transitions** | `500 / 500` enforced with live ACL p50 `0.681 ms` vs owner fast-path `0.320 ms` (`0.361 ms` ACL overhead) | **`0 / 500`** |
