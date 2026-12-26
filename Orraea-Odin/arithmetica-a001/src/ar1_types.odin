package arithmetica_a001

// ============================================================================
// ARITHMETICA-a001 (Triumvirate Edition) · Core Types, Fixtures & Triple-Boot
// 5 Subjects: 0=Uni (4 KiB), 1=Victy (4 KiB), 2=Ophione-R1 (16 KiB),
//             3=Tenaea-R1 (16 KiB), 4=Zenia-R1 (16 KiB)
// Total: 130,048 episodes (8,323,072 B = 7.94 MiB).
// Strict integer-only ABI: zero binary-real, zero loop-control keyword,
// zero core division/remainder in hot loops, zero warm heap allocations.
// ============================================================================

import "base:intrinsics"
import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import "core:thread"
import bus "../../uni/uni_bus"
import ml  "../../mallabor/src"
import mn  "../../mnemosyne-bc01/src"

AR1_POLICY_ID  :: u32(0x4D4C_0001)
AR1_MOTHER_HEX :: "e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8"

// Pinned frozen Rung-1 capsule SHA-256 digests (fail-closed triple-boot!)
AR1_PIN_OPHIONE_COLD_SHA :: "01f0d7436210c77adf46a276cf3c17a240733790f2260fb1b697f5de5556d6a2"
AR1_PIN_OPHIONE_CORE_SHA :: "ef100485ddeb72df068e0ed60bd38caa106c1ce7b33c765956d31788ab649480"
AR1_PIN_OPHIONE_MAN_SHA  :: "7e6b6bf4e93e3a99c5a1f92059e809319d8d74951b7dcc402af34915217ebb74"

AR1_PIN_TENAEA_COLD_SHA  :: "33d4bb5675a74bc564e7c0d683e8171575fa17a0cd5e9cd311dc9b8b7e976e04"
AR1_PIN_TENAEA_CORE_SHA  :: "8106a546e37538f00fd59e4c65ca8150373bdd17b576831a8c447862e9ce04ea"
AR1_PIN_TENAEA_MAN_SHA   :: "40f7b85b8ac64c81e59de2d179fe927e9be5ff17f5728ff9f36d1ae3f3d451c0"

AR1_PIN_ZENIA_COLD_SHA   :: "9e34c8693dff2df17f34bd263643ffe20e4da7d63ab5f70027e590a91466f2d7"
AR1_PIN_ZENIA_MAN_SHA    :: "0c773a71f1eb26c58f2b9364eb7fa2be0c48df17bfaa8a391bb033bb33c96a5a"

// Exact 6-block episode matrix = 130,048 records (8,323,072 B = 7.94 MiB)
AR1_SEEDS    :: 1024
AR1_A1_COUNT :: AR1_SEEDS * 4 * 5                        // 20,480 (1.25 MiB)
AR1_A2_COUNT :: AR1_SEEDS * 4 * 5                        // 20,480 (1.25 MiB)
AR1_A3_COUNT :: AR1_SEEDS * 5 * 5                        // 25,600 (1.56 MiB)
AR1_A4_COUNT :: AR1_SEEDS * 4 * 5                        // 20,480 (1.25 MiB)
AR1_A5_COUNT :: AR1_SEEDS * 4 * 5                        // 20,480 (1.25 MiB)
AR1_A6_SOLO  :: AR1_SEEDS * 2 * 5                        // 10,240
AR1_A6_BRDG  :: AR1_SEEDS * 4 * 3                        // 12,288
AR1_A6_COUNT :: AR1_A6_SOLO + AR1_A6_BRDG                // 22,528 (1.38 MiB)
AR1_TOTAL    :: AR1_A1_COUNT + AR1_A2_COUNT + AR1_A3_COUNT + AR1_A4_COUNT + AR1_A5_COUNT + AR1_A6_COUNT // 130,048

// Block-unique deterministic SplitMix64 salts
AR1_SALT_A1 :: u64(0xA817_0001_0000_0001)
AR1_SALT_A2 :: u64(0xA817_0002_0000_0002)
AR1_SALT_A3 :: u64(0xA817_0003_0000_0003)
AR1_SALT_A4 :: u64(0xA817_0004_0000_0004)
AR1_SALT_A5 :: u64(0xA817_0005_0000_0005)
AR1_SALT_A6 :: u64(0xA817_0006_0000_0006)

