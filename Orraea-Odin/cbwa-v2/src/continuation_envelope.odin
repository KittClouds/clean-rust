package cbwa_v2

import "core:crypto/sha2"

CBWA_ABI_V2_5 :: u32(0x0002_0500)
SEALED_GEN_ENVELOPE_BYTES :: 160
CONTINUATION_FRONTIER_BYTES :: 164

Continuation_Equiv_Tier :: enum u8 {
	Read_Only_Summary       = 1,
	Continuation_Sufficient = 2,
	Revision_Capable_Crystal = 3,
}

CAP_LOSS_RAW_CLOCK_COMPARE  :: u32(1 << 0)
CAP_LOSS_PRE_CUT_RETRACTION :: u32(1 << 1)
CAP_LOSS_EXACT_CONTINUATION :: u32(1 << 2)
CAP_LOSS_EXACT_MODEL_COUNT  :: u32(1 << 3)
CAP_LOSS_ALL :: u32(CAP_LOSS_RAW_CLOCK_COMPARE | CAP_LOSS_PRE_CUT_RETRACTION |
	CAP_LOSS_EXACT_CONTINUATION | CAP_LOSS_EXACT_MODEL_COUNT)

// M/P/G are immutable continuation summaries. H is the digest of the exact
// cold history crystal. The menu digest bounds the domain for which P is valid.
Continuation_Contract :: struct {
	gen_id:                       u64,
	contract_tier:                Continuation_Equiv_Tier,
	capability_loss_mask:         u32,
	continuation_err_bound_micro: u64,
	event_count:                  u64,
	max_causal_height:            u32,
	live_root_count:              u32,
	active_law_count:             u32,
	model_summary_digest:         [32]u8, // M
	proof_frontier_digest:        [32]u8, // P
	generation_state_digest:      [32]u8, // G
	declared_menu_digest:         [32]u8,
	cold_history_digest:          [32]u8, // H
}

Sealed_Gen_Envelope :: struct {
	abi_version:                  u32,
	gen_id:                       u64,
	parent_gen_id:                u64,
	parent_envelope_digest:       [32]u8,
	contract_tier:                Continuation_Equiv_Tier,
	capability_loss_mask:         u32,
	continuation_err_bound_micro: u64,
	event_count:                  u64,
	max_causal_height:            u32,
	live_root_count:              u32,
	active_law_count:             u32,
	frontier_summary_digest:      [32]u8,
	cold_archive_digest:          [32]u8,
	envelope_digest:              [32]u8,
}

Handoff_Verdict :: enum u8 {
	Ok,
	Abi_Version_Mismatch,
	Digest_Mismatch,
	Broken_Gen_Chain,
	Capability_Insufficient,
	Missing_Cold_Crystal_Digest,
	Invalid_Contract,
}

@(private)
envelope_put_u32 :: #force_inline proc "contextless" (bytes: []u8, offset: int, value: u32) {
	for i in 0..<4 do bytes[offset+i] = u8(value >> uint(i*8))
}

@(private)
envelope_put_u64 :: #force_inline proc "contextless" (bytes: []u8, offset: int, value: u64) {
	for i in 0..<8 do bytes[offset+i] = u8(value >> uint(i*8))
}

@(private)
sha256_bytes :: proc (bytes: []u8) -> (digest: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 do sha2.update(&ctx, bytes)
	sha2.final(&ctx, digest[:])
	return
}

@(private)
digest_is_zero :: #force_inline proc "contextless" (digest: [32]u8) -> bool {
	acc: u8 = 0
	for byte in digest do acc |= byte
	return acc == 0
}

continuation_contract_valid :: #force_inline proc "contextless" (contract: Continuation_Contract) -> bool {
	if contract.gen_id == 0 || contract.contract_tier < .Read_Only_Summary ||
		contract.contract_tier > .Revision_Capable_Crystal || (contract.capability_loss_mask & ~CAP_LOSS_ALL) != 0 {
		return false
	}
	if contract.contract_tier == .Read_Only_Summary && contract.capability_loss_mask != CAP_LOSS_ALL do return false
	if contract.contract_tier == .Continuation_Sufficient &&
		contract.capability_loss_mask != (CAP_LOSS_RAW_CLOCK_COMPARE | CAP_LOSS_PRE_CUT_RETRACTION | CAP_LOSS_EXACT_MODEL_COUNT) {
		return false
	}
	if contract.contract_tier == .Revision_Capable_Crystal &&
		(contract.capability_loss_mask != 0 || digest_is_zero(contract.cold_history_digest)) {
		return false
	}
	return true
}

