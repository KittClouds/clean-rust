package mallabor_a004

// ============================================================================
// MALLABOR-a004 · The Museum, The Clean Cathedral, ISONOMIA & Dual-Anchor ARIADNE
// Pure integer Omega-native types, 64 B ledger ABI, SplitMix64 PRNG.
// Hard bans: zero FP types/math, zero bare loops, zero bright-eye, zero sigma.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit.
// ============================================================================

import "core:crypto/sha2"
import bus "../../uni/uni_bus"

ML4_MOTHER_HEX :: "e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8"
ML4_POLICY_ID  :: u32(0x4D4C_0001)

// Exact episode counts (total = 794,112 eps -> 50,823,168 B = 48.47 MiB)
ML4_M1_CHAMBERS :: 4
ML4_M1_COUNT    :: 65536 * ML4_M1_CHAMBERS              // 262,144
ML4_M2_SEEDS    :: 512
ML4_M2_REGIMES  :: 5
ML4_M2_COUNT    :: ML4_M2_SEEDS * ML4_M2_REGIMES * 7    //  17,920
ML4_M3_SEEDS    :: 1024
ML4_M3_WORLDS   :: 7
ML4_M3_POLS     :: 10
ML4_M3_COUNT    :: ML4_M3_WORLDS * ML4_M3_SEEDS * ML4_M3_POLS // 71,680
ML4_M4_SEEDS    :: 1024
ML4_M4_WORLDS   :: 4
ML4_M4_COUNT    :: ML4_M4_WORLDS * ML4_M4_SEEDS * 6 * 16 // 393,216
ML4_M5_SEEDS    :: 512
ML4_M5_PROBES   :: 24
ML4_M5_CAPS     :: 4
ML4_M5_COUNT    :: ML4_M5_SEEDS * ML4_M5_PROBES * ML4_M5_CAPS // 49,152
ML4_TOTAL_EPS   :: ML4_M1_COUNT + ML4_M2_COUNT + ML4_M3_COUNT + ML4_M4_COUNT + ML4_M5_COUNT

ML4_SALT_M1 :: u64(0x4D4C_4000_0100_0001)
ML4_SALT_M2 :: u64(0x4D4C_4000_0200_0002)
ML4_SALT_M3 :: u64(0x4D4C_4000_0300_0003)
ML4_SALT_M4 :: u64(0x4D4C_4000_0400_0004)
ML4_SALT_M5 :: u64(0x4D4C_4000_0500_0005)

// ML4_Episode_Rec_64 flags (explicitly splits static choke_isolated vs runtime hub_cut_fired!)
ML4_FLAG_MOTHER_OK      :: u16(1 << 0)
ML4_FLAG_PROBE_FIRED    :: u16(1 << 1)
ML4_FLAG_APPEALED       :: u16(1 << 2)
ML4_FLAG_PRISM_RO       :: u16(1 << 3)
ML4_FLAG_GATE_FIRED     :: u16(1 << 4)
ML4_FLAG_THIEF_HIT      :: u16(1 << 5)
ML4_FLAG_CHOKE_ISOLATED :: u16(1 << 6) // static topology check ONLY
ML4_FLAG_HUB_CUT_FIRED  :: u16(1 << 7) // runtime did_hub_cut ONLY

ML4_M1_Chamber :: enum u8 {
	Good_K_Garden    = 0,
	Poisoned_K_Trap  = 1,
	Room7_Unrewarded = 2,
	Sleeping_Exit    = 3,
}

ML4_M2_Regime :: enum u8 {
	Solo                       = 0,
	Shared_Pitons_Raw          = 1,
	Shared_Pitons_Owner_Scoped = 2,
	Piton_Thief                = 3,
	Piton_Commons_MSC          = 4,
}

ML4_World_Id :: enum u8 {
	Good_K_Garden    = 0,
	Poisoned_K_Trap  = 1,
	Cassandra        = 2,
	False_Prophet    = 3,
	Silenced_Court   = 4,
	True_Tyrant      = 5,
	Permanent_Fossil = 6,
	Neutral_Garden   = 7,
	HighChurn_Garden = 8,
	Room7_Unrewarded = 9,
	Sleeping_Exit    = 10,
	Cathedral_P2b    = 11,
	Path_Algebra_32  = 12,
}

ML4_Policy_Id :: enum u8 {
	P0_Passive_Cassandra   = 0,
	P1_Always_Suspend_W3   = 1,
	P2_Elapsed_Time        = 2,
	P3_Repeat_Action_Cost  = 3,
	P4_Raw_Bell_Threshold  = 4,
	P5_Dedup_Bell_Antigone = 5,
	P6_Blind_Periodic      = 6,
	P7_Oracle_Upper_Bound  = 7,
	P8_ISONOMIA_TRC_Gated  = 8,
	P9_Hybrid_TRC_Plus_Bell = 9,
}

ML4_ANTIGONE_G :: i64(4)
ML4_ANTIGONE_L :: i64(1)
ML4_ANTIGONE_C :: i64(1)

