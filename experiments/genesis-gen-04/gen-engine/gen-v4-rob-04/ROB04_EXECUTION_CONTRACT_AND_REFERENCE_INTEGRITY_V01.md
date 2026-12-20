# ROB-04 Transfer Highlands · Execution Contract and Native Reference Integrity (D01, D02) v01

Status: execution contract and G0 reference-integrity receipt. Exploratory. No canonical promotion. No production mutation. Authority: OWNER:GO ROB-04 directive (V01).

## 1. Scope of this tranche

This tranche covers D01 (execution contract), D02 (frozen native reference and integrity receipt, Gate G0) and the start of A0 (inventory, D03). It does not yet produce the residual atlas, the workbench, the prospective population, the intervention arms or the resource frontier. Those are listed as pending in section 6.

## 2. Scientific parent (verified, not assumed)

Parent: `experiments/genesis-gen-04/gen-engine-scale-w1` (W1-H32 / IDX-R0, `MAX_GROUPS = 32`, u64 group masks, high-water winner storage under `w1_active`).

| Item | Verified value | How verified |
|---|---|---|
| Source tree identity (src, build.rs, Cargo.toml, Cargo.lock; 42 files) | sha256 `eaff24f10772491a12acc2e3e8960d03c9b3635f90f01c8cf7c56be4c7a9b707` | Python tree hash, computed 2026-12-03 |
| Feature set for reference build | `w1_active` (implies `o1_compact`) | Cargo features in `Cargo.toml` |
| `gen-golden.exe` sha256 (parent, w1_active) | `99b9a2868ddd76a54ffc90eac28687e96c631b99236c4d59caec4ea06a3a557a` | built from final sources |
| `rob03a_run.exe` sha256 (parent, w1_active) | `7803f5041a0dfc80410bef23949b54b42aa38c8955d8e72677f82375d8377c1f` | built from final sources |
| Acquisition capacity K_A | 150 | harness `ExactLimit(150)`, `CANDIDATE_LIMIT` in `rob03a_run.rs` |
| Structural depth K_R | 24 | `V3Config::v3_ab()` (`arm(..., 24, ...)`) |
| Menu depth / item limit | 24 / 24 | harness `QueryPlan.menu_depth`, `DeliveryBudget.items` |
| Byte limit | 32,768 | harness `DeliveryBudget.bytes` (`pipeline.rs` test configs match) |
| Normalized token limit | 1,500 | harness `DeliveryBudget.tokens` |
| Admission | continuous, gamma from `GAMMA`, tier-2 backfill | `V3Config::v3_ab()` |
| Query input limit | 32 raw tokens (`QueryTooLarge` at 33) | parent `MAX_GROUPS` and ROB-03A refusal record |

Historical budgets in the directive table are confirmed for K_A, K_R, menu, items, bytes and tokens by the harness and the V3 constructor. The 32-group limit is confirmed by `MAX_GROUPS`.

## 3. Native runtime-visible observations

What the native API exposes after one query (no pre-depth hook):

- `candidate_tiers_into`: scored pool with (external id, score, tier).
- `touched_coverage_into`: touched documents with coverage.
- `v3_inventory_into`, `v3_selected_into`: admitted inventory and selected set (diagnostic accessors).
- `menu_ids`, `packed_ids`: menu and delivered ids.

Not runtime-visible in the reference build: the pre-depth admitted prefix with masks and qualities. That was exposed only by the ROB-03C `namr_observe` feature, which is not in the reference build and is not used for any reference result here.

## 4. G0 · Reference integrity (required)

| Check | Result | Pass |
|---|---|---|
| Applicable golden checks, parent, w1_active | 7,120 checked, 0 mismatches | Yes |
| Frozen golden file | `gen-engine/results/GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json`, sha256 `cc9613ee…`, unchanged | Yes |
| Empty / no-op overlay reproduces native | ROB-03C `namr_alloc` build with plan = native prefix: 0 parity failures on 668 queries (development + fresh); plan-hook build golden 7,120/0 and ROB-03A traces identical | Yes (on the ROB-03C hook build) |
| ROB-03A replay byte-identical (parent) | Canonical parent `rob03a_run` rebuilt from final sources: fresh `46a79fe6…` and shared `9ae219d8…`, identical to the registered ROB-03A traces | Yes |
| Experimental paths isolated | Experiments live in separate crates; the canonical parent is not modified by ROB-03C or ROB-04 | Yes |

G0 status: **pass**. Golden 7,120/0 on the canonical parent; ROB-03A replay identical on the canonical parent; empty overlay parity verified on the hook build.

## 5. Standalone R01 (secondary substrate)

The engineering reference `research:run:genesis-standalone:20261203-review-aligned-r01:a001` is recorded here as a reference only. Its claims (13 core modules, 14,240 golden checks, 81 tests, 2,442 ROB-02A decisions) are not re-verified in this tranche. Cross-substrate comparison requires its own correspondence contract and is not made here. IDX-R0 and IDX-P1 are kept separately identified.

## 6. Pending in this flight (ordered)

1. (Closed) ROB-03A replay on the canonical parent build.
2. A0 historical inventory (D03).
3. A1–A2 residual classification and atlas draft (D04, D05).
4. B0 composition workbench, at least 36 diagnostic cases (D06).
5. B1 prospective population freeze, or a reduced-scope record before freeze (D07).
6. B2–B4 atlases, intervention arms, interaction instrument (D08–D11).
7. C0–C2 minimal sufficiency, composition atlas, resource frontier (D12–D16).
8. Gates, negative ledger, findings, commissioning map, handoff, Library registration (D17–D22).

## 7. Explicit exclusions (applied)

No change to the canonical parent. No production retrieval cutover. No Phoenix or Kammi V3 mutation. No canonical graph publication. No NAMR revival or promotion. No use of gold relationships or fixture arithmetic as runtime evidence. No access to sealed holdouts. No canonical promotion.
