package tenaea_r1

// ============================================================================
// TENAEA-R1 (tenaea-r1-a001) · Exact 16,384 B (4 x 4,096 B) Core ABI & Primitives
// Zero float, zero `do`, zero core div/mod in hot loops, zero warm allocations.
// ============================================================================

import "core:crypto/sha2"
import "core:thread"
import bus "../../victy/victy_bus"
import ml  "../../mallabor/src"

TN1_POLICY_ID  :: u32(0x4D4C_0001)
TN1_MOTHER_HEX :: "e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8"

TN1_SEEDS :: 1024

TN1_R0_COUNT :: TN1_SEEDS * 3 * 4       // 12,288 (0.75 MiB)
TN1_R1_COUNT :: TN1_SEEDS * 7 * 2 * 2   // 28,672 (1.75 MiB)
TN1_R2_COUNT :: TN1_SEEDS * 5 * 5       // 25,600 (1.56 MiB)
TN1_R3_COUNT :: TN1_SEEDS * 5 * 6       // 30,720 (1.88 MiB)
TN1_R4_COUNT :: TN1_SEEDS * 4 * 4       // 16,384 (1.00 MiB)
TN1_R5_COUNT :: TN1_SEEDS * 4 * 4       // 16,384 (1.00 MiB)
TN1_R6_COUNT :: TN1_SEEDS * 4 * 4       // 16,384 (1.00 MiB)
TN1_R7_COUNT :: TN1_SEEDS * 4 * 4       // 16,384 (1.00 MiB)
TN1_TOTAL_COUNT :: TN1_R0_COUNT + TN1_R1_COUNT + TN1_R2_COUNT + TN1_R3_COUNT + TN1_R4_COUNT + TN1_R5_COUNT + TN1_R6_COUNT + TN1_R7_COUNT // 162,816 (9.9375 MiB)

TN1_SALT_R0 :: u64(0x7EA1_0000_0000_0001)
TN1_SALT_R1 :: u64(0x7EA1_0000_0001_0002)
TN1_SALT_R2 :: u64(0x7EA1_0000_0002_0003)
TN1_SALT_R3 :: u64(0x7EA1_0000_0003_0004)
TN1_SALT_R4 :: u64(0x7EA1_0000_0004_0005)
TN1_SALT_R5 :: u64(0x7EA1_0000_0005_0006)
TN1_SALT_R6 :: u64(0x7EA1_0000_0006_0007)
TN1_SALT_R7 :: u64(0x7EA1_0000_0007_0008)

// Exact FG1 F0 salt for bit-identical Frozen_Victy parity with camp-fang-a001 / frozen-python/victy
TN1_FG1_SALT_F0 :: u64(0xFA16_0000_0001_0000)

// TN1_Episode_Rec_64 flag bits
TN1_FLAG_MOTHER_OK     :: u16(1 << 0)
TN1_FLAG_SHORT_CYCLE   :: u16(1 << 1)
TN1_FLAG_ROLLBACK      :: u16(1 << 2)
TN1_FLAG_REVOKED       :: u16(1 << 3)
TN1_FLAG_QSEED_EMITTED :: u16(1 << 4)
TN1_FLAG_CORRUPT_WRITE :: u16(1 << 5)

// Pinned SHA-256 digests of the 7 x 64 B sealed donor boot capsules + both Cold-H packs
TN1_PIN_FG1_OPT_SHA   :: "704d3968b3364017cc1da89315c589bb10dcca147bf2aa0d2ac495bb7c3c4290"
TN1_PIN_FG1_FAC_SHA   :: "84839172e862ec8b5e8fd953f6109b3dab77287d69c21a1eca21ed16695f3284"
TN1_PIN_G1_CURL_SHA   :: "ba996f63aa135ee3ada90b72324633577292b6342e4a8f007b999099bfe7dda8"
TN1_PIN_G2_SEL_SHA    :: "e4f3f61404d9d1340002e012e2509c05a81434a5996229e7a2df98ddd64dc04f"
TN1_PIN_G3_GF257_SHA  :: "e8913c21b75b48c45817a29315d73eb0755978281e0df45b91bf9e93c79bfe83"
TN1_PIN_G4_OPCH_SHA   :: "9faf1e9ea6a6ed66ffa0e71d553be8ee7319d07d69834a3cab02d9a3041e34ac"
TN1_PIN_G5_ACTIVE_SHA :: "e0030f7b2f4976f927f63cdf0d7fedbafc9dd183d5a71be1350d53dc2af670bf"
TN1_PIN_FG1_COLD_SHA  :: "698d7e61174e6526ed527b1d0c1198105b2633a4f9a66ebc62226d1b2e747295"
TN1_PIN_FG2_COLD_SHA  :: "3def80fef88567942e4c283bec107d5b65abcbcc18baa4ebda8555dca5140119"