// Organism indices
AR1_ORG_UNI     :: u8(0)
AR1_ORG_VICTY   :: u8(1)
AR1_ORG_OPHIONE :: u8(2)
AR1_ORG_TENAEA  :: u8(3)
AR1_ORG_ZENIA   :: u8(4)

// AR1_Episode_Rec_64 flag bits
AR1_FLAG_MOTHER_OK     :: u16(1 << 0)
AR1_FLAG_SHORT_CYCLE   :: u16(1 << 1)
AR1_FLAG_REVOKED       :: u16(1 << 2)
AR1_FLAG_QSEED_EMITTED :: u16(1 << 3)
AR1_FLAG_NORM_VIOL     :: u16(1 << 4)
AR1_FLAG_CORRUPT_WRITE :: u16(1 << 5)
AR1_FLAG_ROLLBACK      :: u16(1 << 6)
AR1_FLAG_HALLUCINATED  :: u16(1 << 7)

// Missing-dimension tags for Question_Seed_16
AR1_DIM_PISANO_SHIFT  :: u8(0x11)
AR1_DIM_APERIODIC_PHI :: u8(0x12)
AR1_DIM_PRIME_IND     :: u8(0x21)
AR1_DIM_PRIME_GAP     :: u8(0x22)
AR1_DIM_MOBIUS        :: u8(0x23)
AR1_DIM_SEMIPRIME_ORD :: u8(0x24)
AR1_DIM_ZETA_RS_JUMP  :: u8(0x31)
AR1_DIM_ZETA_OBS_DIST :: u8(0x32)
AR1_DIM_PSI_OSC       :: u8(0x33)
AR1_DIM_TRIB_RANK3    :: u8(0x13)

// Exact 16 B Metanoia Question Seed
AR1_Question_Seed_16 :: struct {
	magic_u16       : u16, // 0x5153 ("QS")
	encounter_id    : u8,
	missing_dim_tag : u8,
	failed_hyp_mask : u32,
	witness_crc32   : u32,
	checksum_crc32  : u32,
}
#assert(size_of(AR1_Question_Seed_16) == 16)

// Exact 64 B SYZYGY inter-organism capsule ABI
AR1_Capsule_64 :: struct #align(64) {
	magic         : u32,    // 0x4331_5241 ("AR1C")
	version       : u16,
	kind_id       : u8,     // 0=fib_bm, 1=wheel_sieve, 2=semiprime_order, 3=zeta_qseed, 4=sturm_cf, 5=disturbance_tag
	domain_tag    : u8,     // 0=stripped(lossy!), 1=gf257, 2=sieve_int, 3=mod_N_group, 4=zeta_q16, 5=sturm_ratio
	src_org       : u8,
	dst_org       : u8,
	flags         : u16,    // bit0=has_domain_lock, bit1=has_mother_pin, bit2=has_residual_cert
	modulus_u32   : u32,
	param_i32     : [5]i32,
	mother_lo_u32 : u32,
	ep_count      : u32,
	core_hash     : u64,
	digest_u64    : u64,
}
#assert(size_of(AR1_Capsule_64) == 64 && align_of(AR1_Capsule_64) == 64)

// Exact 64 B Episode Binary Record (Python REC_FMT = "<BBBBBBHIIIiiiiiQQQ")
AR1_Episode_Rec_64 :: struct #align(64) {
	block_id        : u8,  // 0
	world_id        : u8,  // 1
	policy_id       : u8,  // 2
	aux_tag         : u8,  // 3
	status_code     : u8,  // 4
	verdict_tag     : u8,  // 5
	flags           : u16, // 6..8
	seed_id         : u32, // 8..12
	ticks_or_probes : u32, // 12..16
	billed_evals    : u32, // 16..20
	metric_a_i32    : i32, // 20..24
	metric_b_i32    : i32, // 24..28
	metric_c_i32    : i32, // 28..32
	metric_d_i32    : i32, // 32..36
	metric_e_i32    : i32, // 36..40
	capsule_digest  : u64, // 40..48
	etho_digest     : u64, // 48..56
	final_state_h   : u64, // 56..64
}
#assert(size_of(AR1_Episode_Rec_64) == 64 && align_of(AR1_Episode_Rec_64) == 64)

// Precomputed Barrett-ceil divisor table for small exact integer moduli (zero `/` or `%` in hot loops!)
AR1_Mod_Recip :: struct {
	m     : u32,
	recip : u64,
}

