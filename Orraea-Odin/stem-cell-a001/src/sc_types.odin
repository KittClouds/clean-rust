package stem_cell_a001

// ============================================================================
// STEM-CELL-A001 · The First Bit (Individual Memory 0..8 Bits & Material GOO)
//
// Investigates every individual memory budget b in 0..8 bits using identical
// inherited local rules within each population, comparing:
//   - Isolated cells (0..8 bits, local table & local integer perceptron)
//   - Independent simpler Reference Substrate (Ref_Sub: fixed & adaptive)
//   - Live unmodified native GMN (gmn-a001/src: FROZEN, PHYSIS, HYBRID)
//
// Zero TwinTsugi, zero floats, zero `do`, zero hardware `/` or `%` in src/.
// Zero hidden task IDs, zero task-specific init, zero exhaustive search
// disguised as local learning.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import gmn "../../gmn-a001/src"

SC_MAX_BITS      :: 8
SC_BUDGET_COUNT  :: 9 // b = 0, 1, 2, 3, 4, 5, 6, 7, 8
SC_REF_CHANNELS  :: 8 // 8 independent integer conductance channels (covers 2-input 4ch x 2 banks OR 3-input 8ch)
SC_K_MIN         :: u32(2)
SC_K_MAX         :: u32(112)
SC_CARVE_U       :: u32(512) // >= theta_write (256): triggers genuine native PHYSIS/HYBRID self-carving!
SC_PROBE_U       :: u32(240) // < theta_write (256): strictly sub-threshold zero-scar stealth readout!
SC_CARVE_TICKS   :: u32(40)  // ticks per carving pulse (carves 2-hop lane from K=2 to K~75+)
SC_PROBE_TICKS   :: u32(24)  // ticks per stealth read probe (rx ~ 280+ carved vs 0 uncarved)
SC_RX_THRESH     :: u64(16)  // clean readout threshold (carved >= 69..450; uncarved == 0)

// Exact 3-input Boolean truth tables for x = (x2<<2)|(x1<<1)|x0 in 0..7
SC_TGT3_PARITY   :: u8(0x96) // x0 ^ x1 ^ x2       (bits 1,2,4,7)
SC_TGT3_NPARITY  :: u8(0x69) // ~(x0 ^ x1 ^ x2)    (bits 0,3,5,6)
SC_TGT3_MAJORITY :: u8(0xE8) // (x0+x1+x2) >= 2    (bits 3,5,6,7)
SC_TGT3_NMAJ     :: u8(0x17) // ~MAJORITY          (bits 0,1,2,4)
SC_TGT3_MUX      :: u8(0xCA) // x2 ? x1 : x0       (bits 1,3,6,7)
SC_TGT3_NMUX     :: u8(0x35) // ~MUX               (bits 0,2,4,5)

// Common 2-input Boolean truth tables for x = (x1<<1)|x0 in 0..3
SC_TGT2_XOR      :: u8(0x6)  // 0110
SC_TGT2_XNOR     :: u8(0x9)  // 1001
SC_TGT2_AND      :: u8(0x8)  // 1000
SC_TGT2_OR       :: u8(0xE)  // 1110

// ============================================================================
// SIMPLER INDEPENDENT REFERENCE SUBSTRATE (Ref_Sub)
//   - 8 integer conductance channels g[0..7] in [2, 112] (7 packed bits each = 56 bits total)
//   - Fixed mode (adaptive == false): g[] never changes during training or eval
//   - Adaptive mode (adaptive == true): write pulse >= 256 increments g[ch] by +40 (capped 112);
//     read probe (u=240 < 256) never mutates g[] and returns 1 iff g[ch] >= 32.
//   - Optional passive decay (relax_every > 0) for SC-G6 retention comparison.
// ============================================================================
Ref_Sub :: struct {
	g:            [SC_REF_CHANNELS]u32,
	adaptive:     bool,
	relax_mask:   u32, // 0 = no decay; 15 = PHYSIS-like passive decay on (t & 15) == 0
	t_clock:      u32,
	train_writes: u64,
	eval_writes:  u64, // MUST stay 0!
	train_ops:    u64,
	eval_ops:     u64,
	comm_train:   u64,
	comm_eval:    u64,
}

