package main

import "core:fmt"
import "core:os"
import "core:strings"
import tw "../src"
import da "../../dendrite_axon/src"
import tb "../../tubulina/src"

run_demo_chip :: proc(b: ^strings.Builder, name: string, rc: tw.TileWires_Receipt_64, drc: tw.Drc_Report, first: ^bool) {
	if !first^ { fmt.sbprint(b, ",\n") }
	first^ = false
	fmt.sbprint(b, "    {")
	fmt.sbprintf(b, "\"chip\":\"%s\",\"tiles\":%d,\"wires\":%d,\"drc_ok\":%v,\"drc_errors\":%d,\"drc_warnings\":%d,\"ticks\":%d,\"delivered\":%d,\"dropped_dormant\":%d,\"refused_crc\":%d,\"refused_fence\":%d,\"refused_dup\":%d,\"refused_backp\":%d,\"digest\":\"0x%016x\",\"root\":\"0x%016x\"",
		name, rc.n_tiles, rc.n_wires, drc.ok, drc.errors, drc.warnings, rc.ticks_run, rc.delivered, rc.dropped_dormant, rc.refused_crc, rc.refused_fence, rc.refused_dup, rc.refused_backp, drc.digest, rc.origin_root)
	fmt.sbprint(b, "}")
	fmt.printf("%-18s | %2dT/%2dW | drc=%-5v (e=%d w=%d) | del=%4d | crc_r=%d fnc=%d dup=%d | root=0x%016x\n",
		name, rc.n_tiles, rc.n_wires, drc.ok, drc.errors, drc.warnings, rc.delivered, rc.refused_crc, rc.refused_fence, rc.refused_dup, rc.origin_root)
}

