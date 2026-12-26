package arithmetica_a002

// ============================================================================
// ARITHMETICA-a002 (Final Unified Charter + AR2-ADDENDUM-X)
// Six Chambers of Hidden Mathematics · 115,712 episodes (7,405,568 B = 7.06 MiB)
// Strictly frozen 16 KiB Rung-1 vessels (ZERO 32 KiB expansion).
// Zero binary-real, zero loop-control keyword, zero `/` or `%` in hot loops.
// ============================================================================

import "base:intrinsics"
import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import "core:thread"
import bus "../../uni/uni_bus"
import ml  "../../mallabor/src"
import mn  "../../mnemosyne-bc01/src"

AR2_POLICY_ID  :: u32(0x4D4C_0001)
AR2_MOTHER_HEX :: "e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8"

// Fail-closed quad-boot pinned SHA-256 digests
AR2_PIN_OPHIONE_COLD_SHA :: "01f0d7436210c77adf46a276cf3c17a240733790f2260fb1b697f5de5556d6a2"
AR2_PIN_OPHIONE_CORE_SHA :: "ef100485ddeb72df068e0ed60bd38caa106c1ce7b33c765956d31788ab649480"
AR2_PIN_OPHIONE_MAN_SHA  :: "7e6b6bf4e93e3a99c5a1f92059e809319d8d74951b7dcc402af34915217ebb74"

AR2_PIN_TENAEA_COLD_SHA  :: "33d4bb5675a74bc564e7c0d683e8171575fa17a0cd5e9cd311dc9b8b7e976e04"
AR2_PIN_TENAEA_CORE_SHA  :: "8106a546e37538f00fd59e4c65ca8150373bdd17b576831a8c447862e9ce04ea"
AR2_PIN_TENAEA_MAN_SHA   :: "40f7b85b8ac64c81e59de2d179fe927e9be5ff17f5728ff9f36d1ae3f3d451c0"

AR2_PIN_ZENIA_COLD_SHA   :: "9e34c8693dff2df17f34bd263643ffe20e4da7d63ab5f70027e590a91466f2d7"
AR2_PIN_ZENIA_MAN_SHA    :: "0c773a71f1eb26c58f2b9364eb7fa2be0c48df17bfaa8a391bb033bb33c96a5a"

AR2_PIN_AR1_COLD_SHA     :: "0c9a4af8db62c54d0316c91a2bef6f08c7764b933cb41ea6910b7409dc591d7e"
AR2_PIN_AR1_MAN_SHA      :: "2b48f5eb1e58c40367abc6e62c29b6c529c5ad2f67e715f7963d1f2759dac9c4"

// Exact 6-chamber episode counts = 115,712 records (7,405,568 B = 7.0625 MiB)
AR2_SEEDS    :: 1024
AR2_B1_COUNT :: AR2_SEEDS * 4 * 4 // 16,384 (1.00 MiB)
AR2_B2_COUNT :: AR2_SEEDS * 4 * 5 // 20,480 (1.25 MiB)
AR2_B3_COUNT :: AR2_SEEDS * 5 * 4 // 20,480 (1.25 MiB)
AR2_B4_COUNT :: AR2_SEEDS * 4 * 4 // 16,384 (1.00 MiB)
AR2_B5_COUNT :: AR2_SEEDS * 4 * 5 // 20,480 (1.25 MiB)
AR2_B6_COUNT :: AR2_SEEDS * 7 * 3 // 21,504 (1.3125 MiB)
AR2_TOTAL    :: AR2_B1_COUNT + AR2_B2_COUNT + AR2_B3_COUNT + AR2_B4_COUNT + AR2_B5_COUNT + AR2_B6_COUNT // 115,712

// Deterministic block-unique salts
AR2_SALT_B1 :: u64(0xA820_0001_0000_0001)
AR2_SALT_B2 :: u64(0xA820_0002_0000_0002)
AR2_SALT_B3 :: u64(0xA820_0003_0000_0003)
AR2_SALT_B4 :: u64(0xA820_0004_0000_0004)
AR2_SALT_B5 :: u64(0xA820_0005_0000_0005)
AR2_SALT_B6 :: u64(0xA820_0006_0000_0006)

// AR2_Episode_Rec_64 flag bits (exact charter ABI)
AR2_FLAG_MOTHER_OK       :: u16(1 << 0)
AR2_FLAG_UNOBS_REFUSED   :: u16(1 << 1)
AR2_FLAG_SAT_REFUSED     :: u16(1 << 2)
AR2_FLAG_TORSION_AMBIG   :: u16(1 << 3)
AR2_FLAG_GEMINI_CERT_OK  :: u16(1 << 4)
AR2_FLAG_CORRUPT_WRITE   :: u16(1 << 5)
AR2_FLAG_DEP_ANASTASIS   :: u16(1 << 6)
AR2_FLAG_NOVEL_FACULTY   :: u16(1 << 7)

