# JEV-L1 Stage A: Narrowly Scoped Execution-Mode Amendment (v01)

**Date:** 2026-11-22  
**Status:** REQUEST FOR CHIEF EXECUTION-MODE APPROVAL — NO STAGE B OR HELD-OUT GRANT REQUESTED  
**Scientific Disposition:** `STAGE_A_NATIVE_FEASIBILITY_PASS`  
**Scope:** Strictly limited to synthetic Stage A v04 fixture execution (38 four-candidate synthetic vectors; zero real checkpoints, zero LFM weights, zero R3/development/held-out data).

---

## 1. Requested Chief Action

Accept the preserved native non-admin Windows Job-Object execution record (`attempt-02`, corroborated bit-for-bit by preserved `attempt-01`) as satisfying formal Stage A v04 synthetic engineering feasibility, and retire the blocked Hyper-V guest path (`JEV-L1-StageA-CPU-v1`, VM ID `1717aa92-b16f-4c77-ac12-2323c6d9702a`, stalled on Windows OOBE keyboard confirmation) **for synthetic Stage A only**, without commissioning a redundant rerun of the 38 synthetic fixture vectors.

This amendment does **not**:
- claim equivalence between native host execution and a Hyper-V VM security boundary;
- waive or relax isolation requirements for Stage B (development checkpoints / frozen LFM backbone) or held-out execution;
- authorize any Stage B or held-out population construction, feature extraction, checkpoint loading, or panel access;
- modify frozen protocol members `v01`, `v02`, `v03`, Stage A v04 sources, verifiers v01–v03, Kammi V2.5, or Kammi Library V1.

---

## 2. Explicit Control Delta (Honest Non-Equivalence Statement)

Native host execution under an unelevated worker account is **not equivalent** to a network-less Hyper-V guest VM. Specifically:

| Control | Original Hyper-V Plan | Actual Native Host Execution (`attempt-02`) | Delta / Risk Assessment for Synthetic Stage A |
|---|---|---|---|
| **Host outbound network firewall** | Zero guest vNICs | **`host_outbound_firewall_applied: false`** (non-admin token cannot create Windows Firewall rules) | **Explicitly un-enforced at OS level.** Mitigated for synthetic Stage A only by running the pinned offline staged runtime (`python -I -B`) over purely synthetic tensors with zero real model/data inputs and zero external calls. **Not acceptable as a precedent for real-data/sensitive stages without separate boundary review.** |
| **OS / kernel isolation** | Dedicated Gen-2 Hyper-V VM | Native host process under non-admin user `shuga` (`IsInRole(Administrator) == False`) | Not VM-isolated; process tree isolated via Win32 Job Object. |
| **CPU-only execution** | Zero VM GPU assignments | `torch 2.11.0+cpu` + `CUDA_VISIBLE_DEVICES=""` | **Enforced.** |
| **Process-tree termination** | VM stop/destroy | Win32 Job Object `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE` + explicit `TerminateJobObject`; `active_processes_at_exit: 0` (2 total processes spawned) | **Enforced.** |
| **CPU time ceiling** | 2 CPU hours (`7,200 s`) | Win32 Job Object `JOB_OBJECT_LIMIT_JOB_TIME` (`7,200 s`); measured **`4.6875 s`** (`4,078.12 ms` user + `609.38 ms` kernel; `4,811.82 ms` wall; 0.065% of cap) | **Enforced.** |
| **Memory ceiling** | 4 GiB static VM RAM | Win32 Job Object `JOB_OBJECT_LIMIT_JOB_MEMORY` (`4,294,967,296 B`); measured peak job **`696.09 MiB`** (`729,899,008 B`; 17.0% of cap) | **Enforced.** |
| **Scratch + output ceiling** | 1 GiB dedicated volume | Create-only destination verified post-run against `1,073,741,824 B`; measured **`23,333 B`** (`22.8 KiB`; 0.002% of cap; `0 B` temp scratch, `0 B` stderr) | **Verified.** |
| **Read-only staged inputs** | Read-only mount | All 9 staged v04 files + `OFFLINE-PAYLOAD.json` + `NATIVE-INTAKE.json` + all 3 verifier files SHA-256 verified **before and after** execution (`allUnchanged: true`) | **Verified (zero mutation).** |

---

## 3. Preserved Stage A Evidence & Cryptographic Bindings

### Bound Staged Inputs, Runner, & Verifiers

