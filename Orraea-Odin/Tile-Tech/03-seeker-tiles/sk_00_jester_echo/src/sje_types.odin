package sk_jester_echo

import "core:crypto/hash"

SJE_MAGIC       :: u32(0x534A_4531) // "SJE1"
SJE_ABI_VERSION :: u32(0x0002_0500)

SJE_BELNAP_UNKNOWN   :: u8(0)
SJE_BELNAP_TRUE      :: u8(1)
SJE_BELNAP_FALSE     :: u8(2)
SJE_BELNAP_CONTESTED :: u8(3)

SJE_FLAG_ARENA_OK   :: u32(1 << 0)
SJE_FLAG_COVERS_OK  :: u32(1 << 1)
SJE_FLAG_ACQUIRE_OK :: u32(1 << 2)
SJE_FLAG_JESTER_OK  :: u32(1 << 3)
SJE_FLAG_REFUSAL_OK :: u32(1 << 4)

Sje_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	arena_bytes:         u32,
	manifest_bytes:      u32,
	ast_bytes:           u32,
	block4_bytes:        u32,
	seed_root:           u64,
	reserved0:           [24]u8,
}
#assert(size_of(Sje_Mother_64) == 64)
#assert(align_of(Sje_Mother_64) == 64)

Sje_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	all_ok:              u8,
	ocellus_slots_added: u8,
	refusals_verified:   u8,
	perms_checked:       u32,
	slot6_survived:      u32,
	c4_baseline_len:     u32,
	c4_baseline_checked: u32,
	block4_len:          u32,
	block4_intra_checked:u32,
	foil_queries:        u32,
	fiber_pairs_total:   u32,
	fiber_invariant_01:  u32,
	fiber_align_dep_01:  u32,
	transitive_t_elig:   u64,
	k5_mixed_escapes:    u32,
	checksum_crc32:      u32,
}
#assert(size_of(Sje_Receipt_64) == 64)
#assert(align_of(Sje_Receipt_64) == 64)
#assert(offset_of(Sje_Receipt_64, checksum_crc32) == 60)

Sje_State_64 :: struct #align(64) {
	step_clk:            u64,
	flags:               u32,
	ocellus_slots_added: u8,
	all_ok:              u8,
	reserved0:           u16,
	checks_passed:       u32,
	refusals_seen:       u32,
	last_digest_lo:      u64,
	last_digest_hi:      u64,
	rng_state:           u64,
	reserved1:           [16]u8,
}
#assert(size_of(Sje_State_64) == 64)
#assert(align_of(Sje_State_64) == 64)

sje_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
	crc := u32(0xFFFF_FFFF)
	for b in data {
		crc ~= u32(b)
		for _ in 0 ..< 8 {
			m := -(crc & 1)
			crc = (crc >> 1) ~ (0xEDB8_8320 & m)
		}
	}
	return ~crc
}

sje_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

sje_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

sje_make_mother :: proc "contextless" (flags, arena_bytes, manifest_bytes, ast_bytes, block4_bytes: u32) -> Sje_Mother_64 {
	return Sje_Mother_64{
		magic               = SJE_MAGIC,
		abi_version         = SJE_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		arena_bytes         = arena_bytes,
		manifest_bytes      = manifest_bytes,
		ast_bytes           = ast_bytes,
		block4_bytes        = block4_bytes,
		seed_root           = 0x534A_455F_3230_3236,
	}
}