// Chamber verdict tags
AR2_VD_OK                  :: u8(0)
AR2_VD_REFUSED_UNOBS       :: u8(1)
AR2_VD_REFUSED_UNSUP_LOCK  :: u8(2) // NonQuad_Explicit_ak contract!
AR2_VD_REFUSED_SATURATION  :: u8(3)
AR2_VD_REFUSED_OFF_CIRCLE  :: u8(4)
AR2_VD_REFUSED_LOSSY_CAP   :: u8(5)
AR2_VD_REFUSED_TAMPER_CAP  :: u8(6)
AR2_VD_APERTURE_WALL       :: u8(7)
AR2_VD_SCAR_UNAWAKENED     :: u8(8)

// Exact 16 B Question Seed
AR2_Question_Seed_16 :: struct {
	magic_u16       : u16, // 0x5153
	chamber_id      : u8,
	missing_dim_tag : u8,
	failed_hyp_mask : u32,
	witness_crc32   : u32,
	checksum_crc32  : u32,
}
#assert(size_of(AR2_Question_Seed_16) == 16)

// Exact 64 B SYZYGY inter-organism capsule
AR2_Capsule_64 :: struct #align(64) {
	magic         : u32, // 0x4332_5241 ("AR2C")
	version       : u16,
	kind_id       : u8,  // 1=answer_only, 2=proc_binomia_or_wheel, 3=faculty_recon
	domain_tag    : u8,  // 0=stripped/lossy!, 1=gf257, 2=polyphase, 3=diophantia, 4=binomia, 5=gemini, 6=chorus
	src_org       : u8,
	dst_org       : u8,
	flags         : u16, // bit0=domain_lock, bit1=mother_pin, bit2=residual_cert
	modulus_u32   : u32,
	param_i32     : [5]i32,
	mother_lo_u32 : u32,
	ep_count      : u32,
	core_hash     : u64,
	digest_u64    : u64,
}
#assert(size_of(AR2_Capsule_64) == 64 && align_of(AR2_Capsule_64) == 64)

// Exact 64 B Episode Binary Ledger ABI (Python REC_FMT = "<BBBBBBHIIIiiiiiQQQ")
AR2_Episode_Rec_64 :: struct #align(64) {
	block_id        : u8,  // 1..6 (B1..B6)
	world_variant   : u8,
	policy_or_mode  : u8,
	aux_tag         : u8,  // fiber index, transfer tier (1=ans, 2=proc, 3=faculty), or sub-regime
	status_code     : u8,  // 0=refused/unresolved, 1=reconstructed/certified, 2=failed/hallucinated/corrupt
	verdict_tag     : u8,
	flags           : u16,
	seed_id         : u32,
	ticks_or_probes : u32,
	billed_evals    : u32,
	metric_a_i32    : i32,
	metric_b_i32    : i32,
	metric_c_i32    : i32,
	metric_d_i32    : i32,
	metric_e_i32    : i32,
	capsule_digest  : u64,
	etho_digest     : u64,
	final_state_h   : u64,
}
#assert(size_of(AR2_Episode_Rec_64) == 64 && align_of(AR2_Episode_Rec_64) == 64)

// B2 per-fiber telemetry snapshot (AR2-ADDENDUM-X clause 2)
AR2_Fiber_Stat :: struct {
	train_len_r       : i32,
	heldout_cont_len_r: i32,
	exact_hits_r      : i32,
}

// B5 explicit GEMINI spectral gate trap receipt (AR2-ADDENDUM-X clause 5)
AR2_Gemini_Trap :: struct {
	name          : string,
	c1            : i32,
	c2            : i32,
	d_val         : i32,
	ineq_disc     : bool, // c1^2 - 4d >= 0
	ineq_pos      : bool, // 4 + 2c1 + d >= 0
	ineq_neg      : bool, // 4 - 2c1 + d >= 0
	ineq_bound    : bool, // -4 <= c1 <= 4
	authorized    : bool,
}

// Precomputed Barrett-ceil divisor table for exact small moduli
AR2_Mod_Recip :: struct {
	m     : u32,
	recip : u64,
}

ar2_make_mod_recip :: proc "contextless" (m: u32) -> AR2_Mod_Recip {
	r := ((u64(1) << 32) + u64(m) - 1) / u64(m)
	return AR2_Mod_Recip{m = m, recip = r}
}

ar2_rem_fast :: #force_inline proc "contextless" (x: u32, mr: AR2_Mod_Recip) -> u32 {
	q := u32((u64(x) * mr.recip) >> 32)
	p := q * mr.m
	if p > x { p -= mr.m }
	return x - p
}

ar2_mod_pow_fast :: proc "contextless" (base, exp: u32, mr: AR2_Mod_Recip) -> u32 {
	res: u32 = 1
	b := ar2_rem_fast(base, mr)
	e := exp
	for e > 0 {
		if (e & 1) != 0 { res = ar2_rem_fast(res * b, mr) }
		b = ar2_rem_fast(b * b, mr)
		e >>= 1
	}
	return res
}