| Role | Path | SHA-256 |
|---|---|---|
| Protocol v01 | `C:\code land\clean-rust\docs\jev-l1-prospective-localization-v01.md` | `6da9f90cc3ce3fe3c5e417146592afd8906f72360c4704830471844dfed515da` |
| Protocol v02 | `C:\code land\clean-rust\docs\jev-l1-prospective-localization-v02-clarification.md` | `44475c77d83f12c00162be2a443d2281cadc82e0032c6130cd2a0f26dc32f16c` |
| Development request v03 | `C:\code land\clean-rust\docs\jev-l1-freeze-readiness-and-development-request-v03.md` | `99ed5b9e8369d986eefa576fc271b72a1c8b6b3305edd65f4879bc1a50e1d500` |
| Staged v04 source intake | `C:\phoenix-data\jev-l1-stage-a-runtime-staging-v01\offline-fixture-source-v04\OFFLINE-SOURCE-INTAKE.json` | `0ba9d0c0b4fcfea5c7e51f6cb5a80f54296d71f1b7532634528803fd961e62e2` |
| Staged v04 manifest | `C:\phoenix-data\jev-l1-stage-a-runtime-staging-v01\offline-fixture-source-v04\experiments\jev-l1-stage-a-source-v04\manifest.json` | `aa99c2c83b7fafac3809a0858ce3e06da197d6bdf2c0b5e854e6670a965755c7` |
| Offline runtime payload (15,632 files) | `C:\phoenix-data\jev-l1-stage-a-runtime-staging-v01\offline-runtime-candidate-v01\OFFLINE-PAYLOAD.json` | `dc7f99e75b000c10d5f6ecdc35f043db1125fe3d3224b785033038aea8389135` |
| Staged Python 3.13.15 executable | `C:\phoenix-data\jev-l1-stage-a-runtime-staging-v01\offline-runtime-candidate-v01\python\python.exe` | `85b71d8c6ec1905935f74be0c9869aae198d00e98f39df699ec66f9c5a84cecd` |
| Native supplement intake (`msvcp140.dll`) | `C:\phoenix-data\jev-l1-stage-a-runtime-staging-v01\native-runtime-supplement-v01\NATIVE-INTAKE.json` | `ba302007dbdc2a613b5d3d74928d4cf67f07fe942908a299a6f393d46811a808` |
| Signed `msvcp140.dll` | `C:\phoenix-data\jev-l1-stage-a-runtime-staging-v01\native-runtime-supplement-v01\msvcp140.dll` | `28856ef7d5c4426a4a873237d52dc008b305be7c344f070cdd4c9e9b2dd490b1` |
| Native Job Object runner | `C:\code land\clean-rust\experiments\jev-l1-stage-a-executor-v01\Run-StageANativeFixture-v01.ps1` | `48ce25bb1a244a230bcae23ac25a79bcbb68f2453b7b0c06d30418260ed50495` |
| Verifier v01 | `C:\code land\clean-rust\experiments\jev-l1-stage-a-executor-v01\verify_fixture_result.py` | `be836ac7b4b83d5dca083953d79d0723080253f05ce85032a2b22bd576551286` |
| Verifier v02 | `C:\code land\clean-rust\experiments\jev-l1-stage-a-executor-v01\verify_fixture_result_v02.py` | `d96deecdbd44656caf56bbeefd3c3e0a9eca81bb3203e82de33e74c086188f43` |
| Verifier v03 | `C:\code land\clean-rust\experiments\jev-l1-stage-a-executor-v01\verify_fixture_result_v03.py` | `71d92e5d9e66d19060c808c7112a3d70e2e2fe4b32708bf46d5695c544707f4b` |

### Preserved Create-Only Outputs

| Artifact | Path | SHA-256 | Notes |
|---|---|---|---|
| **Authoritative fixture result (`attempt-02`)** | `D:\codex-runs\jev-l1-stage-a-native-v01\attempt-02\fixture-results.json` | `c7dd7525c4326865ca76ca4fbf6138e8075524d3154fa59a0c497cbfe19b86ad` | 38 vectors, 7/7 PASS groups, 23/23 residuals, verifier v03 exit `0` |
| **Authoritative execution & verification record (`attempt-02`)** | `D:\codex-runs\jev-l1-stage-a-native-v01\logs-attempt-02\resource-and-exit-record.json` | `d39c17343a7cc70fdd2e2e6671345da2cf0643759cf5a54d1bd7577f9f0f95bd` | Resource telemetry, pre/post hash checks, verifier v03 summary |
| Preserved `attempt-01` fixture result | `D:\codex-runs\jev-l1-stage-a-native-v01\attempt-01\fixture-results.json` | `c7dd7525c4326865ca76ca4fbf6138e8075524d3154fa59a0c497cbfe19b86ad` | Preserved untouched after postprocessing `.Sum` StrictMode bug on empty temp dir; **bit-exact identical SHA-256** to `attempt-02` |

### Key Verified Measurements (`attempt-02`)
- **Vectors:** `38` (`matrix: 28`, `independent-parity: 4`, `original-head-parity: 4`, `candidate-permutation: 2`), consuming `38` of v02's `4,096` fixture vector allowance (`4,058` remaining).
- **Independent Verifier v03:** Exit code `0` (`531.88 ms`, `stderr: ""`), validating `38` vectors, `7` check groups, `23` reported residuals, and recomputed contrast identity residual `6.8918e-8` (vs. `4e-5` tolerance).
- **Parity & Guards:** Functional parity (`0.0`), original `CompatibilityHead` parity (`0.0`), candidate permutation (`0.0`), zero mask (`0.0`), affine midpoints (`1.49e-8`–`1.86e-8`), native/full masks (`2.98e-8`–`5.96e-8`), PCA residuals (`4.44e-18`–`1.55e-15`), donor permutation `[0,2,1,3]` rejected (`true`), exact order-statistic interval `ordered_interval = [49, 78, 49]` with coverage `0.98991` (≥ 0.9875) and narrower coverage `0.98333` (< 0.9875), direction gates (`positive_gate: true`, `wrong_direction_gate: false`).

---

## 4. Carried-Forward Partition Clarification (Resolving v03 Wording Slip)

Per Chief's freeze review (`jev-l1-chief-freeze-review-20261112.md`), this record explicitly resolves the typo in v03's budget paragraph ("first 128 held-out") in favor of the normative v01 split:
- **Development cohort:** First **64** hash-sorted R3 balanced histories (`SHA256("JEV-L1-split-v01|" + canonical_decimal_seed)` ascending, tie-break by seed).
- **Held-out cohort:** Remaining **128** histories — strictly preserved and untouched until separately qualified and authorized.
- **Excluded R3 evaluation panel:** All **192** sealed R3 evaluation histories/panel rows are excluded as L1 population inputs.