ref_init :: proc "contextless" (s: ^Ref_Sub, adaptive: bool, relax_mask: u32 = 0) {
	s^ = {}
	s.adaptive = adaptive
	s.relax_mask = relax_mask
	for i := 0; i < SC_REF_CHANNELS; i += 1 { s.g[i] = SC_K_MIN }
}

ref_carve :: proc "contextless" (s: ^Ref_Sub, ch: u8) {
	c := int(ch & 7)
	s.train_ops += 1
	s.comm_train += u64(SC_CARVE_U)
	if !s.adaptive { return }
	old := s.g[c]
	nv := old + 40
	if nv > SC_K_MAX { nv = SC_K_MAX }
	s.g[c] = nv
	s.train_writes += u64(nv - old)
}

ref_probe :: proc "contextless" (s: ^Ref_Sub, ch: u8) -> u8 {
	c := int(ch & 7)
	s.eval_ops += 1
	s.comm_eval += u64(SC_PROBE_U)
	// Strictly non-destructive read (eval_writes remains 0!)
	return u8(1) if s.g[c] >= 32 else u8(0)
}

ref_step_silent :: proc "contextless" (s: ^Ref_Sub, ticks: u32) {
	if !s.adaptive || s.relax_mask == 0 { s.t_clock += ticks; return }
	for _ in 0 ..< ticks {
		if (s.t_clock & s.relax_mask) == 0 {
			for i := 0; i < SC_REF_CHANNELS; i += 1 {
				if s.g[i] > SC_K_MIN {
					rx := (s.g[i] - SC_K_MIN) >> 6
					if rx == 0 { rx = 1 }
					s.g[i] = s.g[i] - rx if s.g[i] > SC_K_MIN + rx else SC_K_MIN
				}
			}
		}
		s.t_clock += 1
		s.train_ops += SC_REF_CHANNELS
	}
}

// ============================================================================
// LIVE NATIVE GMN SUBSTRATE WRAPPER (Unmodified gmn-a001/src 16x16 Gmn_Pool)
//   - Uses 1 single 16x16 Gmn_Pool containing 8 strictly isolated 2-hop channels:
//       ch 0..3: rows 1, 5, 9, 13; cols 1 -> 3 (Bank 0 for 2-input; low half for 3-input)
//       ch 4..7: rows 1, 5, 9, 13; cols 9 -> 11 (Bank 1 for 2-input; high half for 3-input)
//   - >= 3 empty guard rows AND >= 5 empty guard columns between every channel -> 0 crosstalk!
//   - Verifies pool_wave_sum == 0 BEFORE every frozen eval probe (zero residual-wave leakage!)
//   - Exact integer energy conservation ledger (gmn_lerr == 0) & zero-scar eval (eval_scars == 0)
// ============================================================================
Gmn_Sub :: struct {
	mesh:         gmn.Gmn_Mesh,
	pid:          gmn.Gmn_Pool_Id,
	t_clock:      u32,
	train_ticks:  u64,
	eval_ticks:   u64,
	train_ops:    u64,
	eval_ops:     u64,
	comm_train:   u64,
	comm_eval:    u64,
	eval_scars:   u64,
	wave_leaks:   u64, // MUST stay 0!
}

gmn_ch_coords :: #force_inline proc "contextless" (ch: u8) -> (row, c_tx, c_rx: int) {
	c := int(ch & 7)
	row = 1 + (c & 3) * 4
	c_tx = 1 if c < 4 else 9
	c_rx = c_tx + 2
	return row, c_tx, c_rx
}

gmn_sub_init :: proc "contextless" (gs: ^Gmn_Sub, chem: gmn.Goo_Chemistry) {
	gs^ = {}
	gmn.gmn_init(&gs.mesh, "STEM_CELL_A001_POOL")
	gs.pid = gmn.gmn_add_pool(&gs.mesh, .DIM_2D, chem, 16, 16, 1, 7)
}

gmn_sub_copy_material :: proc "contextless" (dst, src: ^Gmn_Sub, dst_chem: gmn.Goo_Chemistry) {
	gmn_sub_init(dst, dst_chem)
	sp := &src.mesh.pools[src.pid]
	dp := &dst.mesh.pools[dst.pid]
	// Copy ONLY persistent permeability state (kh, kv); volatile wave u[] starts strictly 0!
	dp.kh = sp.kh
	dp.kv = sp.kv
}

