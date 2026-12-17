# `AE_CAPSULE_V1` Reconciled Wire ABI & HMAC Domain Specification

This document reconciles `AE-01`'s `contracts/AE-CAPSULE-V1-ABI.md` and `contracts/INFORMATION-AUTHORITY-CONTRACT.md` against the authoritative Rust (`src/capsule.rs`) and Python (`python/ae01/capsule_io.py`) implementations without modifying the historical `AE-01` artifacts.

## 1. Exact Binary Wire Layout (Canonical Little-Endian)

1. **Fixed Header (`120` bytes total):**
   - Bytes `[0..8]`: `magic` (`[u8; 8]` = `b"AECAPV01"`)
   - Bytes `[8..12]`: `format_version` (`u32` = `1`)
   - Bytes `[12..36]`: `6 x u32` string lengths (`capability_id_len`, `parent_gen_len`, `schema_id_len`, `exec_op_len`, `upd_op_len`, `manifest_id_len`), each strictly `<= 256`
   - Bytes `[36..40]`: `verification_scope` (`u32` = `0` (`RESEARCH_HOLD`))
   - Bytes `[40..48]`: `exec_sec_len` (`u64` <= `64 MiB`)
   - Bytes `[48..56]`: `dev_sec_len` (`u64` <= `64 MiB`)
   - Bytes `[56..64]`: `auth_sec_len` (`u64` <= `1 MiB`)
   - Bytes `[64..72]`: `header_pad_reserved` (`u64` = `0`, fail-closed if non-zero)
   - Bytes `[72..120]`: **`header_ext_reserved` (`[u8; 48]` = all zero `0x00`)** — enforced fail-closed by both `src/capsule.rs:310` and `capsule_io.py:297`; omitted in `AE-01`'s original markdown table (`72` bytes listed vs `120` bytes total).
2. **Header String Table:** UTF-8 concatenation `capability_id || parent_gen || schema_id || exec_op || upd_op || manifest_id`.
3. **Sections:** Canonical JSON UTF-8 bytes for `EXECUTION || DEVELOPMENT || AUTHORITY`.
4. **Integrity Trailer (`64` bytes at `[total_len - 64 .. total_len]`):**
   - `body = bytes[0 .. total_len - 64]`
   - `payload_sha256 = SHA-256(body)` (`32` bytes at `[total_len - 64 .. total_len - 32]`)
   - **`trusted_hmac_sha256 = HMAC-SHA256(key = manifest_hmac_key, msg = payload_sha256)`** (`32` bytes at `[total_len - 32 .. total_len]`)

## 2. Reconciled Erratum in Historical `AE-01` Documentation

- **`AE-CAPSULE-V1-ABI.md` line 26** accurately specified `HMAC-SHA256(key = manifest_hmac_key, msg = payload_sha256)`.
- **`AE-CAPSULE-V1-ABI.md` line 32** (`Recompute SHA256 and HMAC-SHA256 over bytes [0 .. total_len - 64]`) and **`INFORMATION-AUTHORITY-CONTRACT.md` line 22** (`SHA-256 + HMAC-SHA256 verification over [0 .. len - 64]`) ambiguously implied computing HMAC directly over raw `body` bytes `[0 .. total_len - 64]`.
- **Empirical Verification:** Both `src/capsule.rs:257-260` and `python/ae01/capsule_io.py:254-256, 330-335` compute `HMAC-SHA256` with the **32-byte `payload_sha256` digest** as the HMAC message domain. All `AE-01` `.aecap` blobs on disk conform exclusively to `HMAC-SHA256(key, SHA-256(body))` and fail validation if `HMAC-SHA256(key, body)` is substituted.

## 3. AE-02 Custody Recommendation (`AE_CAPSULE_V2` Forward Guidance)

- Keep `AE_CAPSULE_V1` (`format_version = 1`) read/write compatibility unchanged for regression capsules, OR if introducing `AE_CAPSULE_V2` in `AE-02`, bind an explicit ASCII domain tag (`b"AECAPV02-PAYLOAD-V1\0" || payload_sha256 || u64_le(body.len())`) into the HMAC message domain.
