package harmonia_council

import bl "../../blastema-a002/src"
import cb "../../cbwa-v2/src"
import ha "../../harmonia/src"
import hf "../../harmonia-friends-a001/src"
import m2 "../../morphogenesis-relevance-a002/src"
import pwt "../../phase-warper-tile/src"

LISTEN :: hf.LISTEN // 1,024 ticks per stretch
COUNCIL_LANES :: m2.M2_N_SIGNALS // 5 gel lanes: 0=Rules/PW/PWT, 1=Ferryman, 2=Prismatic/QM, 3=Spectre/CBWA, 4=Blastema

// 3 Perfect Cell communication layouts for the 5-channel inter-organ council bus.
Cell_Layout :: enum u8 {
	FLAT_CLAD = 0, // All 5 lanes locked at K_CLAD=2 (closed transport cutoff control)
	SOFT_BUS  = 1, // All 5 lanes locked at K_SOFT=64 (permanently open low-SNR bus)
	VEIN_AUTO = 2, // Adaptive differentiation: K_CLAD=2 <-> K_SOFT=64 <-> K_VEIN=112 via CBWA rent + Blastema trust
}

// Experimental arms: clean single-organ additions over Harmonia-Friends RFP baseline,
// plus full council across all 3 Perfect Cell communication layouts.
Council_Arm :: enum u8 {
	FRIENDS_BASE = 0, // Exact harmonia-friends-a001 RFP baseline (zero new council organs)
	PLUS_PW      = 1, // + Phantomwing a003 (RM(2) Boolean crosstalk repair + WHT flatness noise screen)
	PLUS_PWT     = 2, // + Phase Warper tile (123 Sturmian cadence + OFA + period-2 even/odd phase split)
	PLUS_QM      = 3, // + Quantum Mind Eye v2 (Clifford/Stabilizer obstruction guard)
	PLUS_SP      = 4, // + Spectre a001 (exact dyadic Z[1/sqrt(2)] amplitude weighting over candidates)
	PLUS_BL_CB   = 5, // + Blastema a002 (stem.txt mood shift trigger) + CBWA v2 (provenance/guard/rent)
	COUNCIL_CLAD = 6, // Full council routed through FLAT_CLAD (K=2) gel
	COUNCIL_SOFT = 7, // Full council routed through SOFT_BUS (K=64) gel
	COUNCIL_VEIN = 8, // Full council routed through VEIN_AUTO (adaptive K=2/64/112) gel
}

// Non-linear Boolean RM(2) wire repair idea synthesized by Phantomwing a003.
PW_Repair :: struct {
	active:       bool,
	wires:        int,
	pin_idx:      [6]u8, // input wire indices forming the 6-bit local projection
	n_pins:       int,
	target_mask:  u64,   // bit i set if output wire i has a validated RM(2) residual mask
	rm2_tt:       [ha.WIRES]u64, // 64-entry truth table of correction bit y[i] ^ x[i] over the 6 pins
	max_anf_deg:  int,
	max_wht:      i32,
	wht_flat:     bool,  // true when spectrum looks like random/foreign noise
	inconsistent: int,
	err_sum:      int,
}

// Phase Warper cadence analysis + optional period-2 split idea (even vs odd ticks).
PWT_Split :: struct {
	active:          bool,
	sturmian_mode:   pwt.Clock_Norm_Mode,
	period2_score:   i32, // >0 when even/odd ticks cluster far tighter than mixed ticks
	ofa_distinct:    int,
	even_idea:       hf.Idea,
	odd_idea:        hf.Idea,
	even_valid:      bool,
	odd_valid:       bool,
	combined_right:  int,
}

// Quantum Mind Eye v2 algebraic obstruction report over candidate hypotheses.
QM_Guard :: struct {
	comm_defect:      int,
	unresolved_pairs: int,
	obstructed:       bool,
	extra_ahead:      int, // extra answer margin demanded when obstructed
	ops:              u64,
}

// Spectre a001 exact dyadic Z[1/sqrt(2)] hypothesis interference report.
SP_Belief :: struct {
	winner_idx:  int,
	prob_num:    u64,
	prob_den:    u64,
	margin_q12:  i32,
	p2_norm:     u8,
	norm_viols:  u32,
	active:      bool,
}

// Blastema a002 regime-shift monitor report.
BL_Report :: struct {
	shifts_detected: int,
	last_job:        u8,
	final_taste:     i32,
	final_trust:     i32,
	final_news:      i32,
	rehunt_ticks:    int,
}

// CBWA v2 provenance, guard-conflict, and rent-eviction report.
CB_Report :: struct {
	laws_admitted:  int,
	guard_conflicts: int,
	laws_refuted:   int,
	evictions:      int,
	readmissions:   int,
}

// Perfect Cell M2_Gel communication layout telemetry.
Cell_Bus_Report :: struct {
	layout:          Cell_Layout,
	transmissions:   u32,
	lanes_vein:      u8,
	lanes_soft:      u8,
	lanes_clad:      u8,
	rx_valid_count:  u32,
	rx_exact_count:  u32,
	e_injected:      i64,
	e_damped:        i64,
	e_absorbed:      i64,
	max_ledger_err:  i64,
	gel_ops:         u64,
	neg_clamps:      u32,
	scars:           u32,
	final_lane_k:    [COUNCIL_LANES]i16,
}

// Reusable scratch state for one thread/room.
Council_State :: struct {
	sturmian:    [pwt.PWT_STURMIAN_CNT]pwt.Sturmian_Model,
	genome:      bl.Genome,
	genome_ok:   bool,
	tissue:      bl.Tissue,
	cb_cs:       cb.Conditioning_State,
	cb_reg:      cb.Law_Registry,
	gel:         m2.M2_Gel,
}

Council_Row :: struct {
	alone:         int,
	organs:        int,
	told:          int,
	still_words:   int,
	right:         [Council_Arm]int,
	asked:         [Council_Arm]int,
	adopted:       [Council_Arm]u8, // 0=organs, 1=RFP, 2=PW_RM2, 3=PWT_SPLIT, 4=SP_PICK, 5=BL_REHUNT
	pw_max_deg:    int,
	pw_wht_flat:   bool,
	pw_repaired:   int, // wires repaired by PW RM(2)
	pwt_mode:      pwt.Clock_Norm_Mode,
	pwt_p2_score:  i32,
	qm_obstructed: bool,
	qm_defect:     int,
	sp_norm_viols: u32,
	sp_margin_q12: i32,
	bl_shifts:     int,
	cb_admitted:   int,
	cb_refuted:    int,
	cb_conflicts:  int,
	bus:           [3]Cell_Bus_Report, // indexed by Cell_Layout
}
