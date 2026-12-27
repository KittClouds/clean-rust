package gmn_aerosmith_a002

// ============================================================================
// GMN-AEROSMITH-A002 · THE PARADOX FORGE
//   Fusing A001 Winners (W15, W29, W46, W23, W16, W01) +
//   7 Complementary Tile Effects (E1..E7) +
//   Pushing the Zero-Wire Island Paradox to 3-Island & 7-Island Total Void +
//   CAP Decapitation, Byzantine CAP Poisoning, & Fast-Shift Law Inversion +
//   21 Pairwise Synergy Reactions (I_ij) + 64 Wild Weird Chimeras!
//
// Standalone bare-metal integer Odin:
//   - Zero floating-point arithmetic, zero `do`, zero `/` or `%` in src/*.odin
//   - Zero external `../../` donor imports (A001 & all prior labs untouched!)
//   - Exact 0-drift conservation ledger on every PHYSIS gel run
//
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

PF_MAGIC       :: u32(0x5046_4132) // "PFA2"
PF_N           :: 16
PF_K_MIN       :: i16(2)
PF_K_VIRGIN    :: i16(24)
PF_K_MAX       :: i16(112)
PF_K_SHIFT     :: u32(9)
PF_RX_THRESH   :: i32(3)

TB_N_PROTO     :: 13
TB_SEAM_SHIFT  :: 3
TB_MAX_LEN     :: 48
TB_MAX_MOTORS  :: 16

Wire_Kind :: enum u8 {
	GOO_MYCELIUM             = 0,
	TUBULINA_ONLY            = 1,
	CHIRALIA_ONLY            = 2,
	ONE_OF_EACH_ZOO          = 3,
	TUBULINA_INSIDE_MYCELIUM = 4,
	RANDOM_PER_EDGE_MIX      = 5,
}

Weird_Layout :: enum u8 {
	ISLANDS_2_0W       = 0, // A001 #1 Paradox: 2 islands {0,1,2} | {3,4,5,6}, 0 bridge wires
	ISLANDS_3_0W       = 1, // 3 disconnected islands {0,1} | {2,3} | {4,5,6}, 0 bridge wires!
	TOTAL_VOID_7I_0W   = 2, // ULTIMATE PARADOX: 7 solo islands, ZERO wires on entire chip!
	GHOST_MOAT_0W      = 3, // 2 islands with 0 wires sitting over a living PHYSIS gel moat
	LIFELINE_1W_CHIRAL = 4, // Anti-paradox control: 2 islands + 1 Chiralia emergency lifeline wire
	DORSAL_PERP_CROSS  = 5, // A001 #4 W29 winner layout
	SANDWICH_3D_STACK  = 6, // A001 Pareto W23 winner layout
	SUBMARINE_CAP      = 7, // Weird: CAP buried underneath in gel, Tubulina arch overhead!
	MOBIUS_TWIST_LOOP  = 8, // Weird: twisted helical loop flipping parity each lap
	PARASITIC_DUAL_ARC = 9, // Weird: error-piggybacking dual arc + sparse cross-chords
}

Cap_Mode :: enum u8 {
	NO_CAP              = 0,
	SINGLE_DORSAL       = 1,
	DUAL_DORSAL         = 2,
	PERPENDICULAR       = 3,
	COMPETING_DUAL_CAPS = 4,
	COOP_TRIAD_CAPS     = 5,
	CAP_ON_CAP_META     = 6,
	PARASITIC_ERROR_CAP = 7, // Sub-CAP #2 listens ONLY to Sub-CAP #1's prediction residuals!
}

Cap_Route :: enum u8 {
	DIRECT_DORSAL_TAP    = 0,
	KINESIN_UP_DYNEIN_DN = 1,
	RESIDUAL_BOOST_ONLY  = 2,
	ELITZUR_SILENT_POLL  = 3,
	QUORUM_SYMBIO_LOCK   = 4,
}

// 7 Complementary Tile Effects (bitmask u8, bits 0..6)
Effect_Bit :: enum u8 {
	PALINDROMIA_REWIND    = 0, // E1: 2-bit burst rewind scrubbing (cannot fix persistent lies)
	SYMPHONIA_PACEMAKER   = 1, // E2: storm-gating plasticity cadence (risks lag on fast shift!)
	MIMESIS_SHADOW        = 2, // E3: distilled local shadow reflex (survives decap; stale on shift!)
	JESTER_ECHO_VETO      = 3, // E4: counterfactual Byzantine CAP authority revocation
	PHYSIS_GEL_BLEED      = 4, // E5: wireless 2D gel volume bridge (dies in crater/famine!)
	TUBULINA_GTP_SHIELD   = 5, // E6: rear-anchored Dynein launchpad behind 7 GTP islands
	ANYONICA_Q8_BRAID     = 6, // E7: non-Abelian Q_8 braid phase tagging across wireless hops
}

