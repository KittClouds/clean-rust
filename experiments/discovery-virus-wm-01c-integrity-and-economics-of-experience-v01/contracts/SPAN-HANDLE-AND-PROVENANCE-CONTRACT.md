# Span Handle, UTF-8 Boundary, and Provenance Contract (`DD1`)

## 1. Checked `u32` Span & Handle Representation
- **`WitnessHandle(pub u32)`:** Dense 0-based index into `DemandScratchArena::candidates`. `WitnessHandle::EMPTY = WitnessHandle(u32::MAX)` is reserved as sentinel. `WitnessHandle::try_from_usize(idx)` fails closed with `DemandError::CandidateIndexOverflow` for any `idx >= u32::MAX as usize`.
- **Checked Byte & Token Offsets:** All document lengths, byte offsets (`start_byte`, `end_byte`), token indices (`tok_start`, `tok_end`), and interner byte offsets pass through `checked_u32(field, value)` returning `DemandError::SpanOffsetOverflow` if `> u32::MAX`.
- **UTF-8 Boundary Safety:** Every admitted candidate span is validated at ingestion via `validate_utf8_span(text, start_byte, end_byte)` confirming `start <= end <= text.len()` AND `text.is_char_boundary(start)` AND `text.is_char_boundary(end)`. Non-character boundaries fail closed with `DemandError::InvalidUtf8Boundary`.
- **Zero-Copy Borrow Provenance:** `BorrowedCandidate::surface<'a>(&self, text: &'a str) -> &'a str` borrows directly from the immutable document slice without allocating any `String`.

## 2. Hash-Collision & Cross-Document Leakage Safety
- **Exact Byte Verification:** `SurfaceInterner` probes open-addressed slots by 64-bit FNV-1a+SplitMix64 hash AND verifies `&self.bytes[start..start+len] == probe_bytes` on every match. Adversarial 100% hash collision unit test (`interner_is_immune_to_64bit_hash_collisions_and_resets_cleanly`) verifies zero false merges.
- **Generation Binding:** `execute_demand_prepared` fails closed with `DemandError::GenerationMismatch` unless `generation_id == DVRVGEN2` and `generation_sha256 == 91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`.
- **Anti-Self-Reinforcement & Causal Guards:** Every lazily retrieved witness is runtime-verified against `w.cand_idx != target.cand_idx`, `!w.overlaps(target)`, and (in `CausalPrefixOnly`) `w.end_byte <= target.start_byte` (`DemandError::SelfOrOverlapLeak` / `DemandError::CausalOrderViolation`).
- **Cross-Document Reset Proof:** `DemandScratchArena::verify_clean()` asserts `active_keys == 0 && active_witnesses == 0` and empty interners/candidates after every document reset.
