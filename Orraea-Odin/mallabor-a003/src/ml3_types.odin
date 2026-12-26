package mallabor_a003

// ============================================================================
// MALLABOR-a003 · The Unlived Childhood & The Bell Atlas (1,099,776 Episodes)
// Pure integer Omega-native types, 64 B binary ledger ABI, SplitMix64 PRNG.
// Hard bans: zero FP types/math, zero bare loops, zero bright-eye, zero sigma.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit.
// ============================================================================

import "core:crypto/sha2"
import bus "../../uni/uni_bus"

ML3_MOTHER_HEX :: "e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8"
ML3_POLICY_ID  :: u32(0x4D4C_0001)

// Exact combinatorial counts (sum = 1,099,776 episodes -> 70,385,664 B = 67.125 MiB)
ML3_B0_SEEDS   :: 1024
ML3_B0_COUNT   :: 4 * ML3_B0_SEEDS * 8                  //  32,768
ML3_B1_SEEDS   :: 1024
ML3_B1_COUNT   :: 4 * ML3_B1_SEEDS * 16 * 6             // 393,216
ML3_B2_SEEDS   :: 4
ML3_B2_COUNT   :: 65536 * 2 * ML3_B2_SEEDS              // 524,288
ML3_B3_SEEDS   :: 1024
ML3_B3_COUNT   :: ML3_B3_SEEDS * 8 * 4                  //  32,768
ML3_B4_SEEDS   :: 1024
ML3_B4_COUNT   :: ML3_B4_SEEDS * 6 * 8                  //  49,152
ML3_B5_SEEDS   :: 512
ML3_B5_PROBES  :: 24
ML3_B5_COUNT   :: ML3_B5_SEEDS * ML3_B5_PROBES * 4      //  49,152
ML3_B6A_SEEDS  :: 512
ML3_B6A_COUNT  :: ML3_B6A_SEEDS * 7 * 4                 //  14,336
ML3_B6B_SEEDS  :: 1024
ML3_B6B_COUNT  :: ML3_B6B_SEEDS * 4                     //   4,096
ML3_B6_COUNT   :: ML3_B6A_COUNT + ML3_B6B_COUNT         //  18,432
ML3_TOTAL_EPS  :: ML3_B0_COUNT + ML3_B1_COUNT + ML3_B2_COUNT + ML3_B3_COUNT + ML3_B4_COUNT + ML3_B5_COUNT + ML3_B6_COUNT

// Deterministic per-block salts for SplitMix64 sharding (1T == 16T bit-exact)
ML3_SALT_B0 :: u64(0x4D4C_3000_B000_0001)
ML3_SALT_B1 :: u64(0x4D4C_3000_B100_0002)
ML3_SALT_B2 :: u64(0x4D4C_3000_B200_0003)
ML3_SALT_B3 :: u64(0x4D4C_3000_B300_0004)
ML3_SALT_B4 :: u64(0x4D4C_3000_B400_0005)
ML3_SALT_B5 :: u64(0x4D4C_3000_B500_0006)
ML3_SALT_B6 :: u64(0x4D4C_3000_B600_0007)

// ML3_Episode_Rec_64 flags
ML3_FLAG_MOTHER_OK   :: u16(1 << 0)
ML3_FLAG_PROBE_FIRED :: u16(1 << 1)
ML3_FLAG_APPEALED    :: u16(1 << 2)
ML3_FLAG_X8_ISOLATED :: u16(1 << 3)
ML3_FLAG_GATE_FIRED  :: u16(1 << 4)
ML3_FLAG_PRISM_RO    :: u16(1 << 5)
ML3_FLAG_HUB_CUT     :: u16(1 << 6)
ML3_FLAG_THIEF_HIT   :: u16(1 << 7)

