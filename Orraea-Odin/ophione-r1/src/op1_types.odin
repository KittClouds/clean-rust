package ophione_r1

// ============================================================================
// OPHIONE-R1 (ophione-r1-a001) · Exact 16,384 B (4 x 4,096 B) Core ABI
// Zero float, zero `do`, zero core div/mod in hot loops, zero sigma/bolmo.
// ============================================================================

import "base:intrinsics"
import "core:crypto/sha2"
import "core:thread"
import bus "../../uni/uni_bus"
import ml  "../../mallabor/src"

OP1_POLICY_ID  :: u32(0x4D4C_0001)
OP1_MOTHER_HEX :: "e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8"

OP1_P0_COUNT :: 1024 * 3 * 4   // 12,288 (0.75 MiB)
OP1_P1_COUNT :: 1024 * 4 * 4   // 16,384 (1.00 MiB)
OP1_P2_COUNT :: 1024 * 7 * 5   // 35,840 (2.19 MiB)
OP1_P3_COUNT :: 1024 * 4 * 5   // 20,480 (1.25 MiB)
OP1_P4_COUNT :: 1024 * 5 * 4   // 20,480 (1.25 MiB)
OP1_P5_COUNT :: 1024 * 4 * 4   // 16,384 (1.00 MiB)
OP1_P6_COUNT :: 512  * 7 * 5   // 17,920 (1.09 MiB)
OP1_P7_COUNT :: 1024 * 4 * 4   // 16,384 (1.00 MiB)
OP1_TOTAL_COUNT :: OP1_P0_COUNT + OP1_P1_COUNT + OP1_P2_COUNT + OP1_P3_COUNT + OP1_P4_COUNT + OP1_P5_COUNT + OP1_P6_COUNT + OP1_P7_COUNT // 156,160 (9.53125 MiB)

OP1_SALT_P0 :: u64(0x0910_0000_0000_0001)
OP1_SALT_P1 :: u64(0x0910_0000_0001_0002)
OP1_SALT_P2 :: u64(0x0910_0000_0002_0003)
OP1_SALT_P3 :: u64(0x0910_0000_0003_0004)
OP1_SALT_P4 :: u64(0x0910_0000_0004_0005)
OP1_SALT_P5 :: u64(0x0910_0000_0005_0006)
OP1_SALT_P6 :: u64(0x0910_0000_0006_0007)
OP1_SALT_P7 :: u64(0x0910_0000_0007_0008)

// OP1_Episode_Rec_64 flag bits
OP1_FLAG_MOTHER_OK     :: u16(1 << 0)
OP1_FLAG_ABA_HIT       :: u16(1 << 1)
OP1_FLAG_ROLLBACK      :: u16(1 << 2)
OP1_FLAG_QSEED_EMITTED :: u16(1 << 3)
OP1_FLAG_CORRUPT_WRITE :: u16(1 << 4)
OP1_FLAG_PRISM_RO_OK   :: u16(1 << 5)

OP1_Question_Seed_16 :: struct {
	magic_u16       : u16, // 0x5153
	encounter_id    : u8,
	missing_dim_tag : u8,
	failed_hyp_mask : u32,
	witness_crc32   : u32,
	checksum_crc32  : u32,
}
#assert(size_of(OP1_Question_Seed_16) == 16)

// ── Exact 4 x 4,096 B = 16,384 B (256 cache lines, #align(64), 0 dead B) ────
Ophione_Page0_4096 :: struct #align(64) {
	mother_anchor_64 : bus.Mother_Constitutional_State, //    64
	mother_sha_pre   : [32]u8,                          //    32
	mother_sha_post  : [32]u8,                          //    32
	omega_spine_w0   : [512]u8,                         //   512
	omega_brood_w1   : [128]u8,                         //   128
	axon_3vc_rings   : [3][8][64]u8,                    // 1,536
	axon_lineage     : [16][16]u8,                      //   256
	syzygy_seam_ctx  : [512]u8,                         //   512
	syzygy_rollback  : [448]u8,                         //   448
	golden_ledger    : [128]u8,                         //   128
	cross_page_ctl   : [448]u8,                         //   448
}
#assert(size_of(Ophione_Page0_4096) == 4096 && align_of(Ophione_Page0_4096) == 64)

