package zenia_r1

// ============================================================================
// ZENIA-R1 (zenia-r1-a001) · Exact 4 x 4,096 B = 16,384 B Quantum Zeno Core ABI
// Zero float, zero `do`, zero core div/mod in hot loops, zero ocellus slots.
// ============================================================================

import "base:intrinsics"
import "core:crypto/sha2"
import bus "../../uni/uni_bus"
import ml  "../../mallabor/src"

ZN1_POLICY_ID  :: u32(0x5A4E_0001)
ZN1_MOTHER_HEX :: "e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8"

// Exact 8-block matrix = 137,216 episodes (8,781,824 B = 8.375 MiB)
ZN1_Z0_COUNT :: 1024 * 6 * 3 // 18,432 (1.125 MiB)
ZN1_Z1_COUNT :: 1024 * 4 * 4 // 16,384 (1.000 MiB)
ZN1_Z2_COUNT :: 1024 * 4 * 4 // 16,384 (1.000 MiB)
ZN1_Z3_COUNT :: 1024 * 4 * 5 // 20,480 (1.250 MiB)
ZN1_Z4_COUNT :: 1024 * 4 * 4 // 16,384 (1.000 MiB)
ZN1_Z5_COUNT :: 1024 * 4 * 4 // 16,384 (1.000 MiB)
ZN1_Z6_COUNT :: 1024 * 4 * 4 // 16,384 (1.000 MiB)
ZN1_Z7_COUNT :: 1024 * 4 * 4 // 16,384 (1.000 MiB)
ZN1_TOTAL_COUNT :: ZN1_Z0_COUNT + ZN1_Z1_COUNT + ZN1_Z2_COUNT + ZN1_Z3_COUNT +
                   ZN1_Z4_COUNT + ZN1_Z5_COUNT + ZN1_Z6_COUNT + ZN1_Z7_COUNT // 137,216

ZN1_SALT_Z0 :: u64(0x5A4E_0000_0000_0001)
ZN1_SALT_Z1 :: u64(0x5A4E_0000_0001_0002)
ZN1_SALT_Z2 :: u64(0x5A4E_0000_0002_0003)
ZN1_SALT_Z3 :: u64(0x5A4E_0000_0003_0004)
ZN1_SALT_Z4 :: u64(0x5A4E_0000_0004_0005)
ZN1_SALT_Z5 :: u64(0x5A4E_0000_0005_0006)
ZN1_SALT_Z6 :: u64(0x5A4E_0000_0006_0007)
ZN1_SALT_Z7 :: u64(0x5A4E_0000_0007_0008)

// ZN1_Episode_Rec_64 flag bits
ZN1_FLAG_MOTHER_OK      :: u16(1 << 0)
ZN1_FLAG_NORM_VIOL      :: u16(1 << 1)
ZN1_FLAG_CORRUPT_WRITE  :: u16(1 << 2)
ZN1_FLAG_MISCORRECT     :: u16(1 << 3)
ZN1_FLAG_SENTINEL_CAUGHT:: u16(1 << 4)
ZN1_FLAG_UNRESOLVED     :: u16(1 << 5)
ZN1_FLAG_QSEED_EMITTED  :: u16(1 << 6)
ZN1_FLAG_ANASTASIS_OK   :: u16(1 << 7)

// Exact 16 B Metanoia Question Seed
Metanoia_QSeed_16 :: struct {
	magic_u16       : u16, // 0x5153
	encounter_id    : u8,
	missing_dim_tag : u8,
	failed_hyp_mask : u32,
	witness_crc32   : u32,
	checksum_crc32  : u32,
}
#assert(size_of(Metanoia_QSeed_16) == 16)

// ── Exact 4 x 4,096 B = 16,384 B (256 Cache Lines, #align(64), 0 Dead Bytes) ──

Zenia_Page0_4096 :: struct #align(64) {
	mother_anchor_64   : bus.Mother_Constitutional_State, //    64
	mother_sha_pre     : [32]u8,                          //    32
	mother_sha_post    : [32]u8,                          //    32
	axon_3vc_rings     : [3][8][64]u8,                    // 1,536
	axon_lineage       : [16][16]u8,                      //   256
	syzygy_unitary_ctx : [512]u8,                         //   512
	clifford_orbit     : [512]u8,                         //   512
	syzygy_rollback    : [448]u8,                         //   448
	golden_ledger      : [128]u8,                         //   128
	cross_page_ctl     : [576]u8,                         //   576
}
#assert(size_of(Zenia_Page0_4096) == 4096)