main :: proc() {
	out_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { out_path = os.args[i + 1]; i += 1 }
	}

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprint(&b, "{\n  \"schema\": \"tilewires-a001-raw-v1\",\n  \"chips\": [\n")
	fmt.println("======================================================================================================")
	fmt.println("  TILEWIRES-A001 · Chip-Design Netlist Demos (Live Frozen Donors + Static DRC + Axon_Fabric)")
	fmt.println("======================================================================================================")
	first := true
	root: u64 = 0x5457_A001_0001
	chip := new(tw.TileChip)
	defer free(chip)

	// 1. SPIDER_4 (WALSH, QST, HOLO, CAP)
	{
		s: [4]tw.Tw_Adapter_State
		tw.tw_init(chip, "SPIDER_4")
		a, _ := tw.tw_add_tile(chip, tw.tw_ep_walsh(&s[0], 0))
		q, _ := tw.tw_add_tile(chip, tw.tw_ep_qst(&s[1], 1))
		h, _ := tw.tw_add_tile(chip, tw.tw_ep_holo(&s[2], 2))
		p, _ := tw.tw_add_tile(chip, tw.tw_ep_cap(&s[3], 3))
		_ = tw.tw_spider(chip, {a, q, h, p}, .AXON_CRC, 1)
		_ = tw.tw_compile(chip)
		rc := tw.tw_run(chip, 16)
		run_demo_chip(&b, "SPIDER_4", rc, chip.drc, &first)
		root = tw.tw_hash_chain(root, 1, u64(rc.delivered), rc.origin_root)
	}

	// 2. SERPENT_4 (WALSH -> QST -> HOLO -> CAP + C<~>B + D->A)
	{
		s: [4]tw.Tw_Adapter_State
		tw.tw_init(chip, "SERPENT_4")
		a, _ := tw.tw_add_tile(chip, tw.tw_ep_walsh(&s[0], 0))
		q, _ := tw.tw_add_tile(chip, tw.tw_ep_qst(&s[1], 1))
		h, _ := tw.tw_add_tile(chip, tw.tw_ep_holo(&s[2], 2))
		p, _ := tw.tw_add_tile(chip, tw.tw_ep_cap(&s[3], 3))
		_ = tw.tw_serpent(chip, {a, q, h, p}, .AXON_CRC, .DENDRITE_CREDIT, .AXON_3VC, 1)
		_ = tw.tw_compile(chip)
		rc := tw.tw_run(chip, 16)
		run_demo_chip(&b, "SERPENT_4", rc, chip.drc, &first)
		root = tw.tw_hash_chain(root, 2, u64(rc.delivered), rc.origin_root)
	}

	// 3. FANO_PG22 (7 tiles wired by exact 7 projective lines = 14 wires!)
	{
		s: [7]tw.Tw_Adapter_State
		tw.tw_init(chip, "FANO_PG22")
		n0, _ := tw.tw_add_tile(chip, tw.tw_ep_walsh(&s[0], 0))
		n1, _ := tw.tw_add_tile(chip, tw.tw_ep_qst(&s[1], 1))
		n2, _ := tw.tw_add_tile(chip, tw.tw_ep_holo(&s[2], 2))
		n3, _ := tw.tw_add_tile(chip, tw.tw_ep_cap(&s[3], 3))
		n4, _ := tw.tw_add_tile(chip, tw.tw_ep_holotsugi(&s[4], 4))
		n5, _ := tw.tw_add_tile(chip, tw.tw_ep_palindromia(&s[5], 5))
		n6, _ := tw.tw_add_tile(chip, tw.tw_ep_tubulina(&s[6], 6))
		_ = tw.tw_fano(chip, {n0, n1, n2, n3, n4, n5, n6}, .AXON_CRC, 1)
		_ = tw.tw_compile(chip)
		rc := tw.tw_run(chip, 16)
		run_demo_chip(&b, "FANO_PG22", rc, chip.drc, &first)
		root = tw.tw_hash_chain(root, 3, u64(rc.delivered), rc.origin_root)
	}

	// 4. QUANT_BRIDGE_CHIP: PHYSIS[.QUANT] ==QUANT_PHASE(w=2)==> TUBULINA-V2[.QUANT|.QUANT_BRIDGE] --> HOLOTSUGI --> CAP
	{
		s: [4]tw.Tw_Adapter_State
		tw.tw_init(chip, "QUANT_BRIDGE_CHIP")
		n0, _ := tw.tw_add_tile(chip, tw.tw_ep_physis(&s[0], 0))
		n1, _ := tw.tw_add_tile(chip, tw.tw_ep_tubulina(&s[1], 1))
		n2, _ := tw.tw_add_tile(chip, tw.tw_ep_holotsugi(&s[2], 2))
		n3, _ := tw.tw_add_tile(chip, tw.tw_ep_cap(&s[3], 3))
		_ = tw.tw_wire(chip, n0, n1, .QUANT_PHASE, 2, 1)
		_ = tw.tw_wire(chip, n1, n2, .TUBULINA_REWIND, 1, 1)
		_ = tw.tw_wire(chip, n2, n3, .AXON_CRC, 1, 0)
		_ = tw.tw_compile(chip)
		rc := tw.tw_run(chip, 16)
		run_demo_chip(&b, "QUANT_BRIDGE_CHIP", rc, chip.drc, &first)
		root = tw.tw_hash_chain(root, 4, u64(rc.delivered), rc.origin_root)
	}

	// Negative DRC verification tests
	s_bad: [2]tw.Tw_Adapter_State
	tw.tw_init(chip, "DRC_ZERO_LOOP")
	la, _ := tw.tw_add_tile(chip, tw.tw_ep_walsh(&s_bad[0], 0))
	lb, _ := tw.tw_add_tile(chip, tw.tw_ep_cap(&s_bad[1], 1))
	_ = tw.tw_wire(chip, la, lb, .AXON_CRC, 1, 0)
	_ = tw.tw_wire(chip, lb, la, .AXON_CRC, 1, 0)
	loop_rejected := !tw.tw_compile(chip) && chip.drc.codes[0] == .ERR_ZERO_DELAY_LOOP

	tw.tw_init(chip, "DRC_QUANT_DOMAIN")
	qa, _ := tw.tw_add_tile(chip, tw.tw_ep_physis(&s_bad[0], 0))
	qb, _ := tw.tw_add_tile(chip, tw.tw_ep_qst(&s_bad[1], 1)) // QST is quant-inspired, NOT .QUANT!
	_ = tw.tw_wire(chip, qa, qb, .QUANT_PHASE, 1, 1)
	quant_rejected := !tw.tw_compile(chip) && chip.drc.codes[0] == .ERR_QUANT_DOMAIN

	// Seam repair checks (Axon<->Dendrite + Tubulina)
	slot := da.Dendrite_Slot_32{pol_flip = 1, phase = 2, gen_id = 3, react_cnt = 17}
	slot.m1[0] = -42; slot.m1[11] = 88
	plo, phi := tw.tw_pack_dendrite_slot_pair(&slot, 0, 1, 0, 1)
	got_s, ds_ok := tw.tw_unpack_dendrite_slot_pair(&plo, &phi)
	ds_roundtrip := ds_ok && got_s == slot

	tc: tw.Tubulina_Core; tw.tw_tub_init(&tc, 2, 0)
	pkts: [4]tw.Axon_Packet_64
	nq, _ := tw.tw_tub_step(&tc, tb.Command{credit = 1, deploy_tau_quiesce = true}, 0, pkts[:])
	tau_ok := tc.tau_quiesced && nq == 1 && pkts[0].op == .QUIESCE
	_, _ = tw.tw_tub_step(&tc, tb.Command{credit = 1, deploy_tau_quiesce = false}, 0, pkts[:])
	_, _ = tw.tw_tub_step(&tc, tb.Command{credit = 1}, 0, pkts[:])
	_ = tb.motor_add(&tc.track, .KINESIN, 0, int(tc.tip.tip_len) - 3)
	nc, _ := tw.tw_tub_step(&tc, tb.Command{force_catastrophe = true}, 0, pkts[:])
	_, _ = tw.tw_tub_step(&tc, tb.Command{credit = 0}, 0, pkts[:])
	cat_ok := (nc == 1 && pkts[0].op == .FENCE && tc.detached_events >= 1)

	tc2: tw.Tubulina_Core; tw.tw_tub_init(&tc2, 3, 0)
	for tk in 1 ..< 8 {
		_, _ = tw.tw_tub_step(&tc2, tb.Command{credit = 1}, 0, pkts[:])
		if tk == 4 { tc2.lat[1] ~= u64(1) << 9 }
	}
	r1_ok, _, al1 := tw.tw_tub_repair_with_alert(&tc2)
	tub_1flip_ok := (r1_ok && al1.op == .ACK && al1.belnap == tw.TW_BELNAP_TRUE)
	tc2.lat[0] ~= 1; tc2.lat[1] ~= 1
	r2_ok, _, al2 := tw.tw_tub_repair_with_alert(&tc2)
	tub_2same_refused := (!r2_ok && al2.op == .FENCE && al2.belnap == tw.TW_BELNAP_CONTESTED)

	fmt.sbprint(&b, "\n  ],\n  \"seam_checks\": {")
	fmt.sbprintf(&b, "\"drc_loop_rejected\":%v,\"drc_qst_quant_rejected\":%v,\"dendrite_slot_roundtrip\":%v,\"tub_tau_quiesce_ok\":%v,\"tub_catastrophe_detach_fence\":%v,\"tub_1flip_rewind_ack\":%v,\"tub_2same_refused_contested\":%v",
		loop_rejected, quant_rejected, ds_roundtrip, tau_ok, cat_ok, tub_1flip_ok, tub_2same_refused)
	fmt.sbprint(&b, "},\n")
	fmt.sbprintf(&b, "  \"sizeof_packet_64\": %d, \"sizeof_receipt_64\": %d, \"final_receipt_root\": \"0x%016x\"\n}\n",
		size_of(tw.Axon_Packet_64), size_of(tw.TileWires_Receipt_64), root)

	fmt.printf("\nSEAM_CHECKS loop_rej=%v qst_quant_rej=%v dend_rt=%v tau=%v cat_fence=%v tub_1f=%v tub_2s=%v\n",
		loop_rejected, quant_rejected, ds_roundtrip, tau_ok, cat_ok, tub_1flip_ok, tub_2same_refused)
	fmt.printf("FINAL_RECEIPT_ROOT=0x%016x\n", root)

	if len(out_path) > 0 {
		if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
			fmt.eprintf("write failed: %v\n", err); os.exit(1)
		}
	}
}