gmn_sub_carve :: proc "contextless" (gs: ^Gmn_Sub, ch: u8) {
	p := &gs.mesh.pools[gs.pid]
	row, c_tx, c_rx := gmn_ch_coords(ch)
	W := int(p.nx)
	tx_i := row * W + c_tx
	rx_i := row * W + c_rx
	gmn.pool_flush_wave(p)
	e0 := p.ledger.e_tx_in
	op0 := p.ledger.ops
	for _ in 0 ..< SC_CARVE_TICKS {
		if p.u[tx_i] < SC_CARVE_U {
			add := SC_CARVE_U - p.u[tx_i]
			p.u[tx_i] += add
			p.ledger.e_tx_in += u64(add)
		}
		_ = gmn.pool_step_2d(p, rx_i, gs.t_clock)
		gs.t_clock += 1
		gs.train_ticks += 1
	}
	gmn.pool_flush_wave(p)
	gs.comm_train += p.ledger.e_tx_in - e0
	gs.train_ops += p.ledger.ops - op0
}

// Frozen read probe: verifies wave_sum == 0 before probing, probes with u=240 < theta_write=256,
// uses FROZEN chemistry if force_frozen else live pool chemistry (verifying 0 scars on PHYSIS!).
gmn_sub_probe :: proc "contextless" (gs: ^Gmn_Sub, ch: u8, force_frozen: bool) -> (bit: u8, rx_tot: u64) {
	p := &gs.mesh.pools[gs.pid]
	if gmn.pool_wave_sum(p) != 0 { gs.wave_leaks += 1 }
	row, c_tx, c_rx := gmn_ch_coords(ch)
	W := int(p.nx)
	tx_i := row * W + c_tx
	rx_i := row * W + c_rx
	saved_chem := p.chem
	if force_frozen { p.chem = .FROZEN }
	e0 := p.ledger.e_tx_in
	op0 := p.ledger.ops
	dw0 := p.ledger.d_meas_write
	for _ in 0 ..< SC_PROBE_TICKS {
		if p.u[tx_i] < SC_PROBE_U {
			add := SC_PROBE_U - p.u[tx_i]
			p.u[tx_i] += add
			p.ledger.e_tx_in += u64(add)
		}
		got := gmn.pool_step_2d(p, rx_i, gs.t_clock)
		rx_tot += u64(got)
		gs.t_clock += 1
		gs.eval_ticks += 1
	}
	gmn.pool_flush_wave(p)
	p.chem = saved_chem
	gs.comm_eval += p.ledger.e_tx_in - e0
	gs.eval_ops += p.ledger.ops - op0
	gs.eval_scars += p.ledger.d_meas_write - dw0
	bit = u8(1) if rx_tot >= SC_RX_THRESH else u8(0)
	return bit, rx_tot
}

// Teacher-free active inference tick (used ONLY in SC-G6 active-use retention comparison!)
gmn_sub_active_use_probe :: proc "contextless" (gs: ^Gmn_Sub, ch: u8, ticks: u32) -> (rx_tot: u64) {
	p := &gs.mesh.pools[gs.pid]
	row, c_tx, c_rx := gmn_ch_coords(ch)
	W := int(p.nx)
	tx_i := row * W + c_tx
	rx_i := row * W + c_rx
	gmn.pool_flush_wave(p)
	for _ in 0 ..< ticks {
		if p.u[tx_i] < SC_PROBE_U {
			add := SC_PROBE_U - p.u[tx_i]
			p.u[tx_i] += add
			p.ledger.e_tx_in += u64(add)
		}
		rx_tot += u64(gmn.pool_step_2d(p, rx_i, gs.t_clock))
		gs.t_clock += 1
	}
	gmn.pool_flush_wave(p)
	return rx_tot
}

gmn_sub_step_silent :: proc "contextless" (gs: ^Gmn_Sub, ticks: u32) {
	p := &gs.mesh.pools[gs.pid]
	gmn.pool_flush_wave(p)
	for _ in 0 ..< ticks {
		_ = gmn.pool_step_2d(p, -1, gs.t_clock)
		gs.t_clock += 1
	}
	gmn.pool_sync_resid(p)
}

gmn_sub_lerr :: #force_inline proc "contextless" (gs: ^Gmn_Sub) -> i64 {
	return gmn.gmn_lerr(&gs.mesh.pools[gs.pid].ledger)
}