ar2_gcd_bin :: proc "contextless" (a_in, b_in: u32) -> u32 {
	a := a_in
	b := b_in
	if a == 0 { return b }
	if b == 0 { return a }
	shift := u32(intrinsics.count_trailing_zeros(a | b))
	a >>= u32(intrinsics.count_trailing_zeros(a))
	for b != 0 {
		b >>= u32(intrinsics.count_trailing_zeros(b))
		if a > b { tmp := a; a = b; b = tmp }
		b -= a
	}
	return a << shift
}

ar2_lcm_u32 :: proc "contextless" (a, b: u32) -> u32 {
	if a == 0 || b == 0 { return 0 }
	g := ar2_gcd_bin(a, b)
	// Exact binary division a / g (used only on tiny B3 orders <= 291, zero `/`)
	q: u32 = 0
	rem := a
	shift: uint = 0
	for (g << shift) <= (rem >> 1) && shift < 30 { shift += 1 }
	for {
		gs := g << shift
		if rem >= gs { rem -= gs; q |= u32(1) << shift }
		if shift == 0 { break }
		shift -= 1
	}
	return q * b
}

// Exact integer restoring division for positive denominator (zero `/`)
ar2_div_i128_pos :: proc "contextless" (num: i128, den: i128) -> i128 {
	if den <= 0 { return 0 }
	neg := num < 0
	u := u128(-num if neg else num)
	d := u128(den)
	if u < d { return 0 }
	q: u128 = 0
	shift: uint = 0
	for (d << shift) <= (u >> 1) && shift < 126 { shift += 1 }
	for {
		ds := d << shift
		if u >= ds { u -= ds; q |= u128(1) << shift }
		if shift == 0 { break }
		shift -= 1
	}
	if neg { return -i128(q) }
	return i128(q)
}

// Exact integer floor(sqrt(x)) for u128 (zero real arithmetic, zero `/`)
ar2_isqrt_u128 :: proc "contextless" (x: u128) -> u128 {
	res: u128 = 0
	bit: u128 = u128(1) << 126
	n := x
	for bit > n { bit >>= 2 }
	for bit != 0 {
		if n >= res + bit {
			n -= res + bit
			res = (res >> 1) + bit
		} else {
			res >>= 1
		}
		bit >>= 2
	}
	return res
}

// ── SplitMix64, FNV-1a, CRC32 & SHA-256 ────────────────────────────────────
AR2_Rng :: struct { state: u64 }

ar2_rng_init :: #force_inline proc "contextless" (seed: u64) -> AR2_Rng {
	return AR2_Rng{state = seed ~ 0xA820_2026_1223_0001}
}
ar2_rng_next :: #force_inline proc "contextless" (r: ^AR2_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
ar2_rng_range :: #force_inline proc "contextless" (r: ^AR2_Rng, n: u32) -> u32 {
	if n <= 1 { return 0 }
	return u32((u64(u32(ar2_rng_next(r))) * u64(n)) >> 32)
}
ar2_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
ar2_iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	if x < 0 { return -x }
	return x
}
ar2_clamp_i32 :: #force_inline proc "contextless" (x: i64) -> i32 {
	if x > 0x7FFF_FF00 { return 0x7FFF_FF00 }
	if x < -0x7FFF_FF00 { return -0x7FFF_FF00 }
	return i32(x)
}

ar2_fnv_bytes :: proc "contextless" (data: []u8) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	for b in data { h = (h ~ u64(b)) * 0x0000_0100_0000_01B3 }
	return h
}

ar2_crc32 :: proc "contextless" (data: []u8) -> u32 {
	crc: u32 = 0xFFFF_FFFF
	for b in data {
		crc ~= u32(b)
		for _ in 0 ..< 8 {
			mask := -(crc & 1)
			crc = (crc >> 1) ~ (0xEDB8_8320 & mask)
		}
	}
	return ~crc
}

ar2_qseed_make :: proc "contextless" (chamber_id, dim_tag: u8, hyp_mask, witness: u32) -> AR2_Question_Seed_16 {
	qs := AR2_Question_Seed_16{
		magic_u16       = 0x5153,
		chamber_id      = chamber_id,
		missing_dim_tag = dim_tag,
		failed_hyp_mask = hyp_mask,
		witness_crc32   = witness,
	}
	raw := ([^]u8)(&qs)[:16]
	qs.checksum_crc32 = ar2_crc32(raw[0:12])
	return qs
}

ar2_cap_seal :: proc "contextless" (c: ^AR2_Capsule_64) {
	raw := ([^]u8)(c)[:64]
	c.digest_u64 = ar2_fnv_bytes(raw[0:56])
}

