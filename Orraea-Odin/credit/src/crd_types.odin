package credit

import "core:crypto/hash"

CRD_MAGIC :: u32(0x4352_4431) // "CRD1"

CRD_BELNAP_UNKNOWN   :: u8(0)
CRD_BELNAP_TRUE      :: u8(1)
CRD_BELNAP_FALSE     :: u8(2)
CRD_BELNAP_CONTESTED :: u8(3)

CRD_FLAG_ZERO_FLOAT :: u32(1 << 0)
CRD_FLAG_ZERO_DIV   :: u32(1 << 1)
CRD_FLAG_IDFA_OK    :: u32(1 << 2)
CRD_FLAG_IFF_OK     :: u32(1 << 3)
CRD_FLAG_IPC_GS_OK  :: u32(1 << 4)
CRD_FLAG_META_OK    :: u32(1 << 5)

Crd_Mother_64 :: struct #align(64) {
	magic:         u32,
	abi_version:   u32,
	flags:         u32,
	ocellus_slots: u32, // MUST remain 0!
	t_hi:          u8,
	t_lo:          u8,
	m_cap:         u8,
	reserve_units: u8,
	lut_bytes:     u32, // 64 B shared Tile 5 INV_RSQRT_LUT_Q15
	pins6_bytes:   u32, // 32 B dual-sided i4 Schmitt slot
	reserved0:     u32,
	seed_root:     u64,
	reserved1:     [24]u8,
}
#assert(size_of(Crd_Mother_64) == 64)

Crd_Receipt_64 :: struct #align(64) {
	magic_ver:        u32,
	belnap:           u8,
	reserved0:        u8,
	reserved1:        u16,
	idfa_clean_ok:    u32,
	idfa_noise10_ok:  u32,
	iff_joint_ok:     u32,
	iff_dir_ok:       u32,
	ipc_init_err:     u32,
	ipc_final_err:    u32,
	pins6_clean_25:   u32,
	pins6_writes_25:  u32,
	checksum_crc32:   u32,
	lc4_a_ret_bp:     u32,
	lc4_b_bp:         u32,
	lc4_c_bp:         u32,
	reserved2:        [8]u8,
}
#assert(size_of(Crd_Receipt_64) == 64)

Crd_State_64 :: struct #align(64) {
	vdc_clk:       u64,
	calm_streak:   u32,
	stiff_units:   u32,
	pins6_lut64:   u64,
	rng_state:     u64,
	flags:         u32,
	last_mode:     u32,
	digest_lo:     u64,
	digest_hi:     u64,
	reserved0:     u64,
}
#assert(size_of(Crd_State_64) == 64)

// Dual-sided i4 Schmitt PINS6 state (exact 32 B/slot — 64 nibbles!)
PINS6_Schmitt_32 :: struct {
	nibbles: [32]u8,
}
#assert(size_of(PINS6_Schmitt_32) == 32)

Crd_Rng :: struct { s: u64 }

crd_rng_seed :: #force_inline proc "contextless" (seed: u64) -> Crd_Rng { return Crd_Rng{s = seed} }

crd_rng_u64 :: #force_inline proc "contextless" (r: ^Crd_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

crd_rng_choice_pm1 :: #force_inline proc "contextless" (r: ^Crd_Rng) -> i32 {
	return -1 if (crd_rng_u64(r) & 1) != 0 else 1
}

crd_rng_range_i32 :: #force_inline proc "contextless" (r: ^Crd_Rng, lo, hi_incl: i32) -> i32 {
	span := u64(hi_incl - lo + 1)
	return lo + i32(crd_rng_u64(r) % span)
}

crd_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

crd_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

crd_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

crd_make_mother :: proc "contextless" () -> Crd_Mother_64 {
	return Crd_Mother_64{
		magic = CRD_MAGIC, abi_version = 0x0002_0500,
		flags = CRD_FLAG_ZERO_FLOAT | CRD_FLAG_ZERO_DIV | CRD_FLAG_IDFA_OK | CRD_FLAG_IFF_OK | CRD_FLAG_IPC_GS_OK | CRD_FLAG_META_OK,
		ocellus_slots = 0, t_hi = 24, t_lo = 12, m_cap = 64, reserve_units = 26,
		lut_bytes = 64, pins6_bytes = 32, seed_root = 0x4352_445F_3230_3236,
	}
}