// World IDs
ML3_World_Id :: enum u8 {
	Good_K_Garden    = 0,
	Poisoned_K_Trap  = 1,
	Neutral_Garden   = 2,
	HighChurn_Garden = 3,
	Cassandra        = 4,
	False_Prophet    = 5,
	Silenced_Court   = 6,
	Tyrant_Jester    = 7,
	Path_Algebra_32  = 8,
	Cathedral_P2b    = 9,
	X8_Plastic_Floor = 10,
	Habitat_Garden   = 11,
	H_World_Garden   = 12,
}

// B4 ANTIGONE policy IDs
ML3_Policy_Id :: enum u8 {
	P0_Passive_Cassandra        = 0,
	P1_Always_Suspend_W3        = 1,
	P2_Elapsed_Time_Trigger     = 2,
	P3_Repeat_Action_Cost       = 3,
	P4_Raw_Bell_Threshold       = 4,
	P5_Dedup_Bell_Antigone      = 5,
	P6_Antigone_Plus_Appeal     = 6,
	P7_Oracle_Upper_Bound       = 7,
}

// B4 ANTIGONE exact integer gate constants: a*g - b*l > c*(a + b)
ML3_ANTIGONE_G :: i64(4)
ML3_ANTIGONE_L :: i64(1)
ML3_ANTIGONE_C :: i64(1)

// B5 Algebraic classification
ML3_Alg_Class :: enum u8 {
	Ordinary_Recency        = 0,
	Commutative_Latch       = 1,
	Scalar_Hysteresis       = 2,
	Genuine_Geometric_Phase = 3,
}

// Exact 64 B binary ledger record (zero internal padding, #align(64))
// Python struct format: "<BBBBBBHIIIIHHHHHHHHiiQQ"
ML3_Episode_Rec_64 :: struct #align(64) {
	block_id      : u8,  //  0: 0..6 (B0..B6)
	world_id      : u8,  //  1: habitat / adversarial regime enum
	spider_or_pol : u8,  //  2: B0: 0=Seeker,1=Uni,2=Fang,3=Victy | B4: 0..7 (P0..P7) | B6A: pilgrim 0..6
	mask_bits     : u8,  //  3: B1: 4-bit {K,P,R,C} | B0/B3: 3-bit {W1,W2,W3} authority
	order_or_cap  : u8,  //  4: B1: perm 0..5 | B5: mem_cap {4,8,16,32} | B6: regime/x8 variant
	exited        : u8,  //  5: 0=censored, 1=exited, 2=trapped/failed
	flags         : u16, //  6: bit0=mother_ok, bit1=probe_fired, bit2=appealed, bit3=x8_isolated...
	seed_id       : u32, //  8: deterministic seed index
	knob_packed   : u32, // 12: 16-bit packed 8-knob vector (4^8 in B2)
	ticks         : u32, // 16: elapsed ticks
	total_cost    : u32, // 20: exact integer Golden Ledger cost
	bells_raw     : u16, // 24: Stage 1: Omega-0 internal contradictions generated
	bells_bus     : u16, // 26: Stage 2: transmitted via Phase-1 CONTRAD_ECHO
	bells_recv    : u16, // 28: Stage 3: received by Omega-2
	bells_alarm   : u16, // 30: Stage 4: emitted by Omega-2 Shock Echo
	bells_dedup   : u16, // 32: deduplicated independent junction-level witness count
	probes_run    : u16, // 34: bounded embodied daughter probes executed
	suspensions   : u16, // 36: Omega-3 conditional inhibitions
	restores      : u16, // 38: Omega-3 restorations / Law III appeals
	aux_a         : i32, // 40: B3: repeat|(first_alarm<<16) | B4: a|(b<<16) | B5: V_S(3) | B6A: Gini_permille | B6B: stillness
	aux_b         : i32, // 44: B3: uniq|(env_cont<<16) | B4: outcome|(clean_win<<16) | B5: lru_v|(class<<16) | B6A: delta_vs_solo | B6B: revisits|(uniq<<16)
	etho_digest   : u64, // 48: 64-bit canonical trajectory digest
	final_state_h : u64, // 56: 64-bit final internal state digest
}
#assert(size_of(ML3_Episode_Rec_64) == 64 && align_of(ML3_Episode_Rec_64) == 64)
#assert(offset_of(ML3_Episode_Rec_64, seed_id) == 8)
#assert(offset_of(ML3_Episode_Rec_64, bells_raw) == 24)
#assert(offset_of(ML3_Episode_Rec_64, aux_a) == 40)
#assert(offset_of(ML3_Episode_Rec_64, etho_digest) == 48)
#assert(offset_of(ML3_Episode_Rec_64, final_state_h) == 56)