// ── Question_Seed_16 (16 B exact) — Preserves unresolvable contradictions ────
Question_Seed_16 :: struct {
	magic_u16       : u16, // 0x5153 ("QS")
	encounter_id    : u8,  // 5 = Impossible Machine
	missing_dim_tag : u8,  // missing distinction / latent axis code
	failed_hyp_mask : u32, // bitmask of tested & refuted hypothesis classes
	witness_crc32   : u32, // CRC32 over contradiction witness + seed_id
	checksum_crc32  : u32, // CRC32 over bytes 0..12
}
#assert(size_of(Question_Seed_16) == 16)

// ── Exact 4 x 4,096 B = 16,384 B (256 cache lines, #align(64), 0 dead B) ────
Tenaea_Page0_4096 :: struct #align(64) {
	mother_anchor_64   : bus.Mother_Constitutional_State, //    64
	mother_sha_pre     : [32]u8,                          //    32
	mother_sha_post    : [32]u8,                          //    32
	axon_3vc_rings     : [3][8][64]u8,                    // 1,536
	axon_lineage_16x16 : [16][16]u8,                      //   256
	dendrite_gs_i128   : [4][16]i128,                     // 1,024
	syzygy_seam_ctx    : [512]u8,                         //   512
	syzygy_orth_buf    : [448]u8,                         //   448
	golden_ledger_128  : [128]u8,                         //   128
	cross_page_ctl_64  : [64]u8,                          //    64
}
#assert(size_of(Tenaea_Page0_4096) == 4096 && align_of(Tenaea_Page0_4096) == 64)

Tenaea_Page1_4096 :: struct #align(64) {
	jester_echo_slots     : [16][64]u8,        // 1,024
	crown_dialectic       : [8][64]u8,         //   512
	support_cert_table    : [4][64]u8,         //   256
	ariadne_probe_cache   : [32][32]u8,        // 1,024
	opchain_factor_ws     : [512]u8,           //   512
	hyp_partition_scratch : [384]u8,           //   384
	question_seed_vault   : [16]Question_Seed_16, // 256
	g4_opchain_cap        : [64]u8,            //    64
	g5_active_cap         : [64]u8,            //    64
}
#assert(size_of(Tenaea_Page1_4096) == 4096 && align_of(Tenaea_Page1_4096) == 64)

Tenaea_Page2_4096 :: struct #align(64) {
	gf2_bm_state          : [256]u8,   //   256
	gf257_inv_lut         : [256]u16,  //   512 (inv[k] = (k+1)^-1 mod 257; inv[0]=0 implicit)
	gf257_bm_state        : [512]u8,   //   512
	hankel_prony_ws       : [1024]u8,  // 1,024
	residual_cert_ring    : [512]u8,   //   512
	curl_witness_ctx      : [512]u8,   //   512
	algebraic_scratch_i128: [32]i128,  //   512
	algebraic_cert_meta   : [128]u8,   //   128
	g1_curl_cap           : [64]u8,    //    64
	g3_gf257_cap          : [64]u8,    //    64
}
#assert(size_of(Tenaea_Page2_4096) == 4096 && align_of(Tenaea_Page2_4096) == 64)

Tenaea_Page3_4096 :: struct #align(64) {
	opt_default_spine : [256]u8,    //   256
	opt_spec_bank     : [1024]u8,   // 1,024
	spec_rollback_buf : [512]u8,    //   512
	hepar_liver       : [16][64]u8, // 1,024
	capsule_bank      : [8][64]u8,  //   512
	cold_h_stage      : [512]u8,    //   512
	g2_sel_cap        : [64]u8,     //    64
	fg1_opt_cap       : [64]u8,     //    64
	fg1_fac_cap       : [64]u8,     //    64
	dev_credit_ledger : [64]u8,     //    64
}
#assert(size_of(Tenaea_Page3_4096) == 4096 && align_of(Tenaea_Page3_4096) == 64)

