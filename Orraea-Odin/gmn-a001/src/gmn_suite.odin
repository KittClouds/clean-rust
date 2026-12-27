package gmn_a001

// ============================================================================
// GMN-A001 · Full Fault-Tolerance, Autoscaling, Conservation & Security Suite
//   Runs 7 live end-to-end GMN verification benchmarks:
//     B0 · Static DRC Enforcement (catches stealth ceiling, bad 3D bridge, self-loop, port mismatch)
//     B1 · F1 Wire-Cut Fault Tolerance (primary cut -> hot-standby failover -> CAP self-heal!)
//     B2 · F2 Adaptive Relay Trunk & Dead-Relay Bypass (31 hops: cold r=6 -> warm r=3 -> kill r=12 -> recover!)
//     B3 · F3 Total Sleep/Wake Amnesia Rehydration (2D C=G+E & 3D pure G3 Toeplitz across 2000t famine!)
//     B4 · F4 Byzantine CRC Poisoning + Belnap Quarantine + CAP Ex-Nihilo White-Noise Immunity (0 FB!)
//     B5 · F5 Pool Autoscaling (2D 8x8 -> 12x12 -> 3D 4x4x4 promotion + conserved CAP Z-Bridge!)
//     B6 · F6 Predictive-Coding Stealth Residual Boost & 90-deg Regime Flip (H->V->H lifecycle!)
//
// Zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

import tw "../../tilewires/src"
import ex "../../cap-hildi-ex-nihilo-a001/src"

Gmn_Bench_Report :: struct {
	// B0 · DRC checks (all 4 invalid configs must be rejected!)
	drc_valid_ok:        bool,
	drc_rej_stealth_ok:  bool,
	drc_rej_zbridge_ok:  bool,
	drc_rej_port_ok:     bool,
	drc_rej_loop_ok:     bool,

	// B1 · Wire-Cut Fault Tolerance (2D stealth w=1 lane with backup + CAP heal)
	b1_pre_cut_rx:       u64,
	b1_pre_cut_scars:    u64,
	b1_cut_failover_rx:  u64,
	b1_used_backup:      bool,
	b1_healed_edges:     u32,
	b1_post_heal_rx:     u64, // primary lane back online!
	b1_lerr:             i64,

	// B2 · 31-hop Relay Trunk Autoscaling (cold r=6 -> warm r=3) + Dead-Relay Bypass!
	b2_cold_e_tot:       u64,
	b2_cold_arr:         u32,
	b2_warm_e_tot:       u64,
	b2_warm_arr:         u32,
	b2_dead_bypass_ok:   bool,
	b2_dead_bypass_arr:  u32,
	b2_relay_autoscales: u32,
	b2_relay_failovers:  u32,
	b2_lerr:             i64,

	// B3 · 2,000-Tick Sleep/Wake Amnesia Rehydration (2D + 3D)
	b3_2d_pre_rx:        u64,
	b3_2d_famine_rx:     u64, // MUST be 0 (amnesia verified!)
	b3_2d_rehyd_rx:      u64, // MUST equal b3_2d_pre_rx!
	b3_3d_pre_rx:        u64,
	b3_3d_famine_rx:     u64, // MUST be 0!
	b3_3d_rehyd_rx:      u64, // MUST equal b3_3d_pre_rx!
	b3_cap_drifts:       u64,
	b3_lerr:             i64,

	// B4 · Byzantine CRC + Belnap + CAP Noise Immunity
	b4_good_delivered:   u32,
	b4_crc_refused:      u32,
	b4_belnap_quar:      u32,
	b4_cap_noise_fb:     u64, // MUST be 0!

	// B5 · Pool Autoscaling (8x8 -> 12x12 -> 3D 4x4x4 + Conserved CAP Z-Bridge!)
	b5_start_dim:        u8,
	b5_scaled_2d_w:      u8,
	b5_promoted_dim:     u8,
	b5_autoscales:       u32,
	b5_zbridge_rx:       u64,
	b5_zbridge_arr:      u32,
	b5_lerr:             i64,

	// B6 · 90-deg Regime Flip (H -> V -> H) inside GMN with live CAP Lifecycle
	b6_ph0_h_rx:         u64,
	b6_ph1_v_rx:         u64,
	b6_ph2_h_rx:         u64,
	b6_reversals:        u64,
	b6_wakes:            u64,
	b6_drifts:           u64,
	b6_lerr:             i64,

	// Global Accounting
	max_lerr:            i64,
	total_neg_clamps:    u32,
	total_cap_drifts:    u64,
	total_ops:           u64,
	root:                u64,
}