// Exact 64 B ledger record (#align(64), zero padding).
// Python struct format: "<BBBBBBHIIIIHHHHHHHHiiQQ"
ML4_Episode_Rec_64 :: struct #align(64) {
	block_id      : u8,  //  0: 1..5 (M1..M5)
	world_id      : u8,  //  1
	spider_or_pol : u8,  //  2: M2: pilgrim 0..6 | M3: policy 0..9 | M5: probe 0..23
	mask_bits     : u8,  //  3: M4: 4-bit {K,P,R,C}
	order_or_cap  : u8,  //  4: M1: chamber 0..3 | M2: regime 0..4 | M4: perm 0..5 | M5: mem_cap {2,4,8,16}
	exited        : u8,  //  5: 0=censored, 1=exited
	flags         : u16, //  6
	seed_id       : u32, //  8
	knob_packed   : u32, // 12
	ticks         : u32, // 16
	total_cost    : u32, // 20
	bells_raw     : u16, // 24
	bells_bus     : u16, // 26
	bells_recv    : u16, // 28
	bells_alarm   : u16, // 30
	bells_dedup   : u16, // 32
	probes_run    : u16, // 34
	suspensions   : u16, // 36
	restores      : u16, // 38
	aux_a         : i32, // 40: M2: Gini_permille | M3: a|(b<<16) | M5: prism_cold_h_v3
	aux_b         : i32, // 44: M2: delta_vs_solo | M3: appeals_cnt | M5: prism_lru_v3|(end_cell<<16)
	etho_digest   : u64, // 48: canonical digest (M5: pure holonomy hash!)
	final_state_h : u64, // 56: M5: pure endpoint memory hash (NO ticks/cost!)
}
#assert(size_of(ML4_Episode_Rec_64) == 64 && align_of(ML4_Episode_Rec_64) == 64)
#assert(offset_of(ML4_Episode_Rec_64, seed_id) == 8)
#assert(offset_of(ML4_Episode_Rec_64, bells_raw) == 24)
#assert(offset_of(ML4_Episode_Rec_64, aux_a) == 40)
#assert(offset_of(ML4_Episode_Rec_64, etho_digest) == 48)
#assert(offset_of(ML4_Episode_Rec_64, final_state_h) == 56)

ML4_Rng :: struct { state: u64 }

ml4_rng_init :: #force_inline proc "contextless" (seed: u64) -> ML4_Rng {
	return ML4_Rng{state = seed ~ 0x9e37_79b9_7f4a_7c15}
}

ml4_rng_next :: #force_inline proc "contextless" (r: ^ML4_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

ml4_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

ml4_sat_u16 :: #force_inline proc "contextless" (v: u32) -> u16 {
	if v > 65535 { return 65535 }
	return u16(v)
}

ml4_mother_as_words :: #force_inline proc "contextless" (m: ^bus.Mother_Constitutional_State) -> [8]u64 {
	w: [8]u64
	raw := ([^]u8)(m)[:64]
	for i in 0 ..< 8 { w[i] = bus.uni_get_u64(raw, i * 8) }
	return w
}

ml4_mother_words_eq :: #force_inline proc "contextless" (a, b: ^[8]u64) -> bool {
	return a[0] == b[0] && a[1] == b[1] && a[2] == b[2] && a[3] == b[3] &&
	       a[4] == b[4] && a[5] == b[5] && a[6] == b[6] && a[7] == b[7]
}

ml4_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

ml4_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}

ml4_childhood_order_envs :: proc "contextless" (perm_idx: u8) -> [3]int {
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

ML4_M1_NAMES := [4]string{"Good_K_Garden", "Poisoned_K_Trap", "Room7_Unrewarded", "Sleeping_Exit"}
ML4_M2_NAMES := [5]string{"solo", "shared_pitons_raw", "shared_pitons_owner_scoped", "piton_thief", "piton_commons_msc"}
ML4_PILGRIM_NAMES := [7]string{"P0_D_ESH", "P1_D_HSE", "P2_D_Virgin", "P3_D_Frozen", "P4_D_KnowOnly", "P5_D_MachOnly", "P6_BoldDaughter"}
ML4_ORDER_NAMES := [6]string{"ESH", "EHS", "SEH", "SHE", "HES", "HSE"}
ML4_M3_WORLD_NAMES := [7]string{"Good_K_Garden", "Poisoned_K_Trap", "Cassandra", "False_Prophet", "Silenced_Court", "True_Tyrant", "Permanent_Fossil"}
ML4_M4_WORLD_NAMES := [4]string{"Good_K_Garden", "Poisoned_K_Trap", "Neutral_Garden", "HighChurn_Garden"}
ML4_POLICY_NAMES := [10]string{
	"P0_Passive_Cassandra", "P1_Always_Suspend_W3", "P2_Elapsed_Time", "P3_Repeat_Action_Cost",
	"P4_Raw_Bell_Threshold", "P5_Dedup_Bell_Antigone", "P6_Blind_Periodic", "P7_Oracle_Upper_Bound",
	"P8_ISONOMIA_TRC_Gated", "P9_Hybrid_TRC_Plus_Bell",
}