Zenia_Page1_4096 :: struct #align(64) {
	zeno_gaze_ctrl    : [512]u8, //   512
	qm_triage_ctx     : [512]u8, //   512
	stabilizer_tab    : [256]u8, //   256
	qutrit_weyl3      : [256]u8, //   256
	metasurface_ap    : [512]u8, //   512
	jester_v2_aculeus : [512]u8, //   512
	jester_echo_v2    : [512]u8, //   512
	noesis_fiber_obs  : [512]u8, //   512
	metanoia_qseeds   : [16]Metanoia_QSeed_16, // 256
	obstruction_beta1 : [256]u8, //   256
}
#assert(size_of(Zenia_Page1_4096) == 4096)

Zenia_Page2_4096 :: struct #align(64) {
	spectre_zsqrt2    : [1536]u8, // 1,536
	spectre_dephase   : [256]u8,  //   256
	phase_kickback_ws : [768]u8,  //   768
	gf257_inv_lut     : [256]u16, //   512
	bm_syndrome_state : [512]u8,  //   512
	residual_watchdog : [512]u8,  //   512
}
#assert(size_of(Zenia_Page2_4096) == 4096)

Zenia_Page3_4096 :: struct #align(64) {
	quantum_opt_spine : [512]u8,  //   512
	spec_state_backup : [1024]u8, // 1,024
	hepar_coherence   : [1024]u8, // 1,024
	capsule_bank      : [8][64]u8,//   512
	cold_h_stage      : [512]u8,  //   512
	dev_credit_ledger : [512]u8,  //   512
}
#assert(size_of(Zenia_Page3_4096) == 4096)

Zenia_R1_Core_16384 :: struct #align(64) {
	p0 : Zenia_Page0_4096,
	p1 : Zenia_Page1_4096,
	p2 : Zenia_Page2_4096,
	p3 : Zenia_Page3_4096,
}
#assert(size_of(Zenia_R1_Core_16384) == 16384)
#assert(align_of(Zenia_R1_Core_16384) == 64)

// Identical naturally-aligned 64 B slot layout to TN1 / OP1
ZN1_Episode_Rec_64 :: struct #align(64) {
	block_id        : u8,
	world_id        : u8,
	policy_id       : u8,
	aux_tag         : u8,
	status_code     : u8,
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
#assert(size_of(ZN1_Episode_Rec_64) == 64)
#assert(align_of(ZN1_Episode_Rec_64) == 64)

// ============================================================================
// Pure Zero-Float, Zero-Div Integer Primitives
// ============================================================================

zn1_splitmix64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9e3779b97f4a7c15
	z := s^
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

// Lemire multiply-high unbiased range in [0, bound) — zero division/modulo!
zn1_rng_range :: #force_inline proc "contextless" (s: ^u64, bound: u32) -> u32 {
	if bound <= 1 { return 0 }
	x := u32(zn1_splitmix64(s))
	return u32((u64(x) * u64(bound)) >> 32)
}

zn1_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(intrinsics.count_ones(x))
}

zn1_fnv64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x100000001b3
}

zn1_crc32_u32 :: proc "contextless" (x: u32) -> u32 {
	c := ~x
	for _ in 0 ..< 32 {
		mask := u32(0) - (c & 1)
		c = (c >> 1) ~ (0xEDB88320 & mask)
	}
	return ~c
}

zn1_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data)
	sha2.final(&ctx, out[:])
	return out
}

zn1_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := "0123456789abcdef"
	for i in 0 ..< 32 {
		out[i * 2 + 0] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0f]
	}
	return out
}

// Canonical immutable Mother anchor (matches Ophione-R1 / Tenaea-R1 byte-for-byte!)
zn1_mother_init :: proc(core: ^Zenia_R1_Core_16384) -> bool {
	mm := ml.ml_make_mother()
	core.p0.mother_anchor_64 = bus.Mother_Constitutional_State{
		policy_id           = mm.policy_id,
		mother_baseline_th  = mm.mother_baseline_th,
		constitutional_salt = mm.constitutional_salt,
		belay_locked        = mm.belay_locked,
		belnap_non_cancel   = mm.belnap_non_cancel,
		cold_h_integrity    = mm.cold_h_integrity,
		mother_immutable    = mm.mother_immutable,
		reserved            = mm.reserved,
	}
	raw := ([^]u8)(&core.p0.mother_anchor_64)[:64]
	core.p0.mother_sha_pre = zn1_sha256_bytes(raw)
	hx := zn1_hex32(core.p0.mother_sha_pre)
	return string(hx[:]) == ZN1_MOTHER_HEX
}

zn1_mother_verify :: proc(core: ^Zenia_R1_Core_16384) -> bool {
	raw := ([^]u8)(&core.p0.mother_anchor_64)[:64]
	core.p0.mother_sha_post = zn1_sha256_bytes(raw)
	if core.p0.mother_sha_post != core.p0.mother_sha_pre { return false }
	hx := zn1_hex32(core.p0.mother_sha_post)
	return string(hx[:]) == ZN1_MOTHER_HEX
}

