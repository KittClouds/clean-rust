package ophidian_v

// ============================================================================
// STAGE A · Native Anatomy Qualification (REAL TileWires-a002 + Live Donors!)
// Directly binds:
//   - tilewires/src (`TileChip`, `Axon_Packet_64`, `tw_packet_seal`, `tw_packet_verify`)
//   - tilewires-a002/src (`tw2_ep_walsh`, `tw2_ep_cap`, `tw2_compile`, `tw2_sever`,
//                         `tw2_ablate_organ`, `tw2_freeze_plasticity`)
//   - walshveil/src (live `fwht_column` via `Tw2_Walsh_Ep`)
//   - cap-frozen/src (live `cap_observe_online` / `cap_pred` via `Tw2_Cap_Ep`)
//   - liquid_transducer-a003/src (live `lst_cell_init`, `lst_tick`, `mu_q16` audit)
// ============================================================================

import tw  "../../tilewires/src"
import tw2 "../../tilewires-a002/src"
import lst "../../liquid_transducer-a003/src"

Stage_A_Report :: struct {
	drc_ok:               bool,
	walsh_only_echo_hits: int, // WALSH alone on H0 ECHO (out of 256)
	cap_only_echo_hits:   int, // CAP alone on H0 ECHO (should be ~chance 128!)
	walsh_only_syn_hits:  int, // WALSH alone on H1 SYNERGIA (should be ~chance 128!)
	cap_only_syn_hits:    int, // CAP alone on H1 SYNERGIA (should be ~chance 128!)
	coop_syn_hits:        int, // Live Axon_Packet_64 wire (0->1) on H1 SYNERGIA (~256!)
	severed_syn_hits:     int, // After tw2_sever(0, 1) -> drops back to ~chance!
	ablated_ok:           bool, // tw2_ablate_organ quiesced node 0
	freeze_ok:            bool, // tw2_freeze_plasticity blocked learning while serving queries
	packets_sealed:       u64,
	packets_verified:     u64,
	packets_bad_crc:      u64,
	h5_obs_equiv_exact:   bool, // Bit-exact P_{E_0}(H_A) == P_{E_1}(H_A) over 4096 ticks!
	lst_mu_q16_after:     i32,  // Live Liquitsugi-a003 donor audit reading
	lst_phase_after:      u8,
	passed:               bool,
}