gmn_sub_neg_clamps :: #force_inline proc "contextless" (gs: ^Gmn_Sub) -> u32 {
	return gs.mesh.pools[gs.pid].ledger.neg_clamps
}

// ============================================================================
// FULL SC-G0..SC-G8 BENCHMARK REPORT STRUCT
// ============================================================================

Budget_Accounting :: struct {
	cell_bits:             u32, // b in 0..8
	sub_active_bits:       u32, // packed active channel bits (0 isolated; 56 Ref; 112 GMN active lane edges)
	sub_total_bits_packed: u32, // packed total persistent substrate bits (0 isolated; 56 Ref; 3360 GMN 16x16 edges)
	sub_total_bits_raw:    u32, // raw u32 storage bits (0 isolated; 256 Ref; 15360 GMN 16x16 edges)
	volatile_bits_flushed: u32, // u[256] wave bits flushed to 0 before every eval
	train_ops:             u64,
	eval_ops:              u64,
	train_ticks:           u64,
	eval_ticks:            u64,
	comm_train:            u64,
	comm_eval:             u64,
	eval_scars:            u64,
}

Sc_Report :: struct {
	// SC-G0 · Exhaustive 1-bit baseline reproduction (matches lacey-first-bit-act1-20261226)
	g0_ep1_hist:           [5]u32, // expected [1412, 2424, 260, 0, 0]
	g0_ep2_hist:           [5]u32, // expected [1332, 2584, 180, 0, 0]
	g0_ep4_hist:           [5]u32, // expected [1332, 2584, 180, 0, 0]
	g0_two_bit_exact:      u32,    // expected 1016 / 1016
	g0_two_bit_total:      u32,    // expected 1016
	g0_exact_match:        bool,

	// SC-G1 · Attainable function diversity across EVERY b = 0..8 bits
	g1_theo_k1:            [SC_BUDGET_COUNT]u32, // min(4, 2^b)
	g1_theo_k2:            [SC_BUDGET_COUNT]u32, // min(16, 2^b)
	g1_theo_k3:            [SC_BUDGET_COUNT]u32, // min(256, 2^b)
	g1_iso_k1:             [SC_BUDGET_COUNT]u32, // isolated LOCAL_TABLE(b) on 4 unary
	g1_iso_k2:             [SC_BUDGET_COUNT]u32, // isolated LOCAL_TABLE(b) on 16 binary
	g1_iso_k3:             [SC_BUDGET_COUNT]u32, // isolated LOCAL_TABLE(b) on 256 ternary
	g1_ref_fixed_blank_k2: [SC_BUDGET_COUNT]u32, // fixed blank Ref_Sub adds 0 diversity
	g1_ref_fixed_pre_k2:   [SC_BUDGET_COUNT]u32, // frozen pre-trained Ref_Sub (XOR) + regulator/patch cell b=0..8
	g1_ref_adapt_k2:       [SC_BUDGET_COUNT]u32, // adaptive Ref_Sub + b-bit cell on 16 binary
	g1_ref_adapt_k3:       [SC_BUDGET_COUNT]u32, // adaptive Ref_Sub + b-bit cell on 256 ternary
	g1_gmn_frozen_blank_k2:[SC_BUDGET_COUNT]u32, // live GMN FROZEN blank on 16 binary
	g1_gmn_frozen_pre_k2:  [SC_BUDGET_COUNT]u32, // live GMN FROZEN pre-trained (XOR) + regulator/patch cell b=0..8
	g1_gmn_physis_k2:      [SC_BUDGET_COUNT]u32, // live GMN PHYSIS adaptive + b-bit cell on 16 binary

	// SC-G2 · Fixed vs Adaptive GOO Substrates (Ref_Sub vs Live GMN)
	g2_ref_fixed_acc8:     u8, // PARITY on blank fixed Ref_Sub with b=0 -> 4/8 (chance / const-0)
	g2_ref_adapt_acc8:     u8, // PARITY on adaptive Ref_Sub with b=0 -> 8/8
	g2_gmn_frozen_acc8:    u8, // PARITY on blank frozen GMN with b=0 -> 4/8
	g2_gmn_physis_acc8:    u8, // PARITY on live GMN PHYSIS with b=0 -> 8/8
	g2_gmn_hybrid_acc8:    u8, // PARITY on live GMN HYBRID with b=0 -> 8/8
	g2_gmn_min_on_rx:      u64,
	g2_gmn_max_off_rx:     u64, // MUST be 0 (zero crosstalk!)
	g2_gmn_eval_scars:     u64, // MUST be 0!

	// SC-G3 · Individual / Material Memory Transplantation (on PARITY 0x96 / ~PARITY 0x69 / MAJ 0xE8)
	g3_b0_self_gmn:        u8, // (Cell_A(0b), GMN_A) -> 8/8
	g3_b0_cell_only_gmn:   u8, // (Cell_A(0b), GMN_0) -> 4/8 (const-0; 0 carved channels -> competence lost!)
	g3_b0_mat_only_gmn:    u8, // (Cell_0(0b), GMN_A) -> 8/8 (virgin 0-bit cell inherits full PARITY!)
	g3_b8_cell_only_iso:   u8, // (Cell_A(8b), Blank) -> 8/8 (competence lived in cell)
	g3_b8_mat_only_iso:    u8, // (Cell_0(8b), GMN_A) -> 4/8 (isolated cell ignores substrate)
	// Complement-substrate transplant test (frozen GMN holding ~PARITY, env expects PARITY, 1 local error obs):
	g3_comp_b0_gmn:        u8, // 0-bit cell on frozen ~PARITY -> 0/8!
	g3_comp_mem1b_gmn:     u8, // 1-bit direct-memory cell -> fails (<=5/8)
	g3_comp_reg1b_gmn:     u8, // 1-bit polarity regulator -> 8/8 (flips m: 0->1, ZERO substrate writes!)
	// Negative control: orthogonal transplant (frozen GMN holding MAJ, env expects PARITY):
	g3_ortho_reg1b_gmn:    u8, // honest negative: 4/8 (global flip cannot turn MAJ into PARITY!)
	// Ref_Sub parity mirror:
	g3_b0_mat_only_ref:    u8,
	g3_comp_reg1b_ref:     u8,

	// SC-G4 · All 16 Two-Input Boolean Functions across 3 presentation orders
	g4_iso_by_b:           [SC_BUDGET_COUNT]u32, // [1,2,4,8,16,16,16,16,16]
	g4_ref_adapt_by_b:     [SC_BUDGET_COUNT]u32, // 16/16 for all b=0..8
	g4_gmn_physis_by_b:    [SC_BUDGET_COUNT]u32, // 16/16 for all b=0..8 (verified across 3 orders!)
	g4_gmn_order_invar_b0: bool,                 // all 16/16 exact across all 3 orders at b=0

	// SC-G5 · Three-Input Challenge: PARITY (0x96), MAJORITY (0xE8), MULTIPLEXER (0xCA)
	g5_iso_tab_parity:     [SC_BUDGET_COUNT]u8, // accuracy /8 across b=0..8
	g5_iso_tab_maj:        [SC_BUDGET_COUNT]u8,
	g5_iso_tab_mux:        [SC_BUDGET_COUNT]u8,
	g5_perc_4b_parity:     u8, // 5/8 (nonlinear fails!)
	g5_perc_4b_maj:        u8, // 8/8 (linearly separable solved in 4 bits!)
	g5_perc_4b_mux:        u8, // 5/8 (nonlinear fails!)
	g5_perc_8b_parity:     u8, // 4/8
	g5_perc_8b_maj:        u8, // 8/8
	g5_perc_8b_mux:        u8, // 4/8
	g5_ref_b0_parity:      u8, // 8/8
	g5_ref_b0_maj:         u8, // 8/8
	g5_ref_b0_mux:         u8, // 8/8
	g5_gmn_b0_parity:      u8, // 8/8
	g5_gmn_b0_maj:         u8, // 8/8
	g5_gmn_b0_mux:         u8, // 8/8

	// SC-G6 · Retention After Teaching Signals Disappear (at T = 0,256,512,768,1024,1280,1536,2048)
	g6_iso_8b_2048:        u8,    // 8/8
	g6_gmn_frozen_2048:    u8,    // 8/8
	g6_gmn_physis_curve:   [8]u8, // ticks {0,256,512,768,1024,1280,1536,2048} silent
	g6_gmn_physis_act2048: u8,    // PHYSIS under active stealth use @2048 -> 4/8 (still decays!)
	g6_gmn_hybrid_sil2048: u8,    // HYBRID silent @2048 -> 4/8 (decays when unused!)
	g6_gmn_hybrid_act2048: u8,    // HYBRID active teacher-free use @2048 -> 8/8 (use-it-or-lose-it!)
	// Post-teaching spurious-pulse noise resilience (b=0 open vs b=1 lock gate):
	g6_noise_b0_gmn:       u8,    // 0-bit cell corrupts PARITY under false write burst
	g6_noise_reg1b_lock:   u8,    // 1-bit write-lock gate preserves 8/8 PARITY!
	g6_noise_premature_b1: u8,    // honest failure mode: premature lock before all lanes trained (< 8/8)

	// SC-G7 · Sequential Respecialization & Catastrophic Forgetting (ZERO task IDs!)
	// 7A · Polarity Switch (PARITY -> ~PARITY -> PARITY in live GMN):
	g7a_b0_no_wipe_t2:     u8, // b=0 carving ~PARITY on top of PARITY -> 4/8 (catastrophic merge!)
	g7a_b0_wipe_t2:        u8, // b=0 after 1280t thermal wipe -> 8/8 on ~PARITY
	g7a_b0_wipe_t1_ret:    u8, // b=0 retention of PARITY after wipe -> 4/8 (100% forgotten!)
	g7a_reg1b_frozen_t2:   u8, // b=1 polarity regulator on frozen trained GMN -> 8/8 (order-independent!)
	g7a_reg1b_frozen_ret:  u8, // b=1 return to PARITY -> 8/8 (1 flip, 0 carve, 0 forgetting!)
	g7a_reg1b_adapt_c1_t2: u8, // b=1 on adaptive GMN, conflict-first order -> 8/8!
	g7a_reg1b_adapt_z0_t2: u8, // b=1 on adaptive GMN, zero-first order -> 7/8 (honest 1-lane contamination!)
	g7a_reg2b_adapt_z0_t2: u8, // b=2 (lock + polarity) on adaptive GMN, zero-first order -> 8/8!
	g7a_reg2b_adapt_ret:   u8, // b=2 return to PARITY -> 8/8 (0 carve, 0 forgetting!)
	// 7B · Orthogonal Subset & Non-Subset Switch (OR -> AND -> OR, and XOR -> AND -> XOR in 2-bank live GMN):
	g7b_b0_or_to_and:      u8, // b=0 single-bank GMN OR->AND without wipe -> 2/4 (fails!)
	g7b_reg1b_bank_and:    u8, // b=1 bank selector OR->AND (any order!) -> 4/4 AND!
	g7b_reg1b_bank_or_kept:u8, // b=1 Bank 0 untouched OR preservation -> 4/4 (0% catastrophic forgetting!)
	g7b_reg1b_xor_and_c1:  u8, // b=1 bank selector XOR->AND conflict-first -> 4/4 AND, Bank 0 keeps 4/4 XOR!
	g7b_reg1b_xor_and_x3:  u8, // b=1 bank selector XOR->AND x=3-first -> honest Bank 0 contamination (3/4 XOR)
	g7b_reg2b_xor_and_x3:  u8, // b=2 (lock + bank) XOR->AND x=3-first -> 4/4 AND, Bank 0 keeps 4/4 XOR!
	g7b_iso4b_or_to_and:   u8, // isolated 4-bit cell OR->AND -> 4/4 AND
	g7b_iso4b_or_kept:     u8, // isolated 4-bit cell retention of OR after learning AND -> 2/4 (forgets OR!)

	// SC-G8 · Complete Memory, Operations, Latency & Communication Accounting
	g8_iso_b0:             Budget_Accounting,
	g8_iso_b4:             Budget_Accounting,
	g8_iso_b8:             Budget_Accounting,
	g8_ref_b0:             Budget_Accounting,
	g8_gmn_b0:             Budget_Accounting,
	g8_gmn_b1_reg:         Budget_Accounting,
	g8_gmn_b2_reg:         Budget_Accounting,

	// Global Physical & Verification Invariants
	max_lerr:              i64,
	total_neg_clamps:      u32,
	total_eval_scars:      u64,
	total_wave_leaks:      u64,
	total_ops:             u64,
	origin_root:           u64,
}
