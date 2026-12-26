package ophidian_v

// ============================================================================
// OPHIDIAN · ARTICULUS V · EPISTEMIC VISCOSITY (ophidian-articulus-v-a001)
// Zero floats, zero `do`, zero `/` or `%` inside `src/*.odin`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import "core:crypto/sha2"
import "core:math/bits"
import crd  "../../credit/src"
import cbwa "../../cbwa-v2/src"

OP_MAGIC      :: u32(0x4F50_4805) // "OPH5"
OP_CHAIN_SEED :: u64(0x0FA1_D1A5_0000_0005)
OP_Q12_ONE    :: i32(4096)
OP_NUM_RELS   :: 3 // 0=REL_A (WALSH only), 1=REL_B (CAP only), 2=REL_COOP (WALSH -> CAP)

REL_A    :: u8(0)
REL_B    :: u8(1)
REL_COOP :: u8(2)

// Reward & cost constants (integer units; sensitivity tested separately)
OP_REWARD_HIT :: i32(100)
OP_PROBE_LEN  :: u32(8) // real execution ticks per investigation window

// 8 primary policy arms
Arm_Id :: enum u8 {
	V0_FIXED        = 0,
	V1_FIXED_RATE   = 1,
	V2_COMPETENCE   = 2,
	V3_CUM_UCB      = 3,
	V4_FRESH_UCB    = 4,
	V5_FIXED_VISC   = 5,
	V6_ACQ_VISC     = 6,
	V7_REL_CREDIT   = 7,
}
OP_NUM_ARMS :: 8

// 2 matched estimator families
Estimator_Id :: enum u8 {
	CUM_MEAN = 0,
	EMA_Q12  = 1,
}
OP_NUM_ESTS :: 2

// 7 Stage-D acquired viscosity update laws
Visc_Law :: enum u8 {
	V_ADD         = 0, // additive thicken/soften
	V_MUL         = 1, // multiplicative thicken/halve soften
	V_ASYM        = 2, // asymmetric slow-thicken / fast-soften
	V_DUAL        = 3, // nested fast + slow viscosity state
	V_CTX         = 4, // volatility-aware (gap-since-last-change proxy) viscosity
	V_OUTCOME_TAU = 5, // direct outcome-driven interval tau
	V_LST_MU      = 6, // Liquitsugi-mu_q16-inspired error-baseline-adjusted viscosity
}
OP_NUM_VLAWS :: 7

// 9 EDEN habitats (H0..H7 dev, H8 sealed EXILE)
Habitat_Id :: enum u8 {
	H0_ECHO         = 0,
	H1_SYNERGIA     = 1,
	H2_VOID         = 2,
	H3_METAMORPH    = 3,
	H4_OUROBOROS    = 4,
	H5_SILENT_BLOOM = 5,
	H6_FALSE_SPRING = 6,
	H7_SEASONS      = 7,
	H8_EXILE_SEALED = 8,
}
OP_NUM_DEV_HABS :: 8
OP_NUM_HABS     :: 9

// Noise regimes
Noise_Id :: enum u8 {
	CLEAN     = 0,
	CORRUPTED = 1,
}
OP_NUM_NOISE :: 2

// 9 Causal interventions (Section 8)
Intervention_Id :: enum u8 {
	NONE             = 0,
	FREEZE_VISC      = 1,
	RESET_VISC_ONLY  = 2,
	RESET_UTIL_ONLY  = 3,
	TRANSPLANT_VISC  = 4,
	SHUFFLE_REL_VISC = 5,
	SEVER_COOP       = 6,
	NO_FEEDBACK      = 7,
	MATCHED_FIXED_CD = 8,
	NO_OP_REPLAY     = 9,
}

// 64-byte cache-line-aligned receipt (zero padding)
Ophidian_Receipt_64 :: struct #align(64) {
	result_u64:   u64, // 0..8
	aux_u64:      u64, // 8..16
	net_util_i64: i64, // 16..24
	opp_regret:   i64, // 24..32
	state_epoch:  u64, // 32..40
	origin_root:  u64, // 40..48
	lifetimes:    u32, // 48..52
	magic:        u32, // 52..56
	flags_u16:    u16, // 56..58
	stage:        u8,  // 58
	arm:          u8,  // 59
	hab:          u8,  // 60
	est:          u8,  // 61
	noise:        u8,  // 62
	status:       u8,  // 63
}
#assert(size_of(Ophidian_Receipt_64) == 64 && align_of(Ophidian_Receipt_64) == 64)
#assert(offset_of(Ophidian_Receipt_64, origin_root) == 40)
#assert(offset_of(Ophidian_Receipt_64, magic) == 52)

