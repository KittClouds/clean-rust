package zeta_tile_a002

import "core:crypto/sha2"

// Canonical Cold-H (CBWA ABI V2.5 = 0x00020500) crystal sealer & verifier matching
// wave2_bedrock/cbwa-v2/src/continuation_envelope.odin byte-for-byte without importing
// any frozen tree or using do / float / hardware div.

CBWA_ABI_V2_5 :: u32(0x0002_0500)
COLDH_FRONTIER_BYTES :: 164
COLDH_ENVELOPE_BYTES :: 160
COLDH_TIER_CRYSTAL :: u8(3)

ColdH_Contract :: struct {
	gen_id:                       u64,
	contract_tier:                u8,
	capability_loss_mask:         u32,
	continuation_err_bound_micro: u64,
	event_count:                  u64,
	max_causal_height:            u32,
	live_root_count:              u32,
	active_law_count:             u32,
	model_summary_digest:         [32]u8,
	proof_frontier_digest:        [32]u8,
	generation_state_digest:      [32]u8,
	declared_menu_digest:         [32]u8,
	cold_history_digest:          [32]u8,
}

ColdH_Envelope :: struct {
	abi_version:                  u32,
	gen_id:                       u64,
	parent_gen_id:                u64,
	parent_envelope_digest:       [32]u8,
	contract_tier:                u8,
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

ColdH_Verdict :: enum u8 {
	Ok = 0,
	Abi_Mismatch = 1,
	Digest_Mismatch = 2,
	Broken_Chain = 3,
	Missing_Cold_Digest = 4,
	Invalid_Contract = 5,
}

@(private)
ch_put_u32 :: #force_inline proc "contextless" (buf: []u8, off: int, v: u32) {
	for i := 0; i < 4; i += 1 {
		buf[off + i] = u8(v >> uint(i * 8))
	}
}

@(private)
ch_put_u64 :: #force_inline proc "contextless" (buf: []u8, off: int, v: u64) {
	for i := 0; i < 8; i += 1 {
		buf[off + i] = u8(v >> uint(i * 8))
	}
}

@(private)
ch_digest_is_zero :: #force_inline proc "contextless" (d: [32]u8) -> bool {
	acc: u8 = 0
	for i := 0; i < 32; i += 1 {
		acc |= d[i]
	}
	return acc == 0
}

@(private)
ch_sha256 :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 {
		sha2.update(&ctx, data)
	}
	sha2.final(&ctx, out[:])
	return out
}

coldh_compute_frontier_digest :: proc(c: ColdH_Contract) -> [32]u8 {
	buf: [COLDH_FRONTIER_BYTES]u8
	copy(buf[0:8], "CBWAMPG1")
	ch_put_u32(buf[:], 8, CBWA_ABI_V2_5)
	ch_put_u64(buf[:], 12, c.gen_id)
	buf[20] = c.contract_tier
	ch_put_u32(buf[:], 24, c.capability_loss_mask)
	ch_put_u64(buf[:], 28, c.continuation_err_bound_micro)
	for i := 0; i < 32; i += 1 {
		buf[36 + i] = c.model_summary_digest[i]
		buf[68 + i] = c.proof_frontier_digest[i]
		buf[100 + i] = c.generation_state_digest[i]
		buf[132 + i] = c.declared_menu_digest[i]
	}
	return ch_sha256(buf[:])
}

coldh_compute_envelope_digest :: proc(env: ^ColdH_Envelope) -> [32]u8 {
	buf: [COLDH_ENVELOPE_BYTES]u8
	copy(buf[0:8], "CBWAGENV")
	ch_put_u32(buf[:], 8, env.abi_version)
	ch_put_u64(buf[:], 12, env.gen_id)
	ch_put_u64(buf[:], 20, env.parent_gen_id)
	copy(buf[28:60], env.parent_envelope_digest[:])
	buf[60] = env.contract_tier
	ch_put_u32(buf[:], 64, env.capability_loss_mask)
	ch_put_u64(buf[:], 68, env.continuation_err_bound_micro)
	ch_put_u64(buf[:], 76, env.event_count)
	ch_put_u32(buf[:], 84, env.max_causal_height)
	ch_put_u32(buf[:], 88, env.live_root_count)
	ch_put_u32(buf[:], 92, env.active_law_count)
	copy(buf[96:128], env.frontier_summary_digest[:])
	copy(buf[128:160], env.cold_archive_digest[:])
	return ch_sha256(buf[:])
}

coldh_seal_crystal :: proc(c: ColdH_Contract, parent_gen_id: u64, parent_env_digest: [32]u8) -> (env: ColdH_Envelope, v: ColdH_Verdict) {
	if c.gen_id == 0 || c.contract_tier != COLDH_TIER_CRYSTAL || c.capability_loss_mask != 0 {
		return env, .Invalid_Contract
	}
	if ch_digest_is_zero(c.cold_history_digest) {
		return env, .Missing_Cold_Digest
	}
	env.abi_version = CBWA_ABI_V2_5
	env.gen_id = c.gen_id
	env.parent_gen_id = parent_gen_id
	env.parent_envelope_digest = parent_env_digest
	env.contract_tier = c.contract_tier
	env.capability_loss_mask = c.capability_loss_mask
	env.continuation_err_bound_micro = c.continuation_err_bound_micro
	env.event_count = c.event_count
	env.max_causal_height = c.max_causal_height
	env.live_root_count = c.live_root_count
	env.active_law_count = c.active_law_count
	env.frontier_summary_digest = coldh_compute_frontier_digest(c)
	env.cold_archive_digest = c.cold_history_digest
	env.envelope_digest = coldh_compute_envelope_digest(&env)
	return env, .Ok
}

coldh_verify_crystal :: proc(env: ^ColdH_Envelope, expected_parent_id: u64, expected_parent_digest: [32]u8) -> ColdH_Verdict {
	if env.abi_version != CBWA_ABI_V2_5 {
		return .Abi_Mismatch
	}
	if env.gen_id == 0 || env.contract_tier != COLDH_TIER_CRYSTAL || env.capability_loss_mask != 0 {
		return .Invalid_Contract
	}
	if ch_digest_is_zero(env.cold_archive_digest) {
		return .Missing_Cold_Digest
	}
	if env.parent_gen_id != expected_parent_id || env.parent_envelope_digest != expected_parent_digest {
		return .Broken_Chain
	}
	chk := coldh_compute_envelope_digest(env)
	if chk != env.envelope_digest {
		return .Digest_Mismatch
	}
	return .Ok
}