EFF_PALINDROMIA :: u8(1 << 0)
EFF_SYMPHONIA   :: u8(1 << 1)
EFF_MIMESIS     :: u8(1 << 2)
EFF_JESTER      :: u8(1 << 3)
EFF_PHYSIS_GEL  :: u8(1 << 4)
EFF_GTP_SHIELD  :: u8(1 << 5)
EFF_Q8_BRAID    :: u8(1 << 6)
EFF_ALL_7       :: u8(0x7F)

// ---- Conserved 16x16 PHYSIS Gel Lattice ----
PF_Lattice :: struct {
	hx:             [PF_N][PF_N]i16,
	vy:             [PF_N][PF_N]i16,
	u:              [PF_N][PF_N]i32,
	u_next:         [PF_N][PF_N]i32,
	e_injected:     i64,
	e_damped:       i64,
	e_absorbed:     i64,
	max_ledger_err: i64,
	neg_clamps:     u32,
	scars:          u32,
	tick:           u32,
}

// ---- Real Tubulina v2 13-Protofilament Helical Track ----
TB_Motor_Kind :: enum u8 {
	KINESIN = 0,
	DYNEIN  = 1,
}

TB_Motor :: struct {
	kind:      TB_Motor_Kind,
	p:         u8,
	z:         u8,
	active:    bool,
	delivered: bool,
	payload:   u16,
}

TB_Track :: struct {
	occupied:  [TB_N_PROTO]u64,
	tau:       [TB_N_PROTO]u64,
	gtp_mask:  u64,
	tip_len:   int,
	motors:    [TB_MAX_MOTORS]TB_Motor,
	n_motors:  int,
	moves:     u32,
	waiting:   u32,
	sidesteps: u32,
	ticks:     u32,
}

// ---- Arena 1: Real Physical Kernel Proofs ----
Arena1_Kernels_Report :: struct {
	// 1A: Tubulina baseline vs E6 Rear-Anchored GTP-Shield under 20-tick catastrophe storm
	tub_base_kin_ok:      u32,
	tub_base_dyn_ok:      u32,
	tub_base_storm_pm:    u32,
	tub_shield_kin_ok:    u32,
	tub_shield_dyn_ok:    u32,
	tub_shield_storm_pm:  u32,
	tub_shield_sidesteps: u32,
	tub_rule_best_ok:     bool,
	// 1B: Wireless 2D PHYSIS gel bleed across 0-wire moat (gap=2, 3, 4, crater, famine)
	gel_gap2_rx:          i32,
	gel_gap3_rx:          i32,
	gel_gap4_rx:          i32,
	gel_crater_rx:        i32,
	gel_famine_rx:        i32,
	gel_gap2_scars:       u32,
	gel_max_ledger_err:   i64,
	// 1C: Palindromia 2-bit burst repair vs persistent lie boundary + Q_8 braid + Chiralia
	palin_2bit_ok:        bool,
	palin_lie_blind:      bool, // HONEST BOUNDARY: rewind cannot fix a consistent persistent lie!
	q8_braid_ok:          bool,
	chiralia_detour_pm:   u32,
	ok:                   bool,
}

// ---- Unified Organism Evaluation Result (9 Regimes: R0..R7 + R8_NULL) ----
Organism_Config :: struct {
	id:           u8,
	seed:         u64,
	wire_kind:    Wire_Kind,
	layout:       Weird_Layout,
	cap_mode:     Cap_Mode,
	cap_route:    Cap_Route,
	effect_mask:  u8,  // 7-bit mask of E1..E7
	n_effects:    u8,
	n_wires:      u8,
	n_caps:       u8,
	edge_mask:    u32,
	edge_wires:   [21]u8,
	// Scores (permille 0..1000) across 8 real regimes + 1 null control
	all_score_pm:   u32, // mean of R0..R7
	r0_clean_pm:    u32,
	r1_storm_pm:    u32,
	r2_crater_pm:   u32,
	r3_lag_q8_pm:   u32,
	r4_famine_pm:   u32,
	r5_cap_decap:   u32, // Mid-run Dorsal CAP decapitation!
	r6_cap_poison:  u32, // Byzantine Apate CAP poisoning!
	r7_fast_shift:  u32, // Mid-run legitimate law inversion!
	r8_null_pm:     u32, // Pure 1/8 chance anti-cheating control!
	energy_cost:    u32,
	pareto_eff:     u32, // (all_score_pm * 100) / max(1, energy_cost)
	bit_repairs:    u32,
	veto_triggers:  u32,
	shadow_saves:   u32,
}

