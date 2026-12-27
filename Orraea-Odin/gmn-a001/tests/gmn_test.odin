package gmn_tests

import "core:testing"
import gmn "../src"

@(test)
test_gmn_fault_tolerance_autoscaling_and_conservation :: proc(t: ^testing.T) {
	rep := new(gmn.Gmn_Bench_Report); defer free(rep)
	m   := new(gmn.Gmn_Mesh); defer free(m)
	gmn.run_gmn_a001_suite(rep, m)

	// Dual exact conservation
	testing.expect_value(t, rep.max_lerr, i64(0))
	testing.expect_value(t, rep.total_neg_clamps, u32(0))
	testing.expect_value(t, rep.total_cap_drifts, u64(0))

	// B0: Static DRC catches all 4 illegal schematics & accepts valid schematic
	testing.expect(t, rep.drc_valid_ok, "Valid GMN mesh must pass DRC")
	testing.expect(t, rep.drc_rej_stealth_ok, "DRC must reject unsafe stealth amp >= 256")
	testing.expect(t, rep.drc_rej_zbridge_ok, "DRC must reject CAP_Z_BRIDGE on 2D pool")
	testing.expect(t, rep.drc_rej_port_ok, "DRC must reject incompatible port kinds")
	testing.expect(t, rep.drc_rej_loop_ok, "DRC must reject self-loops")

	// B1: Wire cut -> hot-standby failover -> CAP self-heal -> primary restored!
	testing.expect(t, rep.b1_pre_cut_rx > 0, "Healthy stealth lane must deliver")
	testing.expect_value(t, rep.b1_pre_cut_scars, u64(0))
	testing.expect(t, rep.b1_used_backup && rep.b1_cut_failover_rx > 0, "Cut wire must fail over to backup")
	testing.expect(t, rep.b1_healed_edges >= 1, "CAP must heal severed edge")
	testing.expect_value(t, rep.b1_post_heal_rx, rep.b1_pre_cut_rx)

	// B2: 31-hop relay autoscaling (cold r=6 -> warm r=3) + dead-relay bypass
	testing.expect(t, rep.b2_cold_arr > 0 && rep.b2_warm_arr > 0, "Cold and warm relay passes must arrive")
	testing.expect(t, rep.b2_warm_e_tot < rep.b2_cold_e_tot, "Warm dense relay mode must cut total energy")
	testing.expect(t, rep.b2_dead_bypass_ok, "Dead relay at node 12 must be bypassed via autoscaling")
	testing.expect(t, rep.b2_relay_failovers >= 1 && rep.b2_relay_autoscales >= 2, "Dead relay must trigger real failover + spacing autoscale")

	// B3: 2,000-tick total sleep amnesia -> bit-exact CAP rehydration (2D & 3D!)
	testing.expect_value(t, rep.b3_2d_famine_rx, u64(0))
	testing.expect_value(t, rep.b3_2d_rehyd_rx, rep.b3_2d_pre_rx)
	testing.expect_value(t, rep.b3_3d_famine_rx, u64(0))
	testing.expect_value(t, rep.b3_3d_rehyd_rx, rep.b3_3d_pre_rx)

	// B4: Byzantine CRC & Belnap quarantine + 0 CAP false births on white noise
	testing.expect_value(t, rep.b4_good_delivered, u32(16))
	testing.expect_value(t, rep.b4_crc_refused, u32(16))
	testing.expect_value(t, rep.b4_belnap_quar, u32(16))
	testing.expect_value(t, rep.b4_cap_noise_fb, u64(0))

	// B5: Pool autoscaling (2D 8x8 -> 12x12 -> 3D 4x4x4 + conserved CAP Z-Bridge)
	testing.expect_value(t, rep.b5_scaled_2d_w, u8(12))
	testing.expect_value(t, rep.b5_promoted_dim, u8(gmn.Pool_Dim.DIM_3D))
	testing.expect(t, rep.b5_zbridge_rx > 1000, "Conserved 3D CAP Z-Bridge must deliver high throughput")

	// B6: 90-deg regime flip H -> V -> H with live CAP reversals & wakes
	testing.expect(t, rep.b6_ph0_h_rx > 0 && rep.b6_ph1_v_rx > 0 && rep.b6_ph2_h_rx > 0, "All 3 flip phases must deliver")
	testing.expect(t, rep.b6_reversals >= 1 && rep.b6_wakes >= 1, "Lifecycle must trigger real reversals & wakes")
}

@(test)
test_gmn_fano_pg22_topology_drc :: proc(t: ^testing.T) {
	m := new(gmn.Gmn_Mesh); defer free(m)
	gmn.gmn_init(m, "GMN_FANO_7")
	p := gmn.gmn_add_pool(m, .DIM_2D, .HYBRID, 12, 12, 1)
	ns: [7]gmn.Gmn_Node_Id
	for i := 0; i < 7; i += 1 { ns[i] = gmn.gmn_add_node(m, p, u8(i + 1), u8(i + 1), 0) }
	gmn.gmn_wire_fano(m, ns, .AXON_CRC_DIRECT)
	testing.expect(t, gmn.gmn_compile(m), "7-node Fano PG(2,2) GMN mesh must pass static DRC")
	testing.expect_value(t, m.n_wires, u16(14))
}