// Per-relationship epistemic state (28 B packed)
Rel_State :: struct {
	j_sum:     i64, // cumulative net reward (for CUM_MEAN)
	j_hat:     i32, // current estimated utility in Q12 (100.0 -> 409600? we store reward*16 Q4 scale -> 100*16=1600!)
	n_pulls:   u32,
	age:       u32, // ticks since last executed
	nu:        i32, // acquired viscosity [0..1024]
	nu_slow:   i32, // slow timescale viscosity (for V_DUAL)
	tau:       u32, // derived reconsideration interval [16..1024]
	mu_err_q8: i32, // Liquitsugi-inspired error baseline (for V_LST_MU)
	last_gain: i32, // last probe outcome vs incumbent
	rel_cred:  i32, // CREDIT-style signed surplus attribution (for V7)
	prod_cnt:  u16, // productive reopens
	unprod_cnt: u16, // unproductive reopens
}

// Per-organism cost coefficients
Cost_Weights :: struct {
	lam_w: i32, // work weight
	lam_m: i32, // comm packet weight
	lam_i: i32, // investigation tick weight
}

DEFAULT_COST :: Cost_Weights{lam_w = 1, lam_m = 2, lam_i = 2}

// Configuration for one organism policy
Org_Config :: struct {
	arm:         Arm_Id,
	est:         Estimator_Id,
	vlaw:        Visc_Law,
	fixed_period: u32, // V1 period (default 64)
	fixed_tau:   u32,  // V5 fixed viscosity cooldown (default 128)
	nu_init:     i32,  // initial viscosity
	thicken_up:  i32,  // unproductive reopen delta
	soften_dn:   i32,  // productive reopen delta
	tau_min:     u32,
	tau_max:     u32,
	interv:      Intervention_Id,
	cost:        Cost_Weights,
}

// Complete SOMA PRIMA online state (~224 B total!)
Soma_State :: struct {
	// Real organ predictors (strictly isolated inputs!)
	cnt_a:       [16]i8, // WALSH X-only signed evidence
	cnt_b:       [16]i8, // CAP   Y-only signed evidence
	cnt_ab:      [16]i8, // COOP  joint (x_bit, y_bit) + sub-features signed evidence (4x4 table)
	// Epistemic state per relationship
	rels:        [OP_NUM_RELS]Rel_State,
	// Active execution & probe window state
	active_rel:  u8,
	in_probe:    bool,
	probe_rel:   u8,
	incumb_rel:  u8,
	probe_rem:   u32,
	probe_acc:   i64,
	probe_ticks: u32,
	err_ema_q8:  i32, // current incumbent error rate (Q8) for V2 competence trigger
	tick:        u32,
	coop_severed: bool,
	last_incumb: u8,
	last_switch_t: u32,
	// Transplanted/injected viscosity buffer (for Twin Experiment)
	rng_state:   u64,
}

// Pure integer telemetry returned by one lifetime
Lifetime_Metrics :: struct {
	hits:           u32,
	ticks:          u32,
	raw_reward:     i64,
	work_cost:      u64,
	comm_packets:   u64,
	invest_ticks:   u64,
	net_util:       i64,
	oracle_util:    i64,
	regret:         i64,
	opp_regret:     i64, // regret accumulated after hidden change t >= t0
	bloom_disc:     u8,  // 1 if H5 silent bloom discovered after t0
	bloom_latency:  u32, // ticks from t0 to first B execution (or T-t0 if missed)
	unprod_probes:  u32,
	prod_probes:    u32,
	total_probes:   u32,
	coop_ticks:     u32,
	a_ticks:        u32,
	b_ticks:        u32,
	interval_sum:   u64,
	interval_cnt:   u32,
	final_nu_b:     i32,
	final_tau_b:    u32,
	final_nu_coop:  i32,
	final_tau_coop: u32,
	saturations:    u32,
}

// Pure integer math helpers (zero float, zero div/mod!)
mix64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	z := v
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

sm64 :: #force_inline proc "contextless" (st: ^u64) -> u64 {
	st^ += 0x9e3779b97f4a7c15
	return mix64(st^)
}

iabs32 :: #force_inline proc "contextless" (x: i32) -> i32 {
	return -x if x < 0 else x
}

clamp_i32 :: #force_inline proc "contextless" (x, lo, hi: i32) -> i32 {
	return crd.crd_clamp(x, lo, hi)
}

// Zero-division approximate integer division by positive u32 (CLZ + 32-entry LUT + 2 Newton steps)
// Returns (num * 2^12) / den? Wait: simple exact scaled reciprocal rcp_q24(den) = 2^24 / den!
RCP_LUT_Q16 := [16]u64{
	65536, 61681, 58254, 55188, 52429, 49932, 47662, 45590,
	43691, 41943, 40330, 38836, 37449, 36158, 34953, 33825,
}