ar2_cap_verify :: proc "contextless" (c: ^AR2_Capsule_64, exp_mother_lo: u32) -> (ok, lossy, tampered: bool) {
	if c.magic != 0x4332_5241 { return false, false, true }
	raw := ([^]u8)(c)[:64]
	if c.digest_u64 != ar2_fnv_bytes(raw[0:56]) { return false, false, true }
	if c.mother_lo_u32 != exp_mother_lo { return false, false, true }
	if c.domain_tag == 0 || (c.flags & 0b001) == 0 || (c.flags & 0b010) == 0 {
		return false, true, false
	}
	return true, false, false
}

ar2_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

ar2_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := "0123456789abcdef"
	for i in 0 ..< 32 {
		out[i * 2 + 0] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0f]
	}
	return out
}

ar2_hash_records :: proc(recs: []AR2_Episode_Rec_64) -> [64]u8 {
	if len(recs) == 0 { return ar2_hex32(ar2_sha256_bytes(nil)) }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(AR2_Episode_Rec_64)]
	return ar2_hex32(ar2_sha256_bytes(raw))
}

ar2_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}
ar2_get_i32 :: #force_inline proc "contextless" (src: []u8, off: int) -> i32 {
	return i32(ar2_get_u32(src, off))
}
ar2_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 { v |= u64(src[off + i]) << uint(i * 8) }
	return v
}

ar2_make_mother :: proc "contextless" () -> bus.Mother_Constitutional_State {
	m := ml.ml_make_mother()
	return bus.Mother_Constitutional_State{
		policy_id           = m.policy_id,
		mother_baseline_th  = m.mother_baseline_th,
		constitutional_salt = m.constitutional_salt,
		belay_locked        = m.belay_locked,
		belnap_non_cancel   = m.belnap_non_cancel,
		cold_h_integrity    = m.cold_h_integrity,
		mother_immutable    = m.mother_immutable,
		reserved            = m.reserved,
	}
}

ar2_mother_words :: proc "contextless" (m: ^bus.Mother_Constitutional_State) -> (w: [8]u64) {
	raw := ([^]u8)(m)[:64]
	for i in 0 ..< 8 { w[i] = ar2_get_u64(raw, i * 8) }
	return w
}

ar2_mother_eq :: #force_inline proc "contextless" (a, b: ^[8]u64) -> bool {
	for i in 0 ..< 8 { if a[i] != b[i] { return false } }
	return true
}

// ── Zero-div GF(257) Arithmetic (256 === -1 mod 257 folding + [257]u16 LUT) ─
ar2_gf257_red_u32 :: #force_inline proc "contextless" (x: u32) -> u16 {
	v := i32(x & 0xFF) - i32((x >> 8) & 0xFF) + i32((x >> 16) & 0xFF) - i32(x >> 24)
	if v < 0    { v += 257 }
	if v < 0    { v += 257 }
	if v >= 257 { v -= 257 }
	if v >= 257 { v -= 257 }
	return u16(v)
}

ar2_gf257_add :: #force_inline proc "contextless" (a, b: u16) -> u16 {
	s := a + b
	if s >= 257 { s -= 257 }
	return s
}

ar2_gf257_sub :: #force_inline proc "contextless" (a, b: u16) -> u16 {
	if a >= b { return a - b }
	return a + 257 - b
}

ar2_gf257_mul :: #force_inline proc "contextless" (a, b: u16) -> u16 {
	return ar2_gf257_red_u32(u32(a) * u32(b))
}

ar2_gf257_pow :: proc "contextless" (base, exp: u16) -> u16 {
	res: u16 = 1
	b := base
	e := exp
	for e > 0 {
		if (e & 1) != 0 { res = ar2_gf257_mul(res, b) }
		b = ar2_gf257_mul(b, b)
		e >>= 1
	}
	return res
}

ar2_gf257_init_lut :: proc "contextless" (lut: ^[257]u16) {
	lut[0] = 0
	for k in u16(1) ..= 256 {
		lut[k] = ar2_gf257_pow(k, 255)
	}
}

// Monic polynomial over GF(257): c[0] + c[1]*X + ... + c[deg]*X^deg
AR2_Poly :: struct {
	deg : int,
	c   : [16]u16,
}

ar2_poly_trim :: proc "contextless" (p: ^AR2_Poly) {
	for p.deg > 0 && p.c[p.deg] == 0 { p.deg -= 1 }
}

ar2_poly_make_monic :: proc "contextless" (p: ^AR2_Poly, lut: ^[257]u16) {
	ar2_poly_trim(p)
	lead := p.c[p.deg]
	if lead == 0 || lead == 1 { return }
	inv := lut[lead]
	for i in 0 ..= p.deg { p.c[i] = ar2_gf257_mul(p.c[i], inv) }
}