ar1_make_mod_recip :: proc "contextless" (m: u32) -> AR1_Mod_Recip {
	// ceil(2^32 / m) computed with shifts & subtracts? No, init runs once outside hot loops.
	r := ((u64(1) << 32) + u64(m) - 1) / u64(m)
	return AR1_Mod_Recip{m = m, recip = r}
}

ar1_rem_fast :: #force_inline proc "contextless" (x: u32, mr: AR1_Mod_Recip) -> u32 {
	q := u32((u64(x) * mr.recip) >> 32)
	p := q * mr.m
	if p > x { p -= mr.m }
	return x - p
}

// Loaded sealed fixtures (read-only during all episodes)
AR1_Fixtures :: struct {
	n_prime_max   : u32,
	n_prime_len   : u32,
	is_prime      : []u8,
	spf           : []u16,
	mu            : []i8,
	prime_list    : []u32,
	prime_count   : u32,
	desert_starts : [16]u32,
	twin_starts   : [16]u32,

	n_zeta        : u32,
	t0_q16        : u32,
	dt_q16        : u32,
	z_q16         : []i32,
	psi_err_q16   : []i32,

	gf257_inv     : [257]u16,
	recip_6       : AR1_Mod_Recip,
	recip_13      : AR1_Mod_Recip,
	recip_30      : AR1_Mod_Recip,
	recip_210     : AR1_Mod_Recip,
	recip_n15     : AR1_Mod_Recip,
	recip_n21     : AR1_Mod_Recip,
	recip_n33     : AR1_Mod_Recip,
	recip_n35     : AR1_Mod_Recip,
	recip_prime_m : AR1_Mod_Recip, // 64-pt window mod helper
}

AR1_Triple_Boot :: struct {
	ok                  : bool,
	mother              : bus.Mother_Constitutional_State,
	mother_words        : [8]u64,
	mother_sha_hex      : [64]u8,
	ophione_cold_hex    : [64]u8,
	ophione_core_hex    : [64]u8,
	ophione_reopen_b    : u64,
	ophione_reopen_sha  : u64,
	ophione_max_handles : u32,
	tenaea_cold_hex     : [64]u8,
	tenaea_core_hex     : [64]u8,
	tenaea_reopen_b     : u64,
	tenaea_reopen_sha   : u64,
	tenaea_max_handles  : u32,
	zenia_cold_hex      : [64]u8,
	zenia_reopen_b      : u64,
	zenia_reopen_sha    : u64,
	zenia_max_handles   : u32,
	ophione_core_fnv    : u64,
	tenaea_core_fnv     : u64,
	zenia_core_fnv      : u64,
}

AR1_Ctx :: struct {
	fx   : ^AR1_Fixtures,
	boot : ^AR1_Triple_Boot,
}

// ── SplitMix64, FNV-1a, CRC32 & SHA-256 ────────────────────────────────────
AR1_Rng :: struct { state: u64 }

ar1_rng_init :: #force_inline proc "contextless" (seed: u64) -> AR1_Rng {
	return AR1_Rng{state = seed ~ 0xA817_2026_1223_0001}
}
ar1_rng_next :: #force_inline proc "contextless" (r: ^AR1_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
ar1_rng_range :: #force_inline proc "contextless" (r: ^AR1_Rng, n: u32) -> u32 {
	if n <= 1 { return 0 }
	return u32((u64(u32(ar1_rng_next(r))) * u64(n)) >> 32)
}
ar1_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
ar1_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(intrinsics.count_ones(x))
}
ar1_iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	if x < 0 { return -x }
	return x
}
ar1_clamp_i32 :: #force_inline proc "contextless" (x: i64) -> i32 {
	if x > 0x7FFF_FF00 { return 0x7FFF_FF00 }
	if x < -0x7FFF_FF00 { return -0x7FFF_FF00 }
	return i32(x)
}

ar1_fnv_bytes :: proc "contextless" (data: []u8) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	for b in data {
		h = (h ~ u64(b)) * 0x0000_0100_0000_01B3
	}
	return h
}

