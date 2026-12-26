package forage

import "core:crypto/hash"

FRG_MAGIC :: u32(0x4652_4731) // "FRG1"

FRG_BELNAP_UNKNOWN   :: u8(0)
FRG_BELNAP_TRUE      :: u8(1)
FRG_BELNAP_FALSE     :: u8(2)
FRG_BELNAP_CONTESTED :: u8(3)

FRG_FLAG_ZERO_FLOAT :: u32(1 << 0)
FRG_FLAG_ZERO_DIV   :: u32(1 << 1)
FRG_FLAG_CUSUM_OK   :: u32(1 << 2)
FRG_FLAG_MIRROR_OK  :: u32(1 << 3)
FRG_FLAG_AF2_AF3_OK :: u32(1 << 4)
FRG_FLAG_BUG8_OK    :: u32(1 << 5)

FRG_HUBER_F_Q8 :: i32(28 * 256)
FRG_H_FAST_Q8  :: i32(64 * 256)
FRG_SLACK_F_Q8 :: i32(8 * 256)
FRG_HUBER_S_Q8 :: i32(16 * 256)
FRG_H_SLOW_Q8  :: i32(72 * 256)
FRG_SLACK_S_Q8 :: i32(896) // 3.5 bits in Q8

FRG_MIRROR_THRESH_Q8 :: i32(48 * 256)
FRG_SPLIT_MARGIN_Q8  :: i32(3072) // +12.0 bits over mu_q8

FRG_PEN_LOW_Q12  :: i64(24576) // 6.0 bits in Q12 (low noise)
FRG_PEN_MID_Q12  :: i64(14336) // 3.5 bits in Q12 (medium noise)
FRG_PEN_HIGH_Q12 :: i64(10240) // 2.5 bits in Q12 (high noise)

Frg_Mother_64 :: struct #align(64) {
	magic:          u32,
	abi_version:    u32,
	flags:          u32,
	ocellus_slots:  u32, // MUST remain 0!
	huber_f_bits:   u8,
	h_fast_bits:    u8,
	slack_f_bits:   u8,
	huber_s_bits:   u8,
	h_slow_bits:    u8,
	slack_s_half:   u8, // 7 => 3.5 bits
	settle_dwell:   u8,
	quar_thresh:    u8,
	pow2_rom_bytes: u32, // 64 B base + 64 B nslope
	reserved0:      u32,
	seed_root:      u64,
	reserved1:      [24]u8,
}
#assert(size_of(Frg_Mother_64) == 64)

Frg_Receipt_64 :: struct #align(64) {
	magic_ver:        u32,
	belnap:           u8,
	reserved0:        u8,
	reserved1:        u16,
	bug5_fp_dual_120: u32,
	bug5_drift_30:    u32,
	bug6_inv_fix_50:  u32,
	bug6_sh50_fp_50:  u32,
	af2_n15_b16_soft: u32,
	af3_n15_true_fp:  u32,
	bug8_stuck1_div:  u32,
	af4_acc_bp:       u32,
	af4_queries:      u32,
	checksum_crc32:   u32,
	reserved2:        [16]u8,
}
#assert(size_of(Frg_Receipt_64) == 64)

Frg_State_64 :: struct #align(64) {
	vdc_clk:    u64,
	mu_q8:      i32,
	sf_q8:      i32,
	ss_q8:      i32,
	pen_q12:    i32,
	rng_state:  u64,
	flags:      u32,
	last_alarm: u32,
	digest_lo:  u64,
	digest_hi:  u64,
	reserved0:  u64,
}
#assert(size_of(Frg_State_64) == 64)

Frg_Cusum_64 :: struct #align(64) {
	mu_q8:         i32,
	sf_q8:         i32,
	ss_q8:         i32,
	exc_sum_q8:    i32,
	exc_cnt:       u32,
	dwell_left:    u32,
	calm_sum_q8:   i32,
	calm_cnt:      u32,
	fast_alarms:   u32,
	slow_alarms:   u32,
	mirror_alarms: u32,
	frozen_ticks:  u32,
	calm_ticks:    u32,
	last_err_q8:   i32,
	last_alarm:    u8,
	settle_dwell:  u8,
	relock_mode:   u8,
	reserved0:     u8,
	reserved1:     u32,
}
#assert(size_of(Frg_Cusum_64) == 64)

Frg_Rng :: struct { s: u64 }

frg_rng_seed :: #force_inline proc "contextless" (seed: u64) -> Frg_Rng { return Frg_Rng{s = seed} }

frg_rng_u64 :: #force_inline proc "contextless" (r: ^Frg_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

frg_rng_pct :: #force_inline proc "contextless" (r: ^Frg_Rng, p: int) -> bool {
	if p <= 0 { return false }
	if p >= 100 { return true }
	return int(frg_rng_u64(r) % 100) < p
}

frg_rng_noise_word64 :: proc "contextless" (r: ^Frg_Rng, p_pct: int) -> u64 {
	if p_pct <= 0 { return 0 }
	if p_pct >= 100 { return ~u64(0) }
	w: u64 = 0
	for b in uint(0) ..< 64 {
		if int(frg_rng_u64(r) % 100) < p_pct { w |= u64(1) << b }
	}
	return w
}

frg_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

frg_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

frg_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

frg_make_mother :: proc "contextless" () -> Frg_Mother_64 {
	return Frg_Mother_64{
		magic = FRG_MAGIC, abi_version = 0x0002_0500,
		flags = FRG_FLAG_ZERO_FLOAT | FRG_FLAG_ZERO_DIV | FRG_FLAG_CUSUM_OK | FRG_FLAG_MIRROR_OK | FRG_FLAG_AF2_AF3_OK | FRG_FLAG_BUG8_OK,
		ocellus_slots = 0,
		huber_f_bits = 28, h_fast_bits = 64, slack_f_bits = 8,
		huber_s_bits = 16, h_slow_bits = 72, slack_s_half = 7,
		settle_dwell = 0, quar_thresh = 2,
		pow2_rom_bytes = 128, seed_root = 0x4652_475F_3230_3236,
	}
}