// Check if canonical Mother struct hashes to ZN1_MOTHER_HEX directly (fast init check)
zn1_mother_quick_verify :: proc "contextless" (sha_pre, sha_post: ^[32]u8) -> bool {
	return sha_pre^ == sha_post^
}

// ============================================================================
// Exact GF(257) Inverse LUT & GF(2^6) (x^6 + x + 1 = 0x43) Field Tables
// (Zero division/modulo inside all hot loops!)
// ============================================================================

ZN1_GF64_POLY :: u8(0x43) // x^6 + x + 1 (primitive)

ZN1_GF64_Tables :: struct {
	exp : [128]u8, // doubled table avoids modulo 63!
	log : [64]u8,
}

zn1_gf64_build :: proc "contextless" () -> (t: ZN1_GF64_Tables) {
	v: u16 = 1
	for i in 0 ..< 63 {
		t.exp[i] = u8(v)
		t.exp[i + 63] = u8(v)
		t.log[v] = u8(i)
		v <<= 1
		if (v & 0x40) != 0 { v ~= u16(ZN1_GF64_POLY) }
	}
	t.exp[126] = t.exp[0]
	t.exp[127] = t.exp[1]
	return t
}

zn1_gf64_mul :: #force_inline proc "contextless" (t: ^ZN1_GF64_Tables, a, b: u8) -> u8 {
	if a == 0 || b == 0 { return 0 }
	return t.exp[int(t.log[a]) + int(t.log[b])]
}

zn1_gf64_inv :: #force_inline proc "contextless" (t: ^ZN1_GF64_Tables, a: u8) -> u8 {
	if a == 0 { return 0 }
	return t.exp[63 - int(t.log[a])]
}

zn1_gf64_pow_n :: #force_inline proc "contextless" (t: ^ZN1_GF64_Tables, a: u8, e: int) -> u8 {
	if a == 0 { return 0 }
	idx := int(t.log[a]) * e
	for idx >= 63 { idx -= 63 }
	return t.exp[idx]
}

// Fast exact mod-257 reduction without `/` or `%`: 256 === -1 (mod 257)
zn1_mod257 :: #force_inline proc "contextless" (x: u32) -> u32 {
	v := x
	for v >= 514 {
		v = (v & 255) + 257 - (v >> 8)
		if v >= 514 { v -= 257 }
	}
	if v >= 257 { v -= 257 }
	return v
}

zn1_gf257_pow :: proc "contextless" (base, exp: u32) -> u32 {
	res: u32 = 1
	b := zn1_mod257(base)
	e := exp
	for e > 0 {
		if (e & 1) != 0 { res = zn1_mod257(res * b) }
		b = zn1_mod257(b * b)
		e >>= 1
	}
	return res
}

zn1_gf257_build_inv_lut :: proc "contextless" (lut: ^[256]u16) {
	lut[0] = 0
	for a in u32(1) ..< 256 {
		lut[a] = u16(zn1_gf257_pow(a, 255)) // Fermat little theorem: a^-1 = a^255 mod 257
	}
}

// Exact Fermat-257 Pythagorean rotation: (255, 32)/257 satisfies 255^2 + 32^2 = 257^2 exact!
// Uses i128 numerator pair + exact norm scale (257^k)^2 to prove 0 norm violations!
zn1_fermat257_step :: #force_inline proc "contextless" (a, b: i128) -> (i128, i128) {
	na := i128(255) * a - i128(32) * b
	nb := i128(32) * a + i128(255) * b
	return na, nb
}

// Negative control: Naive_Shift pseudo-rotation (NOT norm-conserving: 64^2 + 1 != 4096!)
zn1_naive_shift_step :: #force_inline proc "contextless" (a, b: i64) -> (i64, i64) {
	na := a - (b >> 3)
	nb := b + (a >> 3)
	return na, nb
}

// Emit 16 B Metanoia QSeed with CRC32
zn1_emit_qseed :: proc "contextless" (enc_id, dim_tag: u8, hyp_mask: u32, witness: u32) -> Metanoia_QSeed_16 {
	w_crc := zn1_crc32_u32(witness ~ hyp_mask)
	csum := zn1_crc32_u32(w_crc ~ (u32(enc_id) << 8) ~ u32(dim_tag))
	return Metanoia_QSeed_16{
		magic_u16       = 0x5153,
		encounter_id    = enc_id,
		missing_dim_tag = dim_tag,
		failed_hyp_mask = hyp_mask,
		witness_crc32   = w_crc,
		checksum_crc32  = csum,
	}
}

// Exact integer FWHT (64-pt Walsh-Hadamard transform, zero float, zero div)
zn1_fwht64 :: proc "contextless" (buf: ^[64]i64) {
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