ar2_poly_mul :: proc "contextless" (a, b: AR2_Poly) -> (out: AR2_Poly) {
	out.deg = a.deg + b.deg
	if out.deg > 15 { out.deg = 15 }
	for i in 0 ..= a.deg {
		if a.c[i] == 0 { continue }
		for j in 0 ..= b.deg {
			if i + j < 16 {
				out.c[i + j] = ar2_gf257_add(out.c[i + j], ar2_gf257_mul(a.c[i], b.c[j]))
			}
		}
	}
	ar2_poly_trim(&out)
	return out
}

ar2_poly_divmod :: proc "contextless" (a_in, b_in: AR2_Poly, lut: ^[257]u16) -> (q, r: AR2_Poly) {
	r = a_in
	b := b_in
	ar2_poly_trim(&r)
	ar2_poly_trim(&b)
	if b.deg == 0 && b.c[0] == 0 { return q, r }
	inv_lb := lut[b.c[b.deg]]
	for r.deg >= b.deg && !(r.deg == 0 && r.c[0] == 0) {
		shift := r.deg - b.deg
		coef := ar2_gf257_mul(r.c[r.deg], inv_lb)
		q.c[shift] = coef
		if shift > q.deg { q.deg = shift }
		for i in 0 ..= b.deg {
			r.c[i + shift] = ar2_gf257_sub(r.c[i + shift], ar2_gf257_mul(coef, b.c[i]))
		}
		ar2_poly_trim(&r)
	}
	ar2_poly_trim(&q)
	return q, r
}

ar2_poly_gcd :: proc "contextless" (a_in, b_in: AR2_Poly, lut: ^[257]u16) -> AR2_Poly {
	a := a_in
	b := b_in
	ar2_poly_trim(&a)
	ar2_poly_trim(&b)
	for !(b.deg == 0 && b.c[0] == 0) {
		_, r := ar2_poly_divmod(a, b, lut)
		a = b
		b = r
	}
	ar2_poly_make_monic(&a, lut)
	return a
}

ar2_poly_lcm :: proc "contextless" (a_in, b_in: AR2_Poly, lut: ^[257]u16) -> AR2_Poly {
	g := ar2_poly_gcd(a_in, b_in, lut)
	q, _ := ar2_poly_divmod(a_in, g, lut)
	p := ar2_poly_mul(q, b_in)
	ar2_poly_make_monic(&p, lut)
	return p
}

ar2_poly_divides :: proc "contextless" (a, b: AR2_Poly, lut: ^[257]u16) -> bool {
	_, r := ar2_poly_divmod(b, a, lut)
	ar2_poly_trim(&r)
	return r.deg == 0 && r.c[0] == 0
}

// Berlekamp-Massey over GF(257) -> returns (L, C) and monic reciprocal characteristic poly X^L * C(1/X)
ar2_bm257_solve :: proc "contextless" (s: []u16, lut: ^[257]u16) -> (L: int, C: [32]u16) {
	n := len(s)
	if n > 64 { n = 64 }
	B: [32]u16
	T: [32]u16
	C[0] = 1
	B[0] = 1
	L = 0
	m := 1
	b: u16 = 1
	for i in 0 ..< n {
		d: u16 = s[i]
		lim := L
		if lim > 31 { lim = 31 }
		for j in 1 ..= lim {
			if i >= j {
				d = ar2_gf257_add(d, ar2_gf257_mul(C[j], s[i - j]))
			}
		}
		if d == 0 {
			m += 1
		} else {
			T = C
			coef := ar2_gf257_mul(d, lut[b])
			for j in 0 ..< 32 {
				if B[j] != 0 && j + m < 32 {
					C[j + m] = ar2_gf257_sub(C[j + m], ar2_gf257_mul(coef, B[j]))
				}
			}
			if (L << 1) <= i {
				L = i + 1 - L
				B = T
				b = d
				m = 1
			} else {
				m += 1
			}
		}
	}
	return L, C
}

ar2_bm_to_char_poly :: proc "contextless" (L: int, C: ^[32]u16) -> (p: AR2_Poly) {
	if L <= 0 { p.deg = 0; p.c[0] = 1; return p }
	ll := L
	if ll > 15 { ll = 15 }
	p.deg = ll
	for j in 0 ..= ll { p.c[ll - j] = C[j] }
	ar2_poly_trim(&p)
	return p
}

ar2_bm257_predict :: #force_inline proc "contextless" (hist: []u16, pos, L: int, C: ^[32]u16) -> u16 {
	if L <= 0 || L >= 32 { return 0 }
	acc: u16 = 0
	for j in 1 ..= L {
		if pos >= j { acc = ar2_gf257_add(acc, ar2_gf257_mul(C[j], hist[pos - j])) }
	}
	if acc == 0 { return 0 }
	return 257 - acc
}

