package bolmo_zf

import "core:crypto/hash"

BLM_MAGIC :: u32(0x424C_4D31) // "BLM1"

BLM_BELNAP_UNKNOWN   :: u8(0)
BLM_BELNAP_TRUE      :: u8(1)
BLM_BELNAP_FALSE     :: u8(2)
BLM_BELNAP_CONTESTED :: u8(3)

BLM_FLAG_ZERO_FLOAT :: u32(1 << 0)
BLM_FLAG_ZERO_DIV   :: u32(1 << 1)
BLM_FLAG_AHO_OK     :: u32(1 << 2)
BLM_FLAG_MLSTM_OK   :: u32(1 << 3)
BLM_FLAG_CODEC_OK   :: u32(1 << 4)
BLM_FLAG_UTF8_OK    :: u32(1 << 5)

Blm_Mother_64 :: struct #align(64) {
	magic:         u32,
	abi_version:   u32,
	flags:         u32,
	ocellus_slots: u32, // MUST remain 0!
	max_patch_len: u16,
	tau_q8:        i16,
	min_cos_q8:    u16,
	utf8_rom_b:    u16, // 256 B 8-state RFC-3629 bitmask DFA
	pow2_rom_b:    u32, // 64 B shared ROM 2
	rcp_rom_b:     u32, // 32 B RCP_LUT_Q15
	log2_rom_b:    u32, // LOG2_1P + LOG2_POS ROM bytes
	aho_rom_b:     u32, // winning Aho-Corasick DFA ROM bytes
	seed_root:     u64,
	reserved0:     [16]u8,
}
#assert(size_of(Blm_Mother_64) == 64)

Blm_Receipt_64 :: struct #align(64) {
	magic_ver:        u32,
	belnap:           u8,
	reserved0:        u8,
	reserved1:        u16,
	aho_mismatches:   u32,
	aho_bytes_tested: u32,
	mlstm_min_cos_q16:i32,
	mlstm_mean_cos_q16:i32,
	mlstm_max_err_q16:u32,
	b3_mm_10k:        u32,
	b4_tv_bp:         u32,
	b4_utf8_errs:     u32,
	b5_log2_err_q16:  u32,
	b5_bpe_66_q4:     u32,
	b5_bpe_100_q4:    u32,
	checksum_crc32:   u32,
	reserved2:        [8]u8,
}
#assert(size_of(Blm_Receipt_64) == 64)

Blm_State_64 :: struct #align(64) {
	step_clk:     u64,
	m_b2_q12:     i32,
	utf8_state:   u8,
	cur_patch_len:u8,
	aho_state:    u16,
	rng_state:    u64,
	flags:        u32,
	last_tok_id:  i32,
	digest_lo:    u64,
	digest_hi:    u64,
	reserved0:    [16]u8,
}
#assert(size_of(Blm_State_64) == 64)

Blm_Rng :: struct { s: u64 }

blm_rng_seed :: #force_inline proc "contextless" (seed: u64) -> Blm_Rng { return Blm_Rng{s = seed} }

blm_rng_u64 :: #force_inline proc "contextless" (r: ^Blm_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

blm_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

blm_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

blm_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

blm_make_mother :: proc "contextless" (log2_rom_b, aho_rom_b: u32) -> Blm_Mother_64 {
	return Blm_Mother_64{
		magic         = BLM_MAGIC,
		abi_version   = 0x0002_0500,
		flags         = BLM_FLAG_ZERO_FLOAT | BLM_FLAG_ZERO_DIV | BLM_FLAG_AHO_OK | BLM_FLAG_MLSTM_OK | BLM_FLAG_CODEC_OK | BLM_FLAG_UTF8_OK,
		ocellus_slots = 0,
		max_patch_len = 16,
		tau_q8        = 0,
		min_cos_q8    = 230,
		utf8_rom_b    = 256,
		pow2_rom_b    = 64,
		rcp_rom_b     = 32,
		log2_rom_b    = log2_rom_b,
		aho_rom_b     = aho_rom_b,
		seed_root     = 0x424C_4D5F_3230_3236,
	}
}
