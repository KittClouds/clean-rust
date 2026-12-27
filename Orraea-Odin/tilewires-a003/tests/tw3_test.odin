package tilewires_a003_tests

import "core:testing"
import tw  "../../tilewires/src"
import tw2 "../../tilewires-a002/src"
import tw3 "../src"

@(test)
test_v2_exact_bit_for_bit_parity :: proc(t: ^testing.T) {
	// Run QUANT_MEASURE_R0 identically on V2 (tw.TileChip + tw2) and V3 (Tw3_Chip) -> BIT-EXACT match!
	v2_chip := new(tw.TileChip); defer free(v2_chip)
	v3_chip := new(tw3.Tw3_Chip); defer free(v3_chip)

	p0a: tw2.Tw2_Physis_Ep; t1a: tw2.Tw2_Tubulina_Ep; h2a: tw2.Tw2_Holotsugi_Ep; c3a: tw2.Tw2_Cap_Ep
	tw.tw_init(v2_chip, "QUANT_MEASURE_R0")
	a0, _ := tw.tw_add_tile(v2_chip, tw2.tw2_ep_physis(&p0a, 0, 0))
	a1, _ := tw.tw_add_tile(v2_chip, tw2.tw2_ep_tubulina(&t1a, 1))
	a2, _ := tw.tw_add_tile(v2_chip, tw2.tw2_ep_holotsugi(&h2a, 2))
	a3, _ := tw.tw_add_tile(v2_chip, tw2.tw2_ep_cap(&c3a, 3))
	_ = tw.tw_wire(v2_chip, a0, a1, .QUANT_PHASE, 1, 1)
	_ = tw.tw_wire(v2_chip, a1, a2, .TUBULINA_REWIND, 1, 1)
	_ = tw.tw_wire(v2_chip, a2, a3, .AXON_CRC, 1, 0)
	ok2 := tw2.tw2_compile(v2_chip)
	rc2 := tw.tw_run(v2_chip, 16)

	p0b: tw2.Tw2_Physis_Ep; t1b: tw2.Tw2_Tubulina_Ep; h2b: tw2.Tw2_Holotsugi_Ep; c3b: tw2.Tw2_Cap_Ep
	tw3.tw3_init(v3_chip, "QUANT_MEASURE_R0")
	b0, _ := tw3.tw3_add_tile(v3_chip, tw2.tw2_ep_physis(&p0b, 0, 0))
	b1, _ := tw3.tw3_add_tile(v3_chip, tw2.tw2_ep_tubulina(&t1b, 1))
	b2, _ := tw3.tw3_add_tile(v3_chip, tw2.tw2_ep_holotsugi(&h2b, 2))
	b3, _ := tw3.tw3_add_tile(v3_chip, tw2.tw2_ep_cap(&c3b, 3))
	_ = tw3.tw3_wire(v3_chip, b0, b1, .QUANT_PHASE, 1, 1)
	_ = tw3.tw3_wire(v3_chip, b1, b2, .TUBULINA_REWIND, 1, 1)
	_ = tw3.tw3_wire(v3_chip, b2, b3, .AXON_CRC, 1, 0)
	ok3 := tw3.tw3_compile(v3_chip)
	rc3 := tw3.tw3_run(v3_chip, 16)

	testing.expect(t, ok2 && ok3)
	testing.expect_value(t, rc3.base.delivered, rc2.delivered)
	testing.expect_value(t, rc3.base.origin_root, rc2.origin_root)
	testing.expect_value(t, v3_chip.chip.drc.digest, v2_chip.drc.digest)
	testing.expect_value(t, t1b.core.tip.tip_len, t1a.core.tip.tip_len)
	testing.expect_value(t, c3b.last_pred, c3a.last_pred)
}

