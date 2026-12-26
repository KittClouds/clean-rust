package holo

import "core:crypto/hash"
import "core:math/bits"

HOLO_MAGIC :: u32(0x484F_4C31) // "HOL1"
HOLO_DIM   :: 1024
HOLO_WORDS :: 16
HOLO_BANKS :: 16
HOLO_PAY_DIM   :: 896
HOLO_PAY_WORDS :: 14
HOLO_Q16_ONE   :: u32(65536)

HOLO_BELNAP_UNKNOWN   :: u8(0)
HOLO_BELNAP_TRUE      :: u8(1)
HOLO_BELNAP_FALSE     :: u8(2)
HOLO_BELNAP_CONTESTED :: u8(3)

HOLO_FLAG_ZERO_FLOAT :: u32(1 << 0)
HOLO_FLAG_GF2_SIGN   :: u32(1 << 1)
HOLO_FLAG_SDM_ISO    :: u32(1 << 2)
HOLO_FLAG_VDC_ZERO_M :: u32(1 << 3)
HOLO_FLAG_RES_RELUP  :: u32(1 << 4)

Holo_Vec    :: [HOLO_WORDS]u64     // 128 B, 1024-bit GF(2) (-1)^b: bit 0 -> +1, bit 1 -> -1
Holo_PayVec :: [HOLO_PAY_WORDS]u64 // 112 B, 896-bit isolated SDM payload

Holo_Factor_Cert :: enum u8 {
	EXACT      = 0,
	COMPATIBLE = 1,
	UNIQUE     = 2,
	AMBIGUOUS  = 3,
	UNRESOLVED = 4,
	REJECTED   = 5,
}

Holo_Edit_Status :: enum u8 {
	OK          = 0,
	INSERTED    = 1,
	AMBIGUOUS   = 2,
	REJECTED    = 3,
	INSUFFICIENT = 4,
}

Holo_Mother_64 :: struct #align(64) {
	magic:         u32,
	abi_version:   u32,
	dim:           u32,
	banks:         u32,
	pay_dim:       u32,
	flags:         u32,
	ocellus_slots: u32,
	reserved0:     u32,
	seed_root:     u64,
	reserved1:     [24]u8,
}

Holo_Receipt_64 :: struct #align(64) {
	magic_ver:      u32,
	belnap:         u8,
	reserved0:      u8,
	reserved1:      u16,
	flags:          u32,
	bug0_fixed_ok:  u32,
	sdm_route_25:   u32,
	sdm_recall_25:  u32,
	sdm_adv_ood_fp: u32,
	res_v48_exact:  u32,
	res_v48_wrong:  u32,
	res_v48_unres:  u32,
	hop_upsert_ok:  u32,
	checksum_crc32: u32,
	prng_state:     u64,
	reserved2:      u64,
	reserved3:      u64,
}

Holo_State_64 :: struct #align(64) {
	prng_s0:       u64,
	prng_s1:       u64,
	write_clock:   u32,
	k_decay:       u32,
	tau_sq:        u32,
	match_dot_thr: u32,
	conv_dot_thr:  u32,
	hop_len:       u32,
	flags:         u32,
	reserved0:     u32,
	digest_lo:     u64,
	digest_hi:     u64,
}

Holo_Rng :: struct { s: u64 }

holo_rng_seed :: #force_inline proc "contextless" (seed: u64) -> Holo_Rng {
	return Holo_Rng{s = seed}
}

holo_rng_u64 :: #force_inline proc "contextless" (r: ^Holo_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

holo_rng_range_i32 :: #force_inline proc "contextless" (r: ^Holo_Rng, lo, hi_excl: i32) -> i32 {
	span := u64(hi_excl - lo)
	return lo + i32(holo_rng_u64(r) % span)
}

holo_rng_vec :: proc "contextless" (r: ^Holo_Rng) -> (v: Holo_Vec) {
	for i in 0 ..< HOLO_WORDS { v[i] = holo_rng_u64(r) }
	return v
}

holo_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_ones(x))
}

holo_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

holo_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

holo_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

holo_make_mother :: proc "contextless" () -> Holo_Mother_64 {
	return Holo_Mother_64{
		magic = HOLO_MAGIC, abi_version = 0x0002_0500,
		dim = HOLO_DIM, banks = HOLO_BANKS, pay_dim = HOLO_PAY_DIM,
		flags = HOLO_FLAG_ZERO_FLOAT | HOLO_FLAG_GF2_SIGN | HOLO_FLAG_SDM_ISO | HOLO_FLAG_VDC_ZERO_M | HOLO_FLAG_RES_RELUP,
		ocellus_slots = 0, seed_root = 0x484F_4C4F_3230_3236,
	}
}
