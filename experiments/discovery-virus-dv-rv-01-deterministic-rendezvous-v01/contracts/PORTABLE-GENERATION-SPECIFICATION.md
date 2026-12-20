# PORTABLE-GENERATION-SPECIFICATION · `DVRVGEN2` & Lossless Adapter Contract

**Contract ID:** `dv-rv-01.portable-generation-specification/v2`  
**Implementation:** [`src/abi/mod.rs`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-rv-01-deterministic-rendezvous-v01/src/abi/mod.rs)

---

## 1. Design Objectives

`PortableRendezvousGenV2` (`DVRVGEN2`) provides a single lossless, versioned, fail-closed generation ABI capable of:
1. Intaking **`DV7CAP01`** (`Dv7CapsuleV1`) with zero loss of 3-namespace geometry (`U_base`, `L_RF3`, `L_RF1`), `f32` weights, `f64` calibration/thresholds, `BC1`, `U4`, and `tau_defer`.
2. Intaking **`DVEKGEN1`** (`DvEkGen1`) with zero loss of native `fid` ordering, `f64` `w_u` and biases, full `CalibratedPolicy` group thresholds/counts, and `BC3` (`PairwiseBoundaryCompat`).
3. Serializing and deserializing native **`DVRVGEN2`** payloads with strict bounds checking, finite-float validation, namespace disjointness checks, and cryptographic SHA-256 trailers.
4. Preventing **verification spoofing**: self-reported header booleans (such as `DVEKGEN1.parity_verified`) are stored strictly as untrusted provenance (`self_reported_parity_flag: Option<bool>`) and can **never** set `parity_verified_against_ref`.

---

## 2. Anti-Spoofing Verification Binding

`PortableRendezvousGenV2.parity_verified_against_ref: Option<String>` obeys two invariants enforced at compile time and runtime:
1. **Unverified on Intake:** `from_dv7_capsule`, `from_ek01_gen`, and `from_dvrvgen2_bytes` unconditionally initialize `parity_verified_against_ref = None`. `DVRVGEN2` intentionally omits any serialized `parity_verified` boolean from its wire format.
2. **Sealed Receipt Gate:** Only `mark_parity_verified(&mut self, receipt: &ParityVerificationReceipt)` can populate `parity_verified_against_ref`. `ParityVerificationReceipt` has a private `_sealed: ()` field and can only be minted via `ParityVerificationReceipt::issue_if_exact(...)` after an actual `ReferenceParityVerifier` passes with `decision_diffs == 0`, `probe_count > 0`, and `max_{q,u,r}_diff <= tolerance`, and `receipt.generation_sha256 == self.generation_sha256`.

---

## 3. Fail-Closed Binary Validation Rules (`Dv7CapsuleV1`, `DvEkGen1`, `DVRVGEN2`)

Every decoder enforces the following ordered checks before returning `Ok(...)`:
1. **Minimum length & Magic:** Verify buffer satisfies minimum header + trailer size and exact 8-byte magic (`DV7CAP01`, `DVEKGEN1`, or `DVRVGEN2`).
2. **Cryptographic SHA-256 Trailer:** Compute FIPS 180-4 SHA-256 over `bytes[..len - trailer_len]` and compare in full against the trailer (`32` raw bytes for `DV7CAP01`/`DVRVGEN2`; `64` lowercase ASCII hex bytes for `DVEKGEN1`).
3. **Checked Allocation & Exact Body Bounds:** Compute expected payload byte length using checked arithmetic (`checked_add`, `checked_mul`) **before** allocating `Vec` capacities, preventing OOM/panic on adversarial headers; verify cursor reaches `body.len()` with zero trailing unparsed bytes.
4. **Version & Feature ABI:** Reject unknown `format_version`, `feature_abi_version`, `origin_pipeline`, `w_u_precision`, or `boundary` discriminants.
5. **Dimension Invariants:**
   - `base_keys` non-empty.
   - `w_e.len() == base_keys.len() + (if cfg.adm_rf3 { rf3_keys.len() } else { 0 })`.
   - `w_t.len() == base_keys.len() + (if cfg.typ_rf1 { rf1_keys.len() } else { 0 })`.
   - `w_u.len() == base_keys.len() + (if cfg.onto_rf1 { rf1_keys.len() } else { 0 })`.
6. **Key Uniqueness & Disjointness:**
   - For sorted universes (`DV7CAP01` and sorted `DVRVGEN2`), enforce strict monotonic ordering `keys[i] > keys[i - 1]` and `O(N)` two-pointer disjointness across `(U_base, L_RF3)`, `(U_base, L_RF1)`, and `(L_RF3, L_RF1)`.
   - For unsorted `DVEKGEN1` (`keys_sorted == false`), preserve native `fid` order while enforcing full uniqueness via `BTreeSet`.
7. **Numerical Finiteness & Threshold Range:** Enforce `.is_finite()` on every weight, bias, calibration parameter, and boundary parameter, and enforce `[0.0, 1.0]` bounds on `tau_exist`, `tau_u`, and `tau_defer`.
