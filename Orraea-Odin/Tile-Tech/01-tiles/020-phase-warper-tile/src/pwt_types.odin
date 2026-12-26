package phase_warper_tile

import "core:crypto/hash"

PWT_MAGIC         :: u32(0x5057_5431) // "PWT1"
PWT_MAX_TRACE_LEN :: 64
PWT_STURMIAN_CNT  :: 123

Clock_Norm_Mode :: enum u8 {
	Sturmian_Exact = 0,
	Exact_GCD      = 1,
	Jitter_Snap    = 2,
	Raw_Monotone   = 3,
	Clock_Fault    = 4,
}

Deadline_Verdict :: enum u8 {
	Refuse     = 0,
	Unresolved = 1,
	Admit      = 2,
}

Causal_Attribution :: enum u8 {
	None                = 0,
	Frame_Warped        = 1,
	Environment_Shifted = 2,
	Circuit_Mutated     = 3,
}

PWT_FF_HAS_FOOTER     :: u16(1 << 0)
PWT_FF_OFA_APPLIED    :: u16(1 << 1)
PWT_FF_GAUGE_APPLIED  :: u16(1 << 2)
PWT_FF_CLOCK_FAULT    :: u16(1 << 3)
PWT_FF_GAP_CONSERVED  :: u16(1 << 4)

// Exact 64 B (1 cache line) standalone Sigma Tile bus frame!
Warp_Bus_Frame_64 :: struct #align(64) {
	canonical_tokens: [8]u16,             //  0..16
	raw_t_arrival:    u64,                // 16..24 (conserved absolute arrival!)
	t_min:            u64,                // 24..32 (exact prospective envelope lo)
	t_max:            u64,                // 32..40 (exact prospective envelope hi)
	delta_t:          u32,                // 40..44 (conserved duration / exact last gap!)
	warp_gen:         u32,                // 44..48 (lease revocation generation!)
	p_scale:          u16,                // 48..50
	q_scale:          u16,                // 50..52
	gauge_id:         u16,                // 52..54
	max_jitter:       u8,                 // 54
	clock_mode:       Clock_Norm_Mode,    // 55
	footer_flags:     u16,                // 56..58
	causal_attr:      Causal_Attribution, // 58
	deadline_verdict: Deadline_Verdict,   // 59
	token_count:      u8,                 // 60
	reserved:         [3]u8,              // 61..64
}
#assert(size_of(Warp_Bus_Frame_64) == 64)
#assert(align_of(Warp_Bus_Frame_64) == 64)

Pwt_Mother_64 :: struct #align(64) {
	magic:         u32,
	abi_version:   u32,
	sturmian_cnt:  u32,
	mirror_bytes:  u32,
	bus_bytes:     u32,
	gauge_bytes:   u32,
	ocellus_slots: u32, // MUST remain 0!
	flags:         u32,
	seed_root:     u64,
	reserved:      [24]u8,
}
#assert(size_of(Pwt_Mother_64) == 64)

Pwt_Receipt_64 :: struct #align(64) {
	magic_ver:        u32,
	belnap:           u8,
	reserved0:        u8,
	reserved1:        u16,
	brute_1000_mm:    u32,
	pos_raw_ok:       u32,
	pos_warped_ok:    u32,
	neg_snapped_ok:   u32,
	neg_footer_ok:    u32,
	attr_3way_ok:     u32,
	leases_revoked:   u32,
	checksum_crc32:   u32,
	warp_gen_final:   u64,
	reserved2:        [16]u8,
}
#assert(size_of(Pwt_Receipt_64) == 64)

Pwt_State_64 :: struct #align(64) {
	incarnation:    u64,
	live_domain_id: u32,
	live_warp_gen:  u32,
	gauge_id:       u16,
	mode:           u8,
	gen_exhausted:  u8,
	clock_mode:     u8,
	reserved0:      [3]u8,
	last_t_min:     u64,
	last_t_max:     u64,
	circuit_hash:   u64,
	rng_state:      u64,
	reserved1:      u64,
}
#assert(size_of(Pwt_State_64) == 64)

pwt_sm64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

pwt_gcd_u64 :: #force_inline proc "contextless" (a, b: u64) -> u64 {
	x := a; y := b
	for y != 0 {
		t := x % y
		x = y; y = t
	}
	return x
}

pwt_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

pwt_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

pwt_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

pwt_make_mother :: proc "contextless" () -> Pwt_Mother_64 {
	return Pwt_Mother_64{
		magic = PWT_MAGIC, abi_version = 0x0002_0500,
		sturmian_cnt = PWT_STURMIAN_CNT, mirror_bytes = 3328, bus_bytes = 64, gauge_bytes = 56,
		ocellus_slots = 0, flags = 0x1F, seed_root = 0x5057_545F_3230_3236,
	}
}