// ---- Arena 2: Pushing the Zero-Wire Island Paradox (12 Named Archetypes) ----
Arena2_Paradox_Report :: struct {
	rows:                [12]Organism_Config,
	base_w15_decap_pm:   u32,
	phoenix_decap_pm:    u32,
	void7_all_pm:        u32,
	naked_void_all_pm:   u32,
	null_all_ok:         bool,
	ok:                  bool,
}

// ---- Arena 3: Single-Effect Ablation & 21 Pairwise Synergy Reactions ----
Synergy_Pair :: struct {
	eff_a:         u8,
	eff_b:         u8,
	u_base:        u32,
	u_a:           u32,
	u_b:           u32,
	u_ab:          u32,
	interaction_i: i32, // I = U(AB) - U(A) - U(B) + U(0) (>0 synergy, <0 antagonism!)
	pareto_ab:     u32,
}

Arena3_Synergy_Report :: struct {
	base_row:         Organism_Config,
	single_rows:      [7]Organism_Config,
	all7_row:         Organism_Config,
	pairs:            [21]Synergy_Pair,
	best_pair_idx:    u8,
	worst_pair_idx:   u8,
	n_synergistic:    u32,
	n_antagonistic:   u32,
	null_all_ok:      bool,
	ok:               bool,
}

// ---- Arena 4: 64 Wild Weird Chimeras (16 Hand-Crafted + 48 Random Mutants) ----
Arena4_Chimeras_Report :: struct {
	configs:            [64]Organism_Config,
	top10_idx:          [10]u8,
	bottom5_idx:        [5]u8,
	best_overall_idx:   u8,
	best_pareto_idx:    u8,
	best_decap_idx:     u8,
	best_poison_idx:    u8,
	best_shift_idx:     u8,
	best_void7_idx:     u8,
	// Main effects
	mean_by_wire:       [6]u32,
	count_by_wire:      [6]u32,
	mean_by_layout:     [10]u32,
	count_by_layout:    [10]u32,
	mean_by_cap:        [8]u32,
	count_by_cap:       [8]u32,
	mean_by_route:      [5]u32,
	count_by_route:     [5]u32,
	mean_with_eff:      [7]u32,
	mean_without_eff:   [7]u32,
	delta_by_eff:       [7]i32, // mean_with - mean_without!
	null_all_ok:        bool,
	ok:                 bool,
}

Paradox_Forge_Report :: struct {
	magic:       u32,
	arena1:      Arena1_Kernels_Report,
	arena2:      Arena2_Paradox_Report,
	arena3:      Arena3_Synergy_Report,
	arena4:      Arena4_Chimeras_Report,
	total_ops:   u64,
	all_ok:      bool,
	origin_root: u64,
}

// ---- Exact Integer Math Helpers (zero floats, zero `/`, zero `%`) ----

pf_div_u64 :: proc "contextless" (num, den: u64) -> u64 {
	if den == 0 || num == 0 { return 0 }
	q: u64 = 0
	r: u64 = 0
	for i := 63; i >= 0; i -= 1 {
		r = (r << 1) | ((num >> u32(i)) & 1)
		if r >= den {
			r -= den
			q |= (u64(1) << u32(i))
		}
	}
	return q
}

pf_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 || num == 0 { return 0 }
	scaled := num * 1000
	if scaled >= den * 1000 { return 1000 }
	return u32(pf_div_u64(scaled, den))
}

pf_xorshift64 :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	if x == 0 { x = 0x9E37_79B9_7F4A_7C15 }
	x ~= (x << 13)
	x ~= (x >> 7)
	x ~= (x << 17)
	s^ = x
	return x
}

pf_fnv_init :: #force_inline proc "contextless" () -> u64 { return 0xcbf2_9ce4_8422_2325 }
pf_fnv_u64  :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x0000_0100_0000_01b3 }

pf_popcount8 :: proc "contextless" (x: u8) -> u8 {
	c: u8 = 0
	for i in u32(0) ..< 8 {
		if (x & (u8(1) << i)) != 0 { c += 1 }
	}
	return c
}

pf_popcount32 :: proc "contextless" (x: u32) -> u32 {
	c: u32 = 0
	for i in u32(0) ..< 32 {
		if (x & (u32(1) << i)) != 0 { c += 1 }
	}
	return c
}