@(test)
test_v3_drc_rejects_all_7_illegal_schematics :: proc(t: ^testing.T) {
	c := new(tw3.Tw3_Chip); defer free(c)
	s0: tw3.Tw3_Pulse_Src_Ep; k1: tw3.Tw3_Sink_Ep
	vals := [2]i64{100, 200}

	// 1. V2 quantum leak (PHYSIS --AXON_CRC--> CAP)
	{
		p: tw2.Tw2_Physis_Ep; cap_e: tw2.Tw2_Cap_Ep
		tw3.tw3_init(c, "BAD_V2_QUANT")
		n0, _ := tw3.tw3_add_tile(c, tw2.tw2_ep_physis(&p, 0, 0))
		n1, _ := tw3.tw3_add_tile(c, tw2.tw2_ep_cap(&cap_e, 1))
		_ = tw3.tw3_wire(c, n0, n1, .AXON_CRC, 1, 1)
		testing.expect(t, !tw3.tw3_compile(c))
		testing.expect_value(t, c.drc3.codes[0], tw3.Tw3_Drc_Code.ERR_V2_BASE_FAIL)
	}
	// 2. Chiral sublattice parity mismatch (r=0, even c=20 is A-site, NOT active Westbound B-site!)
	{
		tw3.tw3_init(c, "BAD_CHIRAL_PARITY")
		n0, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
		n1, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_sink(&k1, 1))
		_, _ = tw3.tw3_wire_chiral(c, n0, n1, 1, 16, 24, 0, 20, 0, 3)
		testing.expect(t, !tw3.tw3_compile(c))
		testing.expect_value(t, c.drc3.codes[0], tw3.Tw3_Drc_Code.ERR_CHIRAL_PARITY_MISMATCH)
	}
	// 3. GOO unsafe stealth amplitude (>= 256)
	{
		tw3.tw3_init(c, "BAD_GOO_STEALTH")
		n0, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
		n1, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_sink(&k1, 1))
		_, _ = tw3.tw3_wire_goo_clad(c, n0, n1, 1, .PHYSIS, .STEALTH_FLAT, 256, true)
		testing.expect(t, !tw3.tw3_compile(c))
		testing.expect_value(t, c.drc3.codes[0], tw3.Tw3_Drc_Code.ERR_GOO_STEALTH_AMP_UNSAFE)
	}
	// 4. GMN-A001 Hybrid stealth self-refresh trap (strict_zero_scar on .HYBRID with theta_q <= 55!)
	{
		tw3.tw3_init(c, "BAD_HYBRID_TRAP")
		n0, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
		n1, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_sink(&k1, 1))
		_, _ = tw3.tw3_wire_goo_clad(c, n0, n1, 1, .HYBRID, .STEALTH_FLAT, 252, true, 2)
		testing.expect(t, !tw3.tw3_compile(c))
		testing.expect_value(t, c.drc3.codes[0], tw3.Tw3_Drc_Code.ERR_GOO_HYBRID_STEALTH_TRAP)
	}
	// 5. GOO cladded lane width dilution (w = 2 violates single-row K=2 cladding law S3!)
	{
		tw3.tw3_init(c, "BAD_CLAD_W2")
		n0, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
		n1, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_sink(&k1, 1))
		_, _ = tw3.tw3_wire_goo_clad(c, n0, n1, 1, .PHYSIS, .STEALTH_FLAT, 252, true, 2, 2, 2)
		testing.expect(t, !tw3.tw3_compile(c))
		testing.expect_value(t, c.drc3.codes[0], tw3.Tw3_Drc_Code.ERR_GOO_CLAD_WIDTH_DILUTION)
	}
	// 6. GOO relay dead cliff (r = 8 fails to arrive per S4!)
	{
		tw3.tw3_init(c, "BAD_RELAY_CLIFF")
		n0, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
		n1, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_sink(&k1, 1))
		_, _ = tw3.tw3_wire_goo_trunk(c, n0, n1, 1, 8, 1, 4)
		testing.expect(t, !tw3.tw3_compile(c))
		testing.expect_value(t, c.drc3.codes[0], tw3.Tw3_Drc_Code.ERR_GOO_RELAY_CLIFF)
	}
	// 7. STEM-CELL-A003 blocked impermeable membrane (pore_enabled = false!)
	{
		tw3.tw3_init(c, "BAD_MEMBRANE_BLOCKED")
		n0, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
		n1, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_sink(&k1, 1))
		_, _ = tw3.tw3_wire_goo_pore(c, n0, n1, 1, false, 80)
		testing.expect(t, !tw3.tw3_compile(c))
		testing.expect_value(t, c.drc3.codes[0], tw3.Tw3_Drc_Code.ERR_GOO_MEMBRANE_BLOCKED)
	}
}

@(test)
test_chiral_wire_crater_detour_depth_sensor_and_guillotine :: proc(t: ^testing.T) {
	c := new(tw3.Tw3_Chip); defer free(c)
	s0: tw3.Tw3_Pulse_Src_Ep; k1: tw3.Tw3_Sink_Ep
	vals := [6]i64{0x101, 0x202, 0x303, 0x404, 0x505, 0x606}
	tw3.tw3_init(c, "CHIRAL_WIRE_TEST")
	n0, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
	n1, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_sink(&k1, 1))
	w_idx, _ := tw3.tw3_wire_chiral(c, n0, n1, 1, 16, 24, 0, 21, 0, 3, 15, 21, 1, false)
	testing.expect(t, tw3.tw3_compile(c))

	// Run 2 clean ticks (2 packets delivered, estimated_crater_d == 0)
	_ = tw3.tw3_run(c, 3)
	testing.expect_value(t, c.chiral_buses[0].estimated_crater_d, 0)

	// Blow a live 6x6 crater straight into the wire! Next packets detour cleanly & report depth == 6!
	testing.expect(t, tw3.tw3_ablate_crater(c, w_idx, 0, 6, 10, 16))
	_ = tw3.tw3_run(c, 2)
	testing.expect_value(t, c.chiral_buses[0].estimated_crater_d, 6)
	testing.expect(t, k1.rx_count >= 3)

	// Blow a full 16x6 guillotine cut -> clean U-turn detection!
	testing.expect(t, tw3.tw3_ablate_crater(c, w_idx, 0, 16, 10, 16))
	rc := tw3.tw3_run(c, 3)
	testing.expect(t, rc.chiral_uturns >= 1)
}

