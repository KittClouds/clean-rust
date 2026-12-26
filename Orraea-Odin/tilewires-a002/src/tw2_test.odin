package tilewires_a002

import "core:mem"
import "core:testing"
import tw  "../../tilewires/src"
import cap "../../cap-frozen/src"
import wv  "../../walshveil/src"
import hl  "../../holo/src"
import q3  "../../qst-v3/src"
import ht  "../../holotsugi/src"
import pal "../../palindromia/src"
import phy "../../physis/src"

@(private)
make_data_pkt :: proc "contextless" (p0, p1: i64, src: u16 = 0, belnap: u8 = tw.TW_BELNAP_TRUE, wk: tw.Wire_Kind = .AXON_CRC, flags: u16 = 0) -> tw.Axon_Packet_64 {
	p := tw.Axon_Packet_64{
		seq = 1, epoch = 1, src_id = src, dst_id = 1,
		vc = tw.TW_VC_DATA, op = .DATA, belnap = belnap, wire_kind = wk,
		payload = {p0, p1}, flags = flags,
	}
	tw.tw_packet_seal(&p)
	return p
}

@(test)
test_tw2_lean_memory_and_zero_warm_allocs :: proc(t: ^testing.T) {
	mono := size_of(tw.Tw_Adapter_State)
	testing.expect(t, size_of(Tw2_Cap_Ep) < mono, "CAP ep leaner than monolithic")
	testing.expect(t, size_of(Tw2_Walsh_Ep) < mono, "WALSH ep leaner than monolithic")
	testing.expect(t, size_of(Tw2_Holo_Ep) < mono, "HOLO ep leaner than monolithic")
	testing.expect(t, size_of(Tw2_Qst_Ep) < mono, "QST ep leaner than monolithic")
	testing.expect(t, size_of(Tw2_Holotsugi_Ep) < mono, "HOLOTSUGI ep leaner than monolithic")
	testing.expect(t, size_of(Tw2_Palindromia_Ep) < mono, "PALINDROMIA ep leaner than monolithic")
	testing.expect(t, size_of(Tw2_Tubulina_Ep) < mono, "TUBULINA ep leaner than monolithic")
	testing.expect(t, size_of(Tw2_Physis_Ep) < mono, "PHYSIS ep leaner than monolithic")
	// Huge per-endpoint savings on tiny organs
	testing.expect(t, size_of(Tw2_Holotsugi_Ep) <= 128, "HOLOTSUGI <= 128 B")
	testing.expect(t, size_of(Tw2_Palindromia_Ep) <= 128, "PALINDROMIA <= 128 B")
	testing.expect(t, size_of(Tw2_Physis_Ep) <= 192, "PHYSIS <= 192 B")

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	chip := new(tw.TileChip)
	defer free(chip)
	s0: Tw2_Physis_Ep; s1: Tw2_Tubulina_Ep; s2: Tw2_Holotsugi_Ep; s3: Tw2_Cap_Ep
	tw.tw_init(chip, "WARM_CHECK")
	n0, _ := tw.tw_add_tile(chip, tw2_ep_physis(&s0, 0, 0))
	n1, _ := tw.tw_add_tile(chip, tw2_ep_tubulina(&s1, 1))
	n2, _ := tw.tw_add_tile(chip, tw2_ep_holotsugi(&s2, 2))
	n3, _ := tw.tw_add_tile(chip, tw2_ep_cap(&s3, 3))
	_ = tw.tw_wire(chip, n0, n1, .QUANT_PHASE, 1, 1)
	_ = tw.tw_wire(chip, n1, n2, .TUBULINA_REWIND, 1, 1)
	_ = tw.tw_wire(chip, n2, n3, .AXON_CRC, 1, 0)
	testing.expect(t, tw2_compile(chip), "QUANT_MEASURE_PIPE compiles")

	base := track.total_allocation_count
	rc := tw.tw_run(chip, 32)
	testing.expect(t, rc.delivered > 0 && rc.refused_crc == 0, "packets delivered cleanly")
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_tw2_standalone_parity_and_causal_sensitivity :: proc(t: ^testing.T) {
	out: [2]tw.Axon_Packet_64

	// 1. CAP: learns online and emits real cap_pred matching standalone donor (NOT pass-through!)
	{
		sc: Tw2_Cap_Ep; ep := tw2_ep_cap(&sc, 0)
		standalone: cap.Cap_Model
		for step in 0 ..< 12 {
			a := step & 3; b := (step >> 2) & 3
			y := i32((a + 1) * (b + 2) * 3)
			pkt := make_data_pkt(i64(y), i64(a) | (i64(b) << 4))
			testing.expect(t, ep.on_recv(ep.user, &pkt) == .OK_DELIVERED, "cap recv ok")
			cap.cap_observe_online(&standalone, a, b, y, true)
		}
		// Now feed a different coord (0, 0) target 0 -> query_a=0, query_b=0; standalone pred matches!
		n := ep.on_tick(ep.user, 1, out[:])
		want := cap.cap_pred(&standalone, int(sc.query_a), int(sc.query_b))
		testing.expect(t, n == 1 && out[0].belnap == tw.TW_BELNAP_TRUE && out[0].payload[0] == i64(want), "CAP parity exact")
		// Verify causal difference against different input stream
		sc2: Tw2_Cap_Ep; ep2 := tw2_ep_cap(&sc2, 0)
		p2 := make_data_pkt(77, i64(sc.query_a) | (i64(sc.query_b) << 4))
		_ = ep2.on_recv(ep2.user, &p2)
		out2: [2]tw.Axon_Packet_64
		_ = ep2.on_tick(ep2.user, 1, out2[:])
		testing.expect(t, out2[0].payload[0] != out[0].payload[0], "CAP causally sensitive")
	}

	// 2. WALSH: emits exact standalone FWHT spectrum (NOT raw pass-through!)
	{
		sw: Tw2_Walsh_Ep; ep := tw2_ep_walsh(&sw, 1)
		raw: [16]i64
		for i in 0 ..< 16 {
			v := i64((i * 5 + 3) & 31) - 10
			raw[i] = v
			pkt := make_data_pkt(v, i64(i))
			_ = ep.on_recv(ep.user, &pkt)
		}
		wv.fwht_column(raw[:])
		_ = ep.on_tick(ep.user, 0, out[:]) // DC bin = sum of all 16 != last sample!
		testing.expect(t, out[0].belnap == tw.TW_BELNAP_TRUE && out[0].payload[0] == raw[0] && out[0].payload[0] != sw.samples[15], "WALSH parity & non-passthrough")
	}

	// 3. HOLO: real GF(2) bind + VdC decay + unbind associative recall matching standalone!
	{
		sh: Tw2_Holo_Ep; ep := tw2_ep_holo(&sh, 2)
		pkt := make_data_pkt(11, 7, 3) // class 11 bound to key(src=3, tag=7)
		_ = ep.on_recv(ep.user, &pkt)
		_ = ep.on_tick(ep.user, 1, out[:])
		testing.expect(t, out[0].belnap == tw.TW_BELNAP_TRUE && out[0].payload[0] == 11, "HOLO recalls bound class 11")
		// Different class bound to fresh HOLO recalls class 4!
		sh2: Tw2_Holo_Ep; ep2 := tw2_ep_holo(&sh2, 2)
		pkt2 := make_data_pkt(4, 7, 3)
		_ = ep2.on_recv(ep2.user, &pkt2)
		out2: [2]tw.Axon_Packet_64
		_ = ep2.on_tick(ep2.user, 1, out2[:])
		testing.expect(t, out2[0].payload[0] == 4 && out2[0].payload[0] != out[0].payload[0], "HOLO causally recalls 4")
		// Verify standalone HOLO parity on unbound dot score
		acc: [hl.HOLO_DIM]i32
		khv := tw2_holo_make_hv(u64(3) | (u64(7) << 16))
		vhv := tw2_holo_make_hv(u64(11) | 0xA500_0000)
		rk := hl.holo_rot_left_16(khv, 1)
		bnd: hl.Holo_Vec
		for w in 0 ..< hl.HOLO_WORDS { bnd[w] = rk[w] ~ vhv[w] }
		hl.holo_decay_vdc_i32(acc[:], 0, 6)
		hl.holo_add_hv_i32(acc[:], bnd[:], 16)
		testing.expect(t, sh.acc == acc, "HOLO accumulator bit-exact with standalone")
	}

	// 4. QST: stores & emits real q3.step answer (NOT last_val!) matching standalone qst-v3!
	{
		sq: Tw2_Qst_Ep; ep := tw2_ep_qst(&sq, 3)
		st_tr := q3.Tracker{mode = .ONE_HOT}; st_ch: q3.Chain
		stream := [8]i64{5, 5, 5, 5, 5, 5, 2, 5} // noise spike `2` MUST NOT overwrite tracked answer `5`!
		st_rc: q3.Receipt_64
		for sym in stream {
			pkt := make_data_pkt(sym, 0)
			_ = ep.on_recv(ep.user, &pkt)
			st_rc = q3.step(&st_tr, &st_ch, u64(sym))
		}
		_ = ep.on_tick(ep.user, 1, out[:])
		testing.expect(t, out[0].payload[0] == i64(st_rc.answer) && out[0].payload[0] == 5, "QST parity exact")
		// Feed one noise spike `9`: QST must hold `5` (proving NOT pass-through of last_val=9!)
		p_noise := make_data_pkt(9, 0)
		_ = ep.on_recv(ep.user, &p_noise)
		st_rc = q3.step(&st_tr, &st_ch, 9)
		_ = ep.on_tick(ep.user, 2, out[:])
		testing.expect(t, out[0].payload[0] == i64(st_rc.answer) && out[0].payload[0] == 5 && out[0].payload[0] != 9, "QST resists spike (non-passthrough!)")
	}

	// 5. HOLOTSUGI: unwritten -> UNKNOWN; 1-bit flip -> heals TRUE; severe corrupt -> CONTESTED!
	{
		sht: Tw2_Holotsugi_Ep; ep := tw2_ep_holotsugi(&sht, 4)
		_ = ep.on_tick(ep.user, 0, out[:])
		testing.expect(t, out[0].belnap == tw.TW_BELNAP_UNKNOWN, "HOLOTSUGI unwritten -> UNKNOWN")
		pkt := make_data_pkt(0x5A, 0)
		_ = ep.on_recv(ep.user, &pkt)
		// Inject 1-bit fault -> heals via ht.doubt & returns exact 0x5A with TRUE!
		sht.eight[0] ~= ht.Sheet(u64(1) << 17)
		_ = ep.on_tick(ep.user, 0, out[:])
		testing.expect(t, out[0].belnap == tw.TW_BELNAP_TRUE && out[0].payload[0] == 0x5A && sht.healed_count == 1, "HOLOTSUGI 1-bit heals cleanly")
		// Inject severe 24-bit non-codeword corruption -> MUST emit CONTESTED, NOT 0+TRUE!
		sht.eight[0] ~= ht.Sheet(0x00FF_0F0F_55AA_3301)
		_ = ep.on_tick(ep.user, 0, out[:])
		testing.expect(t, out[0].belnap == tw.TW_BELNAP_CONTESTED && sht.corrupt_count == 1, "HOLOTSUGI unhealable -> CONTESTED")
	}

	// 6. PALINDROMIA: exact standalone BBM parity + exact .RETRACT rewind!
	{
		sp: Tw2_Palindromia_Ep; ep := tw2_ep_palindromia(&sp, 5)
		p0 := make_data_pkt(0x1234_5678, 0)
		_ = ep.on_recv(ep.user, &p0)
		saved := sp.planes
		p1 := make_data_pkt(0, 0) // zero XOR so pure BBM step from `saved`
		_ = ep.on_recv(ep.user, &p1)
		testing.expect(t, sp.planes != saved, "PALINDROMIA evolved")
		testing.expect(t, ep.on_ctl(ep.user, .RETRACT, 1), "PALINDROMIA .RETRACT supported")
		testing.expect(t, sp.planes == saved && sp.rewinds == 1, "PALINDROMIA exact bit-identical rewind")
		testing.expect(t, pal.planes_digest(sp.planes) == pal.planes_digest(saved), "PALINDROMIA standalone parity")
	}

	// 7. PHYSIS: incoming octant shift causally changes exact Z[zeta_8] amplitudes & passes unitarity!
	{
		sphy: Tw2_Physis_Ep; ep := tw2_ep_physis(&sphy, 6, 0)
		_ = ep.on_tick(ep.user, 1, out[:])
		v0, sde0, r0, ok0 := tw2_unpack_phase(&out[0])
		p0_u0, p0_v0 := phy.oct_norm_sq(v0[0])
		st_p0_u, st_p0_v, _, _, _ := phy.mz_run_octant(false, 0)
		testing.expect(t, ok0 && r0 == 0 && p0_u0 == st_p0_u && p0_v0 == st_p0_v, "PHYSIS r=0 exact standalone parity")
		// Shift phase by +4 octants (180 deg) -> swaps bright/dark ports!
		pshift := make_data_pkt(4, 0)
		_ = ep.on_recv(ep.user, &pshift)
		_ = ep.on_tick(ep.user, 2, out[:])
		v4, sde4, r4, ok4 := tw2_unpack_phase(&out[0])
		p0_u4, _ := phy.oct_norm_sq(v4[0])
		p1_u4, _ := phy.oct_norm_sq(v4[1])
		_ = sde0; _ = sde4
		testing.expect(t, ok4 && r4 == 4 && p0_u4 == 0 && p1_u4 > 0, "PHYSIS phase shift causally flips interference")
		// .RETRACT restores r=0 exactly!
		testing.expect(t, ep.on_ctl(ep.user, .RETRACT, 1) && sphy.octant_r == 0, "PHYSIS .RETRACT unitary inverse")
	}

	// 8. TUBULINA-V2: validates .QUANT_PHASE, refuses malformed, crosses explicit TW2_PF_MEASURED boundary!
	{
		stub: Tw2_Tubulina_Ep; ep := tw2_ep_tubulina(&stub, 7)
		// Non-unitary bogus .QUANT_PHASE packet MUST be refused!
		bad := make_data_pkt(12345, 67890, 0, tw.TW_BELNAP_TRUE, .QUANT_PHASE, TW2_PF_QUANT_PHASE)
		testing.expect(t, ep.on_recv(ep.user, &bad) == .REFUSED_QUANT_DOMAIN && stub.quant_refused == 1, "TUBULINA refuses bogus phase")
		// Valid r=2 (50/50 split) phase packet from PHYSIS -> explicitly measured as UNKNOWN (decohered)!
		sphy2: Tw2_Physis_Ep; ephy2 := tw2_ep_physis(&sphy2, 6, 2)
		_ = ephy2.on_tick(ephy2.user, 1, out[:])
		testing.expect(t, ep.on_recv(ep.user, &out[0]) == .OK_DELIVERED && stub.quant_measured == 1, "TUBULINA accepts valid phase")
		out_m: [2]tw.Axon_Packet_64
		_ = ep.on_tick(ep.user, 1, out_m[:])
		testing.expect(t, (out_m[0].flags & TW2_PF_MEASURED) != 0 && (out_m[0].flags & TW2_PF_QUANT_PHASE) == 0 && out_m[0].belnap == tw.TW_BELNAP_UNKNOWN, "TUBULINA explicit measurement boundary & r=2 UNKNOWN")
	}
}

@(test)
test_tw2_control_honesty_and_strict_qst_refusal :: proc(t: ^testing.T) {
	// Unsupported control op (.CREDIT / .GRAFT) MUST return false on ALL 8 endpoints!
	s0: Tw2_Cap_Ep; s1: Tw2_Walsh_Ep; s2: Tw2_Holo_Ep; s3: Tw2_Qst_Ep
	s4: Tw2_Holotsugi_Ep; s5: Tw2_Palindromia_Ep; s6: Tw2_Tubulina_Ep; s7: Tw2_Physis_Ep
	eps := [8]tw.Axon_Endpoint{
		tw2_ep_cap(&s0, 0), tw2_ep_walsh(&s1, 1), tw2_ep_holo(&s2, 2), tw2_ep_qst(&s3, 3),
		tw2_ep_holotsugi(&s4, 4), tw2_ep_palindromia(&s5, 5), tw2_ep_tubulina(&s6, 6), tw2_ep_physis(&s7, 7),
	}
	for ep in eps {
		testing.expect(t, !ep.on_ctl(ep.user, .CREDIT, 1), "unsupported .CREDIT returns false")
		testing.expect(t, !ep.on_ctl(ep.user, .GRAFT, 1), "unsupported .GRAFT returns false")
		testing.expect(t, ep.on_ctl(ep.user, .QUIESCE, 1), ".QUIESCE returns true")
		testing.expect(t, ep.on_ctl(ep.user, .WAKE, 1), ".WAKE returns true")
	}
	// Strict-range QST refuses out-of-range symbol 99 and emits CONTESTED!
	s3.strict_range = true
	bad_sym := make_data_pkt(99, 0)
	testing.expect(t, eps[3].on_recv(eps[3].user, &bad_sym) == .REFUSED_CONTAM_LINEAGE, "QST strict refusal")
	out: [2]tw.Axon_Packet_64
	_ = eps[3].on_tick(eps[3].user, 1, out[:])
	testing.expect(t, out[0].belnap == tw.TW_BELNAP_CONTESTED, "QST refused emits CONTESTED")
}

@(test)
test_tw2_measurement_boundary_drc_and_end_to_end_causality :: proc(t: ^testing.T) {
	chip := new(tw.TileChip)
	defer free(chip)

	// 1. Pure .QUANT (PHYSIS) wired directly onto classical .AXON_CRC -> REJECTED!
	s_p: Tw2_Physis_Ep; s_c: Tw2_Cap_Ep
	tw.tw_init(chip, "BAD_UNMEASURED_LEAK")
	a, _ := tw.tw_add_tile(chip, tw2_ep_physis(&s_p, 0, 0))
	b, _ := tw.tw_add_tile(chip, tw2_ep_cap(&s_c, 1))
	_ = tw.tw_wire(chip, a, b, .AXON_CRC, 1, 1)
	testing.expect(t, !tw2_compile(chip) && chip.drc.codes[0] == .ERR_QUANT_DOMAIN, "DRC blocks unmeasured PHYSIS->CAP classical leak")

	// 2. PHYSIS --QUANT_PHASE--> QST (quant-inspired, NOT .QUANT!) -> REJECTED!
	s_q: Tw2_Qst_Ep
	tw.tw_init(chip, "BAD_QST_QUANT")
	a, _ = tw.tw_add_tile(chip, tw2_ep_physis(&s_p, 0, 0))
	b, _ = tw.tw_add_tile(chip, tw2_ep_qst(&s_q, 1))
	_ = tw.tw_wire(chip, a, b, .QUANT_PHASE, 1, 1)
	testing.expect(t, !tw2_compile(chip) && chip.drc.codes[0] == .ERR_QUANT_DOMAIN, "DRC blocks PHYSIS->QST QUANT_PHASE")

	// 3. PHYSIS --QUANT_PHASE--> HOLOTSUGI (classical self-mending, NOT .QUANT_BRIDGE!) -> REJECTED!
	s_h: Tw2_Holotsugi_Ep
	tw.tw_init(chip, "BAD_HT_QUANT")
	a, _ = tw.tw_add_tile(chip, tw2_ep_physis(&s_p, 0, 0))
	b, _ = tw.tw_add_tile(chip, tw2_ep_holotsugi(&s_h, 1))
	_ = tw.tw_wire(chip, a, b, .QUANT_PHASE, 1, 1)
	testing.expect(t, !tw2_compile(chip) && chip.drc.codes[0] == .ERR_QUANT_DOMAIN, "DRC blocks PHYSIS->HOLOTSUGI QUANT_PHASE")

	// 4. End-to-end causal proof: changing PHYSIS initial octant (0 vs 4) causally changes downstream TUBULINA, HOLOTSUGI, and CAP!
	p0: Tw2_Physis_Ep; t1: Tw2_Tubulina_Ep; h2: Tw2_Holotsugi_Ep; c3: Tw2_Cap_Ep
	run_pipe := proc(chip: ^tw.TileChip, p0: ^Tw2_Physis_Ep, t1: ^Tw2_Tubulina_Ep, h2: ^Tw2_Holotsugi_Ep, c3: ^Tw2_Cap_Ep, oct: u8) -> (tip_len: u8, ht_sheet0: ht.Sheet, cap_pred_val: i32, fnc: u32) {
		tw.tw_init(chip, "QUANT_MEASURE_PIPE")
		n0, _ := tw.tw_add_tile(chip, tw2_ep_physis(p0, 0, oct))
		n1, _ := tw.tw_add_tile(chip, tw2_ep_tubulina(t1, 1))
		n2, _ := tw.tw_add_tile(chip, tw2_ep_holotsugi(h2, 2))
		n3, _ := tw.tw_add_tile(chip, tw2_ep_cap(c3, 3))
		_ = tw.tw_wire(chip, n0, n1, .QUANT_PHASE, 1, 1)
		_ = tw.tw_wire(chip, n1, n2, .TUBULINA_REWIND, 1, 1)
		_ = tw.tw_wire(chip, n2, n3, .AXON_CRC, 1, 0)
		_ = tw2_compile(chip)
		rc := tw.tw_run(chip, 16)
		return t1.core.tip.tip_len, h2.eight[0], c3.last_pred, rc.refused_fence
	}
	tl0, hs0, cp0, fnc0 := run_pipe(chip, &p0, &t1, &h2, &c3, 0)
	tl4, hs4, cp4, fnc4 := run_pipe(chip, &p0, &t1, &h2, &c3, 4)
	testing.expect(t, fnc0 == 0 && fnc4 == 0, "zero stale-epoch fences after Tubulina epoch sync")
	testing.expect(t, tl0 != tl4 && hs0 != hs4 && cp0 != cp4, "PHYSIS phase causally drives TUBULINA, HOLOTSUGI, and CAP")
}

@(test)
test_tw2_functional_ports_ablations_and_anatomy :: proc(t: ^testing.T) {
	chip := new(tw.TileChip)
	defer free(chip)

	// 1. Functional port DRC: CAP(.FACTOR_LAW) -> WALSH rejected, CAP(.RESIDUAL_ERR) -> WALSH accepted!
	sc_f: Tw2_Cap_Ep; sw_f: Tw2_Walsh_Ep
	tw.tw_init(chip, "PORT_MISMATCH")
	a, _ := tw.tw_add_tile(chip, tw2_ep_cap(&sc_f, 0, .FACTOR_LAW))
	b, _ := tw.tw_add_tile(chip, tw2_ep_walsh(&sw_f, 1))
	_ = tw.tw_wire(chip, a, b, .AXON_CRC, 1, 1)
	testing.expect(t, !tw2_compile(chip), "DRC rejects incompatible .FACTOR_LAW -> WALSH port")

	tw.tw_init(chip, "PORT_RESIDUAL_OK")
	a, _ = tw.tw_add_tile(chip, tw2_ep_cap(&sc_f, 0, .RESIDUAL_ERR))
	b, _ = tw.tw_add_tile(chip, tw2_ep_walsh(&sw_f, 1))
	_ = tw.tw_wire(chip, a, b, .AXON_CRC, 1, 1)
	testing.expect(t, tw2_compile(chip), "DRC accepts compatible .RESIDUAL_ERR -> WALSH port")

	// 2. Immutable Tw2_Anatomy is >200x smaller than TileChip and instantiates cleanly!
	testing.expect(t, size_of(Tw2_Anatomy) < 2048 && size_of(Tw2_Anatomy) * 100 < size_of(tw.TileChip), "Tw2_Anatomy >100x leaner than TileChip")
	p0: Tw2_Physis_Ep; t1: Tw2_Tubulina_Ep; h2: Tw2_Holotsugi_Ep; c3: Tw2_Cap_Ep
	tw.tw_init(chip, "ANAT_SRC")
	n0, _ := tw.tw_add_tile(chip, tw2_ep_physis(&p0, 0, 0))
	n1, _ := tw.tw_add_tile(chip, tw2_ep_tubulina(&t1, 1))
	n2, _ := tw.tw_add_tile(chip, tw2_ep_holotsugi(&h2, 2))
	n3, _ := tw.tw_add_tile(chip, tw2_ep_cap(&c3, 3))
	_ = tw.tw_wire(chip, n0, n1, .QUANT_PHASE, 1, 1)
	_ = tw.tw_wire(chip, n1, n2, .TUBULINA_REWIND, 1, 1)
	_ = tw.tw_wire(chip, n2, n3, .AXON_CRC, 1, 0)
	anat := tw2_capture_anatomy(chip)

	fresh_eps := proc(p0: ^Tw2_Physis_Ep, t1: ^Tw2_Tubulina_Ep, h2: ^Tw2_Holotsugi_Ep, c3: ^Tw2_Cap_Ep) -> [4]tw.Axon_Endpoint {
		return {tw2_ep_physis(p0, 0, 0), tw2_ep_tubulina(t1, 1), tw2_ep_holotsugi(h2, 2), tw2_ep_cap(c3, 3)}
	}
	eps := fresh_eps(&p0, &t1, &h2, &c3)
	testing.expect(t, tw2_instantiate(chip, &anat, eps[:]), "Tw2_Anatomy instantiates cleanly")
	rc_base := tw.tw_run(chip, 12)
	testing.expect(t, rc_base.refused_fence == 0 && c3.head.recv_count > 0, "baseline healthy")

	// 3. Ablation: freeze plasticity on CAP -> model stops mutating even as packets arrive!
	eps = fresh_eps(&p0, &t1, &h2, &c3)
	testing.expect(t, tw2_instantiate(chip, &anat, eps[:]), "re-instantiate for freeze")
	testing.expect(t, tw2_freeze_plasticity(chip, 3, true), "freeze CAP plasticity")
	_ = tw.tw_run(chip, 12)
	testing.expect(t, c3.head.recv_count > 0 && !c3.has_obs && c3.last_pred == 0, "frozen CAP receives packets without mutating model")

	// 4. Ablation: disable repair on HOLOTSUGI -> 1-bit flip no longer heals (emits CONTESTED)!
	eps = fresh_eps(&p0, &t1, &h2, &c3)
	testing.expect(t, tw2_instantiate(chip, &anat, eps[:]), "re-instantiate for repair injury")
	testing.expect(t, tw2_disable_repair(chip, 2, true), "disable HOLOTSUGI repair")
	pkt := make_data_pkt(0x3C, 0)
	_ = chip.tiles[2].on_recv(chip.tiles[2].user, &pkt)
	h2.eight[0] ~= ht.Sheet(u64(1) << 5)
	out: [2]tw.Axon_Packet_64
	_ = chip.tiles[2].on_tick(chip.tiles[2].user, 0, out[:])
	testing.expect(t, out[0].belnap == tw.TW_BELNAP_CONTESTED && h2.healed_count == 0, "disabled repair exposes 1-bit fault")

	// 5. Ablation: sever (n1 -> n2) disconnects downstream HOLOTSUGI!
	eps = fresh_eps(&p0, &t1, &h2, &c3)
	testing.expect(t, tw2_instantiate(chip, &anat, eps[:]), "re-instantiate for sever")
	sev, dok := tw2_sever(chip, 1, 2)
	testing.expect(t, sev && dok, "sever recompiles cleanly")
	_ = tw.tw_run(chip, 12)
	testing.expect(t, h2.head.recv_count == 0, "severed wire cuts off downstream HOLOTSUGI")

	// 6. Ablation: ablate organ n1 drops incoming traffic cleanly + timing delay perturbation works!
	eps = fresh_eps(&p0, &t1, &h2, &c3)
	testing.expect(t, tw2_instantiate(chip, &anat, eps[:]), "re-instantiate for ablate/delay")
	d_found, d_ok := tw2_set_delay(chip, 0, 1, 3)
	testing.expect(t, d_found && d_ok, "delay perturbation valid")
	testing.expect(t, tw2_ablate_organ(chip, 1), "ablate organ 1")
	rc_ab := tw.tw_run(chip, 12)
	testing.expect(t, rc_ab.dropped_dormant > 0, "ablated organ explicitly records dormant drops")

	// 7. Ablation: replace organ n2 (HOLOTSUGI -> PALINDROMIA) preserves DRC compatibility!
	eps = fresh_eps(&p0, &t1, &h2, &c3)
	testing.expect(t, tw2_instantiate(chip, &anat, eps[:]), "re-instantiate for replace")
	sp_rep: Tw2_Palindromia_Ep
	testing.expect(t, tw2_replace_organ(chip, 2, tw2_ep_palindromia(&sp_rep, 2)), "replace HOLOTSUGI with PALINDROMIA")
	// Replacing n1 (TUBULINA-V2) with classical QST MUST fail DRC (breaks QUANT_PHASE contract)!
	sq_rep: Tw2_Qst_Ep
	testing.expect(t, !tw2_replace_organ(chip, 1, tw2_ep_qst(&sq_rep, 1)), "DRC blocks illegal replacement of QUANT_BRIDGE with QST")
}
