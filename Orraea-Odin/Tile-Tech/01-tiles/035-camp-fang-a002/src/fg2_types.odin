package camp_fang_a002

// ============================================================================
// CAMP FANG-OMEGA a002 · Shared 64B ABI, Integer Primitives, GF(257) LUT & Parallelism.
// Zero FP types, zero bare loops, zero sibling tile imports, 1T == 16T bit-exact.
// ============================================================================

import "core:crypto/sha2"
import "core:os"
import "core:thread"
import bus "../../victy/victy_bus"
import ml  "../../mallabor/src"

FG2_POLICY_ID  :: u32(0x4D4C_0001)
FG2_MOTHER_HEX :: "e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8"

FG2_FLAG_MOTHER_OK :: u16(1 << 0)
FG2_FLAG_REFUSED   :: u16(1 << 1)
FG2_FLAG_COMMUTE   :: u16(1 << 2)
FG2_FLAG_GUARD_ON  :: u16(1 << 3)
FG2_FLAG_BLOWUP    :: u16(1 << 4)
FG2_FLAG_EXACT     :: u16(1 << 5)

FG2_SEEDS :: 1024

FG2_G1A_COUNT :: FG2_SEEDS * 3 * 4 // 12,288
FG2_G1B_COUNT :: FG2_SEEDS * 4 * 6 // 24,576
FG2_G1C_COUNT :: FG2_SEEDS * 4 * 2 //  8,192
FG2_G1_COUNT  :: FG2_G1A_COUNT + FG2_G1B_COUNT + FG2_G1C_COUNT // 45,056

FG2_G2A_COUNT :: FG2_SEEDS * 4 * 10 // 40,960
FG2_G2B_COUNT :: FG2_SEEDS * 4 * 4  // 16,384
FG2_G2_COUNT  :: FG2_G2A_COUNT + FG2_G2B_COUNT // 57,344

FG2_G3A_COUNT :: FG2_SEEDS * 4 * 3 // 12,288
FG2_G3B_COUNT :: FG2_SEEDS * 4 * 6 // 24,576
FG2_G3_COUNT  :: FG2_G3A_COUNT + FG2_G3B_COUNT // 36,864

FG2_G4_COUNT  :: FG2_SEEDS * 4 * 8 // 32,768
FG2_G5_COUNT  :: FG2_SEEDS * 4 * 6 * 2 // 49,152

FG2_TOTAL_COUNT :: FG2_G1_COUNT + FG2_G2_COUNT + FG2_G3_COUNT + FG2_G4_COUNT + FG2_G5_COUNT // 221,184

FG2_SALT_G1 :: u64(0xFA26_0000_0001_0000)
FG2_SALT_G2 :: u64(0xFA26_0000_0002_0000)
FG2_SALT_G3 :: u64(0xFA26_0000_0003_0000)
FG2_SALT_G4 :: u64(0xFA26_0000_0004_0000)
FG2_SALT_G5 :: u64(0xFA26_0000_0005_0000)

FG2_Episode_Rec_64 :: struct #align(64) {
	block_id        : u8,  // 0
	world_or_alg    : u8,  // 1
	policy_or_mode  : u8,  // 2
	aux_tag         : u8,  // 3
	status_code     : u8,  // 4
	stolen_id       : u8,  // 5
	flags           : u16, // 6..8
	seed_id         : u32, // 8..12
	ticks_or_probes : u32, // 12..16
	billed_ops      : u32, // 16..20
	metric_a_q10    : i32, // 20..24
	metric_b_q10    : i32, // 24..28
	metric_c_i32    : i32, // 28..32
	metric_d_i32    : i32, // 32..36
	metric_e_i32    : i32, // 36..40
	capsule_digest  : u64, // 40..48
	etho_digest     : u64, // 48..56
	final_state_h   : u64, // 56..64
}
#assert(size_of(FG2_Episode_Rec_64) == 64 && align_of(FG2_Episode_Rec_64) == 64)

