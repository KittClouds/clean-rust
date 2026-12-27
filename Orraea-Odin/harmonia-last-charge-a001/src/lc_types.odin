package harmonia_last_charge

import bl "../../blastema-a002/src"
import cb "../../cbwa-v2/src"
import ha "../../harmonia/src"
import hf "../../harmonia-friends-a001/src"
import hi "../../harmonia-invents-a001/src"
import m2 "../../morphogenesis-relevance-a002/src"
import pal "../../palindromia/src"
import pwt "../../phase-warper-tile/src"

LISTEN :: hf.LISTEN // 1,024

// ---- Arena 1: Super-Scientist Seed S1+S2 (by lot then checkered & by lot then mirrored) ----
Arena1_Row :: struct {
	tile_idx:    int,
	world_id:    int, // 0=calm, 1=by lot then checkered, 2=by lot then mirrored
	life:        int,
	organs:      int,
	told:        int,
	base_right:  int,
	base_asked:  int,
	sci_right:   int, // PWT period-2 split + parity-mask-before-Ferryman
	sci_asked:   int,
	p2_score:    i32,
	sci_adopted: u8,  // 0=organs, 1=base, 2=pwt_checkered_mask, 3=pwt_even_odd_split
}

// ---- Arena 2: Super-Scientist Seed S3 (by lot then quadratic — non-linear 3-way synergy!) ----
Arena2_Row :: struct {
	tile_idx:      int,
	world_id:      int, // 0=calm, 1=quadratic crosstalk, 2=by lot then quadratic
	life:          int,
	organs:        int,
	told:          int,
	base_right:    int, // harmonia-friends RFP
	pw_only_right: int, // Phantomwing alone (no Ferryman)
	fp_only_right: int, // Ferryman + Prismatic (no Phantomwing)
	sci_right:     int, // PW blind-distance kernel BEFORE Ferryman + Prismatic!
	sci_asked:     int,
	pw_kernel_id:  u8,
	pw_anf_deg:    int,
}

// ---- Arena 3: Super-Scientist Seed S4 (A->B->A cyclic return via Palindromia LIN2X2 Fossil Vault) ----
Arena3_Row :: struct {
	tile_idx:          int,
	life:              int,
	organs:            int,
	told:              int,
	no_rehunt_right:   int, // stuck on regime B (by lot) after returning to A (leaking)
	rehunt_right:      int, // Blastema+CBWA re-hunts from scratch
	rehunt_asked:      int,
	rehunt_fm_calls:   int,
	fossil_right:      int, // Palindromia LIN2X2 bit-exact rewind -> instant 0-question recall!
	fossil_asked:      int,
	fossil_fm_calls:   int,
	pal_bit_errors:    int, // MUST BE 0 (exact bijection verify!)
	bl_shifts:         int,
	cb_laws_admitted:  int,
	cb_laws_refuted:   int,
	cb_readmissions:   int,
}

// ---- Palindromia V2 Reversible Fossil Slot (stores a conquered Idea inside 256-bit LIN2X2 planes!) ----
Pal_Fossil :: struct {
	valid:    bool,
	evolved:  pal.Planes, // 32 B reversible evolved state E_T(x)
	horizon:  u32,
	idea:     hf.Idea,    // full Idea metadata verified against bit-exact rewind checksum
	tag_hash: u64,
}

// ---- Arena 4: Pure Vibe Tiling (Holonomia Q8 + Anyonica Z[zeta_10] + Mimesis x Jester-Echo) ----
Arena4_Vibe_Row :: struct {
	tile_idx:             int,
	// V1: Holonomia Q_8 non-Abelian [RULE, LOT] commutator & camouflage audit
	hol_camo_invar_ok:    bool, // 100% gauge-invariant conjugacy classes after random vertex camouflage
	hol_comm_lot_leak:    u8,   // Q_8 Wilson loop for BY_LOT -> LEAK
	hol_comm_leak_lot:    u8,   // Q_8 Wilson loop for LEAK -> BY_LOT
	hol_comm_distinct:    bool, // +k vs -k (non-abelian order sensitivity!)
	hol_emp_asym_lot_lk:  i32,  // empirical stream commutator asymmetry on BY_LOT->LEAK
	hol_emp_asym_lk_lot:  i32,  // empirical stream commutator asymmetry on LEAK->BY_LOT
	// V2: Anyonica Z[zeta_10] Fibonacci Braid Sorter on live Ferryman permutations
	any_swaps_len:        int,
	any_norm_exact:       bool, // fib2_norm_z10 == Z10_ONE (0 drift!)
	any_shake_inv_exact:  bool, // sigma_k * sigma_k^-1 cancels bit-for-bit after 2D shake
	any_max_bits:         u32,
	any_p0_a:             i64,  // Z[phi] exact coefficient a of P(|1>) = a + b*phi
	any_p0_b:             i64,
	// V3: Mimesis black-box distillation + Jester-Echo counterfactual conscience
	mim_pokes:            int,
	mim_clean_acc_pm:     int,  // per-mille accuracy of distilled table on clean Harmonia map
	mim_poison_blocked:   int,  // out of 8 poisoned dreams blocked by Jester-Echo
	mim_clean_admitted:   int,  // out of 8 clean dreams admitted by Jester-Echo
	je_calm_evals_saved:  int,  // from live je2_run_echo_hillclimb comparison
}

// ---- Arena 5: Quad-Physics Vascular Bus Showdown ----
Bus_Substrate :: enum u8 {
	FLAT_CLAD         = 0, // M2_Gel K=2 closed control
	SOFT_BUS          = 1, // M2_Gel K=64 always open
	VEIN_AUTO         = 2, // Perfect Cell M2_Gel adaptive K=2/64/112
	CHIRALIA_EDGE     = 3, // Chiralia 32x32 Floquet chiral interior domain wall
	PRISM_VEIN_HYBRID = 4, // Elitzur Zeno N=64 IFM + Perfect Cell VEIN_AUTO + Chiralia crater detour
}

Bus_Siege :: enum u8 {
	CALM_BUS       = 0, // intact substrate
	CRATER_SIEGE   = 1, // physical dead crater knocks out middle lanes
	BOMB_BYZANTINE = 2, // 2/5 lanes are hair-trigger bombs / Byzantine hijackers
}

Arena5_Bus_Row :: struct {
	tile_idx:       int,
	siege:          Bus_Siege,
	sub:            Bus_Substrate,
	delivered:      int,  // out of 5 council packets delivered intact & unpoisoned
	exact_codec:    int,
	bombs_detonated: int, // physical scars / detonations triggered (Elitzur minimizes!)
	bombs_ifm_caught: int, // caught interaction-free!
	backscattered:  int,  // Chiralia backscatter count (MUST BE 0!)
	e_injected:     i64,
	e_damped:       i64,
	e_absorbed:     i64,
	gel_ledger_err: i64,  // MUST BE 0!
	elz_prob_ppm:   u32,  // MUST BE 1,000,000 (exact conservation!)
	council_right:  int,  // actual downstream Harmonia accuracy (out of 1,024) gated by this bus!
}

// Per-thread reusable state
LC_State :: struct {
	sturmian:  [pwt.PWT_STURMIAN_CNT]pwt.Sturmian_Model,
	genome:    bl.Genome,
	genome_ok: bool,
	tissue:    bl.Tissue,
	cb_cs:     cb.Conditioning_State,
	cb_reg:    cb.Law_Registry,
	gel:       m2.M2_Gel,
}

_ :: hi.Album
_ :: ha.Shape