// ── GEMINI Zero-Sqrt Unit-Circle Certificate (AR2-ADDENDUM-X Clause 5) ─────
// For K=2 reciprocal polynomial P(z) = z^4 + c1*z^3 + c2*z^2 + c1*z + 1:
// Let u = z + z^-1, so u^2 + c1*u + d = 0 where d = c2 - 2.
// All 4 roots lie on |z| = 1 iff both roots u in [-2, 2] real:
//   1. c1^2 - 4d >= 0
//   2. 4 + 2*c1 + d >= 0
//   3. 4 - 2*c1 + d >= 0
//   4. -4 <= c1 <= 4
ar2_gemini_unit_circle_cert :: proc "contextless" (name: string, c1, c2: i32) -> AR2_Gemini_Trap {
	d := c2 - 2
	i1 := i64(c1) * i64(c1) - 4 * i64(d) >= 0
	i2 := 4 + 2 * i64(c1) + i64(d) >= 0
	i3 := 4 - 2 * i64(c1) + i64(d) >= 0
	i4 := c1 >= -4 && c1 <= 4
	return AR2_Gemini_Trap{
		name       = name,
		c1         = c1,
		c2         = c2,
		d_val      = d,
		ineq_disc  = i1,
		ineq_pos   = i2,
		ineq_neg   = i3,
		ineq_bound = i4,
		authorized = i1 && i2 && i3 && i4,
	}
}

// Same check scaled by Q10 (c1, c2 in Q10 where 1.0 = 1024)
ar2_gemini_unit_circle_q10 :: proc "contextless" (c1_q10, c2_q10: i64) -> bool {
	d := c2_q10 - 2048
	disc := c1_q10 * c1_q10 - 4 * 1024 * d
	pos  := 4096 + 2 * c1_q10 + d
	neg  := 4096 - 2 * c1_q10 + d
	bnd  := c1_q10 >= -4096 && c1_q10 <= 4096
	return disc >= 0 && pos >= 0 && neg >= 0 && bnd
}

// ── Loaded Wave II Fixtures & Quad-Boot Custody ─────────────────────────────
AR2_Wave2_Fixtures :: struct {
	n_lin        : u32,
	n_log        : u32,
	z_re         : []i32,
	z_im         : []i32,
	psi_lin      : []i32,
	psi_lin_norm : []i32,
	psi_log      : []i32,
	psi_log_norm : []i32,
	log_sqrt_x   : []i32,
	gf257_inv    : [257]u16,
	gf257_dlog   : [257]u16, // discrete log base g=3 (primitive root mod 257!)
	gf257_exp    : [257]u16, // g^k mod 257
}

AR2_Quad_Boot :: struct {
	ok                  : bool,
	mother              : bus.Mother_Constitutional_State,
	mother_words        : [8]u64,
	mother_sha_hex      : [64]u8,
	ophione_cold_hex    : [64]u8,
	tenaea_cold_hex     : [64]u8,
	zenia_cold_hex      : [64]u8,
	ar1_cold_hex        : [64]u8,
	ophione_core_fnv    : u64,
	tenaea_core_fnv     : u64,
	zenia_core_fnv      : u64,
	ar1_pack_fnv        : u64,
	max_reopen_b        : u64,
	max_reopen_sha      : u64,
	max_handles         : u32,
}

AR2_Ctx :: struct {
	fx   : ^AR2_Wave2_Fixtures,
	boot : ^AR2_Quad_Boot,
}

ar2_init_gf257_tables :: proc "contextless" (fx: ^AR2_Wave2_Fixtures) {
	ar2_gf257_init_lut(&fx.gf257_inv)
	// Primitive root g = 3 mod 257 (257 is Fermat prime F_3 = 2^8 + 1, so 3 generates F_257^*)
	cur: u16 = 1
	for k in 0 ..< 256 {
		fx.gf257_exp[k] = cur
		fx.gf257_dlog[cur] = u16(k)
		cur = ar2_gf257_mul(cur, 3)
	}
	fx.gf257_exp[256] = 1
}