// Generic 64B Blueprint Capsule Header (payload 48B + lineage 8B + fnv64 8B)
FG2_Capsule_64 :: struct #align(64) {
	magic       : u32, // 0..4
	version     : u16, // 4..6
	block_id    : u8,  // 6
	kind_id     : u8,  // 7
	payload     : [40]u8, // 8..48
	lineage_tag : u64, // 48..56
	digest_u64  : u64, // 56..64
}
#assert(size_of(FG2_Capsule_64) == 64 && align_of(FG2_Capsule_64) == 64)

FG2_Rng :: struct { state: u64 }

fg2_rng_init :: #force_inline proc "contextless" (seed: u64) -> FG2_Rng {
	return FG2_Rng{state = seed ~ 0xFA26_2026_1223_0001}
}
fg2_rng_next :: #force_inline proc "contextless" (r: ^FG2_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
fg2_rng_range :: #force_inline proc "contextless" (r: ^FG2_Rng, n: int) -> int {
	if n <= 1 { return 0 }
	return int(fg2_rng_next(r) % u64(n))
}
fg2_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
fg2_iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 { return -x if x < 0 else x }
fg2_isign  :: #force_inline proc "contextless" (x: i64) -> i64 {
	if x > 0 { return 1 }
	if x < 0 { return -1 }
	return 0
}
fg2_clamp_i64 :: #force_inline proc "contextless" (x, lo, hi: i64) -> i64 {
	if x < lo { return lo }
	if x > hi { return hi }
	return x
}
fg2_clamp_i32 :: #force_inline proc "contextless" (x: i64) -> i32 {
	if x > 0x7FFF_FF00 { return 0x7FFF_FF00 }
	if x < -0x7FFF_FF00 { return -0x7FFF_FF00 }
	return i32(x)
}

fg2_isqrt_u128 :: proc "contextless" (n: u128) -> u64 {
	if n == 0 { return 0 }
	bit: u128 = u128(1) << 126
	for bit > n { bit >>= 2 }
	rem := n; res: u128 = 0
	for bit != 0 {
		if rem >= res + bit { rem -= res + bit; res = (res >> 1) + bit }
		else { res >>= 1 }
		bit >>= 2
	}
	return u64(res)
}

fg2_fnv_bytes :: proc "contextless" (data: []u8) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	for b in data { h = (h ~ u64(b)) * 0x0000_0100_0000_01B3 }
	return h
}

fg2_seal_capsule :: proc "contextless" (cap: ^FG2_Capsule_64) {
	raw := ([^]u8)(cap)[:64]
	cap.digest_u64 = fg2_fnv_bytes(raw[0:56])
}

fg2_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

fg2_hash_records :: proc(recs: []FG2_Episode_Rec_64) -> (hex: [64]u8) {
	if len(recs) == 0 { return bus.victy_hex32(fg2_sha256_bytes(nil)) }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(FG2_Episode_Rec_64)]
	return bus.victy_hex32(fg2_sha256_bytes(raw))
}

fg2_make_mother :: proc "contextless" () -> bus.Mother_Constitutional_State {
	m := ml.ml_make_mother()
	return bus.Mother_Constitutional_State{
		policy_id = m.policy_id, mother_baseline_th = m.mother_baseline_th,
		constitutional_salt = m.constitutional_salt, belay_locked = m.belay_locked,
		belnap_non_cancel = m.belnap_non_cancel, cold_h_integrity = m.cold_h_integrity,
		mother_immutable = m.mother_immutable, reserved = m.reserved,
	}
}

fg2_mother_words :: proc "contextless" (m: ^bus.Mother_Constitutional_State) -> (w: [8]u64) {
	raw := ([^]u8)(m)[:64]
	for i in 0 ..< 8 { w[i] = bus.victy_get_u64(raw, i * 8) }
	return w
}
fg2_mother_eq :: #force_inline proc "contextless" (a, b: ^[8]u64) -> bool {
	for i in 0 ..< 8 { if a[i] != b[i] { return false } }
	return true
}

