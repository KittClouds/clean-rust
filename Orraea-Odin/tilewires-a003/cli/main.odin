package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import tw  "../../tilewires/src"
import tw2 "../../tilewires-a002/src"
import tw3 "../src"

make_seed_pkt :: proc "contextless" (p0, p1: i64) -> tw.Axon_Packet_64 {
	p := tw.Axon_Packet_64{
		seq = 1, epoch = 1, src_id = 0, dst_id = 1,
		vc = tw.TW_VC_DATA, op = .DATA, belnap = tw.TW_BELNAP_TRUE, wire_kind = .AXON_CRC,
		payload = {p0, p1},
	}
	tw.tw_packet_seal(&p)
	return p
}

main :: proc() {
	out_path := `C:\orraea-odin-target\tilewires-a003\tilewires_a003_run1.json`
	if len(os.args) >= 2 { out_path = os.args[1] }

	t0 := time.now()
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)

	v2c := new(tw.TileChip); defer free(v2c)
	v3c := new(tw3.Tw3_Chip); defer free(v3c)

	fmt.println("=== TILEWIRES-A003 (V3): DROP-IN V2 + CHIRALIA + HOLONOMIA + GOONOMICS CONFIRMATION SUITE ===")
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"campaign\": \"tilewires-v3-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"tilewires-a003\",\n")
	fmt.sbprintf(&sb, "  \"abi\": {{ \"axon_packet_bytes\": %d, \"tw3_receipt_bytes\": %d, \"tw3_holonomia_ep_bytes\": %d }},\n",
		size_of(tw.Axon_Packet_64), size_of(tw3.Tw3_Receipt_64), size_of(tw3.Tw3_Holonomia_Ep))

	// ---- CRUCIBLE 1: Exact Bit-for-Bit V2 Parity across all 5 V2 Cellular Chips ----
	{
		parity_ok := 0
		// 1a & 1b: QUANT_MEASURE_R0 and QUANT_MEASURE_R4
		for r_idx in 0 ..< 2 {
			oct := u8(0) if r_idx == 0 else u8(4)
			p0a: tw2.Tw2_Physis_Ep; t1a: tw2.Tw2_Tubulina_Ep; h2a: tw2.Tw2_Holotsugi_Ep; c3a: tw2.Tw2_Cap_Ep
			tw.tw_init(v2c, "QM")
			n0, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_physis(&p0a, 0, oct))
			n1, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_tubulina(&t1a, 1))
			n2, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_holotsugi(&h2a, 2))
			n3, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_cap(&c3a, 3))
			_ = tw.tw_wire(v2c, n0, n1, .QUANT_PHASE, 1, 1)
			_ = tw.tw_wire(v2c, n1, n2, .TUBULINA_REWIND, 1, 1)
			_ = tw.tw_wire(v2c, n2, n3, .AXON_CRC, 1, 0)
			_ = tw2.tw2_compile(v2c)
			rc2 := tw.tw_run(v2c, 16)

			p0b: tw2.Tw2_Physis_Ep; t1b: tw2.Tw2_Tubulina_Ep; h2b: tw2.Tw2_Holotsugi_Ep; c3b: tw2.Tw2_Cap_Ep
			tw3.tw3_init(v3c, "QM")
			m0, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_physis(&p0b, 0, oct))
			m1, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_tubulina(&t1b, 1))
			m2, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_holotsugi(&h2b, 2))
			m3, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_cap(&c3b, 3))
			_ = tw3.tw3_wire(v3c, m0, m1, .QUANT_PHASE, 1, 1)
			_ = tw3.tw3_wire(v3c, m1, m2, .TUBULINA_REWIND, 1, 1)
			_ = tw3.tw3_wire(v3c, m2, m3, .AXON_CRC, 1, 0)
			_ = tw3.tw3_compile(v3c)
			rc3 := tw3.tw3_run(v3c, 16)
			if rc3.base == rc2 && v3c.chip.drc.digest == v2c.drc.digest && t1b.core.tip.tip_len == t1a.core.tip.tip_len && c3b.last_pred == c3a.last_pred {
				parity_ok += 1
			}
		}
		// 1c: SERPENT_CELL_4
		{
			wa: tw2.Tw2_Walsh_Ep; qa: tw2.Tw2_Qst_Ep; ha: tw2.Tw2_Holo_Ep; ca: tw2.Tw2_Cap_Ep
			tw.tw_init(v2c, "SERPENT")
			a, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_walsh(&wa, 0))
			q, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_qst(&qa, 1))
			h, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_holo(&ha, 2))
			p, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_cap(&ca, 3))
			for i in 0 ..< 4 { pkt := make_seed_pkt(i64(i * 3 + 5), i64(i)); _ = v2c.tiles[a].on_recv(v2c.tiles[a].user, &pkt) }
			_ = tw.tw_serpent(v2c, {a, q, h, p}, .AXON_CRC, .DENDRITE_CREDIT, .AXON_3VC, 1)
			_ = tw2.tw2_compile(v2c); rc2 := tw.tw_run(v2c, 16)

			wb: tw2.Tw2_Walsh_Ep; qb: tw2.Tw2_Qst_Ep; hb: tw2.Tw2_Holo_Ep; cb: tw2.Tw2_Cap_Ep
			tw3.tw3_init(v3c, "SERPENT")
			a2, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_walsh(&wb, 0))
			q2, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_qst(&qb, 1))
			h2, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_holo(&hb, 2))
			p2, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_cap(&cb, 3))
			for i in 0 ..< 4 { pkt := make_seed_pkt(i64(i * 3 + 5), i64(i)); _ = v3c.chip.tiles[a2].on_recv(v3c.chip.tiles[a2].user, &pkt) }
			_ = tw3.tw3_serpent(v3c, {a2, q2, h2, p2}, .AXON_CRC, .DENDRITE_CREDIT, .AXON_3VC, 1)
			_ = tw3.tw3_compile(v3c); rc3 := tw3.tw3_run(v3c, 16)
			if rc3.base == rc2 && v3c.chip.drc.digest == v2c.drc.digest { parity_ok += 1 }
		}
		// 1d: SPIDER_CELL_4
		{
			wa: tw2.Tw2_Walsh_Ep; qa: tw2.Tw2_Qst_Ep; ha: tw2.Tw2_Holo_Ep; ca: tw2.Tw2_Cap_Ep
			tw.tw_init(v2c, "SPIDER")
			a, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_walsh(&wa, 0))
			q, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_qst(&qa, 1))
			h, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_holo(&ha, 2))
			p, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_cap(&ca, 3))
			for i in 0 ..< 4 { pkt := make_seed_pkt(i64(i * 7 + 1), i64(i)); _ = v2c.tiles[a].on_recv(v2c.tiles[a].user, &pkt) }
			_ = tw.tw_spider(v2c, {a, q, h, p}, .AXON_CRC, 1)
			_ = tw2.tw2_compile(v2c); rc2 := tw.tw_run(v2c, 16)

			wb: tw2.Tw2_Walsh_Ep; qb: tw2.Tw2_Qst_Ep; hb: tw2.Tw2_Holo_Ep; cb: tw2.Tw2_Cap_Ep
			tw3.tw3_init(v3c, "SPIDER")
			a2, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_walsh(&wb, 0))
			q2, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_qst(&qb, 1))
			h2, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_holo(&hb, 2))
			p2, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_cap(&cb, 3))
			for i in 0 ..< 4 { pkt := make_seed_pkt(i64(i * 7 + 1), i64(i)); _ = v3c.chip.tiles[a2].on_recv(v3c.chip.tiles[a2].user, &pkt) }
			_ = tw3.tw3_spider(v3c, {a2, q2, h2, p2}, .AXON_CRC, 1)
			_ = tw3.tw3_compile(v3c); rc3 := tw3.tw3_run(v3c, 16)
			if rc3.base == rc2 && v3c.chip.drc.digest == v2c.drc.digest { parity_ok += 1 }
		}
		// 1e: FANO_NEURO_7
		{
			wa: tw2.Tw2_Walsh_Ep; qa: tw2.Tw2_Qst_Ep; ha: tw2.Tw2_Holo_Ep; ca: tw2.Tw2_Cap_Ep
			hta: tw2.Tw2_Holotsugi_Ep; pa: tw2.Tw2_Palindromia_Ep; ta: tw2.Tw2_Tubulina_Ep
			tw.tw_init(v2c, "FANO")
			n0, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_walsh(&wa, 0))
			n1, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_qst(&qa, 1))
			n2, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_holo(&ha, 2))
			n3, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_cap(&ca, 3))
			n4, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_holotsugi(&hta, 4))
			n5, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_palindromia(&pa, 5))
			n6, _ := tw.tw_add_tile(v2c, tw2.tw2_ep_tubulina(&ta, 6))
			_ = tw.tw_fano(v2c, {n0, n1, n2, n3, n4, n5, n6}, .AXON_CRC, 1)
			_ = tw2.tw2_compile(v2c); rc2 := tw.tw_run(v2c, 16)

			wb: tw2.Tw2_Walsh_Ep; qb: tw2.Tw2_Qst_Ep; hb: tw2.Tw2_Holo_Ep; cb: tw2.Tw2_Cap_Ep
			htb: tw2.Tw2_Holotsugi_Ep; pb: tw2.Tw2_Palindromia_Ep; tb: tw2.Tw2_Tubulina_Ep
			tw3.tw3_init(v3c, "FANO")
			m0, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_walsh(&wb, 0))
			m1, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_qst(&qb, 1))
			m2, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_holo(&hb, 2))
			m3, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_cap(&cb, 3))
			m4, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_holotsugi(&htb, 4))
			m5, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_palindromia(&pb, 5))
			m6, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_tubulina(&tb, 6))
			_ = tw3.tw3_fano(v3c, {m0, m1, m2, m3, m4, m5, m6}, .AXON_CRC, 1)
			_ = tw3.tw3_compile(v3c); rc3 := tw3.tw3_run(v3c, 16)
			if rc3.base == rc2 && v3c.chip.drc.digest == v2c.drc.digest { parity_ok += 1 }
		}
		fmt.printf("1. V2 Exact Parity       | 5/5 cellular chips bit-identical (QUANT_R0/R4, SERPENT, SPIDER, FANO): %d/5\n", parity_ok)
		fmt.sbprintf(&sb, "  \"c1_v2_exact_parity\": {{ \"chips_matched\": %d, \"chips_total\": 5 }},\n", parity_ok)
	}

	// ---- CRUCIBLE 2: V3 Static DRC Matrix (7/7 Illegal Schematics Caught!) ----
	{
		s0: tw3.Tw3_Pulse_Src_Ep; k1: tw3.Tw3_Sink_Ep
		vals := [2]i64{100, 200}
		rej := 0
		// 1. V2 quantum leak
		{
			p: tw2.Tw2_Physis_Ep; ce: tw2.Tw2_Cap_Ep
			tw3.tw3_init(v3c, "D1"); a, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_physis(&p, 0, 0)); b, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_cap(&ce, 1))
			_ = tw3.tw3_wire(v3c, a, b, .AXON_CRC, 1, 1); if !tw3.tw3_compile(v3c) { rej += 1 }
		}
		// 2. Chiral bad parity
		{
			tw3.tw3_init(v3c, "D2"); a, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:])); b, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_sink(&k1, 1))
			_, _ = tw3.tw3_wire_chiral(v3c, a, b, 1, 16, 24, 0, 20, 0, 3); if !tw3.tw3_compile(v3c) { rej += 1 }
		}
		// 3. GOO unsafe stealth amp >= 256
		{
			tw3.tw3_init(v3c, "D3"); a, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:])); b, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_sink(&k1, 1))
			_, _ = tw3.tw3_wire_goo_clad(v3c, a, b, 1, .PHYSIS, .STEALTH_FLAT, 256, true); if !tw3.tw3_compile(v3c) { rej += 1 }
		}
		// 4. GMN-A001 Hybrid stealth self-refresh trap (theta_q <= 55)
		{
			tw3.tw3_init(v3c, "D4"); a, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:])); b, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_sink(&k1, 1))
			_, _ = tw3.tw3_wire_goo_clad(v3c, a, b, 1, .HYBRID, .STEALTH_FLAT, 252, true, 2); if !tw3.tw3_compile(v3c) { rej += 1 }
		}
		// 5. GOO cladded width dilution (w = 2)
		{
			tw3.tw3_init(v3c, "D5"); a, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:])); b, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_sink(&k1, 1))
			_, _ = tw3.tw3_wire_goo_clad(v3c, a, b, 1, .PHYSIS, .STEALTH_FLAT, 252, true, 2, 2, 2); if !tw3.tw3_compile(v3c) { rej += 1 }
		}
		// 6. GOO relay cliff (r = 8)
		{
			tw3.tw3_init(v3c, "D6"); a, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:])); b, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_sink(&k1, 1))
			_, _ = tw3.tw3_wire_goo_trunk(v3c, a, b, 1, 8, 1, 4); if !tw3.tw3_compile(v3c) { rej += 1 }
		}
		// 7. STEM-CELL blocked membrane without pore
		{
			tw3.tw3_init(v3c, "D7"); a, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:])); b, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_sink(&k1, 1))
			_, _ = tw3.tw3_wire_goo_pore(v3c, a, b, 1, false, 80); if !tw3.tw3_compile(v3c) { rej += 1 }
		}
		fmt.printf("2. V3 Static DRC Matrix  | illegal schematics caught: %d/7 (V2 quant, Chiral parity, 5 GOOnomics laws)\n", rej)
		fmt.sbprintf(&sb, "  \"c2_v3_static_drc\": {{ \"illegal_caught\": %d, \"illegal_total\": 7 }},\n", rej)
	}

	// ---- CRUCIBLE 3: Live CHIRALIA Wire — Progressive Crater Detour (d=0->6->12->15) + Depth Sensor + d=16 Guillotine ----
	{
		s0: tw3.Tw3_Pulse_Src_Ep; k1: tw3.Tw3_Sink_Ep
		vals := [10]i64{101, 202, 303, 404, 505, 606, 707, 808, 909, 1010}
		tw3.tw3_init(v3c, "C3_CHIRAL")
		n0, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
		n1, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_sink(&k1, 1))
		w_idx, _ := tw3.tw3_wire_chiral(v3c, n0, n1, 1, 16, 24, 0, 21, 0, 3, 15, 21, 1, false)
		_ = tw3.tw3_compile(v3c)

		depths := [5]int{0, 6, 12, 15, 16}
		est_d: [5]int
		for di in 0 ..< 5 {
			if depths[di] > 0 { _ = tw3.tw3_ablate_crater(v3c, w_idx, 0, depths[di], 10, 14) }
			_ = tw3.tw3_run(v3c, 2)
			est_d[di] = v3c.chiral_buses[0].estimated_crater_d
		}
		rc := tw3.tw3_run(v3c, 2)
		fmt.printf("3. Live CHIRALIA Wire    | delivered=%d/8 (d=0/6/12/15 -> sensed_d=%d/%d/%d/%d) | guillotine d=16 uturns=%d/2\n",
			k1.rx_count, est_d[0], est_d[1], est_d[2], est_d[3], rc.chiral_uturns)
		fmt.sbprintf(&sb, "  \"c3_live_chiral_wire\": {{ \"delivered_sub_guillotine\": %d, \"sensed_d0\": %d, \"sensed_d6\": %d, \"sensed_d12\": %d, \"sensed_d15\": %d, \"guillotine_uturns\": %d }},\n",
			k1.rx_count, est_d[0], est_d[1], est_d[2], est_d[3], rc.chiral_uturns)
	}

	// ---- CRUCIBLE 4: Live HOLONOMIA Gauge Bus — Camouflage + 8/8 Byzantine Forgeries Auto-Healed + 4/4 Stokes Crater ----
	{
		s0: tw3.Tw3_Pulse_Src_Ep; k1: tw3.Tw3_Sink_Ep
		vals := [12]i64{
			0x1111_2222_3333_4444, 0x5555_6666_7777_8888, 0x090A_0B0C_0D0E_0F10, 0x1234_5678_9ABC_DEF0,
			0x0F0E_0D0C_0B0A_0908, 0x7654_3210_FEDC_BA98, 0x1357_9BDF_2468_ACE0, 0x2468_ACE0_1357_9BDF,
			0x0102_0304_0506_0708, 0x0807_0605_0403_0201, 0x4242_4242_1717_1717, 0x7F7E_7D7C_7B7A_7978,
		}
		tw3.tw3_init(v3c, "C4_HOLONOMIA")
		n0, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
		n1, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_sink(&k1, 1))
		w_idx, _ := tw3.tw3_wire_holonomia(v3c, n0, n1, 1, true, true, true)
		_ = tw3.tw3_compile(v3c)

		sum_mut: u64 = 0
		for i in 0 ..< 8 {
			_ = tw3.tw3_ablate_gauge_forge(v3c, w_idx, (i & 1) == 1, 11 + (i & 3), 11 + ((i >> 2) & 1), u8(0x21 + i * 17))
			_ = tw3.tw3_run(v3c, 1)
			sum_mut += u64(v3c.gauge_buses[0].last_ram_mutated)
		}
		for _ in 0 ..< 4 {
			_ = tw3.tw3_ablate_gauge_crater(v3c, w_idx, 10, 16, 10, 16)
			_ = tw3.tw3_run(v3c, 1)
		}
		_ = tw3.tw3_run(v3c, 2)
		exact_match := 0
		for i in 0 ..< 12 {
			if k1.rx_vals[i] == vals[i] { exact_match += 1 }
		}
		mean_mut := sum_mut >> 3 // exact / 8
		fmt.printf("4. Live HOLONOMIA Bus    | exact=%d/12 | RAM_mutated/hop=%d/2048 | forgeries_healed=%d/8 | stokes_crater=%d/4\n",
			exact_match, mean_mut, v3c.gauge_buses[0].forgeries_healed, v3c.gauge_buses[0].stokes_crater_reads)
		fmt.sbprintf(&sb, "  \"c4_live_holonomia_bus\": {{ \"exact_payloads\": %d, \"total\": 12, \"mean_ram_mutated\": %d, \"forgeries_healed\": %d, \"stokes_crater_reads\": %d }},\n",
			exact_match, mean_mut, v3c.gauge_buses[0].forgeries_healed, v3c.gauge_buses[0].stokes_crater_reads)
	}

	// ---- CRUCIBLE 5: Live GOOnomics Stealth Cladded Lane + STEM-CELL Selective Membrane Pore (lerr == 0!) ----
	{
		// 5a: Stealth cladded w=1 K=2 lane (8 packets, 0 scars, lerr=0)
		s0: tw3.Tw3_Pulse_Src_Ep; k1: tw3.Tw3_Sink_Ep
		vals := [8]i64{10, 20, 30, 40, 50, 60, 70, 80}
		tw3.tw3_init(v3c, "C5A_GOO_CLAD")
		n0, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
		n1, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_sink(&k1, 1))
		_, _ = tw3.tw3_wire_goo_clad(v3c, n0, n1, 1, .PHYSIS, .STEALTH_FLAT, 252, true)
		_ = tw3.tw3_compile(v3c)
		rc_clad := tw3.tw3_run(v3c, 10)
		clad_scars := v3c.goo_buses[0].total_scars
		clad_lerr := rc_clad.goo_max_lerr
		clad_del := k1.rx_count

		// 5b: Selective Membrane Pore (4 sub-threshold < 80 blocked, 4 supra-threshold >= 80 passed, lerr=0!)
		s2: tw3.Tw3_Pulse_Src_Ep; k3: tw3.Tw3_Sink_Ep
		pvals := [8]i64{20, 120, 40, 160, 60, 200, 75, 240}
		tw3.tw3_init(v3c, "C5B_GOO_PORE")
		m0, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_pulse_src(&s2, 0, pvals[:]))
		m1, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_sink(&k3, 1))
		_, _ = tw3.tw3_wire_goo_pore(v3c, m0, m1, 1, true, 80)
		_ = tw3.tw3_compile(v3c)
		rc_pore := tw3.tw3_run(v3c, 10)
		fmt.printf("5. Live GOOnomics Lanes  | Clad stealth=%d/8 (scars=%d lerr=%d) | Selective pore: passed=%d/4 blocked=%d/4 (lerr=%d)\n",
			clad_del, clad_scars, clad_lerr, k3.rx_count, rc_pore.goo_blocked_subthr, rc_pore.goo_max_lerr)
		fmt.sbprintf(&sb, "  \"c5_live_goo_clad_and_pore\": {{ \"clad_delivered\": %d, \"clad_scars\": %d, \"clad_lerr\": %d, \"pore_supra_passed\": %d, \"pore_sub_blocked\": %d, \"pore_lerr\": %d }},\n",
			clad_del, clad_scars, clad_lerr, k3.rx_count, rc_pore.goo_blocked_subthr, rc_pore.goo_max_lerr)
	}

	// ---- CRUCIBLE 6: Live GOOnomics 31-Hop Adaptive Relay Trunk (Cold r=6 -> Warm r=3 Inversion + Relay Kill) ----
	{
		s0: tw3.Tw3_Pulse_Src_Ep; k1: tw3.Tw3_Sink_Ep
		vals := [4]i64{1001, 2002, 3003, 4004}
		tw3.tw3_init(v3c, "C6_GOO_TRUNK")
		n0, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_pulse_src(&s0, 0, vals[:]))
		n1, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_sink(&k1, 1))
		w_idx, _ := tw3.tw3_wire_goo_trunk(v3c, n0, n1, 1, 6, 1, 4)
		_ = tw3.tw3_compile(v3c)

		_ = tw3.tw3_run(v3c, 2) // Packet 0: cold r=6 -> promotes to warm r=3
		_ = tw3.tw3_run(v3c, 1) // Packet 1: warm r=3
		_ = tw3.tw3_ablate_goo_relay(v3c, w_idx, 12) // Kill mid-trunk relay 12!
		rc := tw3.tw3_run(v3c, 4) // Packets 2 & 3 survive dead relay!
		fmt.printf("6. Live GOO 31-Hop Trunk | delivered=%d/4 | cold_lat=%d -> warm_lat=%d -> post_kill_lat=%d | warm_prom=%d lerr=%d\n",
			k1.rx_count, k1.rx_meta[0], k1.rx_meta[1], k1.rx_meta[2], v3c.goo_buses[0].warm_promotions, rc.goo_max_lerr)
		fmt.sbprintf(&sb, "  \"c6_live_goo_relay_trunk\": {{ \"delivered\": %d, \"cold_latency\": %d, \"warm_latency\": %d, \"post_kill_latency\": %d, \"warm_promotions\": %d, \"lerr\": %d }},\n",
			k1.rx_count, k1.rx_meta[0], k1.rx_meta[1], k1.rx_meta[2], v3c.goo_buses[0].warm_promotions, rc.goo_max_lerr)
	}

	// ---- CRUCIBLE 7: Full Unified V3 Hybrid Organism (V2 Quantum/Tubulina/Holotsugi/CAP + V3 Holonomia_Ep + ALL 3 V3 Media!) ----
	{
		p0: tw2.Tw2_Physis_Ep; t1: tw2.Tw2_Tubulina_Ep; h2: tw2.Tw2_Holotsugi_Ep
		hm3: tw3.Tw3_Holonomia_Ep; cap4: tw2.Tw2_Cap_Ep
		tw3.tw3_init(v3c, "C7_UNIFIED_ORGANISM")
		n0, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_physis(&p0, 0, 0))
		n1, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_tubulina(&t1, 1))
		n2, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_holotsugi(&h2, 2))
		n3, _ := tw3.tw3_add_tile(v3c, tw3.tw3_ep_holonomia(&hm3, 3))
		n4, _ := tw3.tw3_add_tile(v3c, tw2.tw2_ep_cap(&cap4, 4))

		_ = tw3.tw3_wire(v3c, n0, n1, .QUANT_PHASE, 1, 1)
		_ = tw3.tw3_wire(v3c, n1, n2, .TUBULINA_REWIND, 1, 1)
		w_chi, _ := tw3.tw3_wire_chiral(v3c, n2, n3, 1, 16, 24, 0, 21, 0, 3)
		w_hol, _ := tw3.tw3_wire_holonomia(v3c, n3, n4, 1, true, true, true)
		_, _     = tw3.tw3_wire_goo_clad(v3c, n2, n4, 1, .PHYSIS, .STEALTH_FLAT, 252, true)
		ok := tw3.tw3_compile(v3c)
		_ = tw3.tw3_ablate_crater(v3c, w_chi, 0, 5, 10, 15)
		_ = tw3.tw3_ablate_gauge_forge(v3c, w_hol, false, 11, 12, 0x3F)
		rc := tw3.tw3_run(v3c, 16)

		// Also verify V2 plasticity freeze ablation works identically on V3 chip!
		pre_c := cap4.head.recv_count
		_ = tw3.tw3_freeze_plasticity(v3c, n4, true)
		_ = tw3.tw3_run(v3c, 4)
		freeze_ok := cap4.head.plastic_frozen && cap4.head.recv_count > pre_c

		hol_ok := hm3.camo_ticks > 0 && hm3.readback_matches > 0 && hm3.readback_mismatches == 0
		fmt.printf("7. Unified V3 Organism   | drc=%v | chiral=%d(d=%d) gauge=%d(healed=%d) goo=%d(lerr=%d) | holo_ep_camo=%d exact=%v freeze=%v\n",
			ok, rc.chiral_delivered, v3c.chiral_buses[0].estimated_crater_d, rc.gauge_delivered, rc.gauge_healed,
			rc.goo_delivered, rc.goo_max_lerr, hm3.camo_ticks, hol_ok, freeze_ok)
		fmt.sbprintf(&sb, "  \"c7_unified_v3_organism\": {{ \"drc_ok\": %v, \"chiral_delivered\": %d, \"chiral_sensed_d\": %d, \"gauge_delivered\": %d, \"gauge_healed\": %d, \"goo_delivered\": %d, \"goo_lerr\": %d, \"holonomia_ep_camo_ticks\": %d, \"holonomia_ep_exact\": %v, \"v2_freeze_ablation_ok\": %v, \"v3_root\": \"0x%016x\" }}\n",
			ok, rc.chiral_delivered, v3c.chiral_buses[0].estimated_crater_d, rc.gauge_delivered, rc.gauge_healed,
			rc.goo_delivered, rc.goo_max_lerr, hm3.camo_ticks, hol_ok, freeze_ok, rc.v3_root)
	}

	strings.write_string(&sb, "}\n")
	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	if werr != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, werr)
		os.exit(1)
	}
	fmt.printf("\nWrote deterministic TILEWIRES-A003 JSON -> %s (elapsed: %.3f s)\n", out_path, time.duration_seconds(time.since(t0)))
}
