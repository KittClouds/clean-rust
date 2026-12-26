package camp_fang_a001

// ============================================================================
// CAMP FANG-OMEGA a001 · Shared ABI, Constants, Integer Math & Parallelism.
// Zero floating-point types, zero bare loops, bit-exact 1T == 16T determinism.
// ============================================================================

import "core:crypto/sha2"
import "core:thread"
import bus "../../victy/victy_bus"
import ml  "../../mallabor/src"

FG1_POLICY_ID :: u32(0x4D4C_0001)
FG1_MOTHER_HEX :: "e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8"

FG1_FLAG_MOTHER_OK  :: u16(1 << 0)
FG1_FLAG_IDEMPOTENT :: u16(1 << 1)
FG1_FLAG_TRANSFER   :: u16(1 << 2)
FG1_FLAG_REFUSED    :: u16(1 << 3)
FG1_FLAG_K5_ZERO    :: u16(1 << 4)
FG1_FLAG_K7_ZERO    :: u16(1 << 5)
FG1_FLAG_R5_BLOWUP  :: u16(1 << 6)
FG1_FLAG_GAUGE_SYNC :: u16(1 << 7)

FG1_F0_SEEDS :: 1024
FG1_F0_COUNT :: FG1_F0_SEEDS * 4 * 4 // 16,384

FG1_F1_SEEDS :: 1024
FG1_F1A_COUNT :: FG1_F1_SEEDS * 4 * 3 // 12,288
FG1_F1B_COUNT :: FG1_F1_SEEDS * 5 * 6 // 30,720
FG1_F1_COUNT  :: FG1_F1A_COUNT + FG1_F1B_COUNT // 43,008

FG1_F2_SEEDS  :: 1024
FG1_F2A_COUNT :: FG1_F2_SEEDS * 4 * 6 // 24,576
FG1_F2B_COUNT :: FG1_F2_SEEDS * 2 * 4 //  8,192
FG1_F2_COUNT  :: FG1_F2A_COUNT + FG1_F2B_COUNT // 32,768

FG1_F3_SEEDS :: 1024
FG1_F3_COUNT :: FG1_F3_SEEDS * 8 * 2 // 16,384

FG1_F4_SEEDS :: 1024
FG1_F4_COUNT :: FG1_F4_SEEDS * 4 * 8 // 32,768

FG1_TOTAL_COUNT :: FG1_F0_COUNT + FG1_F1_COUNT + FG1_F2_COUNT + FG1_F3_COUNT + FG1_F4_COUNT // 141,312

FG1_SALT_F0 :: u64(0xFA16_0000_0001_0000)
FG1_SALT_F1 :: u64(0xFA16_0000_0002_0000)
FG1_SALT_F2 :: u64(0xFA16_0000_0003_0000)
FG1_SALT_F3 :: u64(0xFA16_0000_0004_0000)
FG1_SALT_F4 :: u64(0xFA16_0000_0005_0000)

FG1_Episode_Rec_64 :: struct #align(64) {
	block_id        : u8,
	world_or_arch   : u8,
	policy_or_stage : u8,
	aux_tag         : u8,
	status_code     : u8,
	stolen_rule_id  : u8,
	flags           : u16,
	seed_id         : u32,
	ticks_or_steps  : u32,
	evals_or_cost   : u32,
	metric_a_q10    : i32,
	metric_b_q10    : i32,
	metric_c_i32    : i32,
	metric_d_i32    : i32,
	capsule_digest  : u64,
	etho_digest     : u64,
	final_state_h   : u64,
}
#assert(size_of(FG1_Episode_Rec_64) == 64 && align_of(FG1_Episode_Rec_64) == 64)

// Harvested rule IDs for Block F1
FG1_Rule_Id :: enum u8 {
	R0_IntSGD           = 0,
	R1_IntMom           = 1,
	R2_SignGD           = 2,
	R3_SignMom_s1       = 3,
	R3_SignMom_s2       = 4,
	R3_SignMom_s3       = 5,
	R4_DyadicRayMom     = 6,
	R5_SecondDiffDirect = 7,
}

// Sealed <= 64 B Ouroboros candidate capsule (exported into Cold-H 0x00020500)
FG1_Tenaea_Opt_Capsule_64 :: struct #align(64) {
	magic           : u32, // "TNO1" = 0x314F_4E54
	version         : u16,
	rule_id         : u8,
	q_shift         : u8,
	lr_num          : i32,
	lr_den          : i32,
	beta_num        : i32,
	beta_den        : i32,
	clip_bound      : i32,
	win_count       : u32,
	source_loss_q10 : i32,
	nonconvex_flag  : u8,
	reserved_u8     : [3]u8,
	lineage_tag     : u64, // 40..48
	digest_u64      : u64, // 48..56
	pad             : [8]u8, // 56..64
}
#assert(size_of(FG1_Tenaea_Opt_Capsule_64) == 64 && align_of(FG1_Tenaea_Opt_Capsule_64) == 64)

FG1_Interaction_Capsule_64 :: struct #align(64) {
	magic           : u32, // 0..4 ("TNF1" = 0x3146_4E54)
	version         : u16, // 4..6
	family_hint     : u8,  // 6..7
	guard_mode      : u8,  // 7..8
	anf_coeffs      : [16]i8, // 8..24 Exact signed Mobius/ANF basis over 4 binary features
	sig_hash        : u64, // 24..32
	train_shots     : u16, // 32..34
	train_err       : u16, // 34..36
	margin_q10      : i32, // 36..40
	confidence_q10  : i32, // 40..44
	pad0            : u32, // 44..48
	lineage_tag     : u64, // 48..56
	digest_u64      : u64, // 56..64
}
#assert(size_of(FG1_Interaction_Capsule_64) == 64 && align_of(FG1_Interaction_Capsule_64) == 64)

