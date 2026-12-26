package main

import "core:fmt"
import "core:os"
import "core:strings"
import tw  "../../tilewires/src"
import tw2 "../src"
import cap "../../cap-frozen/src"
import wv  "../../walshveil/src"
import hl  "../../holo/src"
import q3  "../../qst-v3/src"
import ht  "../../holotsugi/src"
import pal "../../palindromia/src"
import phy "../../physis/src"

make_pkt :: proc "contextless" (p0, p1: i64, src: u16 = 0, belnap: u8 = tw.TW_BELNAP_TRUE, wk: tw.Wire_Kind = .AXON_CRC, flags: u16 = 0) -> tw.Axon_Packet_64 {
	p := tw.Axon_Packet_64{
		seq = 1, epoch = 1, src_id = src, dst_id = 1,
		vc = tw.TW_VC_DATA, op = .DATA, belnap = belnap, wire_kind = wk,
		payload = {p0, p1}, flags = flags,
	}
	tw.tw_packet_seal(&p)
	return p
}

emit_chip_row :: proc(b: ^strings.Builder, name: string, rc: tw.TileWires_Receipt_64, drc: tw.Drc_Report, note: string, first: ^bool) {
	if !first^ { fmt.sbprint(b, ",\n") }
	first^ = false
	fmt.sbprint(b, "    {")
	fmt.sbprintf(b, "\"chip\":\"%s\",\"tiles\":%d,\"wires\":%d,\"drc_ok\":%v,\"drc_errors\":%d,\"drc_warnings\":%d,\"ticks\":%d,\"delivered\":%d,\"dropped_dormant\":%d,\"refused_crc\":%d,\"refused_fence\":%d,\"refused_dup\":%d,\"refused_backp\":%d,\"digest\":\"0x%016x\",\"root\":\"0x%016x\",\"note\":\"%s\"",
		name, rc.n_tiles, rc.n_wires, drc.ok, drc.errors, drc.warnings, rc.ticks_run, rc.delivered, rc.dropped_dormant, rc.refused_crc, rc.refused_fence, rc.refused_dup, rc.refused_backp, drc.digest, rc.origin_root, note)
	fmt.sbprint(b, "}")
	fmt.printf("%-20s | %2dT/%2dW | drc=%-5v | del=%4d | crc_r=%d fnc=%d | root=0x%016x | %s\n",
		name, rc.n_tiles, rc.n_wires, drc.ok, rc.delivered, rc.refused_crc, rc.refused_fence, rc.origin_root, note)
}