// Canonical digest over M/P/G and the declared menu. H is kept in the
// envelope's independent cold_archive_digest field.
compute_frontier_summary_digest :: proc (contract: Continuation_Contract) -> (digest: [32]u8) {
	bytes: [CONTINUATION_FRONTIER_BYTES]u8
	for &byte in bytes do byte = 0
	copy(bytes[0:8], "CBWAMPG1")
	envelope_put_u32(bytes[:], 8, CBWA_ABI_V2_5)
	envelope_put_u64(bytes[:], 12, contract.gen_id)
	bytes[20] = u8(contract.contract_tier)
	// 21..24 are canonical zero padding.
	envelope_put_u32(bytes[:], 24, contract.capability_loss_mask)
	envelope_put_u64(bytes[:], 28, contract.continuation_err_bound_micro)
	for i in 0..<32 {
		bytes[36+i] = contract.model_summary_digest[i]
		bytes[68+i] = contract.proof_frontier_digest[i]
		bytes[100+i] = contract.generation_state_digest[i]
		bytes[132+i] = contract.declared_menu_digest[i]
	}
	return sha256_bytes(bytes[:])
}

// Explicit 160-byte little-endian canonical envelope hash; no Odin struct
// padding or envelope_digest field participates in the digest.
compute_envelope_digest :: proc (env: ^Sealed_Gen_Envelope) -> (digest: [32]u8) {
	if env == nil do return
	bytes: [SEALED_GEN_ENVELOPE_BYTES]u8
	for &byte in bytes do byte = 0
	copy(bytes[0:8], "CBWAGENV")
	envelope_put_u32(bytes[:], 8, env.abi_version)
	envelope_put_u64(bytes[:], 12, env.gen_id)
	envelope_put_u64(bytes[:], 20, env.parent_gen_id)
	copy(bytes[28:60], env.parent_envelope_digest[:])
	bytes[60] = u8(env.contract_tier)
	// 61..64 are canonical zero padding.
	envelope_put_u32(bytes[:], 64, env.capability_loss_mask)
	envelope_put_u64(bytes[:], 68, env.continuation_err_bound_micro)
	envelope_put_u64(bytes[:], 76, env.event_count)
	envelope_put_u32(bytes[:], 84, env.max_causal_height)
	envelope_put_u32(bytes[:], 88, env.live_root_count)
	envelope_put_u32(bytes[:], 92, env.active_law_count)
	copy(bytes[96:128], env.frontier_summary_digest[:])
	copy(bytes[128:160], env.cold_archive_digest[:])
	return sha256_bytes(bytes[:])
}

seal_generation_envelope :: proc(
	contract: Continuation_Contract,
	parent_gen_id: u64,
	parent_envelope_digest: [32]u8,
) -> (sealed: Sealed_Gen_Envelope, verdict: Handoff_Verdict) {
	if !continuation_contract_valid(contract) do return {}, .Invalid_Contract
	if contract.gen_id <= parent_gen_id || (parent_gen_id == 0) != digest_is_zero(parent_envelope_digest) {
		return {}, .Broken_Gen_Chain
	}
	sealed = Sealed_Gen_Envelope{
		abi_version = CBWA_ABI_V2_5,
		gen_id = contract.gen_id,
		parent_gen_id = parent_gen_id,
		parent_envelope_digest = parent_envelope_digest,
		contract_tier = contract.contract_tier,
		capability_loss_mask = contract.capability_loss_mask,
		continuation_err_bound_micro = contract.continuation_err_bound_micro,
		event_count = contract.event_count,
		max_causal_height = contract.max_causal_height,
		live_root_count = contract.live_root_count,
		active_law_count = contract.active_law_count,
		frontier_summary_digest = compute_frontier_summary_digest(contract),
		cold_archive_digest = contract.cold_history_digest,
	}
	sealed.envelope_digest = compute_envelope_digest(&sealed)
	return sealed, .Ok
}