@(test)
test_holonomia_wire_camouflage_forgery_heal_and_stokes_crater :: proc(t: ^testing.T) {
	c := new(tw3.Tw3_Chip); defer free(c)
	s0: tw3.Tw3_Pulse_Src_Ep; k1: tw3.Tw3_Sink_Ep
	vals := [4]i64{0x1122334455667788, 0x0A0B0C0D0E0F1011, 0x7766554433221100, 0x123456789ABCDEF0}
	tw3.tw3_init(c, "HOLONOMIA_WIRE_TEST")
	n0, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
	n1, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_sink(&k1, 1))
	w_idx, _ := tw3.tw3_wire_holonomia(c, n0, n1, 1, true, true, true)
	testing.expect(t, tw3.tw3_compile(c))

	// Packet 0: clean camouflaged transit
	_ = tw3.tw3_run(c, 1)
	testing.expect(t, c.gauge_buses[0].last_ram_mutated > 2000)

	// Packet 1: inject Byzantine single-edge forgery -> localized & auto-healed!
	testing.expect(t, tw3.tw3_ablate_gauge_forge(c, w_idx, true, 12, 12, 0x5A))
	_ = tw3.tw3_run(c, 1)
	testing.expect_value(t, c.gauge_buses[0].forgeries_healed, u32(1))

	// Packet 2: wipe entire 6x6 crater interior -> Discrete Stokes perimeter readout succeeds!
	testing.expect(t, tw3.tw3_ablate_gauge_crater(c, w_idx, 10, 16, 10, 16))
	_ = tw3.tw3_run(c, 1)
	testing.expect_value(t, c.gauge_buses[0].stokes_crater_reads, u32(1))

	// Drain final packet & check exact payload integrity on all 4 packets!
	_ = tw3.tw3_run(c, 3)
	testing.expect_value(t, k1.rx_count, u32(4))
	for i in 0 ..< 4 {
		testing.expect_value(t, k1.rx_vals[i], vals[i])
	}
}

@(test)
test_goo_clad_stealth_zero_scar_and_exact_lerr0 :: proc(t: ^testing.T) {
	c := new(tw3.Tw3_Chip); defer free(c)
	s0: tw3.Tw3_Pulse_Src_Ep; k1: tw3.Tw3_Sink_Ep
	vals := [4]i64{10, 20, 30, 40}
	tw3.tw3_init(c, "GOO_CLAD_STEALTH")
	n0, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
	n1, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_sink(&k1, 1))
	_, _ = tw3.tw3_wire_goo_clad(c, n0, n1, 1, .PHYSIS, .STEALTH_FLAT, 252, true)
	testing.expect(t, tw3.tw3_compile(c))
	rc := tw3.tw3_run(c, 6)
	testing.expect_value(t, k1.rx_count, u32(4))
	testing.expect_value(t, c.goo_buses[0].total_scars, u64(0))
	testing.expect_value(t, rc.goo_max_lerr, i64(0))
}

@(test)
test_goo_selective_pore_blocks_subthresh_passes_suprathresh :: proc(t: ^testing.T) {
	c := new(tw3.Tw3_Chip); defer free(c)
	s0: tw3.Tw3_Pulse_Src_Ep; k1: tw3.Tw3_Sink_Ep
	// Alternating sub-threshold noise (30, 50 < 80) and supra-threshold signals (160, 200 >= 80)!
	vals := [4]i64{30, 160, 50, 200}
	tw3.tw3_init(c, "GOO_SELECTIVE_PORE")
	n0, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
	n1, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_sink(&k1, 1))
	_, _ = tw3.tw3_wire_goo_pore(c, n0, n1, 1, true, 80)
	testing.expect(t, tw3.tw3_compile(c))
	rc := tw3.tw3_run(c, 6)
	testing.expect_value(t, k1.rx_count, u32(2))
	testing.expect_value(t, rc.goo_blocked_subthr, u32(2))
	testing.expect_value(t, k1.rx_vals[0], i64(160))
	testing.expect_value(t, k1.rx_vals[1], i64(200))
	testing.expect_value(t, rc.goo_max_lerr, i64(0))
}