main :: proc() {
	out_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { out_path = os.args[i + 1]; i += 1 }
	}

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprint(&b, "{\n  \"schema\": \"tilewires-a002-raw-v1\",\n  \"chips\": [\n")
	fmt.println("================================================================================================================")
	fmt.println("  TILEWIRES-A002 · Functional Mathematical Endpoints + Measurement Boundary DRC (Inheriting Frozen TileWires)")
	fmt.println("================================================================================================================")
	first := true
	root: u64 = 0x5457_A002_0001
	chip := new(tw.TileChip); defer free(chip)

	// 1. QUANT_MEASURE_PIPE (r=0 constructive vs r=4 destructive — proves end-to-end causal quantum->classical!)
	tl0, tl4: u8
	cp0, cp4: i32
	{
		p0: tw2.Tw2_Physis_Ep; t1: tw2.Tw2_Tubulina_Ep; h2: tw2.Tw2_Holotsugi_Ep; c3: tw2.Tw2_Cap_Ep
		tw.tw_init(chip, "QUANT_MEASURE_PIPE_R0")
		n0, _ := tw.tw_add_tile(chip, tw2.tw2_ep_physis(&p0, 0, 0))
		n1, _ := tw.tw_add_tile(chip, tw2.tw2_ep_tubulina(&t1, 1))
		n2, _ := tw.tw_add_tile(chip, tw2.tw2_ep_holotsugi(&h2, 2))
		n3, _ := tw.tw_add_tile(chip, tw2.tw2_ep_cap(&c3, 3))
		_ = tw.tw_wire(chip, n0, n1, .QUANT_PHASE, 1, 1)
		_ = tw.tw_wire(chip, n1, n2, .TUBULINA_REWIND, 1, 1)
		_ = tw.tw_wire(chip, n2, n3, .AXON_CRC, 1, 0)
		_ = tw2.tw2_compile(chip)
		rc := tw.tw_run(chip, 16)
		tl0 = t1.core.tip.tip_len; cp0 = c3.last_pred
		emit_chip_row(&b, "QUANT_MEASURE_R0", rc, chip.drc, "PHYSIS(r=0)->TUB->HOLO->CAP", &first)
		root = tw.tw_hash_chain(root, 1, u64(rc.delivered), rc.origin_root)
	}
	{
		p0: tw2.Tw2_Physis_Ep; t1: tw2.Tw2_Tubulina_Ep; h2: tw2.Tw2_Holotsugi_Ep; c3: tw2.Tw2_Cap_Ep
		tw.tw_init(chip, "QUANT_MEASURE_PIPE_R4")
		n0, _ := tw.tw_add_tile(chip, tw2.tw2_ep_physis(&p0, 0, 4))
		n1, _ := tw.tw_add_tile(chip, tw2.tw2_ep_tubulina(&t1, 1))
		n2, _ := tw.tw_add_tile(chip, tw2.tw2_ep_holotsugi(&h2, 2))
		n3, _ := tw.tw_add_tile(chip, tw2.tw2_ep_cap(&c3, 3))
		_ = tw.tw_wire(chip, n0, n1, .QUANT_PHASE, 1, 1)
		_ = tw.tw_wire(chip, n1, n2, .TUBULINA_REWIND, 1, 1)
		_ = tw.tw_wire(chip, n2, n3, .AXON_CRC, 1, 0)
		_ = tw2.tw2_compile(chip)
		rc := tw.tw_run(chip, 16)
		tl4 = t1.core.tip.tip_len; cp4 = c3.last_pred
		emit_chip_row(&b, "QUANT_MEASURE_R4", rc, chip.drc, "PHYSIS(r=4)->TUB->HOLO->CAP", &first)
		root = tw.tw_hash_chain(root, 2, u64(rc.delivered), rc.origin_root)
	}

	// 2. SERPENT_CELL_4 (Seeded WALSH -> QST -> HOLO -> CAP with registered loops)
	{
		sw: tw2.Tw2_Walsh_Ep; sq: tw2.Tw2_Qst_Ep; sh: tw2.Tw2_Holo_Ep; sc: tw2.Tw2_Cap_Ep
		tw.tw_init(chip, "SERPENT_CELL_4")
		a, _ := tw.tw_add_tile(chip, tw2.tw2_ep_walsh(&sw, 0))
		q, _ := tw.tw_add_tile(chip, tw2.tw2_ep_qst(&sq, 1))
		h, _ := tw.tw_add_tile(chip, tw2.tw2_ep_holo(&sh, 2))
		p, _ := tw.tw_add_tile(chip, tw2.tw2_ep_cap(&sc, 3))
		// Seed WALSH with deterministic initial samples so spectral energy drives the loop!
		for i in 0 ..< 4 {
			pkt := make_pkt(i64(i * 3 + 5), i64(i))
			_ = chip.tiles[a].on_recv(chip.tiles[a].user, &pkt)
		}
		_ = tw.tw_serpent(chip, {a, q, h, p}, .AXON_CRC, .DENDRITE_CREDIT, .AXON_3VC, 1)
		_ = tw2.tw2_compile(chip)
		rc := tw.tw_run(chip, 16)
		emit_chip_row(&b, "SERPENT_CELL_4", rc, chip.drc, "WALSH->QST->HOLO->CAP", &first)
		root = tw.tw_hash_chain(root, 3, u64(rc.delivered), rc.origin_root)
	}

	// 3. SPIDER_CELL_4
	{
		sw: tw2.Tw2_Walsh_Ep; sq: tw2.Tw2_Qst_Ep; sh: tw2.Tw2_Holo_Ep; sc: tw2.Tw2_Cap_Ep
		tw.tw_init(chip, "SPIDER_CELL_4")
		a, _ := tw.tw_add_tile(chip, tw2.tw2_ep_walsh(&sw, 0))
		q, _ := tw.tw_add_tile(chip, tw2.tw2_ep_qst(&sq, 1))
		h, _ := tw.tw_add_tile(chip, tw2.tw2_ep_holo(&sh, 2))
		p, _ := tw.tw_add_tile(chip, tw2.tw2_ep_cap(&sc, 3))
		for i in 0 ..< 4 {
			pkt := make_pkt(i64(i * 7 + 1), i64(i))
			_ = chip.tiles[a].on_recv(chip.tiles[a].user, &pkt)
		}
		_ = tw.tw_spider(chip, {a, q, h, p}, .AXON_CRC, 1)
		_ = tw2.tw2_compile(chip)
		rc := tw.tw_run(chip, 16)
		emit_chip_row(&b, "SPIDER_CELL_4", rc, chip.drc, "4-tile full mesh", &first)
		root = tw.tw_hash_chain(root, 4, u64(rc.delivered), rc.origin_root)
	}

	// 4. FANO_NEURO_7 (7 heterogeneous functional organs over PG(2,2)!)
	{
		sw: tw2.Tw2_Walsh_Ep; sq: tw2.Tw2_Qst_Ep; sh: tw2.Tw2_Holo_Ep; sc: tw2.Tw2_Cap_Ep
		sht: tw2.Tw2_Holotsugi_Ep; sp: tw2.Tw2_Palindromia_Ep; st: tw2.Tw2_Tubulina_Ep
		tw.tw_init(chip, "FANO_NEURO_7")
		n0, _ := tw.tw_add_tile(chip, tw2.tw2_ep_walsh(&sw, 0))
		n1, _ := tw.tw_add_tile(chip, tw2.tw2_ep_qst(&sq, 1))
		n2, _ := tw.tw_add_tile(chip, tw2.tw2_ep_holo(&sh, 2))
		n3, _ := tw.tw_add_tile(chip, tw2.tw2_ep_cap(&sc, 3))
		n4, _ := tw.tw_add_tile(chip, tw2.tw2_ep_holotsugi(&sht, 4))
		n5, _ := tw.tw_add_tile(chip, tw2.tw2_ep_palindromia(&sp, 5))
		n6, _ := tw.tw_add_tile(chip, tw2.tw2_ep_tubulina(&st, 6))
		for i in 0 ..< 4 {
			pkt := make_pkt(i64(i * 5 + 2), i64(i))
			_ = chip.tiles[n0].on_recv(chip.tiles[n0].user, &pkt)
		}
		_ = tw.tw_fano(chip, {n0, n1, n2, n3, n4, n5, n6}, .AXON_CRC, 1)
		_ = tw2.tw2_compile(chip)
		rc := tw.tw_run(chip, 16)
		emit_chip_row(&b, "FANO_NEURO_7", rc, chip.drc, "PG(2,2) 7-organ tissue", &first)
		root = tw.tw_hash_chain(root, 5, u64(rc.delivered), rc.origin_root)
	}

	// ---- Standalone Parity, Causal Sensitivity, Control Honesty, and Measurement Boundary Checks ----
	out: [2]tw.Axon_Packet_64

	// CAP parity
	sc_p: tw2.Tw2_Cap_Ep; ep_cap := tw2.tw2_ep_cap(&sc_p, 0); st_cap: cap.Cap_Model
	for i in 0 ..< 8 {
		pkt := make_pkt(i64((i + 1) * 7), i64(i & 3) | (i64((i >> 2) & 3) << 4))
		_ = ep_cap.on_recv(ep_cap.user, &pkt)
		cap.cap_observe_online(&st_cap, i & 3, (i >> 2) & 3, i32((i + 1) * 7), true)
	}
	_ = ep_cap.on_tick(ep_cap.user, 1, out[:])
	cap_parity := out[0].payload[0] == i64(cap.cap_pred(&st_cap, int(sc_p.query_a), int(sc_p.query_b)))

	// WALSH parity
	sw_p: tw2.Tw2_Walsh_Ep; ep_wv := tw2.tw2_ep_walsh(&sw_p, 1); raw_w: [16]i64
	for i in 0 ..< 16 {
		v := i64(i * 3 - 11); raw_w[i] = v
		pkt := make_pkt(v, i64(i)); _ = ep_wv.on_recv(ep_wv.user, &pkt)
	}
	wv.fwht_column(raw_w[:])
	_ = ep_wv.on_tick(ep_wv.user, 0, out[:])
	walsh_parity := out[0].payload[0] == raw_w[0] && out[0].payload[0] != sw_p.samples[15]

	// HOLO parity
	sh_p: tw2.Tw2_Holo_Ep; ep_hl := tw2.tw2_ep_holo(&sh_p, 2)
	p_hl := make_pkt(13, 5, 2); _ = ep_hl.on_recv(ep_hl.user, &p_hl)
	_ = ep_hl.on_tick(ep_hl.user, 1, out[:])
	holo_parity := out[0].belnap == tw.TW_BELNAP_TRUE && out[0].payload[0] == 13
	_ = hl.HOLO_DIM

	// QST parity + non-passthrough
	sq_p: tw2.Tw2_Qst_Ep; ep_q := tw2.tw2_ep_qst(&sq_p, 3); st_q := q3.Tracker{mode = .ONE_HOT}; st_qc: q3.Chain
	q_stream := [7]i64{6, 6, 6, 6, 6, 6, 1}
	st_qrc: q3.Receipt_64
	for sym in q_stream {
		pkt := make_pkt(sym, 0); _ = ep_q.on_recv(ep_q.user, &pkt)
		st_qrc = q3.step(&st_q, &st_qc, u64(sym))
	}
	_ = ep_q.on_tick(ep_q.user, 1, out[:])
	qst_parity := out[0].payload[0] == i64(st_qrc.answer) && out[0].payload[0] == 6 && out[0].payload[0] != 1

	// HOLOTSUGI unknown/heal/contested
	sht_p: tw2.Tw2_Holotsugi_Ep; ep_ht := tw2.tw2_ep_holotsugi(&sht_p, 4)
	_ = ep_ht.on_tick(ep_ht.user, 0, out[:])
	ht_unk := out[0].belnap == tw.TW_BELNAP_UNKNOWN
	p_ht := make_pkt(0xA7, 0); _ = ep_ht.on_recv(ep_ht.user, &p_ht)
	sht_p.eight[0] ~= ht.Sheet(u64(1) << 9)
	_ = ep_ht.on_tick(ep_ht.user, 0, out[:])
	ht_heal := out[0].belnap == tw.TW_BELNAP_TRUE && out[0].payload[0] == 0xA7
	sht_p.eight[0] ~= ht.Sheet(0x00FF_0F0F_55AA_3301)
	_ = ep_ht.on_tick(ep_ht.user, 0, out[:])
	ht_fail := out[0].belnap == tw.TW_BELNAP_CONTESTED
	holotsugi_honest := ht_unk && ht_heal && ht_fail

	// PALINDROMIA exact rewind
	sp_p: tw2.Tw2_Palindromia_Ep; ep_pal := tw2.tw2_ep_palindromia(&sp_p, 5)
	p_p0 := make_pkt(0x55AA_1234, 0); _ = ep_pal.on_recv(ep_pal.user, &p_p0)
	sav_p := sp_p.planes
	p_p1 := make_pkt(0, 0); _ = ep_pal.on_recv(ep_pal.user, &p_p1)
	pal_rewind := ep_pal.on_ctl(ep_pal.user, .RETRACT, 1) && sp_p.planes == sav_p
	_ = pal.planes_digest(sav_p)

	// PHYSIS + TUBULINA phase validation & boundary
	sphy_p: tw2.Tw2_Physis_Ep; ep_phy := tw2.tw2_ep_physis(&sphy_p, 6, 0)
	_ = ep_phy.on_tick(ep_phy.user, 1, out[:])
	v0, _, _, ok_p0 := tw2.tw2_unpack_phase(&out[0])
	u0, _ := phy.oct_norm_sq(v0[0])
	st_u0, _, _, _, _ := phy.mz_run_octant(false, 0)
	physis_parity := ok_p0 && u0 == st_u0
	stub_p: tw2.Tw2_Tubulina_Ep; ep_tub := tw2.tw2_ep_tubulina(&stub_p, 7)
	bogus_q := make_pkt(111, 222, 0, tw.TW_BELNAP_TRUE, .QUANT_PHASE, tw2.TW2_PF_QUANT_PHASE)
	tub_refuse_bad_q := ep_tub.on_recv(ep_tub.user, &bogus_q) == .REFUSED_QUANT_DOMAIN

	// Control honesty (unsupported .CREDIT returns false on all 8)
	ctl_honest := !ep_cap.on_ctl(ep_cap.user, .CREDIT, 1) && !ep_wv.on_ctl(ep_wv.user, .CREDIT, 1) &&
		!ep_hl.on_ctl(ep_hl.user, .CREDIT, 1) && !ep_q.on_ctl(ep_q.user, .CREDIT, 1) &&
		!ep_ht.on_ctl(ep_ht.user, .CREDIT, 1) && !ep_pal.on_ctl(ep_pal.user, .CREDIT, 1) &&
		!ep_tub.on_ctl(ep_tub.user, .CREDIT, 1) && !ep_phy.on_ctl(ep_phy.user, .CREDIT, 1)

	// Negative DRC checks (4)
	tw.tw_init(chip, "NEG_UNMEASURED_LEAK")
	na, _ := tw.tw_add_tile(chip, tw2.tw2_ep_physis(&sphy_p, 0, 0))
	nb, _ := tw.tw_add_tile(chip, tw2.tw2_ep_cap(&sc_p, 1))
	_ = tw.tw_wire(chip, na, nb, .AXON_CRC, 1, 1)
	drc_unmeasured_rej := !tw2.tw2_compile(chip)

	tw.tw_init(chip, "NEG_QST_QUANT")
	na, _ = tw.tw_add_tile(chip, tw2.tw2_ep_physis(&sphy_p, 0, 0))
	nb, _ = tw.tw_add_tile(chip, tw2.tw2_ep_qst(&sq_p, 1))
	_ = tw.tw_wire(chip, na, nb, .QUANT_PHASE, 1, 1)
	drc_qst_rej := !tw2.tw2_compile(chip)

	tw.tw_init(chip, "NEG_HT_QUANT")
	na, _ = tw.tw_add_tile(chip, tw2.tw2_ep_physis(&sphy_p, 0, 0))
	nb, _ = tw.tw_add_tile(chip, tw2.tw2_ep_holotsugi(&sht_p, 1))
	_ = tw.tw_wire(chip, na, nb, .QUANT_PHASE, 1, 1)
	drc_ht_rej := !tw2.tw2_compile(chip)

	tw.tw_init(chip, "NEG_ZERO_LOOP")
	na, _ = tw.tw_add_tile(chip, tw2.tw2_ep_walsh(&sw_p, 0))
	nb, _ = tw.tw_add_tile(chip, tw2.tw2_ep_cap(&sc_p, 1))
	_ = tw.tw_wire(chip, na, nb, .AXON_CRC, 1, 0)
	_ = tw.tw_wire(chip, nb, na, .AXON_CRC, 1, 0)
	drc_loop_rej := !tw2.tw2_compile(chip)

	causal_quant_to_cap := (tl0 != tl4) && (cp0 != cp4)

	// Functional port DRC & Ablation verification
	tw.tw_init(chip, "NEG_PORT_FACTOR")
	na, _ = tw.tw_add_tile(chip, tw2.tw2_ep_cap(&sc_p, 0, .FACTOR_LAW))
	nb, _ = tw.tw_add_tile(chip, tw2.tw2_ep_walsh(&sw_p, 1))
	_ = tw.tw_wire(chip, na, nb, .AXON_CRC, 1, 1)
	drc_port_factor_rej := !tw2.tw2_compile(chip)

	p0_a: tw2.Tw2_Physis_Ep; t1_a: tw2.Tw2_Tubulina_Ep; h2_a: tw2.Tw2_Holotsugi_Ep; c3_a: tw2.Tw2_Cap_Ep
	tw.tw_init(chip, "ANAT_DEMO")
	a0, _ := tw.tw_add_tile(chip, tw2.tw2_ep_physis(&p0_a, 0, 0))
	a1, _ := tw.tw_add_tile(chip, tw2.tw2_ep_tubulina(&t1_a, 1))
	a2, _ := tw.tw_add_tile(chip, tw2.tw2_ep_holotsugi(&h2_a, 2))
	a3, _ := tw.tw_add_tile(chip, tw2.tw2_ep_cap(&c3_a, 3))
	_ = tw.tw_wire(chip, a0, a1, .QUANT_PHASE, 1, 1)
	_ = tw.tw_wire(chip, a1, a2, .TUBULINA_REWIND, 1, 1)
	_ = tw.tw_wire(chip, a2, a3, .AXON_CRC, 1, 0)
	anat := tw2.tw2_capture_anatomy(chip)
	eps_a := [4]tw.Axon_Endpoint{tw2.tw2_ep_physis(&p0_a, 0, 0), tw2.tw2_ep_tubulina(&t1_a, 1), tw2.tw2_ep_holotsugi(&h2_a, 2), tw2.tw2_ep_cap(&c3_a, 3)}
	inst_ok := tw2.tw2_instantiate(chip, &anat, eps_a[:])
	_ = tw2.tw2_freeze_plasticity(chip, 3, true)
	_ = tw.tw_run(chip, 12)
	ablate_freeze_ok := inst_ok && c3_a.head.recv_count > 0 && !c3_a.has_obs
	eps_a = {tw2.tw2_ep_physis(&p0_a, 0, 0), tw2.tw2_ep_tubulina(&t1_a, 1), tw2.tw2_ep_holotsugi(&h2_a, 2), tw2.tw2_ep_cap(&c3_a, 3)}
	_ = tw2.tw2_instantiate(chip, &anat, eps_a[:])
	sev_ok, sev_drc := tw2.tw2_sever(chip, 1, 2)
	_ = tw.tw_run(chip, 12)
	ablate_sever_ok := sev_ok && sev_drc && h2_a.head.recv_count == 0
	eps_a = {tw2.tw2_ep_physis(&p0_a, 0, 0), tw2.tw2_ep_tubulina(&t1_a, 1), tw2.tw2_ep_holotsugi(&h2_a, 2), tw2.tw2_ep_cap(&c3_a, 3)}
	_ = tw2.tw2_instantiate(chip, &anat, eps_a[:])
	_ = tw2.tw2_ablate_organ(chip, 1)
	rc_ab := tw.tw_run(chip, 12)
	ablate_organ_ok := rc_ab.dropped_dormant > 0

	fmt.sbprint(&b, "\n  ],\n  \"endpoint_bytes\": {")
	fmt.sbprintf(&b, "\"monolithic_a001\":%d,\"tilechip_bytes\":%d,\"anatomy_bytes\":%d,\"cap\":%d,\"walsh\":%d,\"holo\":%d,\"qst\":%d,\"holotsugi\":%d,\"palindromia\":%d,\"tubulina\":%d,\"physis\":%d",
		size_of(tw.Tw_Adapter_State), size_of(tw.TileChip), size_of(tw2.Tw2_Anatomy), size_of(tw2.Tw2_Cap_Ep), size_of(tw2.Tw2_Walsh_Ep), size_of(tw2.Tw2_Holo_Ep),
		size_of(tw2.Tw2_Qst_Ep), size_of(tw2.Tw2_Holotsugi_Ep), size_of(tw2.Tw2_Palindromia_Ep), size_of(tw2.Tw2_Tubulina_Ep), size_of(tw2.Tw2_Physis_Ep))
	fmt.sbprint(&b, "},\n  \"checks\": {")
	fmt.sbprintf(&b, "\"cap_parity\":%v,\"walsh_parity\":%v,\"holo_parity\":%v,\"qst_parity\":%v,\"holotsugi_honest\":%v,\"pal_rewind\":%v,\"physis_parity\":%v,\"tub_refuse_bad_q\":%v,\"ctl_honest\":%v,\"causal_quant_to_cap\":%v,\"drc_unmeasured_rej\":%v,\"drc_qst_rej\":%v,\"drc_ht_rej\":%v,\"drc_loop_rej\":%v,\"drc_port_factor_rej\":%v,\"ablate_freeze_ok\":%v,\"ablate_sever_ok\":%v,\"ablate_organ_ok\":%v",
		cap_parity, walsh_parity, holo_parity, qst_parity, holotsugi_honest, pal_rewind, physis_parity, tub_refuse_bad_q, ctl_honest, causal_quant_to_cap, drc_unmeasured_rej, drc_qst_rej, drc_ht_rej, drc_loop_rej, drc_port_factor_rej, ablate_freeze_ok, ablate_sever_ok, ablate_organ_ok)
	fmt.sbprint(&b, "},\n")
	fmt.sbprint(&b, "  \"causal_probe\": {")
	fmt.sbprintf(&b, "\"r0_tip_len\":%d,\"r4_tip_len\":%d,\"r0_cap_pred\":%d,\"r4_cap_pred\":%d", tl0, tl4, cp0, cp4)
	fmt.sbprint(&b, "},\n")
	fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\"\n}\n", root)

	fmt.printf("\nBYTES mono_a001=%d chip=%d anatomy=%d | cap=%d walsh=%d holo=%d qst=%d ht=%d pal=%d tub=%d phy=%d\n",
		size_of(tw.Tw_Adapter_State), size_of(tw.TileChip), size_of(tw2.Tw2_Anatomy), size_of(tw2.Tw2_Cap_Ep), size_of(tw2.Tw2_Walsh_Ep), size_of(tw2.Tw2_Holo_Ep),
		size_of(tw2.Tw2_Qst_Ep), size_of(tw2.Tw2_Holotsugi_Ep), size_of(tw2.Tw2_Palindromia_Ep), size_of(tw2.Tw2_Tubulina_Ep), size_of(tw2.Tw2_Physis_Ep))
	fmt.printf("CAUSAL_PROBE r0(tip=%d,cap=%d) vs r4(tip=%d,cap=%d) -> causal=%v | PORT_DRC=%v | ABLATIONS(frz=%v sev=%v org=%v)\n",
		tl0, cp0, tl4, cp4, causal_quant_to_cap, drc_port_factor_rej, ablate_freeze_ok, ablate_sever_ok, ablate_organ_ok)
	fmt.printf("FINAL_RECEIPT_ROOT=0x%016x\n", root)

	if len(out_path) > 0 {
		if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
			fmt.eprintf("write failed: %v\n", err); os.exit(1)
		}
	}
}
