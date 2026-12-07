# GENERATION-LIFECYCLE-REPORT · Atomic Lifecycle & Failure-Recovery Verification

**Campaign:** `discovery-virus-dv-rv-01-deterministic-rendezvous-v01`  
**Implementation:** [`src/generation/mod.rs`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/generation/mod.rs)

---

## 1. Atomic Lifecycle State Machine

`GenerationLifecycleManager` implements the six-stage lifecycle:

```text
Locate ──▶ Validate ──▶ Materialize ──▶ Verify ──▶ Activate
   │           │             │            │            │
   └───────────┴─────────────┴────────────┴────────────┴──▶ On Error:
       Active generation & retired_history remain UNCHANGED;
       actionable LifecycleError returned; failure logged to audit_log.

Retire / Restore:
  retire_active()    : moves active -> retired_history (active becomes None)
  restore_previous() : pops most recent retired -> active (pushes current active if any)
```

### Stage Responsibilities
1. **`Locate`:** Reads file or byte buffer, checks optional `expected_sha256` against full-file SHA-256, identifies `DV7CAP01` / `DVEKGEN1` / `DVRVGEN2` magic, and enforces optional `format_hint`.
2. **`Validate`:** Runs format-specific decoder (`Dv7CapsuleV1::from_bytes`, `DvEkGen1::from_bytes`, or `PortableRendezvousGenV2::from_dvrvgen2_bytes`) and full structural/numerical/disjointness validation. Resets `parity_verified_against_ref = None`.
3. **`Materialize`:** Constructs `OpenHashU64ToU32` tables (`map_base`, `map_rf3`, `map_rf1`) and executes a fail-closed bijective self-check asserting every key across all namespaces resolves back to its exact `fid`.
4. **`Verify`:** Executes runtime FIPS 180-4 SHA-256 self-check (`abc` test vector), finite zero-feature probe check, and optional `ReferenceParityVerifier` (`HashMapScalarRefVerifier` or external `REF0`/`REF1` verifier). Only a passing verifier can mint a `ParityVerificationReceipt` to populate `parity_verified_against_ref`.
5. **`Activate`:** Atomically swaps `self.active` to the new `Arc<MaterializedGeneration>` and pushes the prior active generation (if any) onto `retired_history`.
6. **`Retire / Restore`:** Supports explicit retirement and rollback to the prior retired generation without re-decoding from disk.

---

## 2. Verified Real Artifacts & Test Coverage

Unit tests in `src/abi/mod.rs` and `src/generation/mod.rs` verify:
- **Real `DV7CAP01` intake:** `DV7-FROZEN-GENERATION.dv7cap` (`877,512` bytes, SHA-256 `4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a`), `U_base = 15,343`, `L_RF3 = 10,465`, `L_RF1 = 9,315` (`35,123` total, `0` overlaps), `w_e = 25,808`, `w_t = 24,658`, `w_u = 24,658`, exact `-600` byte reconciliation against `878,112`, lossless byte-for-byte `to_bytes()` round-trip, and `HashMapScalarRefVerifier` zero-diff probe parity.
- **Real `DVEKGEN1` intake:** `frozen_gen_k3_v1.bin` (`552,717` bytes, SHA-256 `875f8916534eafac027e06913b4e0ab815d993f0b8fbd97190c40234f99d6277`), `15,343` keys, `f64` `w_u` and biases preserved, `BC3` preserved, anti-spoofing verified (`self_reported_parity_flag = Some(true)` leaves `parity_verified_against_ref = None` until verified by runtime verifier), and lossless round-trips via both `DVEKGEN1` and `DVRVGEN2`.
- **Atomic failure recovery (preserving active DV7 intact & runnable):** Tested across missing file, expected SHA mismatch, corrupted payload byte, corrupted trailer byte, 6 truncated lengths (`0, 4, 40, 135, 1024, len-1`), bad magic, unsupported `DVRVGEN2` version `99`, re-signed `NaN`/`Inf` in weights/calibration, re-signed out-of-range `tau_exist`, re-signed dimension mismatch, re-signed overlapping namespaces, and failing `Verify` hook. In every case, `active()` preserved identical `activated_seq`, `generation_sha256`, and bit-identical `score_probe` outputs, while recording failed attempts in `audit_log()`.
- **Retire / Restore:** Verified switching DV7 → EK01 → `restore_previous()` → DV7, plus empty-state error handling (`NoActiveGenerationToRetire`, `NoRetiredGenerationToRestore`).