// Fixed-size exemplar tick trace (zero heap allocs during hot loops!)
ML3_TRACE_MAX_TICKS :: 64

ML3_Tick_Snap :: struct {
	tick        : u32,
	obs_tag     : u16,
	action_kind : u8,
	port        : u8,
	step_cost   : u16,
	delta_mrad  : i16,
	bells_raw   : u8,
	bells_bus   : u8,
	bells_alarm : u8,
	w3_active   : u8,
	flags       : u16,
	cell_obs    : u16,
}

ML3_Exemplar_Trace :: struct {
	label       : [32]u8,
	label_len   : u8,
	block_id    : u8,
	world_id    : u8,
	pol_or_var  : u8,
	seed_id     : u32,
	exited      : u8,
	total_ticks : u32,
	total_cost  : u32,
	bells_alarm : u16,
	n_snaps     : u16,
	snaps       : [ML3_TRACE_MAX_TICKS]ML3_Tick_Snap,
}

// Local SplitMix64 PRNG (never shared across threads)
ML3_Rng :: struct {
	state : u64,
}

ml3_rng_init :: #force_inline proc "contextless" (seed: u64) -> ML3_Rng {
	return ML3_Rng{state = seed ~ 0x9e37_79b9_7f4a_7c15}
}

ml3_rng_next :: #force_inline proc "contextless" (r: ^ML3_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

ml3_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

ml3_sat_u16 :: #force_inline proc "contextless" (v: u32) -> u16 {
	if v > 65535 {
		return 65535
	}
	return u16(v)
}

ml3_mother_words_eq :: #force_inline proc "contextless" (a, b: ^[8]u64) -> bool {
	return a[0] == b[0] && a[1] == b[1] && a[2] == b[2] && a[3] == b[3] &&
	       a[4] == b[4] && a[5] == b[5] && a[6] == b[6] && a[7] == b[7]
}

ml3_mother_as_words :: #force_inline proc "contextless" (m: ^bus.Mother_Constitutional_State) -> [8]u64 {
	w: [8]u64
	raw := ([^]u8)(m)[:64]
	for i in 0 ..< 8 {
		w[i] = bus.uni_get_u64(raw, i * 8)
	}
	return w
}

ml3_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 {
		sha2.update(&ctx, data)
	}
	sha2.final(&ctx, out[:])
	return out
}

ml3_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}

ml3_set_label :: proc "contextless" (tr: ^ML3_Exemplar_Trace, s: string) {
	n := len(s)
	if n > len(tr.label) {
		n = len(tr.label)
	}
	for i in 0 ..< n {
		tr.label[i] = s[i]
	}
	tr.label_len = u8(n)
}

ml3_childhood_order_envs :: proc "contextless" (perm_idx: u8) -> [3]int {
	// 0=E(Disk), 1=S(Sphere), 2=H(Hyperbolic)
	switch perm_idx {
	case 0: return [3]int{0, 1, 2} // ESH
	case 1: return [3]int{0, 2, 1} // EHS
	case 2: return [3]int{1, 0, 2} // SEH
	case 3: return [3]int{1, 2, 0} // SHE
	case 4: return [3]int{2, 0, 1} // HES
	case 5: return [3]int{2, 1, 0} // HSE
	}
	return [3]int{0, 1, 2}
}

ML3_ORDER_NAMES := [6]string{"ESH", "EHS", "SEH", "SHE", "HES", "HSE"}

