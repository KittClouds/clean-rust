# `AE_CAPSULE_V1` Skill Capsule ABI Contract

Binary container format independently parsed, verified, and cold-executed by the Rust verifier and Python runtime bridge.

## 1. Wire Format (Little-Endian Canonical Layout)
1. **Header (Fixed `120` bytes + variable ID strings):**
   - `magic`: `[u8; 8]` = `b"AECAPV01"`
   - `format_version`: `u32` = `1`
   - `capability_id_len`: `u32`, `parent_gen_len`: `u32`, `schema_id_len`: `u32` (each bounded `<= 256` bytes!)
   - `exec_op_len`: `u32`, `upd_op_len`: `u32`, `manifest_id_len`: `u32` (each bounded `<= 256` bytes!)
   - `verification_scope`: `u32` (`0 = RESEARCH_HOLD`, others invalid)
   - `exec_sec_len`: `u64` (bounded `<= 64 MiB`)
   - `dev_sec_len`: `u64` (bounded `<= 64 MiB`)
   - `auth_sec_len`: `u64` (bounded `<= 1 MiB`)
   - `header_pad_reserved`: `u64` = `0`
2. **Header String Table (canonical UTF-8 order):**
   `capability_id || parent_gen || schema_id || exec_op || upd_op || manifest_id`
3. **EXECUTION Section (`exec_sec_len` bytes, canonical JSON or packed little-endian f32):**
   - Contains fixed parameter hash/reference, constructed/learned parameter arrays (verified finite!), and `acquired_execution_state` (`e`, STM/LTM/M/P active state).
4. **DEVELOPMENT Section (`dev_sec_len` bytes):**
   - Contains explicit `developmental_state` (`d`, SEAM-style `d` or fast-weight meta/sync traces `alpha/beta`), `pending_feedback` queue, `continuation_cursor`, `event_consumption_ledger` (consumed `(event_id, payload_hash)` pairs for replay/conflict dedup!), and optional `optimizer_state` / `rng_state`.
5. **AUTHORITY Section (`auth_sec_len` bytes):**
   - Contains `evidence_manifest_identity`, `permitted_operation_contract`, `expected_parent_gen`, `generation_authority: "PROPOSED_RESEARCH_HOLD"`, `state_only_verified: bool`.
6. **INTEGRITY Trailer (`64` bytes, excluded from digest input):**
   - `payload_sha256: [u8; 32]` = `SHA256(all bytes from byte 0 up to end of AUTHORITY section)`
   - `trusted_hmac_sha256: [u8; 32]` = `HMAC-SHA256(key = manifest_hmac_key, msg = payload_sha256)`

## 2. Fail-Closed Validation Rules (`AE-NC47..AE-NC51`)
Before **any** large buffer allocation or capability activation:
1. Check `magic == b"AECAPV01"` and `format_version == 1`.
2. Enforce header bounds on string lengths (`<= 256`) and section lengths (`exec <= 64 MiB`, `dev <= 64 MiB`, `auth <= 1 MiB`) and confirm exact match against total file/slice length (reject truncated files AND trailing garbage bytes!).
3. Recompute `SHA256` and `HMAC-SHA256` over bytes `[0 .. total_len - 64]` and reject on mismatch.
4. Validate `expected_parent_gen` and `schema_id` compatibility.
5. Validate every float in `EXECUTION` and `DEVELOPMENT` is finite (`is_finite()`, reject `NaN`/`Inf`).
6. If any check fails, abort atomically leaving active capability state untouched!