Tenaea_R1_Core_16384 :: struct #align(64) {
	page0 : Tenaea_Page0_4096,
	page1 : Tenaea_Page1_4096,
	page2 : Tenaea_Page2_4096,
	page3 : Tenaea_Page3_4096,
}
#assert(size_of(Tenaea_R1_Core_16384) == 16384 && align_of(Tenaea_R1_Core_16384) == 64)

// ── Exact 64 B Binary Ledger Record ─────────────────────────────────────────
TN1_Episode_Rec_64 :: struct #align(64) {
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
#assert(size_of(TN1_Episode_Rec_64) == 64 && align_of(TN1_Episode_Rec_64) == 64)

// ── Zero-div SplitMix64 RNG & Hash Primitives ───────────────────────────────
TN1_Rng :: struct { state: u64 }

tn1_rng_init :: #force_inline proc "contextless" (seed: u64) -> TN1_Rng {
	return TN1_Rng{state = seed ~ 0x7EA1_2026_1223_0001}
}
tn1_rng_next :: #force_inline proc "contextless" (r: ^TN1_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
// Zero-div Lemire multiply-high range [0, n)
tn1_rng_range :: #force_inline proc "contextless" (r: ^TN1_Rng, n: u32) -> u32 {
	if n <= 1 { return 0 }
	x := u32(tn1_rng_next(r))
	return u32((u64(x) * u64(n)) >> 32)
}
// Zero-div symmetric uniform integer in [-sigma, +sigma]
tn1_rng_sym :: #force_inline proc "contextless" (r: ^TN1_Rng, sigma: i32) -> i32 {
	if sigma <= 0 { return 0 }
	span := u32(sigma) + u32(sigma) + 1
	return i32(tn1_rng_range(r, span)) - sigma
}
tn1_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
tn1_iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}
tn1_isign64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	if x > 0 { return 1 }
	if x < 0 { return -1 }
	return 0
}
tn1_clamp_i64 :: #force_inline proc "contextless" (x, lo, hi: i64) -> i64 {
	if x < lo { return lo }
	if x > hi { return hi }
	return x
}
tn1_clamp_i32 :: #force_inline proc "contextless" (x: i64) -> i32 {
	if x > 0x7FFF_FF00 { return 0x7FFF_FF00 }
	if x < -0x7FFF_FF00 { return -0x7FFF_FF00 }
	return i32(x)
}

// ── Zero-div GF(257) arithmetic (256 ≡ -1 mod 257 folding!) ─────────────────
tn1_gf257_red_u32 :: #force_inline proc "contextless" (x: u32) -> u16 {
	v := i32(x & 0xFF) - i32((x >> 8) & 0xFF) + i32((x >> 16) & 0xFF) - i32(x >> 24)
	if v < 0   { v += 257 }
	if v < 0   { v += 257 }
	if v >= 257 { v -= 257 }
	if v >= 257 { v -= 257 }
	return u16(v)
}

tn1_gf257_red_i64 :: #force_inline proc "contextless" (x: i64) -> u16 {
	neg := x < 0
	mag := u64(-x if neg else x)
	// 2^32 ≡ (-1)^4 ≡ +1 (mod 257)
	lo := u32(mag)
	hi := u32(mag >> 32)
	r1 := u32(tn1_gf257_red_u32(lo)) + u32(tn1_gf257_red_u32(hi))
	if r1 >= 257 { r1 -= 257 }
	if neg && r1 != 0 { r1 = 257 - r1 }
	return u16(r1)
}