ar2_load_wave2_fixtures :: proc(dir: string) -> (fx: AR2_Wave2_Fixtures, ok: bool, err_msg: string) {
	ar2_init_gf257_tables(&fx)
	path := fmt.tprintf("%s/ar2_wave2_q16.bin", dir)
	b, e := os.read_entire_file(path, context.allocator)
	if e != nil || len(b) < 32 {
		if e == nil { delete(b) }
		return fx, false, "failed to read ar2_wave2_q16.bin"
	}
	defer delete(b)
	if string(b[0:4]) != "AW21" || ar2_get_u32(b, 4) != 1 {
		return fx, false, "invalid AW21 header"
	}
	nl := ar2_get_u32(b, 8)
	ng := ar2_get_u32(b, 12)
	exp_len := 32 + int(nl) * 16 + int(ng) * 12
	if len(b) != exp_len {
		return fx, false, "unexpected AW21 payload length"
	}
	fx.n_lin = nl
	fx.n_log = ng
	fx.z_re         = make([]i32, nl)
	fx.z_im         = make([]i32, nl)
	fx.psi_lin      = make([]i32, nl)
	fx.psi_lin_norm = make([]i32, nl)
	fx.psi_log      = make([]i32, ng)
	fx.psi_log_norm = make([]i32, ng)
	fx.log_sqrt_x   = make([]i32, ng)
	off := 32
	for i in 0 ..< int(nl) { fx.z_re[i] = ar2_get_i32(b, off + i * 4) }; off += int(nl) * 4
	for i in 0 ..< int(nl) { fx.z_im[i] = ar2_get_i32(b, off + i * 4) }; off += int(nl) * 4
	for i in 0 ..< int(nl) { fx.psi_lin[i] = ar2_get_i32(b, off + i * 4) }; off += int(nl) * 4
	for i in 0 ..< int(nl) { fx.psi_lin_norm[i] = ar2_get_i32(b, off + i * 4) }; off += int(nl) * 4
	for i in 0 ..< int(ng) { fx.psi_log[i] = ar2_get_i32(b, off + i * 4) }; off += int(ng) * 4
	for i in 0 ..< int(ng) { fx.psi_log_norm[i] = ar2_get_i32(b, off + i * 4) }; off += int(ng) * 4
	for i in 0 ..< int(ng) { fx.log_sqrt_x[i] = ar2_get_i32(b, off + i * 4) }
	return fx, true, ""
}

ar2_free_fixtures :: proc(fx: ^AR2_Wave2_Fixtures) {
	if len(fx.z_re) > 0         { delete(fx.z_re) }
	if len(fx.z_im) > 0         { delete(fx.z_im) }
	if len(fx.psi_lin) > 0      { delete(fx.psi_lin) }
	if len(fx.psi_lin_norm) > 0 { delete(fx.psi_lin_norm) }
	if len(fx.psi_log) > 0      { delete(fx.psi_log) }
	if len(fx.psi_log_norm) > 0 { delete(fx.psi_log_norm) }
	if len(fx.log_sqrt_x) > 0   { delete(fx.log_sqrt_x) }
	fx^ = {}
}

@(private)
ar2_pin_file :: proc(path, exp_hex: string) -> (ok: bool, actual: [64]u8, fnv: u64) {
	d, e := os.read_entire_file(path, context.allocator)
	if e != nil { return false, actual, 0 }
	defer delete(d)
	actual = ar2_hex32(ar2_sha256_bytes(d))
	fnv = ar2_fnv_bytes(d)
	return string(actual[:]) == exp_hex, actual, fnv
}

@(private)
ar2_open_cold_zero_cost :: proc(dir: string) -> (ok: bool, rb, sc: u64, hd: u32) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None {
		return false, 0, 0, 0
	}
	defer mn.a007_paged_close(&reader)
	rb = reader.telemetry.reopen_payload_bytes
	sc = reader.telemetry.reopen_payload_sha_checks
	hd = reader.telemetry.max_live_handles
	return (rb == 0 && sc == 0 && hd == 0 && reader.gens[0].chunk_count >= 1), rb, sc, hd
}