// ── Shared unlabeled Q16 fixture loader (G1A + G2B) ─────────────────────────
FG2_Trace_Step :: struct {
	theta  : [4]i32,
	grad   : [4]i32,
	dtheta : [4]i32,
	loss   : i32,
}

FG2_Fixture :: struct {
	n_g1a   : int,
	n_g2b   : int,
	steps   : int,
	raw_i32 : []i32,
	sha_hex : [64]u8,
}

fg2_fixture_load :: proc(path: string) -> (fx: FG2_Fixture, ok: bool) {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil || len(data) < 32 { return fx, false }
	defer delete(data)
	if string(data[0:8]) != "FGTQ0002" { return fx, false }
	ver  := bus.victy_get_u32(data, 8)
	ng1  := int(bus.victy_get_u32(data, 12))
	ng2  := int(bus.victy_get_u32(data, 16))
	stp  := int(bus.victy_get_u32(data, 20))
	dim  := int(bus.victy_get_u32(data, 24))
	qsh  := int(bus.victy_get_u32(data, 28))
	if ver != 2 || ng1 != FG2_G1A_COUNT || ng2 != FG2_G2B_COUNT || stp != 24 || dim != 4 || qsh != 16 { return fx, false }
	tot_i32 := (ng1 + ng2) * stp * 13
	if len(data) != 32 + tot_i32 * 4 { return fx, false }
	fx.n_g1a = ng1; fx.n_g2b = ng2; fx.steps = stp
	fx.sha_hex = bus.victy_hex32(fg2_sha256_bytes(data))
	fx.raw_i32 = make([]i32, tot_i32)
	for i in 0 ..< tot_i32 { fx.raw_i32[i] = i32(bus.victy_get_u32(data, 32 + i * 4)) }
	return fx, true
}

fg2_fixture_free :: proc(fx: ^FG2_Fixture) {
	if len(fx.raw_i32) > 0 { delete(fx.raw_i32); fx.raw_i32 = nil }
}

fg2_fx_step :: #force_inline proc "contextless" (fx: ^FG2_Fixture, trace_idx, t: int) -> FG2_Trace_Step {
	base := (trace_idx * fx.steps + t) * 13
	r := fx.raw_i32[base : base + 13]
	return FG2_Trace_Step{
		theta = {r[0], r[1], r[2], r[3]}, grad = {r[4], r[5], r[6], r[7]},
		dtheta = {r[8], r[9], r[10], r[11]}, loss = r[12],
	}
}

// ── Thread pool helper ──────────────────────────────────────────────────────
FG2_Range_Fn :: #type proc(out: []FG2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr)
FG2_Worker_Arg :: struct { out: []FG2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr, fn: FG2_Range_Fn }

@(private)
fg2_worker_entry :: proc(t: ^thread.Thread) {
	a := (^FG2_Worker_Arg)(t.data)
	a.fn(a.out, a.lo, a.hi, a.ctx_ptr)
}

fg2_run_parallel :: proc(out: []FG2_Episode_Rec_64, n_threads: int, ctx_ptr: rawptr, fn: FG2_Range_Fn) {
	n := len(out); if n == 0 { return }
	nt := n_threads
	if nt < 1 { nt = 1 }; if nt > 64 { nt = 64 }; if nt > n { nt = n }
	if nt == 1 { fn(out, 0, n, ctx_ptr); return }
	args: [64]FG2_Worker_Arg; threads: [64]^thread.Thread
	base := n / nt; rem := n % nt; cur := 0
	for i in 0 ..< nt {
		ch := base + (1 if i < rem else 0)
		args[i] = FG2_Worker_Arg{out = out, lo = cur, hi = cur + ch, ctx_ptr = ctx_ptr, fn = fn}
		cur += ch
		threads[i] = thread.create(fg2_worker_entry); threads[i].data = &args[i]; thread.start(threads[i])
	}
	for i in 0 ..< nt { thread.join(threads[i]); thread.destroy(threads[i]) }
}
