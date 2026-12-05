# ROB-04R · Geometry of Delivery · Bounded Factorial Rescue · Experimental Contract V01

Authority: `[OWNER]:[GO] · ROB-04R · EXECUTION AUTHORIZED` (OWNER_GO__ROB04R_GEOMETRY_OF_DELIVERY__BOUNDED_FACTORIAL_RESCUE__384_INVOCATIONS__FROZEN_PARENT__OPERATIONAL_AUTONOMY).

Status: developmental. Not independent confirmation. Not intervention qualification. Stage 7 deferred. No semantic claim.

## 1. Frozen scientific parent

- Parent crate: `genesis-gen-04/gen-engine-scale-w1`, unmodified. Verified against the POST_BUILD source manifest recorded by RG01 (42 of 42 files match). Check: `analysis/reference_integrity.json`, `parent_source_manifest`.
- Reference: `ROB04-NATIVE-W1H32-R0-RG01`. Native binding unchanged: `GenEngine::build_v3(passages, true, V3Config::v3_ab())`, `AcqV01Config::gen_acq_v02()` (via the parent), `CandidatePoolPolicy::ExactLimit(150)`, menu depth 24, structural depth 24, delivery items 24, delivery bytes 32,768, feature `w1_active`, IDX-R0 `NestedIdx`, raw query-token boundary 32, continuous admission gamma 0.25, multi-field enabled.

## 2. Isolated harness

- Crate: `rescue-r04/` (package `rescue_r04`). Copied from the RG01 census harness. Its only functional changes are: (a) the delivery token budget is a run argument; (b) the packet window size is a builder argument. Stage observation is on for all arms, as in RG01 Pass C.
- Dependency lock: `rescue-r04/Cargo.lock` (sha256 recorded in the receipt). It differs from the RG01 census lock only by the new root package entry; third-party package versions are compared in `outputs/ROB04R_EXECUTION_RECEIPT_V01.json`.
- Executables: `target/release/rescue_run.exe`, `target/release/rescue_packet.exe` (sha256 in receipt).

## 3. Population (frozen, reused, unchanged)

- 12 development source roots; 48 information needs (36 with located evidence, 12 with none); 96 formulations; 39 designated evidence quotes; 78 quote × formulation evaluations.
- Source bytes, query formulations and evidence obligations are read from the RG01 frozen inputs. No audit roots, reserve roots or protected material are read.

## 4. Geometry and packets

- Window geometry is fixed-token windows with zero overlap, stride equal to window size, and a retained remainder window. Byte coordinates partition the source exactly. The tokenizer is verified token-by-token against `gen_engine::pack_eval::tokenize_qps_exact`.
- `G*0` uses the frozen RG01 V02 packet (256-token windows; 430 windows). The packet was rebuilt with the new builder and is byte-identical to the frozen packet (sha256 in receipt).
- `G*1` uses a new 128-token packet (`packets/w128/`; 857 windows; zero oversize windows; reconstruction and coverage checks pass). Its manifest records `FROZEN`, with no problems.

## 5. Arms

| Arm | Window (tokens) | Stride | Delivery token budget | Invocations |
|---|---:|---:|---:|---:|
| G00 | 256 | 256 | 1500 | 96 |
| G01 | 256 | 256 | 1536 | 96 |
| G10 | 128 | 128 | 1500 | 96 |
| G11 | 128 | 128 | 1536 | 96 |

Total developmental invocations: 384 (within the 384 envelope). Each arm ran once, with no retry or rerun. Synthetic smoke validation was not run as a separate step; reference-integrity checks on G00 cover the same runtime path.

## 6. Interpretation boundary

- G01 and G11 change the delivery token budget. The packer's normalised cost term `tokens/1500` is computed against the 1,500 constant, so the budget change may alter both capacity and the normalised cost objective. G01 and G11 are therefore not pure capacity interventions. Displacement analysis (`outputs/diagnostics.json`) reports how the delivered set changed.
- Window geometry changes document frequency, term coverage, eligibility, structural scoring, candidate competition and evidence boundaries. These are measured, not assumed.

## 7. Reference-integrity conditions (pre-declared)

1. Parent source files match the RG01 POST_BUILD manifest.
2. The rebuilt 256-token packet is byte-identical to the frozen RG01 packet.
3. G00 reproduces the frozen RG01 Pass A, Pass B and Pass C delivery identities (qid, refusal, menu, delivered) on all 96 queries.
4. G00 reproduces the frozen RG01 Pass C stage fields (touched, scored, inventory, selected, menu, delivered) on all 96 queries.
5. Upstream fields (touched, scored, inventory, selected, menu) of G01 equal those of G00, and of G11 equal those of G10.

If any of these failed, the expedition would have stopped and preserved the failure. All five passed (`analysis/reference_integrity.json`, `all_checks_ok: true`).

## 8. Primary mechanical evaluation

For every arm, each of the 78 quote × formulation evaluations is remapped to its exact covering windows in that arm's geometry. Outcomes are: fully delivered (all covering windows delivered), partially delivered, entirely missing. First observable missing boundary follows the RG01 stage order (touched ⊇ inventory ⊇ scored = selected = menu ⊇ delivered). Denominators: 78 evaluations, 39 quotes, 36 needs with evidence, 12 needs without designated evidence (kept in the workload; not classified as successes or failures).

## 9. Paired analysis

Each candidate arm is compared with G00 on the same 78 evaluation keys: historical losses recovered, historical successes lost, gross gains and losses, net mechanical benefit, root and formulation distributions, cross-window completeness, and changes in eligibility, structural selection and delivery losses.

## 10. Oracle

Offline only. Uses designated coordinates and the arm's own frozen menu and inventory. Reports individual quote feasibility, joint feasibility of each need × formulation query (union of covering windows), native achieved delivery and the oracle opportunity. No oracle result is a feasible native policy.

## 11. Preserved boundaries

No B1 audit. No V04. No NAMR revival. No protected evaluation. No production change. No scientific-parent mutation. No genesis-core promotion. No further optimisation flight. G1, G2 and G3 remain unpassed. No Stage 7 claim.

## 12. Library route

Local V03 CLI only (`kammi library register --manifest`). The legacy Worker route is not used. Registration is proposed authority, metadata-only retention, AI-only review. Failures would be preserved, not retried automatically.