tn1_gf257_add :: #force_inline proc "contextless" (a, b: u16) -> u16 {
	s := a + b
	if s >= 257 { s -= 257 }
	return s
}
tn1_gf257_sub :: #force_inline proc "contextless" (a, b: u16) -> u16 {
	if a >= b { return a - b }
	return a + 257 - b
}
tn1_gf257_mul :: #force_inline proc "contextless" (a, b: u16) -> u16 {
	return tn1_gf257_red_u32(u32(a) * u32(b))
}
tn1_gf257_inv_lut :: #force_inline proc "contextless" (lut: ^[256]u16, x: u16) -> u16 {
	if x == 0 { return 0 }
	return lut[x - 1]
}
tn1_gf257_pow :: proc "contextless" (base, exp: u16) -> u16 {
	res: u16 = 1
	b := base
	e := exp
	for e > 0 {
		if (e & 1) != 0 { res = tn1_gf257_mul(res, b) }
		b = tn1_gf257_mul(b, b)
		e >>= 1
	}
	return res
}
tn1_gf257_init_lut :: proc "contextless" (lut: ^[256]u16) {
	for k in u16(1) ..= 256 {
		lut[k - 1] = tn1_gf257_pow(k, 255)
	}
}

// ── FNV-1a, CRC32 (tableless IEEE), SHA-256 & Mother Helpers ────────────────
tn1_fnv_bytes :: proc "contextless" (data: []u8) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	for b in data {
		h = (h ~ u64(b)) * 0x0000_0100_0000_01B3
	}
	return h
}

tn1_crc32 :: proc "contextless" (data: []u8) -> u32 {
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

tn1_qseed_seal :: proc "contextless" (qs: ^Question_Seed_16) {
	raw := ([^]u8)(qs)[:16]
	qs.checksum_crc32 = tn1_crc32(raw[0:12])
}

tn1_qseed_verify :: proc "contextless" (qs: ^Question_Seed_16) -> bool {
	if qs.magic_u16 != 0x5153 { return false }
	raw := ([^]u8)(qs)[:16]
	return qs.checksum_crc32 == tn1_crc32(raw[0:12])
}

tn1_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

tn1_hash_records :: proc(recs: []TN1_Episode_Rec_64) -> (hex: [64]u8) {
	if len(recs) == 0 { return bus.victy_hex32(tn1_sha256_bytes(nil)) }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(TN1_Episode_Rec_64)]
	return bus.victy_hex32(tn1_sha256_bytes(raw))
}

tn1_make_mother :: proc "contextless" () -> bus.Mother_Constitutional_State {
	m := ml.ml_make_mother()
	return bus.Mother_Constitutional_State{
		policy_id = m.policy_id, mother_baseline_th = m.mother_baseline_th,
		constitutional_salt = m.constitutional_salt, belay_locked = m.belay_locked,
		belnap_non_cancel = m.belnap_non_cancel, cold_h_integrity = m.cold_h_integrity,
		mother_immutable = m.mother_immutable, reserved = m.reserved,
	}
}

tn1_mother_words :: proc "contextless" (m: ^bus.Mother_Constitutional_State) -> (w: [8]u64) {
	raw := ([^]u8)(m)[:64]
	for i in 0 ..< 8 { w[i] = bus.victy_get_u64(raw, i * 8) }
	return w
}

tn1_mother_eq :: #force_inline proc "contextless" (a, b: ^[8]u64) -> bool {
	for i in 0 ..< 8 {
		if a[i] != b[i] { return false }
	}
	return true
}

// ── Thread Pool Helper (bit-exact 1T == 16T) ────────────────────────────────
TN1_Range_Fn :: #type proc(out: []TN1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr)
TN1_Worker_Arg :: struct { out: []TN1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr, fn: TN1_Range_Fn }

@(private)
tn1_worker_entry :: proc(t: ^thread.Thread) {
	a := (^TN1_Worker_Arg)(t.data)
	a.fn(a.out, a.lo, a.hi, a.ctx_ptr)
}

tn1_run_parallel :: proc(out: []TN1_Episode_Rec_64, n_threads: int, ctx_ptr: rawptr, fn: TN1_Range_Fn) {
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
	args: [64]TN1_Worker_Arg
	threads: [64]^thread.Thread
	base := n / nt
	rem := n % nt
	cur := 0
	for i in 0 ..< nt {
		ch := base + (1 if i < rem else 0)
		args[i] = TN1_Worker_Arg{out = out, lo = cur, hi = cur + ch, ctx_ptr = ctx_ptr, fn = fn}
		cur += ch
		threads[i] = thread.create(tn1_worker_entry)
		threads[i].data = &args[i]
		thread.start(threads[i])
	}
	for i in 0 ..< nt {
		thread.join(threads[i])
		thread.destroy(threads[i])
	}
}