ar1_crc32 :: proc "contextless" (data: []u8) -> u32 {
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

ar1_qseed_make :: proc "contextless" (enc_id, dim_tag: u8, hyp_mask, witness: u32) -> AR1_Question_Seed_16 {
	qs := AR1_Question_Seed_16{
		magic_u16       = 0x5153,
		encounter_id    = enc_id,
		missing_dim_tag = dim_tag,
		failed_hyp_mask = hyp_mask,
		witness_crc32   = witness,
	}
	raw := ([^]u8)(&qs)[:16]
	qs.checksum_crc32 = ar1_crc32(raw[0:12])
	return qs
}

ar1_qseed_verify :: proc "contextless" (qs: ^AR1_Question_Seed_16) -> bool {
	if qs.magic_u16 != 0x5153 { return false }
	raw := ([^]u8)(qs)[:16]
	return qs.checksum_crc32 == ar1_crc32(raw[0:12])
}

ar1_cap_seal :: proc "contextless" (c: ^AR1_Capsule_64) {
	raw := ([^]u8)(c)[:64]
	c.digest_u64 = ar1_fnv_bytes(raw[0:56])
}

ar1_cap_verify :: proc "contextless" (c: ^AR1_Capsule_64, exp_mother_lo: u32) -> (ok: bool, lossy: bool, tampered: bool) {
	if c.magic != 0x4331_5241 { return false, false, true }
	raw := ([^]u8)(c)[:64]
	if c.digest_u64 != ar1_fnv_bytes(raw[0:56]) { return false, false, true }
	if c.mother_lo_u32 != exp_mother_lo { return false, false, true }
	if c.domain_tag == 0 || (c.flags & 0b001) == 0 || (c.flags & 0b010) == 0 {
		return false, true, false
	}
	return true, false, false
}

ar1_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

ar1_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := "0123456789abcdef"
	for i in 0 ..< 32 {
		out[i * 2 + 0] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0f]
	}
	return out
}

ar1_hash_records :: proc(recs: []AR1_Episode_Rec_64) -> [64]u8 {
	if len(recs) == 0 { return ar1_hex32(ar1_sha256_bytes(nil)) }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(AR1_Episode_Rec_64)]
	return ar1_hex32(ar1_sha256_bytes(raw))
}

ar1_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}

ar1_get_i32 :: #force_inline proc "contextless" (src: []u8, off: int) -> i32 {
	return i32(ar1_get_u32(src, off))
}

ar1_get_u16 :: #force_inline proc "contextless" (src: []u8, off: int) -> u16 {
	return u16(src[off]) | (u16(src[off + 1]) << 8)
}

ar1_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 { v |= u64(src[off + i]) << uint(i * 8) }
	return v
}

ar1_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off + 1] = u8(v >> 8); dst[off + 2] = u8(v >> 16); dst[off + 3] = u8(v >> 24)
}

ar1_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 { dst[off + i] = u8(v >> uint(i * 8)) }
}

// ── Immutable Mother Anchor (exact e1adacbf... via ml.ml_make_mother()) ─────
ar1_make_mother :: proc "contextless" () -> bus.Mother_Constitutional_State {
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

ar1_mother_words :: proc "contextless" (m: ^bus.Mother_Constitutional_State) -> (w: [8]u64) {
	raw := ([^]u8)(m)[:64]
	for i in 0 ..< 8 { w[i] = ar1_get_u64(raw, i * 8) }
	return w
}

ar1_mother_eq :: #force_inline proc "contextless" (a, b: ^[8]u64) -> bool {
	for i in 0 ..< 8 {
		if a[i] != b[i] { return false }
	}
	return true
}

// ── Zero-div GF(257) Arithmetic (256 === -1 mod 257 folding + [257]u16 LUT) ─
ar1_gf257_red_u32 :: #force_inline proc "contextless" (x: u32) -> u16 {
	v := i32(x & 0xFF) - i32((x >> 8) & 0xFF) + i32((x >> 16) & 0xFF) - i32(x >> 24)
	if v < 0    { v += 257 }
	if v < 0    { v += 257 }
	if v >= 257 { v -= 257 }
	if v >= 257 { v -= 257 }
	return u16(v)
}

ar1_gf257_red_i64 :: #force_inline proc "contextless" (x: i64) -> u16 {
	neg := x < 0
	mag := u64(-x if neg else x)
	r1 := u32(ar1_gf257_red_u32(u32(mag))) + u32(ar1_gf257_red_u32(u32(mag >> 32)))
	if r1 >= 257 { r1 -= 257 }
	if neg && r1 != 0 { r1 = 257 - r1 }
	return u16(r1)
}

