package docalc

import "core:crypto/hash"

DCL_MAGIC :: u32(0x4443_4C31) // "DCL1"

DCL_BELNAP_UNKNOWN   :: u8(0)
DCL_BELNAP_TRUE      :: u8(1)
DCL_BELNAP_FALSE     :: u8(2)
DCL_BELNAP_CONTESTED :: u8(3)

DCL_FLAG_ZERO_FLOAT :: u32(1 << 0)
DCL_FLAG_ZERO_DIV   :: u32(1 << 1)
DCL_FLAG_VOLTERRA   :: u32(1 << 2)
DCL_FLAG_FLIP_EXACT :: u32(1 << 3)
DCL_FLAG_ROOT_CLAMP :: u32(1 << 4)
DCL_FLAG_CUT_MASKED :: u32(1 << 5)

Dcl_Mother_64 :: struct #align(64) {
	magic:         u32,
	abi_version:   u32,
	flags:         u32,
	ocellus_slots: u32, // MUST remain 0!
	max_nodes:     u8,
	max_card:      u8,
	taint_mode:    u8,
	reserved0:     u8,
	n_exog:        u32,
	seed_root:     u64,
	reserved1:     [32]u8,
}
#assert(size_of(Dcl_Mother_64) == 64)

Dcl_Receipt_64 :: struct #align(64) {
	magic_ver:     u32,
	belnap:        u8,
	reserved0:     u8,
	reserved1:     u16,
	banzhaf_mm:    u32,
	volterra_diag: u32,
	or3_card:      u32,
	root_do_cnt:   u32,
	cut_dirty_bit: u32,
	dc2_obs_num:   u32,
	dc3_pn_num:    u32,
	dc3_ps_num:    u32,
	bp_lo_num:     u32,
	bp_hi_num:     u32,
	narc_actual:   u32,
	crc32:         u32,
	reserved2:     [8]u8,
}
#assert(size_of(Dcl_Receipt_64) == 64)

Dcl_State_64 :: struct #align(64) {
	eval_count:    u64,
	do_count:      u64,
	actual_roots:  u64,
	dream_props:   u64,
	tainted_props: u64,
	rng_state:     u64,
	flags:         u32,
	last_mode:     u32,
	reserved0:     u64,
}
#assert(size_of(Dcl_State_64) == 64)

Dcl_Gate_16 :: struct #align(16) {
	lut:       u64,
	srcs:      [6]u8,
	flags:     u8,
	reserved0: u8,
}
#assert(size_of(Dcl_Gate_16) == 16)

Dcl_Cut_Guard_16 :: struct #align(16) {
	mask: u64,
	val:  u64,
}
#assert(size_of(Dcl_Cut_Guard_16) == 16)

Dcl_Witness_Kind :: enum u8 {
	Dream_Witness  = 0,
	Actual_Witness = 1,
}

Dcl_Firewall :: struct {
	roots:         [64]u64,
	taint:         [64]bool,
	n_roots:       int,
	dream_props:   u64,
	tainted_props: u64,
	dup_hits:      u64,
}

Dcl_Rng :: struct { s: u64 }

dcl_rng_seed :: #force_inline proc "contextless" (seed: u64) -> Dcl_Rng { return Dcl_Rng{s = seed} }

dcl_rng_u64 :: #force_inline proc "contextless" (r: ^Dcl_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

dcl_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

dcl_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

dcl_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

dcl_make_mother :: proc "contextless" () -> Dcl_Mother_64 {
	return Dcl_Mother_64{
		magic = DCL_MAGIC,
		abi_version = 0x0002_0500,
		flags = DCL_FLAG_ZERO_FLOAT | DCL_FLAG_ZERO_DIV | DCL_FLAG_VOLTERRA | DCL_FLAG_FLIP_EXACT | DCL_FLAG_ROOT_CLAMP | DCL_FLAG_CUT_MASKED,
		ocellus_slots = 0,
		max_nodes = 16,
		max_card = 6,
		taint_mode = 1,
		n_exog = 6,
		seed_root = 0x4443_4C5F_3230_3236,
	}
}