@(private)
upd_max_lerr :: #force_inline proc "contextless" (max_l: ^i64, e: i64) {
	ae := -e if e < 0 else e
	am := -max_l^ if max_l^ < 0 else max_l^
	if ae > am { max_l^ = e }
}

run_gmn_a001_suite :: proc "contextless" (rep: ^Gmn_Bench_Report, m: ^Gmn_Mesh) {
	rep^ = {}

	// ========================================================================
	// B0 · Static DRC Enforcement
	// ========================================================================
	{
		// Invalid 1: STEALTH_FLAT with amp_cap = 300 (>= theta_write 256!) -> MUST REJECT!
		gmn_init(m, "DRC_STEALTH_BAD")
		p := gmn_add_pool(m, .DIM_2D, .HYBRID, 12, 12, 1)
		n0 := gmn_add_node(m, p, 2, 2, 0); n1 := gmn_add_node(m, p, 8, 2, 0)
		_ = gmn_connect(m, n0, n1, .GOO_CLAD_LANE, .STEALTH_FLAT, 1, 300, true)
		rep.drc_rej_stealth_ok = !gmn_compile(m) && m.drc.codes[0] == .ERR_STEALTH_AMP_UNSAFE

		// Invalid 2: CAP_Z_BRIDGE on 2D pool -> MUST REJECT!
		gmn_init(m, "DRC_ZBRIDGE_BAD")
		p = gmn_add_pool(m, .DIM_2D, .HYBRID, 12, 12, 1)
		n0 = gmn_add_node(m, p, 2, 2, 0); n1 = gmn_add_node(m, p, 8, 2, 0)
		_ = gmn_connect(m, n0, n1, .CAP_Z_BRIDGE, .STEALTH_FLAT, 1, 252, false)
		rep.drc_rej_zbridge_ok = !gmn_compile(m) && m.drc.codes[0] == .ERR_ZBRIDGE_NEEDS_3D

		// Invalid 3: Port mismatch (CRYSTAL_LAW emitted to SCALAR_PRED-only receiver) -> MUST REJECT!
		gmn_init(m, "DRC_PORT_BAD")
		p = gmn_add_pool(m, .DIM_2D, .HYBRID, 12, 12, 1)
		n0 = gmn_add_node(m, p, 2, 2, 0, .CRYSTAL_LAW, 0x0F)
		n1 = gmn_add_node(m, p, 8, 2, 0, .SCALAR_PRED, 0x01)
		_ = gmn_connect(m, n0, n1, .GOO_CLAD_LANE, .STEALTH_FLAT, 1, 252, false)
		rep.drc_rej_port_ok = !gmn_compile(m) && m.drc.codes[0] == .ERR_PORT_MISMATCH

		// Invalid 4: Self-loop -> MUST REJECT!
		gmn_init(m, "DRC_LOOP_BAD")
		p = gmn_add_pool(m, .DIM_2D, .HYBRID, 12, 12, 1)
		n0 = gmn_add_node(m, p, 2, 2, 0)
		_ = gmn_connect(m, n0, n0, .GOO_CLAD_LANE, .STEALTH_FLAT, 1, 252, false)
		rep.drc_rej_loop_ok = !gmn_compile(m) && m.drc.codes[0] == .ERR_SELF_LOOP
	}

	// ========================================================================
	// B1 · Wire-Cut Fault Tolerance (Stealth w=1 -> Edge Cut -> Failover -> CAP Self-Heal!)
	// ========================================================================
	{
		gmn_init(m, "GMN_B1_WIRECUT")
		// Strict zero-scar stealth pool: PHYSIS with theta_write=256 > u_cap=252 (0 active scars guaranteed!)
		p := gmn_add_pool(m, .DIM_2D, .PHYSIS, 12, 12, 1, 7)
		n0 := gmn_add_node(m, p, 2, 4, 0)
		n1 := gmn_add_node(m, p, 8, 4, 0)
		w0 := gmn_connect(m, n0, n1, .GOO_CLAD_LANE, .STEALTH_FLAT, 1, 252, true)
		rep.drc_valid_ok = gmn_compile(m)

		// Snapshot healthy pool into embedded LIVE CAP Ex-Nihilo (C=G+E)
		_ = gmn_cap_snapshot_2d_pool(m, p)

		// 1. Pre-cut healthy stealth transmission (0 active scars!)
		pkt1 := gmn_make_packet(1, 1, n0, n1, 42, 0)
		r1 := gmn_transmit_packet(m, w0, &pkt1, 2048, true)
		rep.b1_pre_cut_rx = r1.e_rx
		rep.b1_pre_cut_scars = r1.d_meas

		// 2. INJECT PHYSICAL FAULT: sever edge (row=4, col=5) right in the middle of the w=1 lane!
		gmn_inject_edge_cut_2d(&m.pools[p], 4, 5)
		pkt2 := gmn_make_packet(2, 1, n0, n1, 99, 0)
		r2 := gmn_transmit_packet(m, w0, &pkt2, 2048, true)
		rep.b1_cut_failover_rx = r2.e_rx
		rep.b1_used_backup = r2.used_backup
		rep.b1_healed_edges = r2.healed_edges

		// 3. Verify primary lane is now self-healed & transmitting cleanly on its own again!
		pkt3 := gmn_make_packet(3, 1, n0, n1, 123, 0)
		r3 := gmn_transmit_packet(m, w0, &pkt3, 2048, false)
		rep.b1_post_heal_rx = r3.e_rx

		rep.b1_lerr = gmn_lerr(&m.pools[p].ledger)
		upd_max_lerr(&rep.max_lerr, rep.b1_lerr)
		rep.total_neg_clamps += m.pools[p].ledger.neg_clamps
		rep.total_cap_drifts += m.pools[p].cap_drifts
		rep.total_ops += m.pools[p].ledger.ops
	}

	// ========================================================================
	// B2 · 31-Hop Adaptive Relay Trunk (Cold r=6 -> Warm r=3 -> Kill Relay -> Bypass!)
	// ========================================================================
	{
		gmn_init(m, "GMN_B2_RELAYS")
		p := gmn_add_pool(m, .DIM_1D_TRUNK, .PHYSIS, 32, 1, 1, 4)
		n0 := gmn_add_node(m, p, 0, 0, 0)
		n1 := gmn_add_node(m, p, 31, 0, 0)
		w0 := gmn_connect(m, n0, n1, .GOO_RELAY_TRUNK, .IMPULSE_CEIL, 1, 128, false)
		_ = gmn_compile(m)

		// 1. Cold carving pass (starts at optimal cold r=6, thr=1 -> auto-promotes to warm r=3!)
		e0_before := m.pools[p].ledger.e_tx_in + m.pools[p].ledger.e_relay_in
		pkt1 := gmn_make_packet(1, 1, n0, n1, 10, 0)
		r1 := gmn_transmit_packet(m, w0, &pkt1, 0, false)
		rep.b2_cold_e_tot = (m.pools[p].ledger.e_tx_in + m.pools[p].ledger.e_relay_in) - e0_before
		rep.b2_cold_arr = r1.t_arr

		// 2. Warm pass (autoscaled to dense r=3, thr=2 -> much cheaper & faster!)
		e1_before := m.pools[p].ledger.e_tx_in + m.pools[p].ledger.e_relay_in
		pkt2 := gmn_make_packet(2, 1, n0, n1, 20, 0)
		r2 := gmn_transmit_packet(m, w0, &pkt2, 0, false)
		rep.b2_warm_e_tot = (m.pools[p].ledger.e_tx_in + m.pools[p].ledger.e_relay_in) - e1_before
		rep.b2_warm_arr = r2.t_arr

		// 3. INJECT RELAY KILL FAULT: reset to sparse r=6 and kill relay at node 12!
		//    GMN detects stall (rx==0) and autoscales spacing 6 -> 3 to bypass dead relay 12!
		m.pools[p].relay_spacing = 6
		gmn_inject_relay_kill(&m.pools[p], 12)
		pkt3 := gmn_make_packet(3, 1, n0, n1, 30, 0)
		r3 := gmn_transmit_packet(m, w0, &pkt3, 0, false)
		rep.b2_dead_bypass_ok = r3.delivered
		rep.b2_dead_bypass_arr = r3.t_arr
		rep.b2_relay_autoscales = m.pools[p].relay_autoscales
		rep.b2_relay_failovers = m.wires[w0].failover_count

		rep.b2_lerr = gmn_lerr(&m.pools[p].ledger)
		upd_max_lerr(&rep.max_lerr, rep.b2_lerr)
		rep.total_neg_clamps += m.pools[p].ledger.neg_clamps
		rep.total_ops += m.pools[p].ledger.ops
	}

	// ========================================================================
	// B3 · 2,000-Tick Total Sleep Amnesia & Bit-Exact CAP Rehydration (2D & 3D!)
	// ========================================================================
	{
		// 2D pool sleep/wake
		gmn_init(m, "GMN_B3_SLEEP_2D")
		p2 := gmn_add_pool(m, .DIM_2D, .FROZEN, 12, 12, 1, 7)
		n0 := gmn_add_node(m, p2, 2, 5, 0); n1 := gmn_add_node(m, p2, 8, 5, 0)
		w0 := gmn_connect(m, n0, n1, .GOO_CLAD_LANE, .STEALTH_FLAT, 1, 252, false)
		_ = gmn_compile(m)
		_ = gmn_cap_snapshot_2d_pool(m, p2)

		pkt := gmn_make_packet(1, 1, n0, n1, 7, 0)
		r_pre := gmn_transmit_packet(m, w0, &pkt, 2048, false)
		rep.b3_2d_pre_rx = r_pre.e_rx

		gmn_inject_sleep_famine(&m.pools[p2], 2000)
		r_fam := gmn_transmit_packet(m, w0, &pkt, 2048, false)
		rep.b3_2d_famine_rx = r_fam.e_rx

		_ = gmn_cap_rehydrate_2d_pool(m, p2)
		r_reh := gmn_transmit_packet(m, w0, &pkt, 2048, false)
		rep.b3_2d_rehyd_rx = r_reh.e_rx

		l2 := gmn_lerr(&m.pools[p2].ledger)
		rep.b3_cap_drifts += m.pools[p2].cap_drifts
		rep.total_neg_clamps += m.pools[p2].ledger.neg_clamps
		rep.total_ops += m.pools[p2].ledger.ops

		// 3D 4x4x4 staircase pool sleep/wake (pure G3 Toeplitz restoration!)
		gmn_init(m, "GMN_B3_SLEEP_3D")
		p3 := gmn_add_pool(m, .DIM_3D, .FROZEN, 4, 4, 4, 7)
		for s in 0 ..< 3 {
			m.pools[p3].kh[s * 12 + 1 * 3 + s] = 104
			m.pools[p3].kz[s * 16 + 1 * 4 + (s + 1)] = 104
		}
		_ = gmn_cap_snapshot_3d_staircase(m, p3)

		probe_3d_cube :: proc "contextless" (p: ^Gmn_Pool) -> (rx: u64) {
			pool_flush_wave(p)
			tx_i := 4; rx_i := (3 << 4) | (1 << 2) | 3
			ei: u64 = 0
			for t := u32(0); t < 256; t += 1 {
				rem := u64(2048) - ei
				if rem > 0 && p.u[tx_i] < 512 {
					add := 512 - p.u[tx_i]; if u64(add) > rem { add = u32(rem) }
					p.u[tx_i] += add; p.ledger.e_tx_in += u64(add); ei += u64(add)
				}
				rx += u64(pool_step_3d(p, rx_i, t))
			}
			pool_sync_resid(p)
			return rx
		}
		rep.b3_3d_pre_rx = probe_3d_cube(&m.pools[p3])
		gmn_inject_sleep_famine(&m.pools[p3], 2000)
		rep.b3_3d_famine_rx = probe_3d_cube(&m.pools[p3])
		_ = gmn_cap_rehydrate_3d_staircase(m, p3, 1)
		rep.b3_3d_rehyd_rx = probe_3d_cube(&m.pools[p3])

		l3 := gmn_lerr(&m.pools[p3].ledger)
		rep.b3_lerr = l2 + l3
		upd_max_lerr(&rep.max_lerr, l2); upd_max_lerr(&rep.max_lerr, l3)
		rep.b3_cap_drifts += m.pools[p3].cap_drifts
		rep.total_cap_drifts += rep.b3_cap_drifts
		rep.total_neg_clamps += m.pools[p3].ledger.neg_clamps
		rep.total_ops += m.pools[p3].ledger.ops
	}

	// ========================================================================
	// B4 · Byzantine CRC Poisoning + Belnap Quarantine + CAP White-Noise Immunity
	// ========================================================================
	{
		gmn_init(m, "GMN_B4_SECURITY")
		p := gmn_add_pool(m, .DIM_2D, .HYBRID, 12, 12, 1, 7)
		n0 := gmn_add_node(m, p, 2, 4, 0); n1 := gmn_add_node(m, p, 8, 4, 0)
		w0 := gmn_connect(m, n0, n1, .AXON_CRC_DIRECT, .STEALTH_FLAT, 1, 252, false)
		_ = gmn_compile(m)

		for s := u32(0); s < 16; s += 1 {
			good := gmn_make_packet(s + 1, 1, n0, n1, i64(s), 0)
			_ = gmn_transmit_packet(m, w0, &good, 0, false)

			bad_crc := gmn_make_packet(s + 100, 1, n0, n1, i64(s), 0)
			bad_crc.payload[0] ~= 0x00FF // tamper after seal!
			_ = gmn_transmit_packet(m, w0, &bad_crc, 0, false)

			bad_bel := gmn_make_packet(s + 200, 1, n0, n1, i64(s), 0, tw.TW_BELNAP_CONTESTED)
			_ = gmn_transmit_packet(m, w0, &bad_bel, 0, false)
		}
		rep.b4_good_delivered = m.crc_delivered
		rep.b4_crc_refused = m.crc_refused
		rep.b4_belnap_quar = m.belnap_quarant

		// Blast pure white noise into embedded LIVE CAP Ex-Nihilo -> MUST have 0 false births!
		ex.ex_init(&m.cap_st, 16)
		m.cap_diag = {}
		rng := u64(0xDEAD_BEEF_CAFE_0004)
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				v := i32(int(ex.ex_sm64(&rng) & 15) - 7)
				_ = ex.ex_observe_online(&m.cap_st, &m.cap_ws, &m.cap_diag, m.cap_genome, a, b, v)
			}
		}
		for _ in 0 ..< 4 { if !ex.ex_try_crystallize(&m.cap_st, &m.cap_ws, &m.cap_diag, m.cap_genome) { break } }
		rep.b4_cap_noise_fb = m.cap_diag.births
		rep.total_cap_drifts += m.cap_diag.conserve_drifts
	}

	// ========================================================================
	// B5 · Pool Autoscaling (8x8 -> 12x12 -> 3D 4x4x4 Promotion + CAP Z-Bridge!)
	// ========================================================================
	{
		gmn_init(m, "GMN_B5_AUTOSCALE")
		p := gmn_add_pool(m, .DIM_2D, .FROZEN, 8, 8, 1, 7)
		rep.b5_start_dim = u8(m.pools[p].dim)
		// Place node beyond 8x8 -> gmn_compile automatically autoscales 8x8 -> 12x12!
		n0 := gmn_add_node(m, p, 2, 9, 0)
		n1 := gmn_add_node(m, p, 10, 9, 0)
		_ = gmn_connect(m, n0, n1, .GOO_CLAD_LANE, .STEALTH_FLAT, 1, 252, true)
		_ = gmn_compile(m)
		rep.b5_scaled_2d_w = m.pools[p].nx

		// Now trigger 2D -> 3D promotion (resolving crossing conflict via 4x4x4 cube + conserved CAP Z-Bridge!)
		_ = gmn_pool_promote_2d_to_3d(&m.pools[p])
		m.total_autoscales += 1
		rep.b5_promoted_dim = u8(m.pools[p].dim)
		rep.b5_autoscales = m.total_autoscales

		// Wire z=0 intra-plane lane (0..2) -> CAP Z-Bridge (z=0->z=3) -> z=3 lane (2..3)
		m.pools[p].kh[0 * 12 + 1 * 3 + 0] = 104
		m.pools[p].kh[0 * 12 + 1 * 3 + 1] = 104
		m.pools[p].kh[3 * 12 + 1 * 3 + 2] = 104
		m.n_nodes = 0; m.n_wires = 0
		z0 := gmn_add_node(m, p, 0, 1, 0)
		z3 := gmn_add_node(m, p, 3, 1, 3)
		wz := gmn_connect(m, z0, z3, .CAP_Z_BRIDGE, .IMPULSE_CEIL, 1, 512, false)
		_ = gmn_compile(m)
		pkt := gmn_make_packet(1, 1, z0, z3, 777, 0)
		rz := gmn_transmit_packet(m, wz, &pkt, 2048, false)
		rep.b5_zbridge_rx = rz.e_rx
		rep.b5_zbridge_arr = rz.t_arr
		rep.b5_lerr = gmn_lerr(&m.pools[p].ledger)
		upd_max_lerr(&rep.max_lerr, rep.b5_lerr)
		rep.total_neg_clamps += m.pools[p].ledger.neg_clamps
		rep.total_ops += m.pools[p].ledger.ops
	}

	// ========================================================================
	// B6 · Live 90-Degree Regime Flip (H -> V -> H) With Mandatory CAP Lifecycle
	// ========================================================================
	{
		gmn_init(m, "GMN_B6_FLIP")
		p := gmn_add_pool(m, .DIM_2D, .FROZEN, 12, 12, 1, 7)
		ex.ex_init(&m.cap_st, 16)
		m.cap_genome = ex.ex_default_genome(0x3F)
		m.cap_genome.enable_lifecycle = true
		m.cap_diag = {}

		mat_h: [16][16]i32; mat_v: [16][16]i32
		for r in ([4]int{2, 5, 8, 10}) { for c in 0 ..< 16 { mat_h[r][c] = 12; mat_v[c][r] = 12 } }

		run_flip_ph :: proc "contextless" (m: ^Gmn_Mesh, p: ^Gmn_Pool, is_v: bool, mat: ^[16][16]i32) -> (rx: u64) {
			for _ in 0 ..< 2 {
				for a in 0 ..< 16 {
					for b in 0 ..< 16 {
						if (ex.ex_mix64(0x7700, u64((a << 4) | b)) & 3) != 0 {
							_ = ex.ex_observe_online(&m.cap_st, &m.cap_ws, &m.cap_diag, m.cap_genome, a, b, mat[a][b])
						}
					}
				}
				for _ in 0 ..< 3 { if !ex.ex_try_crystallize(&m.cap_st, &m.cap_ws, &m.cap_diag, m.cap_genome) { break } }
			}
			// Imprint pure active G blueprint onto 12x12 pool
			for r in 0 ..< 12 {
				for c in 0 ..< 11 {
					s0: i32 = 0; s1: i32 = 0
					for ai in 0 ..< ex.EX_MAX_G {
						if m.cap_st.atoms[ai].state == .ACTIVE {
							s0 += ex.ex_eval_atom_full(&m.cap_st.atoms[ai], r, c)
							s1 += ex.ex_eval_atom_full(&m.cap_st.atoms[ai], r, c + 1)
						}
					}
					p.kh[r * 11 + c] = 104 if (iabs32(s0) >= 6 && iabs32(s1) >= 6) else 2
				}
			}
			for r in 0 ..< 11 {
				for c in 0 ..< 12 {
					s0: i32 = 0; s1: i32 = 0
					for ai in 0 ..< ex.EX_MAX_G {
						if m.cap_st.atoms[ai].state == .ACTIVE {
							s0 += ex.ex_eval_atom_full(&m.cap_st.atoms[ai], r, c)
							s1 += ex.ex_eval_atom_full(&m.cap_st.atoms[ai], r + 1, c)
						}
					}
					p.kv[r * 12 + c] = 104 if (iabs32(s0) >= 6 && iabs32(s1) >= 6) else 2
				}
			}
			pool_flush_wave(p)
			tx_i := (2 * 12 + 5) if is_v else (5 * 12 + 2)
			rx_i := (8 * 12 + 5) if is_v else (5 * 12 + 8)
			ei: u64 = 0
			for t := u32(0); t < 256; t += 1 {
				rem := u64(2048) - ei
				if rem > 0 && p.u[tx_i] < 512 {
					add := 512 - p.u[tx_i]; if u64(add) > rem { add = u32(rem) }
					p.u[tx_i] += add; p.ledger.e_tx_in += u64(add); ei += u64(add)
				}
				rx += u64(pool_step_2d(p, rx_i, t))
			}
			pool_sync_resid(p)
			return rx
		}

		rep.b6_ph0_h_rx = run_flip_ph(m, &m.pools[p], false, &mat_h)
		rep.b6_ph1_v_rx = run_flip_ph(m, &m.pools[p], true, &mat_v)
		rep.b6_ph2_h_rx = run_flip_ph(m, &m.pools[p], false, &mat_h)
		rep.b6_reversals = m.cap_diag.reversals
		rep.b6_wakes = m.cap_diag.wakes
		rep.b6_drifts = m.cap_diag.conserve_drifts
		rep.b6_lerr = gmn_lerr(&m.pools[p].ledger)
		upd_max_lerr(&rep.max_lerr, rep.b6_lerr)
		rep.total_cap_drifts += rep.b6_drifts
		rep.total_neg_clamps += m.pools[p].ledger.neg_clamps
		rep.total_ops += m.pools[p].ledger.ops
	}

	// Deterministic FNV-1a origin root
	h: u64 = 0xcbf29ce484222325
	mix :: #force_inline proc "contextless" (h: ^u64, v: u64) { h^ ~= v; h^ *= 0x100000001b3 }
	mix(&h, rep.b1_pre_cut_rx); mix(&h, rep.b1_cut_failover_rx); mix(&h, rep.b1_post_heal_rx)
	mix(&h, rep.b2_cold_e_tot); mix(&h, rep.b2_warm_e_tot); mix(&h, u64(rep.b2_dead_bypass_arr))
	mix(&h, rep.b3_2d_rehyd_rx); mix(&h, rep.b3_3d_rehyd_rx)
	mix(&h, u64(rep.b4_crc_refused)); mix(&h, u64(rep.b4_belnap_quar)); mix(&h, rep.b4_cap_noise_fb)
	mix(&h, rep.b5_zbridge_rx); mix(&h, u64(rep.b5_autoscales))
	mix(&h, rep.b6_ph0_h_rx); mix(&h, rep.b6_ph1_v_rx); mix(&h, rep.b6_ph2_h_rx)
	mix(&h, u64(rep.max_lerr)); mix(&h, rep.total_cap_drifts); mix(&h, u64(rep.total_neg_clamps))
	rep.root = h
}