Ophione_Page1_4096 :: struct #align(64) {
	jester_v2_state     : [512]u8,                //   512
	jester_v2_probes    : [16][64]u8,             // 1,024
	metanoia_qseeds     : [16]OP1_Question_Seed_16, // 256
	jester_echo_v2_ctx  : [512]u8,                //   512
	je2_law_leases      : [8][64]u8,              //   512
	isonomia_refractory : [16][32]u8,             //   512
	crown_dockets       : [8][64]u8,              //   512
	spec_echo_rollback  : [256]u8,                //   256
}
#assert(size_of(Ophione_Page1_4096) == 4096 && align_of(Ophione_Page1_4096) == 64)

Ophione_Page2_4096 :: struct #align(64) {
	warper_w4_clock     : [512]u8,     //   512
	warper_leases       : [8][32]u8,   //   256
	folded_childhoods   : [12][128]u8, // 1,536
	regime_signatures   : [16][32]u8,  //   512
	skill_catalyst_bank : [12][64]u8,  //   768
	long_life_trace     : [512]u8,     //   512
}
#assert(size_of(Ophione_Page2_4096) == 4096 && align_of(Ophione_Page2_4096) == 64)

Ophione_Page3_4096 :: struct #align(64) {
	indexed_atlas    : [32][64]u8, // 2,048
	piton_commons    : [16][32]u8, //   512
	daughter_caps    : [8][64]u8,  //   512
	cold_h_stage     : [512]u8,    //   512
	prism_ro_hooks   : [256]u8,    //   256
	dev_reach_ledger : [256]u8,    //   256
}
#assert(size_of(Ophione_Page3_4096) == 4096 && align_of(Ophione_Page3_4096) == 64)

Ophione_R1_Core_16384 :: struct #align(64) {
	page0 : Ophione_Page0_4096,
	page1 : Ophione_Page1_4096,
	page2 : Ophione_Page2_4096,
	page3 : Ophione_Page3_4096,
}
#assert(size_of(Ophione_R1_Core_16384) == 16384 && align_of(Ophione_R1_Core_16384) == 64)

// Exact 64 B binary ledger record
OP1_Episode_Rec_64 :: struct #align(64) {
	block_id        : u8,  // 0..7
	world_id        : u8,
	policy_id       : u8,
	aux_tag         : u8,
	status_code     : u8,  // 0=censored/refused, 1=exited/solved/reauth, 2=failed/trapped/blowup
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
#assert(size_of(OP1_Episode_Rec_64) == 64 && align_of(OP1_Episode_Rec_64) == 64)

OP1_Rng :: struct { state: u64 }
op1_rng_init :: #force_inline proc "contextless" (seed: u64) -> OP1_Rng {
	return OP1_Rng{state = seed ~ 0x0910_2026_1223_0001}
}
op1_rng_next :: #force_inline proc "contextless" (r: ^OP1_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
op1_rng_range :: #force_inline proc "contextless" (r: ^OP1_Rng, n: u32) -> u32 {
	if n <= 1 { return 0 }
	return u32((u64(u32(op1_rng_next(r))) * u64(n)) >> 32)
}
op1_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
op1_pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(intrinsics.count_ones(x))
}
op1_iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 { return -x if x < 0 else x }
op1_clamp_i32 :: #force_inline proc "contextless" (x: i64) -> i32 {
	if x > 0x7FFF_FF00 { return 0x7FFF_FF00 }
	if x < -0x7FFF_FF00 { return -0x7FFF_FF00 }
	return i32(x)
}