verify_gen_chain_handoff :: proc(
	sealed: ^Sealed_Gen_Envelope,
	required_tier: Continuation_Equiv_Tier,
	active_parent_gen_id: u64,
	active_parent_digest: [32]u8,
) -> Handoff_Verdict {
	if sealed == nil || required_tier < .Read_Only_Summary || required_tier > .Revision_Capable_Crystal do return .Invalid_Contract
	if compute_envelope_digest(sealed) != sealed.envelope_digest do return .Digest_Mismatch
	if sealed.abi_version != CBWA_ABI_V2_5 do return .Abi_Version_Mismatch
	if sealed.contract_tier < .Read_Only_Summary || sealed.contract_tier > .Revision_Capable_Crystal ||
		(sealed.capability_loss_mask & ~CAP_LOSS_ALL) != 0 {
		return .Invalid_Contract
	}
	if sealed.gen_id <= sealed.parent_gen_id || sealed.parent_gen_id != active_parent_gen_id ||
		sealed.parent_envelope_digest != active_parent_digest {
		return .Broken_Gen_Chain
	}
	if sealed.contract_tier < required_tier do return .Capability_Insufficient
	if required_tier == .Continuation_Sufficient &&
		(sealed.capability_loss_mask & CAP_LOSS_EXACT_CONTINUATION) != 0 {
		return .Capability_Insufficient
	}
	if required_tier == .Revision_Capable_Crystal {
		if sealed.capability_loss_mask != 0 do return .Capability_Insufficient
		if digest_is_zero(sealed.cold_archive_digest) do return .Missing_Cold_Crystal_Digest
	}
	return .Ok
}

Cold_History_Record :: struct {
	event_id:      u64,
	causal_height: u32,
	offset:        u64,
	byte_count:    u32,
	digest:        [32]u8,
}

Cold_History_Crystal_View :: struct {
	gen_id: u64,
	archive_digest: [32]u8,
	bytes: []u8,
	records: []Cold_History_Record,
}

History_Record_View :: struct {
	event_id:      u64,
	causal_height: u32,
	bytes:         []u8,
}

History_Reconstitution_Status :: enum u8 {
	Ok,
	Invalid_Input,
	Envelope_Digest_Mismatch,
	Missing_Cold_Crystal,
	Archive_Digest_Mismatch,
	Missing_Record,
	Duplicate_Selection,
	Output_Too_Small,
	Record_Out_Of_Bounds,
	Record_Digest_Mismatch,
}

// Selective zero-copy reconstitution against caller-provided cold bytes. The
// function validates the archive and each selected record, then returns spans;
// it performs no allocation and makes no claim about a disk I/O adapter.
selective_reconstitute_history :: proc(
	crystal: ^Cold_History_Crystal_View,
	expected_gen_id: u64,
	expected_archive_digest: [32]u8,
	event_ids: []u64,
	output: []History_Record_View,
) -> (written: int, status: History_Reconstitution_Status) {
	if crystal == nil || crystal.gen_id != expected_gen_id || len(event_ids) == 0 do return 0, .Invalid_Input
	if len(output) < len(event_ids) do return 0, .Output_Too_Small
	if crystal.archive_digest != expected_archive_digest || sha256_bytes(crystal.bytes) != expected_archive_digest {
		return 0, .Archive_Digest_Mismatch
	}
	for event_id, i in event_ids {
		for prior in event_ids[:i] do if prior == event_id do return 0, .Duplicate_Selection
		found := false
		matches := 0
		for record in crystal.records {
			if record.event_id != event_id do continue
			matches += 1
			if matches > 1 do return 0, .Invalid_Input
			found = true
			start := u64(record.offset)
			end := start + u64(record.byte_count)
			if end < start || end > u64(len(crystal.bytes)) do return 0, .Record_Out_Of_Bounds
			span := crystal.bytes[int(start):int(end)]
			if sha256_bytes(span) != record.digest do return 0, .Record_Digest_Mismatch
			output[i] = History_Record_View{event_id = event_id, causal_height = record.causal_height, bytes = span}
			break
		}
		if !found do return 0, .Missing_Record
	}
	return len(event_ids), .Ok
}

reconstitute_from_sealed_generation :: proc(
	sealed: ^Sealed_Gen_Envelope,
	crystal: ^Cold_History_Crystal_View,
	event_ids: []u64,
	output: []History_Record_View,
) -> (written: int, status: History_Reconstitution_Status) {
	if sealed == nil || crystal == nil do return 0, .Invalid_Input
	if compute_envelope_digest(sealed) != sealed.envelope_digest do return 0, .Envelope_Digest_Mismatch
	if digest_is_zero(sealed.cold_archive_digest) do return 0, .Missing_Cold_Crystal
	return selective_reconstitute_history(crystal, sealed.gen_id, sealed.cold_archive_digest, event_ids, output)
}
