package boundary

import "core:crypto/hash"
import "core:math/bits"

BND_MAGIC :: u32(0x424E_4431) // "BND1"
BND_DIM   :: 1024
BND_WORDS :: 16   // 16 x u64 = 1024 bits = 128 bytes
BND_COSETS :: 512
BND_WALSH :: 1024
BND_FIELD_POLY :: u32(0x211) // t^9 + t^4 + 1 (primitive irreducible over GF(2))

BND_BELNAP_UNKNOWN   :: u8(0)
BND_BELNAP_TRUE      :: u8(1)
BND_BELNAP_FALSE     :: u8(2)
BND_BELNAP_CONTESTED :: u8(3)

BND_FLAG_ZERO_FLOAT :: u32(1 << 0)
BND_FLAG_KERDOCK_OK :: u32(1 << 1)
BND_FLAG_HDC_SET_OK :: u32(1 << 2)
BND_FLAG_PROB_CERT  :: u32(1 << 3)
BND_FLAG_CROWN_OK   :: u32(1 << 4)

Bnd_Vec :: [BND_WORDS]u64

Bnd_Mother_64 :: struct #align(64) {
	magic:       u32,
	abi_version: u32,
	field_poly:  u32,
	dim:         u32,
	cosets:      u32,
	walsh_size:  u32,
	flags:       u32,
	reserved0:   u32,
	seed_root:   u64,
	gen_digest:  [24]u8,
}

Bnd_Receipt_64 :: struct #align(64) {
	magic_ver:      u32,
	belnap:         u8,
	prec_profile:   u8,
	sample_mode:    u8,
	reserved0:      u8,
	flags:          u32,
	ocellus_slots:  u32,
	kerdock_pairs:  u32,
	kerdock_fails:  u32,
	radix_tests:    u32,
	radix_fails:    u32,
	nucleus_disc:   u32,
	hdc_perm_fails: u32,
	checksum_crc32: u32,
	prng_state:     u64,
	reserved1:      u64,
	reserved2:      u64,
}

Bnd_Sampler_State_64 :: struct #align(64) {
	prng_s0:      u64,
	prng_s1:      u64,
	mode:         u8,
	prec_profile: u8,
	reserved0:    u16,
	inv_temp_q16: u32,
	top_k:        u32,
	top_p_q16:    u32,
	eps_num:      u32,
	eps_den:      u32,
	draws_total:  u64,
	rejects_tot:  u64,
	omitted_u:    u64,
	retained_s:   u64,
}

Bnd_Rng :: struct {
	s: u64,
}

bnd_rng_seed :: #force_inline proc "contextless" (seed: u64) -> Bnd_Rng {
	return Bnd_Rng{s = seed}
}

bnd_rng_u64 :: #force_inline proc "contextless" (r: ^Bnd_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

bnd_rng_range_i32 :: #force_inline proc "contextless" (r: ^Bnd_Rng, lo, hi_excl: i32) -> i32 {
	span := u64(hi_excl - lo)
	return lo + i32(bnd_rng_u64(r) % span)
}

bnd_rng_vec :: proc "contextless" (r: ^Bnd_Rng) -> (v: Bnd_Vec) {
	for i in 0 ..< BND_WORDS {
		v[i] = bnd_rng_u64(r)
	}
	return v
}

bnd_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_ones(x))
}

bnd_pop_vec :: #force_inline proc "contextless" (v: Bnd_Vec) -> int {
	acc := 0
	for w in v { acc += bnd_pop64(w) }
	return acc
}

bnd_vec_eq :: #force_inline proc "contextless" (a, b: Bnd_Vec) -> bool {
	for i in 0 ..< BND_WORDS {
		if a[i] != b[i] { return false }
	}
	return true
}

bnd_vec_xor :: #force_inline proc "contextless" (a, b: Bnd_Vec) -> (out: Bnd_Vec) {
	for i in 0 ..< BND_WORDS { out[i] = a[i] ~ b[i] }
	return out
}

bnd_dot_binary :: #force_inline proc "contextless" (a, b: Bnd_Vec) -> i32 {
	diff := 0
	for i in 0 ..< BND_WORDS { diff += bnd_pop64(a[i] ~ b[i]) }
	return i32(BND_DIM - 2 * diff)
}

bnd_vec_to_bytes :: proc "contextless" (v: Bnd_Vec) -> (out: [128]u8) {
	for i in 0 ..< BND_WORDS {
		w := v[i]
		for b in 0 ..< 8 {
			out[i * 8 + b] = u8(w >> uint(b * 8))
		}
	}
	return out
}

bnd_bytes_to_vec :: proc "contextless" (src: []u8) -> (v: Bnd_Vec) {
	for i in 0 ..< BND_WORDS {
		w: u64 = 0
		for b in 0 ..< 8 {
			w |= u64(src[i * 8 + b]) << uint(b * 8)
		}
		v[i] = w
	}
	return v
}

bnd_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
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

bnd_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

bnd_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

bnd_make_mother :: proc "contextless" () -> Bnd_Mother_64 {
	return Bnd_Mother_64{
		magic = BND_MAGIC,
		abi_version = 0x0002_0500,
		field_poly = BND_FIELD_POLY,
		dim = BND_DIM,
		cosets = BND_COSETS,
		walsh_size = BND_WALSH,
		flags = BND_FLAG_ZERO_FLOAT | BND_FLAG_KERDOCK_OK | BND_FLAG_HDC_SET_OK | BND_FLAG_PROB_CERT | BND_FLAG_CROWN_OK,
		seed_root = 0x424E_445F_3230_3236,
	}
}