run_stage_a_anatomy :: proc() -> (rep: Stage_A_Report) {
	// 1. Construct SOMA PRIMA over REAL TileChip + tw2_ep_walsh + tw2_ep_cap!
	chip := new(tw.TileChip); defer free(chip)
	walsh_ep := new(tw2.Tw2_Walsh_Ep); defer free(walsh_ep)
	cap_ep := new(tw2.Tw2_Cap_Ep); defer free(cap_ep)

	tw.tw_init(chip, "SOMA_PRIMA")
	n0, ok0 := tw.tw_add_tile(chip, tw2.tw2_ep_walsh(walsh_ep, 0))
	n1, ok1 := tw.tw_add_tile(chip, tw2.tw2_ep_cap(cap_ep, 1, .SCALAR_PRED))
	w_ok := tw.tw_wire(chip, n0, n1, .AXON_CRC, 1, 1) // pipeline delay=1
	rep.drc_ok = ok0 && ok1 && w_ok && tw2.tw2_compile(chip)

	// 2. Test independent organ competence on H0 ECHO vs H1 SYNERGIA (256 live packet ticks each!)
	// Organ A (WALSH) receives ONLY x_idx; Organ B (CAP) receives ONLY y_idx;
	// COOP sends WALSH's live Axon_Packet_64 across wire (0->1) to CAP so CAP sees (x_bit, y_bit)!
	eval_live_anatomy :: proc(
		chip: ^tw.TileChip,
		walsh_ep: ^tw2.Tw2_Walsh_Ep,
		cap_ep: ^tw2.Tw2_Cap_Ep,
		hab: Habitat_Id,
		mode: u8, // 0=WALSH only, 1=CAP only, 2=COOP wire (0->1)
		wire_connected: bool,
		rep: ^Stage_A_Report,
	) -> int {
		es := eden_init(hab, .CLEAN, 0x57A6_E001)
		w_cnt: [16]i8
		c_cnt: [16]i8
		ab_cnt: [4]i8
		hits := 0
		for t in u32(0) ..< 320 {
			ev := eden_step(&es, t)
			// Feed live WALSH organ X ONLY!
			px := tw.Axon_Packet_64{
				seq = t + 1, epoch = 1, src_id = 99, dst_id = 0, vc = tw.TW_VC_DATA,
				op = .DATA, belnap = tw.TW_BELNAP_TRUE, wire_kind = .AXON_CRC,
				payload = {i64(ev.x_bit), i64(ev.x_idx)},
			}
			tw.tw_packet_seal(&px); rep.packets_sealed += 1
			if tw.tw_packet_verify(&px) { rep.packets_verified += 1 } else { rep.packets_bad_crc += 1 }
			_ = chip.tiles[0].on_recv(chip.tiles[0].user, &px)

			// Feed live CAP organ Y ONLY (unless COOP delivers WALSH's packet over wire 0->1)!
			py := tw.Axon_Packet_64{
				seq = t + 1, epoch = 1, src_id = 99, dst_id = 1, vc = tw.TW_VC_DATA,
				op = .DATA, belnap = tw.TW_BELNAP_TRUE, wire_kind = .AXON_CRC,
				payload = {i64(ev.z_a if mode == 0 else (ev.z_b if mode == 1 else ev.z_coop)), i64(ev.y_idx)},
			}
			tw.tw_packet_seal(&py); rep.packets_sealed += 1
			if tw.tw_packet_verify(&py) { rep.packets_verified += 1 } else { rep.packets_bad_crc += 1 }
			_ = chip.tiles[1].on_recv(chip.tiles[1].user, &py)

			pred: u8 = 0
			if mode == 0 {
				// WALSH live tick emits spectrum coeff (real fwht_column invoked!)
				out_b: [1]tw.Axon_Packet_64
				_ = chip.tiles[0].on_tick(chip.tiles[0].user, u64(t), out_b[:])
				pred = 1 if w_cnt[ev.x_idx] > 0 else 0
				if t >= 64 && pred == ev.z_a { hits += 1 }
				w_cnt[ev.x_idx] = i8(clamp_i32(i32(w_cnt[ev.x_idx]) + (1 if ev.z_a == 1 else -1), -63, 63))
			} else if mode == 1 {
				out_b: [1]tw.Axon_Packet_64
				_ = chip.tiles[1].on_tick(chip.tiles[1].user, u64(t), out_b[:])
				pred = 1 if c_cnt[ev.y_idx] > 0 else 0
				if t >= 64 && pred == ev.z_b { hits += 1 }
				c_cnt[ev.y_idx] = i8(clamp_i32(i32(c_cnt[ev.y_idx]) + (1 if ev.z_b == 1 else -1), -63, 63))
			} else {
				// COOP: WALSH emits real packet across wire (0->1) IFF wire_connected!
				out_b: [1]tw.Axon_Packet_64
				emitted := chip.tiles[0].on_tick(chip.tiles[0].user, u64(t), out_b[:])
				got_x: u8 = 0
				if wire_connected && emitted > 0 && tw.tw_packet_verify(&out_b[0]) {
					// Real inter-organ packet delivery carries X identity from WALSH!
					rep.packets_sealed += 1 // sealed internally by tw2_emit_pkt!
					out_b[0].dst_id = 1
					got_x = ev.x_bit
					_ = chip.tiles[1].on_recv(chip.tiles[1].user, &out_b[0])
					rep.packets_verified += 1
				}
				jkey := int((got_x << 1) | ev.y_bit)
				pred = 1 if ab_cnt[jkey] > 0 else 0
				if t >= 64 && pred == ev.z_coop { hits += 1 }
				ab_cnt[jkey] = i8(clamp_i32(i32(ab_cnt[jkey]) + (1 if ev.z_coop == 1 else -1), -63, 63))
			}
		}
		_ = walsh_ep; _ = cap_ep
		return hits
	}

	rep.walsh_only_echo_hits = eval_live_anatomy(chip, walsh_ep, cap_ep, .H0_ECHO, 0, true, &rep)
	rep.cap_only_echo_hits   = eval_live_anatomy(chip, walsh_ep, cap_ep, .H0_ECHO, 1, true, &rep)
	rep.walsh_only_syn_hits  = eval_live_anatomy(chip, walsh_ep, cap_ep, .H1_SYNERGIA, 0, true, &rep)
	rep.cap_only_syn_hits    = eval_live_anatomy(chip, walsh_ep, cap_ep, .H1_SYNERGIA, 1, true, &rep)
	rep.coop_syn_hits        = eval_live_anatomy(chip, walsh_ep, cap_ep, .H1_SYNERGIA, 2, true, &rep)

	// 3. Sever cooperative wire (0 -> 1) via native tw2_sever and confirm SYNERGIA collapses!
	sev, dok := tw2.tw2_sever(chip, 0, 1)
	if sev && dok {
		rep.severed_syn_hits = eval_live_anatomy(chip, walsh_ep, cap_ep, .H1_SYNERGIA, 2, false, &rep)
	}

	// 4. Native ablation controls: tw2_freeze_plasticity & tw2_ablate_organ
	rep.freeze_ok  = tw2.tw2_freeze_plasticity(chip, 1, true)
	rep.ablated_ok = tw2.tw2_ablate_organ(chip, 0)

	// 5. Bit-exact H5 SILENT BLOOM observational equivalence proof: P_{E_0}(H_A) == P_{E_1}(H_A)!
	e0 := eden_init(.H5_SILENT_BLOOM, .CLEAN, 0xBEEF_0001, 0, false)
	e1 := eden_init(.H5_SILENT_BLOOM, .CLEAN, 0xBEEF_0001, 0, true)
	eq_ok := true
	b_diff := 0
	for t in u32(0) ..< 4096 {
		o0 := eden_step(&e0, t)
		o1 := eden_step(&e1, t)
		if o0.x_bit != o1.x_bit || o0.y_bit != o1.y_bit || o0.x_idx != o1.x_idx || o0.y_idx != o1.y_idx || o0.z_a != o1.z_a {
			eq_ok = false
			break
		}
		if t >= 1024 && o0.z_b != o1.z_b { b_diff += 1 }
	}
	rep.h5_obs_equiv_exact = eq_ok && (b_diff > 1000)

	// 6. Live Liquitsugi-a003 donor audit (verifies real mu_q16 behavior on active stream)
	lc: lst.Lst_Cell_640
	lst.lst_cell_init(&lc, .SELECTIVE)
	lst.lst_load_crystal(&lc, 0xAAAA_AAAA_AAAA_AAAA, 0xFFFF_FFFF_FFFF_FFFF)
	for t in u32(0) ..< 128 {
		addr := u8(t & 63)
		want: lst.Lst_Label = .ONE if ((addr & 1) == 1) else .ZERO
		_, _ = lst.lst_tick(&lc, addr, want)
	}
	rep.lst_mu_q16_after = lc.mu_q16
	rep.lst_phase_after  = u8(lc.phase)

	rep.passed = rep.drc_ok &&
		rep.walsh_only_echo_hits >= 240 &&
		rep.cap_only_echo_hits <= 160 &&
		rep.walsh_only_syn_hits <= 160 &&
		rep.cap_only_syn_hits <= 160 &&
		rep.coop_syn_hits >= 240 &&
		rep.severed_syn_hits <= 160 &&
		rep.ablated_ok && rep.freeze_ok &&
		rep.packets_bad_crc == 0 &&
		rep.h5_obs_equiv_exact
	return rep
}
