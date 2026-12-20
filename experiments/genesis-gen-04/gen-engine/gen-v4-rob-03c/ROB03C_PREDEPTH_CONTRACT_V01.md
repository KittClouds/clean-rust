# ROB-03C C0 Pre-Depth Observation Contract v01

Status: C0 reconnaissance and contract. Read-only. No canonical promotion. No change to native scoring, admission order, K_A, K_R, eligibility, packing, query rewriting, reserve-size sweeps, or C128 adoption.

Parent: `experiments/genesis-gen-04/gen-engine-scale-w1` (W1-H, `--features w1_active`, high-water winner storage, `MAX_GROUPS = 32`, u64 group masks). Canonical parent is unchanged by this flight.

Isolated experimental crate: `experiments/genesis-gen-04/gen-engine-scale-w1-namr` (byte-identical copy of the parent `src/`, `tests/`, `examples/`, `build.rs`, `Cargo.toml`, `Cargo.lock`, verified by `diff -r`). Not the C128 candidate. All C0 and later NAMR work happens in this crate.

## 1. Reconnaissance findings (direct source reads, `src/direct_runtime.rs`)

| Item | Location | Finding | Pre-depth available? |
|---|---|---|---|
| Query-group weights | `v3_wg` set at ~2485–2486 from `g_rnorm` (`acq_group_weights`) | Written before `v3_build_pool` is called (~2703). Per query, length `group_count`. | Yes |
| Winner state | `winners_kind` / `winners_qual` (historical) or `winners_ord` + `desc_kind` / `desc_qual` (`o1_compact`) | Acquisition traversal completes before `v3_build_pool`. | Yes |
| Admission tuples | `scratch.elig_cands: Vec<(score, doc, cov)>` built in `v3_build_pool` (~3252–3300) | All eligible docs of the query exist before the depth truncation. | Yes |
| Admitted prefix | `osel::select_exact_prefix(&mut elig_cands, k_a, continuous_cmp)` returns `admitted` | Admitted prefix P = min(E, K_A) is ordered; suffix unordered. | Yes |
| K_R truncation | `scratch.pool_cands.extend_from_slice(&elig_cands[..admitted]); pool_cands.truncate(v3.structural_depth)` (~3395–3399) | The depth cut. Everything in P beyond K_R is discarded here. | The truncation point is the observation point |
| Group masks | `v3_group_mask(scratch, di)` (~3515): for g in `0..v3_group_count`, bit g set iff `kind_at(base+g, g) != None`; quality `qual_at` | Derived on demand from winner state; not stored pre-depth. Callers at ~3631, 3670, 3772, 3813, 3950 (all scoring or explain paths). | Yes, by calling the same function on the admitted prefix |
| Positional decoding | `kind_at` / `qual_at` (~4683–4716): `dec_row(slot, g)` + descriptor index under `o1_compact` | O(1) per (doc, group). Cost per query for observation = |P| × gc decodes. | Yes, cost bounded by K_A × gc |
| Diagnostics | `d.truncated_by_ka`, `d.truncated_by_kr` (~3407–3408) | Counts only. | Yes |

Conclusions:
- All quantities needed for observation (query weights, admitted tuples with cov/score, group masks, qualities) exist before the K_R truncation.
- Masks are not stored pre-depth. Observation must call the existing `v3_group_mask`, so it is identical to what scoring would later see.
- MAX_GROUPS = 32 in this parent. Widths 33–128 are out of scope for the parent; ROB-03C instruments use widths within 32 groups, consistent with the parent.
- No new winner storage is needed.

## 2. Observation definition (C0 scope)

A read-only accessor, applied at the K_R truncation point, before `truncate`. It records, for each admitted candidate in P (not only the K_R-scored prefix):

- `ext_doc` (doc index), `admission_rank` (index in ordered P),
- `score` (admission score), `cov` (cov_weight clamped to 1.0), `tier` (tier1/tier2 decision as already stored),
- `mask` (u64, via `v3_group_mask`), `quals[g]` (via the same function),
- per-query: `v3_wg[..gc]`, `gc`, `k_a`, `k_r = structural_depth`, `admitted`, `eligible`.

Output type: `PreDepthRecord` vector in `DenseScratch`, cleared per query. Not retained beyond the query unless the harness asks.

Contract rules:
1. **Read-only.** The accessor takes `&DenseScratch`, writes only into a separate observation buffer, and never reorders `elig_cands`, `pool_cands`, or `doc_prerank`.
2. **Observation-off / on parity.** Ranking, scores, delivered set, menu and packing identical with observation enabled or disabled (checked per query).
3. **Empty-intervention exact.** Calling the accessor with no further action equals the parent output byte-for-byte (golden 7,120 digests and ROB-03A trace hashes).
4. **Feature gated.** Observation exists only under cargo feature `namr_observe`. Default and parent builds do not compile it.
5. **Cost reported.** Decode count |P| × gc per query, recorded in the resource ledger in C4.

## 3. Build identity

- Crate: `gen-engine-scale-w1-namr`, feature set `w1_active` (the parent set), optional `namr_observe`, and later `namr_alloc`.
- Build: `cargo build --release --features <set> --bin <name>` with `CARGO_TARGET_DIR` in the session scratchpad.
- Executable sha256 recorded for every run.

## 4. C0 integrity gate (planned checks)

| Check | Method | Pass criterion |
|---|---|---|
| G0.1 golden (w1_active) | `gen-golden verify` against `gen-engine/results/GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json` (sha256 `cc9613ee…`) on the namr build without observation | 7,120 checked, 0 mismatches |
| G0.2 golden with observation on | same, built with `namr_observe` | 7,120 checked, 0 mismatches |
| G0.3 observation on/off parity | `rob03a_run` (984 queries) with observation off and on | 0 record differences |
| G0.4 ROB-03A replay | `rob03a_run` fresh and shared | trace hashes equal the registered parent traces (fresh `46a79fe6…`, shared `9ae219d8…`) |
| G0.5 refusal | 33-raw-token refusal at the parent limit | `QueryTooLarge` as in parent |

Status of gates at the time of writing: G0.1 build in progress (see section 5). Other gates pending.

## 5. Status

- C0 reconnaissance: complete (section 1).
- Isolated crate: created at `experiments/genesis-gen-04/gen-engine-scale-w1-namr` (source identical to the parent, verified by `diff -r`).
- C0 integrity gate: pending the w1_active build of the isolated crate.