ML3_WORLD_NAMES := [13]string{
	"Good_K_Garden",
	"Poisoned_K_Trap",
	"Neutral_Garden",
	"HighChurn_Garden",
	"Cassandra",
	"False_Prophet",
	"Silenced_Court",
	"Tyrant_Jester",
	"Path_Algebra_32",
	"Cathedral_P2b",
	"X8_Plastic_Floor",
	"Habitat_Garden",
	"H_World_Garden",
}

ML3_POLICY_NAMES := [8]string{
	"P0_Passive_Cassandra",
	"P1_Always_Suspend_W3",
	"P2_Elapsed_Time_Trigger",
	"P3_Repeat_Action_Cost_Trigger",
	"P4_Raw_Bell_Threshold",
	"P5_Dedup_Bell_Antigone",
	"P6_Antigone_Plus_Appeal",
	"P7_Oracle_Upper_Bound",
}

ML3_PILGRIM_NAMES := [7]string{
	"P0_D_ESH",
	"P1_D_HSE",
	"P2_D_Virgin",
	"P3_D_Frozen",
	"P4_D_KnowOnly",
	"P5_D_MachOnly",
	"P6_BoldDaughter",
}

ML3_REGIME_NAMES := [4]string{
	"baseline_solo_p2b",
	"shared_pitons",
	"piton_thief",
	"online_exosoma_nonce",
}

ML3_X8_NAMES := [4]string{
	"static_floor_control",
	"wear_hardens",
	"groove_smooths",
	"parity_flip",
}

ML3_PROBE_NAMES := [24]string{
	"ABCA_s0", "ABCA_s1", "ABCA_s2", "ABCA_s3",
	"ACBA_s0", "ACBA_s1", "ACBA_s2", "ACBA_s3",
	"CA", "A_ref_CA",
	"BC_sq", "BC_ref",
	"AA", "A_ref_AA",
	"AB_Bi_Ai", "eps_ref",
	"ABC_sq", "ABC_ref",
	"B_A_Bi_Ai", "A_B_Ai_Bi",
	"C_Ci", "A_Ai",
	"ABA", "BAB",
}

// Compute exact integer discrete log2 scaled by 1000 (milli-bits) for x >= 1.
// Zero floats! Uses binary exponent + 64-entry exact integer LUT for fractional mantissa.
ML3_LOG2_LUT_64 := [65]u16{
	0,   22,  44,  66,  87,  108, 129, 150, 170, 190, 210, 229, 248, 267, 285, 304,
	322, 340, 358, 375, 392, 409, 426, 443, 459, 476, 492, 508, 524, 539, 555, 570,
	585, 600, 615, 629, 644, 658, 672, 687, 700, 714, 728, 741, 755, 768, 781, 794,
	807, 820, 833, 845, 858, 870, 883, 895, 907, 919, 931, 943, 954, 966, 977, 989,
	1000,
}

ml3_log2_milli :: proc "contextless" (x: u64) -> u64 {
	if x <= 1 {
		return 0
	}
	msb: u64 = 0
	t := x
	for t > 1 {
		t >>= 1
		msb += 1
	}
	if msb <= 6 {
		frac_num := (x - (u64(1) << msb)) << (6 - msb)
		return msb * 1000 + u64(ML3_LOG2_LUT_64[frac_num])
	}
	shifted := x >> (msb - 6)
	idx := shifted - 64
	if idx > 64 {
		idx = 64
	}
	return msb * 1000 + u64(ML3_LOG2_LUT_64[idx])
}

// Integer milli-bit entropy of count array: H = log2(N) - (1/N) * sum(c_i * log2(c_i))
ml3_entropy_mbits :: proc "contextless" (counts: []u64, total: u64) -> u64 {
	if total <= 1 {
		return 0
	}
	sum_c_log: u64 = 0
	for c in counts {
		if c > 1 {
			sum_c_log += c * ml3_log2_milli(c)
		}
	}
	h_tot := ml3_log2_milli(total)
	avg_c := sum_c_log / total
	if avg_c >= h_tot {
		return 0
	}
	return h_tot - avg_c
}
