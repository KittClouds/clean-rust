# ROB-03C C0 Integrity Gate Results v01

Status: C0 gate run complete. Scope: pre-depth observation accessor only. No canonical promotion. No change to native scoring, admission, K_A, K_R, eligibility, packing, or C128 adoption. Contract: `ROB03C_PREDEPTH_CONTRACT_V01.md`.

## 1. What was built

Isolated crate `experiments/genesis-gen-04/gen-engine-scale-w1-namr` (copy of the W1-H parent). Changes versus the parent, as a feature-gated patch (`analysis/ROB03C_NAMR_CRATE_DIFF_VS_PARENT_V01.patch`):

- `Cargo.toml`: new feature `namr_observe = []`.
- `src/direct_runtime.rs`: `PreDepthRecord` struct; `predepth` buffer on `DenseScratch`; `namr_observe_predepth()` called once per query immediately before the K_R truncation; accessors `namr_predepth()` and `namr_group_weights()`. All cfg-gated on `namr_observe`.
- `src/pipeline.rs`: `QueryWorkspace` wrappers for the same accessors (cfg-gated).
- `src/bin/namr_probe.rs`: C0 non-vacuity probe (new bin; not part of retrieval).

The observation only reads `elig_cands[..admitted]` and calls the existing `v3_group_mask`. It writes only `scratch.predepth`.

## 2. Build identities (sha256)

| Binary | Features | sha256 |
|---|---|---|
| gen-golden (off) | `w1_active` | `78d339c02077a878c74fd14b8262f18b0c44457a9e945c9795d6a8e11da01539` |
| rob03a_run (off) | `w1_active` | `ed0e7fc59b67829e8d57ce00f6bf8b6c19864a9724ff22ac59da3ca0cb81f3c7` |
| gen-golden (observe on) | `w1_active namr_observe` | `f24c737a30b2ade4683aa5e5c1e021a438242e190784a3948dcd18a8e2e0198d` |
| rob03a_run (observe on) | `w1_active namr_observe` | `85e941d1ddc93511fcd23952f5bf8448b58a9dd9040019e5783a23c4e22eec17` |
| namr_probe (observe on) | `w1_active namr_observe` | recorded in `receipts/ROB03C_C0_ARTIFACT_HASHES_V01.txt` |

Note: the first off build (before the observe feature was added) was superseded by the off rebuild above from final sources. Both gave identical golden and trace results.

## 3. Gate results

| Gate | Check | Result | Pass |
|---|---|---|---|
| G0.1 | golden, off build | 7,120 checked, 0 mismatches | Yes |
| G0.2 | golden, observe-on build | 7,120 checked, 0 mismatches | Yes |
| G0.3 | observe on vs off, 984 ROB-03A queries, fresh and shared | off and on traces identical (fresh `46a79fe6…`, shared `9ae219d8…`); 0 internal parity mismatches in both arms | Yes |
| G0.4 | ROB-03A replay vs registered traces | Byte-identical to `gen-v4-rob-03a/raw/native_{fresh,shared}_v02.json` (fresh `46a79fe6…`, shared `9ae219d8…`) | Yes |
| G0.5 | refusals | Same three refusals as registered: `bnd:raw00:orig` (empty), `bnd:raw33:orig`, `bnd:raw33oov:orig` (33 raw tokens, parent limit 32) | Yes |
| G0.6 | non-vacuity of observation | 984 queries run, 981 accepted; 310 accepted queries with admitted > K_R = 24; 18,481 admitted candidates at rank ≥ 24 observed; 969 accepted queries with a non-empty mask | Yes |

Non-vacuity detail: `raw/ROB03C_C0_PROBE_OBSERVE_ON_V01.json`. Observed admitted sizes reach 150 (= K_A).

## 4. Caveats

- G0.6 shows the observation runs and captures pre-depth candidates. It does not yet check that observation records agree with the scored set ordering. That is a C2/C3 check.
- Build for the final sources was run; the unit test suite (`cargo test`) was not re-run in C0.
- Decode cost for observation was not measured (contract section 2 rule 5 defers it to C4's resource ledger).

## 5. Verdict

C0 integrity gate passed on the isolated crate. Proceed to C1 only with the controlled and natural instrument definitions below, once written.