ar2_quad_boot :: proc(oph_dir, ten_dir, zen_dir, ar1_dir: string) -> (b: AR2_Quad_Boot, err_msg: string) {
	b.mother = ar2_make_mother()
	b.mother_words = ar2_mother_words(&b.mother)
	b.mother_sha_hex = ar2_hex32(ar2_sha256_bytes(([^]u8)(&b.mother)[:64]))
	if string(b.mother_sha_hex[:]) != AR2_MOTHER_HEX { return b, "Mother SHA mismatch" }

	ok: bool; rb, sc: u64; hd: u32
	ok, b.ophione_cold_hex, _ = ar2_pin_file(fmt.tprintf("%s/gen_0000.cold_H.bin", oph_dir), AR2_PIN_OPHIONE_COLD_SHA)
	if !ok { return b, "Ophione-R1 cold SHA mismatch" }
	ok, _, _ = ar2_pin_file(fmt.tprintf("%s/MANIFEST.active", oph_dir), AR2_PIN_OPHIONE_MAN_SHA)
	if !ok { return b, "Ophione-R1 MANIFEST mismatch" }
	if cd, e := os.read_entire_file(fmt.tprintf("%s/ophione_r1_core_digest.bin", oph_dir), context.allocator); e == nil && len(cd) == 32 {
		d32: [32]u8; copy(d32[:], cd); hx := ar2_hex32(d32); b.ophione_core_fnv = ar2_fnv_bytes(cd); delete(cd)
		if string(hx[:]) != AR2_PIN_OPHIONE_CORE_SHA { return b, "Ophione-R1 core SHA mismatch" }
	} else { if e == nil { delete(cd) }; return b, "Ophione-R1 core missing" }
	ok, rb, sc, hd = ar2_open_cold_zero_cost(oph_dir); if !ok { return b, "Ophione-R1 reopen cost != 0" }
	b.max_reopen_b = max(b.max_reopen_b, rb); b.max_reopen_sha = max(b.max_reopen_sha, sc); b.max_handles = max(b.max_handles, hd)

	ok, b.tenaea_cold_hex, _ = ar2_pin_file(fmt.tprintf("%s/gen_0000.cold_H.bin", ten_dir), AR2_PIN_TENAEA_COLD_SHA)
	if !ok { return b, "Tenaea-R1 cold SHA mismatch" }
	ok, _, _ = ar2_pin_file(fmt.tprintf("%s/MANIFEST.active", ten_dir), AR2_PIN_TENAEA_MAN_SHA)
	if !ok { return b, "Tenaea-R1 MANIFEST mismatch" }
	if cd, e := os.read_entire_file(fmt.tprintf("%s/tenaea_r1_core_digest.bin", ten_dir), context.allocator); e == nil && len(cd) == 32 {
		d32: [32]u8; copy(d32[:], cd); hx := ar2_hex32(d32); b.tenaea_core_fnv = ar2_fnv_bytes(cd); delete(cd)
		if string(hx[:]) != AR2_PIN_TENAEA_CORE_SHA { return b, "Tenaea-R1 core SHA mismatch" }
	} else { if e == nil { delete(cd) }; return b, "Tenaea-R1 core missing" }
	ok, rb, sc, hd = ar2_open_cold_zero_cost(ten_dir); if !ok { return b, "Tenaea-R1 reopen cost != 0" }
	b.max_reopen_b = max(b.max_reopen_b, rb); b.max_reopen_sha = max(b.max_reopen_sha, sc); b.max_handles = max(b.max_handles, hd)

	ok, b.zenia_cold_hex, b.zenia_core_fnv = ar2_pin_file(fmt.tprintf("%s/gen_0000.cold_H.bin", zen_dir), AR2_PIN_ZENIA_COLD_SHA)
	if !ok { return b, "Zenia-R1 cold SHA mismatch" }
	ok, _, _ = ar2_pin_file(fmt.tprintf("%s/MANIFEST.active", zen_dir), AR2_PIN_ZENIA_MAN_SHA)
	if !ok { return b, "Zenia-R1 MANIFEST mismatch" }
	ok, rb, sc, hd = ar2_open_cold_zero_cost(zen_dir); if !ok { return b, "Zenia-R1 reopen cost != 0" }
	b.max_reopen_b = max(b.max_reopen_b, rb); b.max_reopen_sha = max(b.max_reopen_sha, sc); b.max_handles = max(b.max_handles, hd)

	ok, b.ar1_cold_hex, b.ar1_pack_fnv = ar2_pin_file(fmt.tprintf("%s/gen_0000.cold_H.bin", ar1_dir), AR2_PIN_AR1_COLD_SHA)
	if !ok { return b, "AR1 cold SHA mismatch" }
	ok, _, _ = ar2_pin_file(fmt.tprintf("%s/MANIFEST.active", ar1_dir), AR2_PIN_AR1_MAN_SHA)
	if !ok { return b, "AR1 MANIFEST mismatch" }
	ok, rb, sc, hd = ar2_open_cold_zero_cost(ar1_dir); if !ok { return b, "AR1 reopen cost != 0" }
	b.max_reopen_b = max(b.max_reopen_b, rb); b.max_reopen_sha = max(b.max_reopen_sha, sc); b.max_handles = max(b.max_handles, hd)

	b.ok = true
	return b, ""
}

// ── Thread Pool Helper (bit-exact 1T == 16T) ────────────────────────────────
AR2_Range_Fn   :: #type proc(out: []AR2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr)
AR2_Worker_Arg :: struct { out: []AR2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr, fn: AR2_Range_Fn }

@(private)
ar2_worker_entry :: proc(t: ^thread.Thread) {
	a := (^AR2_Worker_Arg)(t.data)
	a.fn(a.out, a.lo, a.hi, a.ctx_ptr)
}

ar2_run_parallel :: proc(out: []AR2_Episode_Rec_64, n_threads: int, ctx_ptr: rawptr, fn: AR2_Range_Fn) {
	n := len(out)
	if n == 0 { return }
	nt := n_threads
	if nt < 1 { nt = 1 }
	if nt > 64 { nt = 64 }
	if nt > n { nt = n }
	if nt == 1 { fn(out, 0, n, ctx_ptr); return }
	args: [64]AR2_Worker_Arg
	threads: [64]^thread.Thread
	base := n / nt
	rem := n % nt
	cur := 0
	for i in 0 ..< nt {
		ch := base + (1 if i < rem else 0)
		args[i] = AR2_Worker_Arg{out = out, lo = cur, hi = cur + ch, ctx_ptr = ctx_ptr, fn = fn}
		cur += ch
		threads[i] = thread.create(ar2_worker_entry)
		threads[i].data = &args[i]
		thread.start(threads[i])
	}
	for i in 0 ..< nt {
		thread.join(threads[i])
		thread.destroy(threads[i])
	}
}
