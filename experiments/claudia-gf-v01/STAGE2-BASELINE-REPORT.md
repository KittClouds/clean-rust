# STAGE2-BASELINE-REPORT · CLAUDIA-GF (`gf_curriculum_v01`)

> **Generated (UTC):** `2026-12-01T12:50:15.843269+00:00`  
> **Device:** `cuda` (`NVIDIA GeForce RTX 3080`), `batch_size=32`, `train_steps=4000`, `subset_steps=250`  
> **Curriculum Manifest:** `D:\codex-runs\claudia-gf-v01\cache\gf_curriculum_v01\manifest.json` (`sha256: cba259a30dede1cc22d4354420b5ca83615ed93e1a534fee71e344cb3a1a799a`)

## 1. Materialized `gf_curriculum_v01` Splits & `test_curriculum.py`

| Split | Families | Roots | Entities | Bytes | SHA-256 |
|---|---:|---:|---|---:|---|
| `TRAIN` | 4096 | 8192 | 8..16 | 25,751,090 | `ab529bba87514805094f0daea9f039aab4e1049386b73b1918b654f7a0665ca0` |
| `DEV_IN` | 512 | 1024 | 8..16 | 3,225,781 | `187ffafafa3264d30eee3f79acaa449bcb6f6827b0ade609d668733d417a40dc` |
| `DEV_EXTRAP_DEPTH` | 128 | 256 | 11..16 | 699,311 | `82d9e1666ed0664d31698ad8512c879be2690e4bb38c92d7a766c65a4b855a24` |
| `DEV_EXTRAP_SIZE` | 128 | 256 | 24..48 | 786,445 | `55ccbe0ee6f6dbd8302287045e9585984de399b27aae9a7f3d7202980bd00b0b` |

- **Test 1 (`oracle_agreement`):** `9,728` roots, `175,013` clauses, `90,452` queries, `52,278` permissions -> `0` mismatches (`100.00%`).
- **Test 2 (`collision_diagnostic`):** `9,728` unique canonical signatures, `0` conflicts, `0` TRAIN/DEV_IN canonical overlap.
- **Test 3 (`input_target_isolation`):** `391` sampled roots + raw `tokenize_root` -> `0` input tensor byte diffs under target mutation.
- **Test 4 (`coverage_and_invariants`):** Dense `B1` 8 cells x 7 preds, `B2` minimal pairs + DEV role-filler pair disjointness, `B3` exact depths `1..6`, `B4` paired `changed`/`unaffected` + cross-binding, `make_ids` orthonormal to `1e-4` up to `MAX_ENT=64`.

## 2. Headline Disaggregated Results (No Composite Score)

### 2.1 Overall Split Metrics (`DEV_IN`, `DEV_EXTRAP_DEPTH`, `DEV_EXTRAP_SIZE`)

| Model | Params | Split | `fq_acc` | `clause_acc` | `cand_exact` | `legality_acc` | `perm_acc` | `root_exact_all` | `fq_unk_f1` | `q_conf_f1` |
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `OracleRef` | 0 | `TRAIN_val` | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 |
| `OracleRef` | 0 | `DEV_IN` | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 |
| `OracleRef` | 0 | `DEV_EXTRAP_DEPTH` | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | n/a |
| `OracleRef` | 0 | `DEV_EXTRAP_SIZE` | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | n/a |
| `TypedMLP` | 457,105 | `TRAIN_val` | 0.7122 | 0.8885 | 0.6652 | 0.8075 | 0.7905 | 0.0801 | 0.6870 | 0.2146 |
| `TypedMLP` | 457,105 | `DEV_IN` | 0.7130 | 0.8940 | 0.6750 | 0.8136 | 0.8000 | 0.0693 | 0.6854 | 0.2353 |
| `TypedMLP` | 457,105 | `DEV_EXTRAP_DEPTH` | 0.7712 | 0.8060 | 0.5643 | 0.5643 | 0.7661 | 0.2109 | 0.3253 | n/a |
| `TypedMLP` | 457,105 | `DEV_EXTRAP_SIZE` | 0.7089 | 0.9187 | 0.7753 | 0.7932 | 0.8720 | 0.1445 | 0.6144 | n/a |
| `RulerBaseline` | 293,265 | `TRAIN_val` | 0.9688 | 0.9054 | 0.7060 | 0.8354 | 0.7946 | 0.1626 | 0.9557 | 0.9640 |
| `RulerBaseline` | 293,265 | `DEV_IN` | 0.9719 | 0.9078 | 0.7121 | 0.8409 | 0.8004 | 0.1729 | 0.9586 | 0.9602 |
| `RulerBaseline` | 293,265 | `DEV_EXTRAP_DEPTH` | 0.7939 | 0.8828 | 0.7368 | 0.7368 | 0.7310 | 0.2695 | 0.4163 | n/a |
| `RulerBaseline` | 293,265 | `DEV_EXTRAP_SIZE` | 0.8964 | 0.9453 | 0.8497 | 0.8735 | 0.8690 | 0.3867 | 0.8475 | n/a |

### 2.2 `B1_COMPLETENESS` (`DEV_IN` `fq_acc` across all 8 Completeness x Presence Cells)