@(test)
test_goo_relay_trunk_cold_to_warm_inversion_and_dead_relay_bypass :: proc(t: ^testing.T) {
	c := new(tw3.Tw3_Chip); defer free(c)
	s0: tw3.Tw3_Pulse_Src_Ep; k1: tw3.Tw3_Sink_Ep
	vals := [3]i64{111, 222, 333}
	tw3.tw3_init(c, "GOO_RELAY_TRUNK")
	n0, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
	n1, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_sink(&k1, 1))
	w_idx, _ := tw3.tw3_wire_goo_trunk(c, n0, n1, 1, 6, 1, 4)
	testing.expect(t, tw3.tw3_compile(c))

	// Packet 0: cold carving (r=6) -> auto-promotes to warm (r=3, thr=2)!
	_ = tw3.tw3_run(c, 2)
	testing.expect_value(t, c.goo_buses[0].warm_promotions, u32(1))
	cold_lat := k1.rx_meta[0]

	// Packet 1: warm r=3 -> strictly faster than cold!
	_ = tw3.tw3_run(c, 1)
	// Kill relay 12 mid-trunk before Packet 2!
	testing.expect(t, tw3.tw3_ablate_goo_relay(c, w_idx, 12))
	rc := tw3.tw3_run(c, 3)

	testing.expect_value(t, k1.rx_count, u32(3))
	warm_lat := k1.rx_meta[1]
	testing.expect(t, warm_lat < cold_lat)
	testing.expect_value(t, rc.goo_max_lerr, i64(0))
}

@(test)
test_unified_hybrid_v3_organism_all_media_plus_v2_endpoints :: proc(t: ^testing.T) {
	// One compiled Tw3_Chip uniting frozen V2 PHYSIS -> TUBULINA -> HOLOTSUGI -> V3 HOLONOMIA_EP -> V2 CAP
	// over V2 QUANT_PHASE + V2 TUBULINA_REWIND + V3 CHIRAL (cratered!) + V3 HOLONOMIA (forged!) + V3 GOO_CLAD!
	c := new(tw3.Tw3_Chip); defer free(c)
	p0: tw2.Tw2_Physis_Ep; t1: tw2.Tw2_Tubulina_Ep; h2: tw2.Tw2_Holotsugi_Ep
	hm3: tw3.Tw3_Holonomia_Ep; cap4: tw2.Tw2_Cap_Ep

	tw3.tw3_init(c, "HYBRID_V3_ORGANISM")
	n0, _ := tw3.tw3_add_tile(c, tw2.tw2_ep_physis(&p0, 0, 0))
	n1, _ := tw3.tw3_add_tile(c, tw2.tw2_ep_tubulina(&t1, 1))
	n2, _ := tw3.tw3_add_tile(c, tw2.tw2_ep_holotsugi(&h2, 2))
	n3, _ := tw3.tw3_add_tile(c, tw3.tw3_ep_holonomia(&hm3, 3))
	n4, _ := tw3.tw3_add_tile(c, tw2.tw2_ep_cap(&cap4, 4))

	_ = tw3.tw3_wire(c, n0, n1, .QUANT_PHASE, 1, 1)
	_ = tw3.tw3_wire(c, n1, n2, .TUBULINA_REWIND, 1, 1)
	w_chi, _ := tw3.tw3_wire_chiral(c, n2, n3, 1, 16, 24, 0, 21, 0, 3)
	w_hol, _ := tw3.tw3_wire_holonomia(c, n3, n4, 1, true, true, true)
	_, _     = tw3.tw3_wire_goo_clad(c, n2, n4, 1, .PHYSIS, .STEALTH_FLAT, 252, true)
	testing.expect(t, tw3.tw3_compile(c))

	// Inject live crater into CHIRALIA wire AND live forgery into HOLONOMIA wire!
	testing.expect(t, tw3.tw3_ablate_crater(c, w_chi, 0, 5, 10, 15))
	testing.expect(t, tw3.tw3_ablate_gauge_forge(c, w_hol, false, 11, 12, 0x3F))

	rc := tw3.tw3_run(c, 12)
	testing.expect(t, rc.chiral_delivered > 0)
	testing.expect(t, rc.gauge_delivered > 0 && rc.gauge_healed == 1)
	testing.expect(t, rc.goo_delivered > 0 && rc.goo_max_lerr == 0)
	testing.expect(t, hm3.camo_ticks > 0 && hm3.readback_matches > 0 && hm3.readback_mismatches == 0)
	testing.expect(t, cap4.head.recv_count > 0)
}