// Integer SplitMix64 RNG
FG1_Rng :: struct { state: u64 }

fg1_rng_init :: #force_inline proc "contextless" (seed: u64) -> FG1_Rng {
	return FG1_Rng{state = seed ~ 0xFA16_2026_1222_0001}
}
fg1_rng_next :: #force_inline proc "contextless" (r: ^FG1_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
fg1_rng_range :: #force_inline proc "contextless" (r: ^FG1_Rng, n: int) -> int {
	if n <= 1 { return 0 }
	return int(fg1_rng_next(r) % u64(n))
}
fg1_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

fg1_iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 { return -x if x < 0 else x }
fg1_clamp_i64 :: #force_inline proc "contextless" (x, lo, hi: i64) -> i64 {
	if x < lo { return lo }
	if x > hi { return hi }
	return x
}
fg1_clamp_i32 :: #force_inline proc "contextless" (x: i64) -> i32 {
	if x > 0x7FFF_FF00 { return 0x7FFF_FF00 }
	if x < -0x7FFF_FF00 { return -0x7FFF_FF00 }
	return i32(x)
}

// Exact integer floor sqrt for u128 via Newton/binary step (zero FP)
fg1_isqrt_u128 :: proc "contextless" (n: u128) -> u64 {
	if n == 0 { return 0 }
	bit: u128 = u128(1) << 126
	for bit > n { bit >>= 2 }
	rem := n
	res: u128 = 0
	for bit != 0 {
		if rem >= res + bit {
			rem -= res + bit
			res = (res >> 1) + bit
		} else {
			res >>= 1
		}
		bit >>= 2
	}
	return u64(res)
}

// Integer cosine scaled by 1024 (Q10) between two [4]i64 vectors
fg1_cos_q10 :: proc "contextless" (a, b: [4]i64) -> i32 {
	dot: i128 = 0
	na: u128 = 0
	nb: u128 = 0
	for j in 0 ..< 4 {
		aj := i128(a[j])
		bj := i128(b[j])
		dot += aj * bj
		na += u128(aj * aj)
		nb += u128(bj * bj)
	}
	if na == 0 || nb == 0 { return 0 }
	sa := u128(fg1_isqrt_u128(na))
	sb := u128(fg1_isqrt_u128(nb))
	den := i128(sa * sb)
	if den == 0 { return 0 }
	c := (dot * 1024) / den
	if c > 1024 { return 1024 }
	if c < -1024 { return -1024 }
	return i32(c)
}

fg1_mother_from_ml :: #force_inline proc "contextless" (m: ml.Mother_Constitutional_State) -> bus.Mother_Constitutional_State {
	return bus.Mother_Constitutional_State{
		policy_id = m.policy_id, mother_baseline_th = m.mother_baseline_th,
		constitutional_salt = m.constitutional_salt, belay_locked = m.belay_locked,
		belnap_non_cancel = m.belnap_non_cancel, cold_h_integrity = m.cold_h_integrity,
		mother_immutable = m.mother_immutable, reserved = m.reserved,
	}
}

fg1_mother_words :: proc "contextless" (m: ^bus.Mother_Constitutional_State) -> (w: [8]u64) {
	raw := ([^]u8)(m)[:64]
	for i in 0 ..< 8 { w[i] = bus.victy_get_u64(raw, i * 8) }
	return w
}
fg1_mother_eq :: #force_inline proc "contextless" (a, b: ^[8]u64) -> bool {
	for i in 0 ..< 8 { if a[i] != b[i] { return false } }
	return true
}

fg1_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

fg1_hash_records :: proc(recs: []FG1_Episode_Rec_64) -> (hex: [64]u8) {
	if len(recs) == 0 { return bus.victy_hex32(fg1_sha256_bytes(nil)) }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(FG1_Episode_Rec_64)]
	return bus.victy_hex32(fg1_sha256_bytes(raw))
}

fg1_fnv_bytes :: proc "contextless" (data: []u8) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	for b in data { h = (h ~ u64(b)) * 0x0000_0100_0000_01B3 }
	return h
}

FG1_Range_Fn :: #type proc(out: []FG1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr)

FG1_Worker_Arg :: struct {
	out     : []FG1_Episode_Rec_64,
	lo, hi  : int,
	ctx_ptr : rawptr,
	fn      : FG1_Range_Fn,
}

@(private)
fg1_worker_entry :: proc(t: ^thread.Thread) {
	a := (^FG1_Worker_Arg)(t.data)
	a.fn(a.out, a.lo, a.hi, a.ctx_ptr)
}

fg1_run_parallel :: proc(out: []FG1_Episode_Rec_64, n_threads: int, ctx_ptr: rawptr, fn: FG1_Range_Fn) {
	n := len(out)
	if n == 0 { return }
	nt := n_threads
	if nt < 1 { nt = 1 }
	if nt > 64 { nt = 64 }
	if nt > n { nt = n }
	if nt == 1 { fn(out, 0, n, ctx_ptr); return }
	args: [64]FG1_Worker_Arg
	threads: [64]^thread.Thread
	base := n / nt; rem := n % nt; cur := 0
	for i in 0 ..< nt {
		ch := base + (1 if i < rem else 0)
		args[i] = FG1_Worker_Arg{out = out, lo = cur, hi = cur + ch, ctx_ptr = ctx_ptr, fn = fn}
		cur += ch
		threads[i] = thread.create(fg1_worker_entry)
		threads[i].data = &args[i]
		thread.start(threads[i])
	}
	for i in 0 ..< nt {
		thread.join(threads[i])
		thread.destroy(threads[i])
	}
}