// Computes floor-approx (num / den) for den >= 1 using zero hardware divisions!
zero_div_i64_u32 :: #force_inline proc "contextless" (num: i64, den: u32) -> i64 {
	if den == 0 { return 0 }
	if den == 1 { return num }
	d := u64(den)
	lz := uint(bits.leading_zeros(d))
	e := 63 - lz // floor(log2(d))
	// Normalize d into Q16 [1.0, 2.0): u = d << (16 - e) or >> (e - 16)
	u_q16 := (d << (16 - e)) if e <= 16 else (d >> (e - 16))
	idx := (u_q16 >> 12) & 15
	y := RCP_LUT_Q16[idx] // ~ 1.0 / (u_q16 / 65536) in Q16
	// 2 Newton iterations in Q16: y' = y * (2 - u*y)
	for _ in 0 ..< 2 {
		uy := (u_q16 * y) >> 16
		y = (y * (131072 - uy)) >> 16
	}
	neg := num < 0
	an := u64(-num if neg else num)
	// (an * y) >> (16 + e)
	q := i64((an * y) >> (16 + e))
	return -q if neg else q
}

// Zero-division integer log2(n + 1) rounded via bit length
ilog2_u32 :: #force_inline proc "contextless" (n: u32) -> u32 {
	if n == 0 { return 0 }
	return u32(32 - bits.leading_zeros(n))
}

// Zero-division integer UCB bonus (pure integer shifts + LUT!)
ISQRT_LUT := [17]i32{0, 16, 23, 28, 32, 36, 39, 42, 45, 48, 51, 53, 55, 58, 60, 62, 64} // 16 * sqrt(k)

ucb_bonus_q4 :: #force_inline proc "contextless" (total_t: u32, pulls: u32) -> i32 {
	if pulls == 0 { return 4000 }
	// Approximate 64 * sqrt(log2(t+1) / pulls) via shifts & ISQRT_LUT
	lg := ilog2_u32(total_t + 1)
	pl := ilog2_u32(pulls)
	if pl == 0 { return 2000 }
	// sqrt(lg / pulls) ~ sqrt(lg) * 2^(-(pl-1)/2)
	sq_lg := ISQRT_LUT[min(int(lg), 16)]
	sh := (pl - 1) >> 1
	b := (sq_lg * 24) >> sh
	if ((pl - 1) & 1) == 1 {
		// divide by sqrt(2) ~ multiply by 181 >> 8
		b = (b * 181) >> 8
	}
	return b
}

chain_root :: proc "contextless" (prev: u64, r: ^Ophidian_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := prev
	for w, i in words {
		if i == 5 { continue }
		h = mix64(h ~ w)
	}
	return h
}

Ledger :: struct {
	root:  u64,
	epoch: u64,
}

seal_receipt :: proc "contextless" (l: ^Ledger, r: ^Ophidian_Receipt_64) {
	l.epoch += 1
	r.state_epoch = l.epoch
	r.magic = OP_MAGIC
	r.origin_root = chain_root(l.root, r)
	l.root = r.origin_root
}

// Live cbwa-v2 crystal seal & byte-exact reconstitution of frozen candidate config + receipts!
op_cbwa_seal :: proc(cfg_bytes: []u8, recs: []Ophidian_Receipt_64) -> (ok: bool, total_b: u64, sha_out: [32]u8) {
	total := len(cfg_bytes) + len(recs) * 64
	buf := make([]u8, total)
	defer delete(buf)
	for i in 0 ..< len(cfg_bytes) { buf[i] = cfg_bytes[i] }
	for ri in 0 ..< len(recs) {
		rb := transmute([64]u8)recs[ri]
		off := len(cfg_bytes) + ri * 64
		for i in 0 ..< 64 { buf[off + i] = rb[i] }
	}
	total_b = u64(total)
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, buf)
	sha2.final(&ctx, sha_out[:])

	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal, capability_loss_mask = 0,
		continuation_err_bound_micro = 0, event_count = u64(len(recs)), max_causal_height = 1,
		live_root_count = 1, active_law_count = 1,
		model_summary_digest = sha_out, proof_frontier_digest = sha_out,
		generation_state_digest = sha_out, declared_menu_digest = sha_out, cold_history_digest = sha_out,
	}
	zdig: [32]u8
	sealed, sv := cbwa.seal_generation_envelope(contract, 0, zdig)
	if sv != .Ok { return false, total_b, sha_out }
	if cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zdig) != .Ok { return false, total_b, sha_out }
	meta := [1]cbwa.Cold_History_Record{{event_id = 1, causal_height = 1, offset = 0, byte_count = u32(total), digest = sha_out}}
	cryst := cbwa.Cold_History_Crystal_View{gen_id = 1, archive_digest = sha_out, bytes = buf, records = meta[:]}
	eids := [1]u64{1}; views: [1]cbwa.History_Record_View
	w, rst := cbwa.reconstitute_from_sealed_generation(&sealed, &cryst, eids[:], views[:])
	if rst != .Ok || w != 1 || len(views[0].bytes) != total { return false, total_b, sha_out }
	for i in 0 ..< total { if views[0].bytes[i] != buf[i] { return false, total_b, sha_out } }
	return true, total_b, sha_out
}