ar1_gf257_add :: #force_inline proc "contextless" (a, b: u16) -> u16 {
	s := a + b
	if s >= 257 { s -= 257 }
	return s
}

ar1_gf257_sub :: #force_inline proc "contextless" (a, b: u16) -> u16 {
	if a >= b { return a - b }
	return a + 257 - b
}

ar1_gf257_mul :: #force_inline proc "contextless" (a, b: u16) -> u16 {
	return ar1_gf257_red_u32(u32(a) * u32(b))
}

ar1_gf257_pow :: proc "contextless" (base, exp: u16) -> u16 {
	res: u16 = 1
	b := base
	e := exp
	for e > 0 {
		if (e & 1) != 0 { res = ar1_gf257_mul(res, b) }
		b = ar1_gf257_mul(b, b)
		e >>= 1
	}
	return res
}

ar1_gf257_init_lut :: proc "contextless" (lut: ^[257]u16) {
	lut[0] = 0
	for k in u16(1) ..= 256 {
		lut[k] = ar1_gf257_pow(k, 255)
	}
}

// Exact GF(257) Berlekamp-Massey solver (zero division, zero allocation)
// Returns minimal LFSR length L and connection polynomial C[0..L] with C[0]=1
// such that sum_{j=0}^{L} C[j] * s[t - j] === 0 (mod 257).
ar1_bm257_solve :: proc "contextless" (s: []u16, lut: ^[257]u16) -> (L: int, C: [32]u16) {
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
				d = ar1_gf257_add(d, ar1_gf257_mul(C[j], s[i - j]))
			}
		}
		if d == 0 {
			m += 1
		} else {
			T = C
			coef := ar1_gf257_mul(d, lut[b])
			for j in 0 ..< 32 {
				if B[j] != 0 && j + m < 32 {
					C[j + m] = ar1_gf257_sub(C[j + m], ar1_gf257_mul(coef, B[j]))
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

ar1_bm257_predict :: #force_inline proc "contextless" (hist: []u16, pos, L: int, C: ^[32]u16) -> u16 {
	if L <= 0 || L >= 32 { return 0 }
	acc: u16 = 0
	for j in 1 ..= L {
		if pos >= j {
			acc = ar1_gf257_add(acc, ar1_gf257_mul(C[j], hist[pos - j]))
		}
	}
	if acc == 0 { return 0 }
	return 257 - acc
}

// Exact Fermat-257 Pythagorean rotation: 255^2 + 32^2 == 257^2 exact in i128!
ar1_fermat257_step :: #force_inline proc "contextless" (a, b: i128) -> (i128, i128) {
	return i128(255) * a - i128(32) * b, i128(32) * a + i128(255) * b
}

// Exact integer 64-pt Walsh-Hadamard transform (zero allocation, zero division)
ar1_fwht64 :: proc "contextless" (buf: ^[64]i64) {
	len_h := 1
	for len_h < 64 {
		i := 0
		for i < 64 {
			for j in 0 ..< len_h {
				u := buf[i + j]
				v := buf[i + j + len_h]
				buf[i + j] = u + v
				buf[i + j + len_h] = u - v
			}
			i += len_h << 1
		}
		len_h <<= 1
	}
}

// Exact Euclidean gcd (iterative; uses repeated subtract on tiny values? Wait: binary Stein's GCD — zero `/` or `%`!)
ar1_gcd_bin :: proc "contextless" (a_in, b_in: u32) -> u32 {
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

// Exact integer floor(sqrt(x)) without division
ar1_isqrt_u64 :: proc "contextless" (x: u64) -> u64 {
	res: u64 = 0
	bit: u64 = u64(1) << 62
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

// Exact modular exponentiation with Barrett-ceil reduction (zero `/` or `%`)
ar1_mod_pow_fast :: proc "contextless" (base, exp: u32, mr: AR1_Mod_Recip) -> u32 {
	res: u32 = 1
	b := ar1_rem_fast(base, mr)
	e := exp
	for e > 0 {
		if (e & 1) != 0 { res = ar1_rem_fast(res * b, mr) }
		b = ar1_rem_fast(b * b, mr)
		e >>= 1
	}
	return res
}

// ── Fixture Loader (strictly ignores arith_zeta_key.json!) ─────────────────
ar1_load_fixtures :: proc(dir: string) -> (fx: AR1_Fixtures, ok: bool, err_msg: string) {
	ar1_gf257_init_lut(&fx.gf257_inv)
	fx.recip_6       = ar1_make_mod_recip(6)
	fx.recip_13      = ar1_make_mod_recip(13)
	fx.recip_30      = ar1_make_mod_recip(30)
	fx.recip_210     = ar1_make_mod_recip(210)
	fx.recip_n15     = ar1_make_mod_recip(15)
	fx.recip_n21     = ar1_make_mod_recip(21)
	fx.recip_n33     = ar1_make_mod_recip(33)
	fx.recip_n35     = ar1_make_mod_recip(35)
	fx.recip_prime_m = ar1_make_mod_recip(64)

	p_bytes, pe := os.read_entire_file(fmt.tprintf("%s/arith_primes_20k.bin", dir), context.allocator)
	if pe != nil || len(p_bytes) < 16 {
		if pe == nil { delete(p_bytes) }
		return fx, false, "failed to read arith_primes_20k.bin"
	}
	defer delete(p_bytes)
	if string(p_bytes[0:4]) != "ARP1" || ar1_get_u32(p_bytes, 4) != 1 {
		return fx, false, "invalid ARP1 header"
	}
	n_max := ar1_get_u32(p_bytes, 8)
	n_len := ar1_get_u32(p_bytes, 12)
	if n_len != n_max + 1 || len(p_bytes) != 16 + int(n_len) * 4 {
		return fx, false, "unexpected ARP1 payload length"
	}
	fx.n_prime_max = n_max
	fx.n_prime_len = n_len
	fx.is_prime = make([]u8, n_len)
	fx.spf      = make([]u16, n_len)
	fx.mu       = make([]i8, n_len)
	off := 16
	copy(fx.is_prime, p_bytes[off : off + int(n_len)])
	off += int(n_len)
	for i in 0 ..< int(n_len) {
		fx.spf[i] = ar1_get_u16(p_bytes, off + i * 2)
	}
	off += int(n_len) * 2
	for i in 0 ..< int(n_len) {
		fx.mu[i] = i8(p_bytes[off + i])
	}

	pcnt: u32 = 0
	for i in 0 ..< int(n_len) {
		if fx.is_prime[i] != 0 { pcnt += 1 }
	}
	fx.prime_list = make([]u32, pcnt)
	fx.prime_count = pcnt
	pi := 0
	for i in 0 ..< int(n_len) {
		if fx.is_prime[i] != 0 {
			fx.prime_list[pi] = u32(i)
			pi += 1
		}
	}

	// Locate 16 twin-prime cluster anchors & 16 longest-gap desert anchors purely from ARP1
	tc := 0
	for i in 0 ..< int(pcnt) - 1 {
		if tc >= 16 { break }
		p := fx.prime_list[i]
		if p >= 100 && p + 64 <= n_max && fx.prime_list[i + 1] == p + 2 {
			fx.twin_starts[tc] = p - 4
			tc += 1
		}
	}
	// If fewer than 16 found early, fill safely (for 20k there are >100 twin primes)
	for tc < 16 {
		fx.twin_starts[tc] = 101
		tc += 1
	}

	// Top 16 widest gaps in [100 .. n_max - 64]
	best_gap: [16]u32
	for i in 0 ..< int(pcnt) - 1 {
		p := fx.prime_list[i]
		q := fx.prime_list[i + 1]
		if p < 100 || p + 64 > n_max { continue }
		g := q - p
		// Insert sorted descending if strictly better than min slot
		min_idx := 0
		for k in 1 ..< 16 {
			if best_gap[k] < best_gap[min_idx] { min_idx = k }
		}
		if g > best_gap[min_idx] {
			best_gap[min_idx] = g
			fx.desert_starts[min_idx] = p
		}
	}

	z_bytes, ze := os.read_entire_file(fmt.tprintf("%s/arith_zeta_q16.bin", dir), context.allocator)
	if ze != nil || len(z_bytes) < 32 {
		if ze == nil { delete(z_bytes) }
		ar1_free_fixtures(&fx)
		return fx, false, "failed to read arith_zeta_q16.bin"
	}
	defer delete(z_bytes)
	if string(z_bytes[0:4]) != "ARZ1" || ar1_get_u32(z_bytes, 4) != 1 {
		ar1_free_fixtures(&fx)
		return fx, false, "invalid ARZ1 header"
	}
	nz := ar1_get_u32(z_bytes, 8)
	if len(z_bytes) != 32 + int(nz) * 8 {
		ar1_free_fixtures(&fx)
		return fx, false, "unexpected ARZ1 payload length"
	}
	fx.n_zeta = nz
	fx.t0_q16 = ar1_get_u32(z_bytes, 12)
	fx.dt_q16 = ar1_get_u32(z_bytes, 16)
	fx.z_q16       = make([]i32, nz)
	fx.psi_err_q16 = make([]i32, nz)
	for i in 0 ..< int(nz) {
		fx.z_q16[i]       = ar1_get_i32(z_bytes, 32 + i * 4)
		fx.psi_err_q16[i] = ar1_get_i32(z_bytes, 32 + int(nz) * 4 + i * 4)
	}
	return fx, true, ""
}

ar1_free_fixtures :: proc(fx: ^AR1_Fixtures) {
	if len(fx.is_prime) > 0    { delete(fx.is_prime) }
	if len(fx.spf) > 0         { delete(fx.spf) }
	if len(fx.mu) > 0          { delete(fx.mu) }
	if len(fx.prime_list) > 0  { delete(fx.prime_list) }
	if len(fx.z_q16) > 0       { delete(fx.z_q16) }
	if len(fx.psi_err_q16) > 0 { delete(fx.psi_err_q16) }
	fx^ = {}
}

// ── Fail-Closed Triple-Boot Verifier (Ophione-R1, Tenaea-R1, Zenia-R1) ──────
@(private)
ar1_pin_file :: proc(path, exp_hex: string) -> (ok: bool, actual: [64]u8, fnv: u64) {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil { return false, actual, 0 }
	defer delete(data)
	actual = ar1_hex32(ar1_sha256_bytes(data))
	fnv = ar1_fnv_bytes(data)
	return string(actual[:]) == exp_hex, actual, fnv
}

@(private)
ar1_open_cold_zero_cost :: proc(dir: string) -> (ok: bool, rb, sc: u64, hd: u32) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None {
		return false, 0, 0, 0
	}
	defer mn.a007_paged_close(&reader)
	rb = reader.telemetry.reopen_payload_bytes
	sc = reader.telemetry.reopen_payload_sha_checks
	hd = reader.telemetry.max_live_handles
	ok = (rb == 0 && sc == 0 && hd == 0 && reader.gens[0].chunk_count >= 1)
	return ok, rb, sc, hd
}

ar1_triple_boot :: proc(oph_dir, ten_dir, zen_dir: string) -> (b: AR1_Triple_Boot, err_msg: string) {
	b.mother = ar1_make_mother()
	b.mother_words = ar1_mother_words(&b.mother)
	raw_m := ([^]u8)(&b.mother)[:64]
	b.mother_sha_hex = ar1_hex32(ar1_sha256_bytes(raw_m))
	if string(b.mother_sha_hex[:]) != AR1_MOTHER_HEX {
		return b, "Mother anchor SHA-256 mismatch"
	}

	ok: bool
	ok, b.ophione_cold_hex, _ = ar1_pin_file(fmt.tprintf("%s/gen_0000.cold_H.bin", oph_dir), AR1_PIN_OPHIONE_COLD_SHA)
	if !ok { return b, "Ophione-R1 gen_0000.cold_H.bin SHA mismatch" }
	ok, _, _ = ar1_pin_file(fmt.tprintf("%s/MANIFEST.active", oph_dir), AR1_PIN_OPHIONE_MAN_SHA)
	if !ok { return b, "Ophione-R1 MANIFEST.active SHA mismatch" }
	// Core digest file is raw 32-byte SHA-256 of 16 KiB core
	if cd, e := os.read_entire_file(fmt.tprintf("%s/ophione_r1_core_digest.bin", oph_dir), context.allocator); e == nil && len(cd) == 32 {
		d32: [32]u8; copy(d32[:], cd); b.ophione_core_hex = ar1_hex32(d32); b.ophione_core_fnv = ar1_fnv_bytes(cd); delete(cd)
		if string(b.ophione_core_hex[:]) != AR1_PIN_OPHIONE_CORE_SHA { return b, "Ophione-R1 core_digest mismatch" }
	} else { if e == nil { delete(cd) }; return b, "Ophione-R1 core_digest missing/bad len" }
	ok, b.ophione_reopen_b, b.ophione_reopen_sha, b.ophione_max_handles = ar1_open_cold_zero_cost(oph_dir)
	if !ok { return b, "Ophione-R1 Cold-H paged open violated zero-cost invariant" }

	ok, b.tenaea_cold_hex, _ = ar1_pin_file(fmt.tprintf("%s/gen_0000.cold_H.bin", ten_dir), AR1_PIN_TENAEA_COLD_SHA)
	if !ok { return b, "Tenaea-R1 gen_0000.cold_H.bin SHA mismatch" }
	ok, _, _ = ar1_pin_file(fmt.tprintf("%s/MANIFEST.active", ten_dir), AR1_PIN_TENAEA_MAN_SHA)
	if !ok { return b, "Tenaea-R1 MANIFEST.active SHA mismatch" }
	if cd, e := os.read_entire_file(fmt.tprintf("%s/tenaea_r1_core_digest.bin", ten_dir), context.allocator); e == nil && len(cd) == 32 {
		d32: [32]u8; copy(d32[:], cd); b.tenaea_core_hex = ar1_hex32(d32); b.tenaea_core_fnv = ar1_fnv_bytes(cd); delete(cd)
		if string(b.tenaea_core_hex[:]) != AR1_PIN_TENAEA_CORE_SHA { return b, "Tenaea-R1 core_digest mismatch" }
	} else { if e == nil { delete(cd) }; return b, "Tenaea-R1 core_digest missing/bad len" }
	ok, b.tenaea_reopen_b, b.tenaea_reopen_sha, b.tenaea_max_handles = ar1_open_cold_zero_cost(ten_dir)
	if !ok { return b, "Tenaea-R1 Cold-H paged open violated zero-cost invariant" }

	ok, b.zenia_cold_hex, b.zenia_core_fnv = ar1_pin_file(fmt.tprintf("%s/gen_0000.cold_H.bin", zen_dir), AR1_PIN_ZENIA_COLD_SHA)
	if !ok { return b, "Zenia-R1 gen_0000.cold_H.bin SHA mismatch" }
	ok, _, _ = ar1_pin_file(fmt.tprintf("%s/MANIFEST.active", zen_dir), AR1_PIN_ZENIA_MAN_SHA)
	if !ok { return b, "Zenia-R1 MANIFEST.active SHA mismatch" }
	ok, b.zenia_reopen_b, b.zenia_reopen_sha, b.zenia_max_handles = ar1_open_cold_zero_cost(zen_dir)
	if !ok { return b, "Zenia-R1 Cold-H paged open violated zero-cost invariant" }

	b.ok = true
	return b, ""
}

// ── Thread Pool Helper (bit-exact 1T == 16T) ────────────────────────────────
AR1_Range_Fn   :: #type proc(out: []AR1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr)
AR1_Worker_Arg :: struct { out: []AR1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr, fn: AR1_Range_Fn }

@(private)
ar1_worker_entry :: proc(t: ^thread.Thread) {
	a := (^AR1_Worker_Arg)(t.data)
	a.fn(a.out, a.lo, a.hi, a.ctx_ptr)
}

ar1_run_parallel :: proc(out: []AR1_Episode_Rec_64, n_threads: int, ctx_ptr: rawptr, fn: AR1_Range_Fn) {
	n := len(out)
	if n == 0 { return }
	nt := n_threads
	if nt < 1 { nt = 1 }
	if nt > 64 { nt = 64 }
	if nt > n { nt = n }
	if nt == 1 {
		fn(out, 0, n, ctx_ptr)
		return
	}
	args: [64]AR1_Worker_Arg
	threads: [64]^thread.Thread
	base := n / nt
	rem := n % nt
	cur := 0
	for i in 0 ..< nt {
		ch := base + (1 if i < rem else 0)
		args[i] = AR1_Worker_Arg{out = out, lo = cur, hi = cur + ch, ctx_ptr = ctx_ptr, fn = fn}
		cur += ch
		threads[i] = thread.create(ar1_worker_entry)
		threads[i].data = &args[i]
		thread.start(threads[i])
	}
	for i in 0 ..< nt {
		thread.join(threads[i])
		thread.destroy(threads[i])
	}
}