| Cell | `OracleRef` | `TypedMLP` | `RulerBaseline` |
|---|---:|---:|---:|
| `COMPLETE_ABSENT` | 1.0000 | 0.9355 | 0.9883 |
| `COMPLETE_CONFLICTING` | 1.0000 | 0.5365 | 0.9818 |
| `COMPLETE_NEGATED` | 1.0000 | 0.7168 | 1.0000 |
| `COMPLETE_PRESENT` | 1.0000 | 0.4125 | 0.9859 |
| `INCOMPLETE_ABSENT` | 1.0000 | 0.8086 | 0.9434 |
| `INCOMPLETE_CONFLICTING` | 1.0000 | 0.7005 | 0.9896 |
| `INCOMPLETE_NEGATED` | 1.0000 | 0.8555 | 0.9961 |
| `INCOMPLETE_PRESENT` | 1.0000 | 0.6922 | 0.9922 |

### 2.3 `B2_ROLE_BINDING` (`DEV_IN` across Swap / Interference Types)

| Swap Type | `OracleRef` (`fq`/`cand`) | `TypedMLP` (`fq`/`cand`) | `RulerBaseline` (`fq`/`cand`) |
|---|---|---|---|
| `in_domain` | 1.0000 / 1.0000 | 0.3828 / 0.3203 | 0.9961 / 0.4688 |
| `multi_rel_same_pair` | 1.0000 / 1.0000 | 0.9422 / 0.9414 | 1.0000 / 0.9102 |
| `original` | 1.0000 / 1.0000 | 0.5352 / 0.5645 | 0.9902 / 0.6973 |
| `repeated_entity` | 1.0000 / 1.0000 | 0.8984 / 0.7422 | 0.9922 / 0.9180 |
| `undeclared_slot` | 1.0000 / 1.0000 | 0.2930 / 0.3789 | 0.9492 / 0.4805 |

### 2.4 `B3_DEPTH` (`fq_target` by Exact Minimal Hop Depth `1..6`)

| Split & Depth | `OracleRef` | `TypedMLP` | `RulerBaseline` |
|---|---:|---:|---:|
| `DEV_IN:d=1` | 1.0000 | 0.5469 | 0.8594 |
| `DEV_IN:d=2` | 1.0000 | 0.5938 | 0.7188 |
| `DEV_IN:d=3` | 1.0000 | 0.4844 | 0.7969 |
| `DEV_IN:d=4` | 1.0000 | 0.4375 | 0.5938 |
| `DEV_EXTRAP_DEPTH:d=5` | 1.0000 | 0.4453 | 0.6562 |
| `DEV_EXTRAP_DEPTH:d=6` | 1.0000 | 0.3594 | 0.6016 |
| `DEV_EXTRAP_SIZE:d=1` | 1.0000 | 0.4062 | 0.8125 |
| `DEV_EXTRAP_SIZE:d=2` | 1.0000 | 0.3125 | 0.7812 |
| `DEV_EXTRAP_SIZE:d=3` | 1.0000 | 0.3438 | 0.5625 |
| `DEV_EXTRAP_SIZE:d=4` | 1.0000 | 0.3125 | 0.5312 |
| `DEV_EXTRAP_SIZE:d=5` | 1.0000 | 0.3125 | 0.6562 |
| `DEV_EXTRAP_SIZE:d=6` | 1.0000 | 0.3125 | 0.5312 |

### 2.5 `B4_REVISION` (`DEV_IN` & `DEV_EXTRAP_SIZE` Flip Recovery, Preservation, Cross-Binding Interference)

| Model | Split | `pair_exact` | `fq_flip_rec` | `fq_unaff_pres` | `fq_xb_interf` | `clause_flip_rec` | `clause_unaff_pres` | `perm_flip_rec` | `perm_unaff_pres` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `OracleRef` | `DEV_IN` | 1.0000 | 1.0000 | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 |
| `OracleRef` | `DEV_EXTRAP_SIZE` | 1.0000 | 1.0000 | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 |
| `TypedMLP` | `DEV_IN` | 0.0000 | 0.6159 | 0.5648 | 0.4531 | 0.6458 | 0.9643 | 0.1875 | 0.9688 |
| `TypedMLP` | `DEV_EXTRAP_SIZE` | 0.0000 | 0.6176 | 0.5455 | 0.4583 | 0.5833 | 0.9603 | 0.2083 | 0.9800 |
| `RulerBaseline` | `DEV_IN` | 0.2109 | 0.7609 | 0.9772 | 0.0000 | 0.6042 | 0.9798 | 0.1875 | 0.9688 |
| `RulerBaseline` | `DEV_EXTRAP_SIZE` | 0.2500 | 0.7941 | 0.9720 | 0.0000 | 0.6250 | 0.9794 | 0.1667 | 0.9800 |

## 3. Resource Telemetry, Invariances & Small-Subset (`n=128`) Fit

| Model | `sub128 fq` | `sub128 clause` | Train (s) | Peak VRAM (MB) | Peak RSS (MB) | `DEV_IN` CPU (ms/root, us/q) | `DEV_IN` GPU (ms/root, us/q) | Invariances |
|---|---:|---:|---:|---:|---:|---|---|---|
| `OracleRef` | n/a | n/a | 0.0 | 0.0 | n/a | 0.796 ms, 49.7 us | n/a | `PASS` (0.0 diff) |
| `TypedMLP` | 0.5385 | 0.7859 | 131.3 | 51.8 | 1506.5 | 0.422 ms, 26.3 us | 0.421 ms, 26.3 us | `PASS` (ent=0.0e+00) |
| `RulerBaseline` | 0.6121 | 0.7930 | 134.2 | 55.7 | 1545.6 | 0.449 ms, 28.0 us | 0.518 ms, 32.4 us | `PASS` (ent=0.0e+00) |