op1_fnv_bytes :: proc "contextless" (data: []u8) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	for b in data { h = (h ~ u64(b)) * 0x0000_0100_0000_01B3 }
	return h
}
op1_crc32 :: proc "contextless" (data: []u8) -> u32 {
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
op1_qseed_seal :: proc "contextless" (qs: ^OP1_Question_Seed_16) {
	raw := ([^]u8)(qs)[:16]
	qs.checksum_crc32 = op1_crc32(raw[0:12])
}
op1_qseed_verify :: proc "contextless" (qs: ^OP1_Question_Seed_16) -> bool {
	if qs.magic_u16 != 0x5153 { return false }
	raw := ([^]u8)(qs)[:16]
	return qs.checksum_crc32 == op1_crc32(raw[0:12])
}
op1_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}
op1_hash_records :: proc(recs: []OP1_Episode_Rec_64) -> (hex: [64]u8) {
	if len(recs) == 0 { return bus.uni_hex32(op1_sha256_bytes(nil)) }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(OP1_Episode_Rec_64)]
	return bus.uni_hex32(op1_sha256_bytes(raw))
}

op1_make_mother :: proc "contextless" () -> bus.Mother_Constitutional_State {
	m := ml.ml_make_mother()
	return bus.Mother_Constitutional_State{
		policy_id = m.policy_id, mother_baseline_th = m.mother_baseline_th,
		constitutional_salt = m.constitutional_salt, belay_locked = m.belay_locked,
		belnap_non_cancel = m.belnap_non_cancel, cold_h_integrity = m.cold_h_integrity,
		mother_immutable = m.mother_immutable, reserved = m.reserved,
	}
}
op1_mother_words :: proc "contextless" (m: ^bus.Mother_Constitutional_State) -> (w: [8]u64) {
	raw := ([^]u8)(m)[:64]
	for i in 0 ..< 8 { w[i] = bus.uni_get_u64(raw, i * 8) }
	return w
}
op1_mother_eq :: #force_inline proc "contextless" (a, b: ^[8]u64) -> bool {
	for i in 0 ..< 8 { if a[i] != b[i] { return false } }
	return true
}
op1_init_core :: proc "contextless" (core: ^Ophione_R1_Core_16384, mm: ^bus.Mother_Constitutional_State, m_words: ^[8]u64) {
	core^ = Ophione_R1_Core_16384{}
	core.page0.mother_anchor_64 = mm^
	for i in 0 ..< 8 {
		w := m_words[i]
		for b in 0 ..< 4 {
			core.page0.mother_sha_pre[i * 4 + b] = u8(w >> uint(b * 8))
			core.page0.mother_sha_post[i * 4 + b] = u8(w >> uint(b * 8))
		}
	}
}
op1_core_mother_ok :: #force_inline proc "contextless" (core: ^Ophione_R1_Core_16384, anchor: ^[8]u64) -> bool {
	w := op1_mother_words(&core.page0.mother_anchor_64)
	return op1_mother_eq(&w, anchor)
}

// ── Thread Pool Helper (bit-exact 1T == 16T) ────────────────────────────────
OP1_Range_Fn :: #type proc(out: []OP1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr)
OP1_Worker_Arg :: struct { out: []OP1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr, fn: OP1_Range_Fn }

@(private)
op1_worker_entry :: proc(t: ^thread.Thread) {
	a := (^OP1_Worker_Arg)(t.data)
	a.fn(a.out, a.lo, a.hi, a.ctx_ptr)
}
op1_run_parallel :: proc(out: []OP1_Episode_Rec_64, n_threads: int, ctx_ptr: rawptr, fn: OP1_Range_Fn) {
	n := len(out); if n == 0 { return }
	nt := n_threads; if nt < 1 { nt = 1 }; if nt > 64 { nt = 64 }; if nt > n { nt = n }
	if nt == 1 { fn(out, 0, n, ctx_ptr); return }
	args: [64]OP1_Worker_Arg; threads: [64]^thread.Thread
	base := n / nt; rem := n % nt; cur := 0
	for i in 0 ..< nt {
		ch := base + (1 if i < rem else 0)
		args[i] = OP1_Worker_Arg{out = out, lo = cur, hi = cur + ch, ctx_ptr = ctx_ptr, fn = fn}
		cur += ch
		threads[i] = thread.create(op1_worker_entry); threads[i].data = &args[i]; thread.start(threads[i])
	}
	for i in 0 ..< nt { thread.join(threads[i]); thread.destroy(threads[i]) }
}
