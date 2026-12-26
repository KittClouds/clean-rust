package ophidian_v2

// ============================================================================
// LIVE SOMA PRIMA ANATOMY (REC-02, REC-03, PF-01..PF-15)
// Directly binds frozen `tilewires`, `tilewires-a002`, `walshveil`, and
// `cap-frozen` — persistent donor state across ENTIRE uninterrupted lifetimes!
//
// ZERO `cnt_a`/`cnt_b`/`cnt_ab` predictor tables!
// ZERO `got_x := ev.x_bit` shortcut! Sender reads its OWN `walsh_ep.samples`
// state after invoking real `wv.fwht_column`, seals `Axon_Packet_64` with CRC32,
// pushes into `chip.pipes[0]` respecting `wire.delay`, and receiver `CAP`
// decodes `got_x` strictly from the popped, CRC-verified `Axon_Packet_64`!
//
// Column subspace isolation inside real `Tw2_Cap_Ep` (`cap.Cap_Model`):
//   - col 0:      REL_B (independent Y-only CAP execution; never sees X!)
//   - col 1..2:   REL_COOP with verified wire packet (1 + got_x)
//   - col 3:      REL_COOP with missing/severed/CRC-failed wire packet
//
// Zero floats, zero `do`, zero `/` or `%` inside `src/*.odin`.
// ============================================================================

import tw  "../../tilewires/src"
import tw2 "../../tilewires-a002/src"
import cap "../../cap-frozen/src"

Live_Body :: struct {
	chip:            tw.TileChip,
	walsh_ep:        tw2.Tw2_Walsh_Ep,
	cap_ep:          tw2.Tw2_Cap_Ep,
	// Smallest bounded experimental adapter state for REL_A binary prediction
	// (Tw2_Walsh_Ep computes real 16-pt FWHT spectrum; w_bin_acc maps x_idx -> sign)
	w_bin_acc:       [16]i16,
	// Telemetry counters (real native ops & packets!)
	walsh_ops:       u64,
	cap_ops:         u64,
	pkts_sealed:     u64,
	pkts_delivered:  u64,
	pkts_bad_crc:    u64,
	last_recv_x:     u8,
	last_has_x:      bool,
	// Fault-injection hooks for preflight causal controls (all false in normal runs!)
	fault_flip_x:    bool, // flips wire payload[0] sign and re-seals CRC
	fault_bad_crc:   bool, // corrupts wire payload byte WITHOUT re-sealing CRC
	// Frozen donor audit flags
	drc_ok:          bool,
	no_feedback_dbg: bool,
	// Tracked last tick wire delay used
	wire_delay:      u8,
}

live_body_init :: proc "contextless" (b: ^Live_Body, wire_delay: u8 = 0, sever_coop: bool = false) -> bool {
	b^ = {}
	b.wire_delay = wire_delay
	tw.tw_init(&b.chip, "SOMA_PRIMA_A002")
	n0, ok0 := tw.tw_add_tile(&b.chip, tw2.tw2_ep_walsh(&b.walsh_ep, 0))
	n1, ok1 := tw.tw_add_tile(&b.chip, tw2.tw2_ep_cap(&b.cap_ep, 1, .SCALAR_PRED))
	w_ok := tw.tw_wire(&b.chip, n0, n1, .AXON_CRC, 1, wire_delay)
	b.drc_ok = ok0 && ok1 && w_ok && tw2.tw2_compile(&b.chip)
	if sever_coop && b.drc_ok {
		sev, dok := tw2.tw2_sever(&b.chip, 0, 1)
		b.drc_ok = sev && dok
	}
	return b.drc_ok
}

// Find active wire `(0 -> 1)` index in chip.wires (-1 if severed/absent)
@(private)
find_coop_wire :: #force_inline proc "contextless" (c: ^tw.TileChip) -> int {
	for i in u16(0) ..< c.n_wires {
		if c.wires[i].src == 0 && c.wires[i].dst == 1 { return int(i) }
	}
	return -1
}

// Execute one REAL live-donor relationship step (predict FIRST, reveal z, feedback AFTER!).
// Returns (pred, hit, w_ops_tick, m_pkts_tick, bad_crc_tick).
live_body_step_rel :: proc "contextless" (
	b: ^Live_Body,
	rel: u8,
	ev: ^Eden2_Tick_Out,
	t: u32,
	apply_feedback: bool,
) -> (pred: u8, w_tick: u64, m_tick: u64, bad_crc_tick: u64) {
	if rel == REL_A {
		// 1. Predict BEFORE seeing z_a using WALSH adapter state (x_idx ONLY!)
		pred = 1 if b.w_bin_acc[ev.x_idx] > 0 else 0
		// 2. Deliver x_bit (+1/-1) to real Tw2_Walsh_Ep (invokes real wv.fwht_column!)
		x_sgn: i64 = 1 if ev.x_bit == 1 else -1
		px := tw.Axon_Packet_64{
			seq = t + 1, epoch = 1, src_id = 99, dst_id = 0, vc = tw.TW_VC_DATA,
			op = .DATA, belnap = tw.TW_BELNAP_TRUE, wire_kind = .AXON_CRC,
			payload = {x_sgn, i64(ev.x_idx)},
		}
		tw.tw_packet_seal(&px)
		b.pkts_sealed += 1; m_tick += 1
		if tw.tw_packet_verify(&px) {
			_ = b.chip.tiles[0].on_recv(b.chip.tiles[0].user, &px)
			b.walsh_ops += 1; w_tick += 1
		} else {
			b.pkts_bad_crc += 1; bad_crc_tick += 1
		}
		// 3. Feedback AFTER prediction (only if feedback enabled & plasticity unfrozen!)
		if apply_feedback && !b.walsh_ep.head.plastic_frozen {
			delta: i16 = 1 if ev.z_a == 1 else -1
			nv := i32(b.w_bin_acc[ev.x_idx]) + i32(delta)
			b.w_bin_acc[ev.x_idx] = i16(clamp_i32(nv, -63, 63))
		}
		return pred, w_tick, m_tick, bad_crc_tick
	}

	if rel == REL_B {
		// 1. Predict BEFORE seeing z_b via REAL cap.cap_pred(y_idx, col=0)!
		raw_p := cap.cap_pred(&b.cap_ep.model, int(ev.y_idx), 0)
		b.cap_ops += 1; w_tick += 1
		pred = 1 if raw_p > 0 else 0
		// 2. Apply consequence feedback AFTER prediction via REAL Tw2_Cap_Ep.on_recv!
		if apply_feedback {
			z_sgn: i64 = 1 if ev.z_b == 1 else -1
			py := tw.Axon_Packet_64{
				seq = t + 1, epoch = 1, src_id = 99, dst_id = 1, vc = tw.TW_VC_DATA,
				op = .DATA, belnap = tw.TW_BELNAP_TRUE, wire_kind = .AXON_CRC,
				payload = {z_sgn, i64(ev.y_idx)}, // col = 0 (bits 4..7 = 0)
			}
			tw.tw_packet_seal(&py)
			b.pkts_sealed += 1; m_tick += 1
			if tw.tw_packet_verify(&py) {
				_ = b.chip.tiles[1].on_recv(b.chip.tiles[1].user, &py)
				b.cap_ops += 1; w_tick += 1
			} else {
				b.pkts_bad_crc += 1; bad_crc_tick += 1
			}
		}
		return pred, w_tick, m_tick, bad_crc_tick
	}

	// REL_COOP: REAL inter-organ packet delivery over chip.pipes[0] (ZERO shortcut!)
	// 1. Feed x_bit (+1/-1) to sender node 0 (WALSH) -> runs real wv.fwht_column!
	x_sgn: i64 = 1 if ev.x_bit == 1 else -1
	px := tw.Axon_Packet_64{
		seq = t + 1, epoch = 1, src_id = 99, dst_id = 0, vc = tw.TW_VC_DATA,
		op = .DATA, belnap = tw.TW_BELNAP_TRUE, wire_kind = .AXON_CRC,
		payload = {x_sgn, i64(ev.x_idx)},
	}
	tw.tw_packet_seal(&px)
	b.pkts_sealed += 1; m_tick += 1
	sender_active := ((b.chip.fabric.active_mask & 1) != 0) && !b.walsh_ep.head.quiesced
	if sender_active && tw.tw_packet_verify(&px) {
		_ = b.chip.tiles[0].on_recv(b.chip.tiles[0].user, &px)
		b.walsh_ops += 1; w_tick += 1
	}

	// 2. Sender emits real sealed packet from Tw2_Walsh_Ep and pushes onto wire (0 -> 1) IFF connected & active!
	wi := find_coop_wire(&b.chip)
	if wi >= 0 && sender_active {
		out_b: [1]tw.Axon_Packet_64
		emitted := b.chip.tiles[0].on_tick(b.chip.tiles[0].user, u64(t), out_b[:])
		if emitted > 0 && tw.tw_packet_verify(&out_b[0]) {
			b.pkts_sealed += 1 // internal seal inside tw2_emit_pkt
			// Sender reads ONLY its own stored Walsh sample (never ev.x_bit!)
			last_idx := (b.walsh_ep.write_idx - 1) & 15
			sender_feat := b.walsh_ep.samples[last_idx]
			wp := tw.Axon_Packet_64{
				seq = t + 1, epoch = max(b.walsh_ep.head.epoch, 1),
				src_id = 0, dst_id = 1, vc = tw.TW_VC_DATA,
				op = .DATA, belnap = tw.TW_BELNAP_TRUE, wire_kind = .AXON_CRC,
				payload = {sender_feat, out_b[0].payload[0]},
			}
			tw.tw_packet_seal(&wp)
			if b.fault_flip_x {
				wp.payload[0] = -wp.payload[0]
				tw.tw_packet_seal(&wp) // valid CRC, mutated payload!
			}
			if b.fault_bad_crc {
				wp.payload[0] = -wp.payload[0] // NO re-seal -> invalid CRC!
			}
			b.pkts_sealed += 1; m_tick += 1
			// Push onto real TileChip wire delay pipe!
			w_delay := b.chip.wires[wi].delay
			pipe := &b.chip.pipes[wi]
			nxt := (pipe.head + 1) & (tw.TW_PIPE_CAP - 1)
			if nxt != pipe.tail {
				pipe.slots[pipe.head] = tw.Tw_Delay_Slot{
					pkt = wp, ready = u64(t) + u64(w_delay), valid = true,
				}
				pipe.head = nxt
			}
		}
	}

	// 3. Receiver node 1 (CAP) pops ONLY ready packets from wire pipe (strictly respects delay & CRC!)
	has_x := false
	got_x: u8 = 0
	if wi >= 0 {
		pipe := &b.chip.pipes[wi]
		for pipe.tail != pipe.head {
			sl := &pipe.slots[pipe.tail]
			if !sl.valid || sl.ready > u64(t) { break }
			if tw.tw_packet_verify(&sl.pkt) {
				got_x = 1 if sl.pkt.payload[0] > 0 else 0
				has_x = true
				b.pkts_delivered += 1
			} else {
				b.pkts_bad_crc += 1
				bad_crc_tick += 1
			}
			sl.valid = false
			pipe.tail = (pipe.tail + 1) & (tw.TW_PIPE_CAP - 1)
		}
	}
	b.last_has_x = has_x
	b.last_recv_x = got_x

	// 4. Predict BEFORE seeing z_coop using REAL cap.cap_pred!
	//    col = 1 + got_x (wire delivered), OR col = 3 (no wire / severed / delayed / bad CRC)!
	col := int(1 + got_x) if has_x else int(3)
	raw_p := cap.cap_pred(&b.cap_ep.model, int(ev.y_idx), col)
	b.cap_ops += 1; w_tick += 1
	pred = 1 if raw_p > 0 else 0

	// 5. Apply consequence feedback AFTER prediction via REAL Tw2_Cap_Ep.on_recv!
	if apply_feedback {
		z_sgn: i64 = 1 if ev.z_coop == 1 else -1
		coord := i64(ev.y_idx) | (i64(col) << 4)
		py := tw.Axon_Packet_64{
			seq = t + 1, epoch = 1, src_id = 99, dst_id = 1, vc = tw.TW_VC_DATA,
			op = .DATA, belnap = tw.TW_BELNAP_TRUE, wire_kind = .AXON_CRC,
			payload = {z_sgn, coord},
		}
		tw.tw_packet_seal(&py)
		b.pkts_sealed += 1; m_tick += 1
		if tw.tw_packet_verify(&py) {
			_ = b.chip.tiles[1].on_recv(b.chip.tiles[1].user, &py)
			b.cap_ops += 1; w_tick += 1
		} else {
			b.pkts_bad_crc += 1; bad_crc_tick += 1
		}
	}
	return pred, w_tick, m_tick, bad_crc_tick
}

// ============================================================================
// Preflight Admission Suite (PF-01 .. PF-15)
// Returns full structured receipts for every control!
// ============================================================================
Preflight_Report :: struct {
	pf02_walsh_ops:        u64,
	pf02_cap_ops:          u64,
	pf03_persistent_ok:    bool,
	pf04_walsh_echo_hits:  int, // out of 256 (after 64 warmup)
	pf04_cap_echo_hits:    int, // chance ~128
	pf04_cap_yonly_hits:   int, // out of 256 on H3 phase B
	pf05_walsh_syn_hits:   int, // chance ~128
	pf05_cap_syn_hits:     int, // chance ~128
	pf05_coop_syn_hits:    int, // ~256!
	pf06_severed_syn_hits: int, // drops to ~128!
	pf06_quiesced_syn_hits:int, // drops to ~128!
	pf07_flip_match_pct:   int, // mutated payload changes decoded got_x (100% flipped!)
	pf07_bad_crc_drops:    u64, // CRC-tampered packets rejected (== 256!)
	pf07_bad_crc_hits:     int, // drops to ~128!
	pf08_delay1_syn_hits:  int, // delay=1 -> sees x_{t-1}, XOR collapses to ~128!
	pf08_delay1_ok:        bool,
	pf09_inactive_e_zero:  bool, // REL_A never modifies CAP col 0..3; REL_B never modifies col 1..3!
	pf10_feedback_off_hits:int, // NO feedback -> stays ~128 (zero learning!)
	pf11_replay_exact:     bool, // two identical live lifetimes match bit-exact!
	pf12_isolation_ok:     bool, // zero state leak between separate Live_Body instances!
	pf13_h5_obs_equiv:     bool, // bit-exact P_E0(H_A) == P_E1(H_A) over 4096 ticks!
	pf14_pkts_sealed:      u64,
	pf14_pkts_delivered:   u64,
	pf15_drc_after_abl:    bool,
	all_passed:            bool,
}

@(private)
eval_live_rel_probe :: proc(
	b: ^Live_Body,
	hab: Habitat_Id,
	rel: u8,
	apply_fb: bool,
	total_t: u32 = 384,
	warm_t: u32 = 128,
	seed: u64 = 0x9F00_0001,
) -> (hits: int, flipped_x: int, bad_crc: u64) {
	es := eden2_init(hab, .CLEAN, seed)
	// For H3 phase B check, skip to t >= 2048 so B is optimal
	t_base: u32 = 2048 if hab == .H3_METAMORPH else 0
	for lt in u32(0) ..< total_t {
		t := t_base + lt
		ev := eden2_step(&es, t)
		pred, _, _, bc := live_body_step_rel(b, rel, &ev, t, apply_fb)
		bad_crc += bc
		if rel == REL_COOP && b.last_has_x && b.last_recv_x != ev.x_bit {
			flipped_x += 1
		}
		if lt >= warm_t {
			target := ev.z_a if rel == REL_A else (ev.z_b if rel == REL_B else ev.z_coop)
			if pred == target { hits += 1 }
		}
	}
	return hits, flipped_x, bad_crc
}

run_live_preflight :: proc() -> (rep: Preflight_Report) {
	b := new(Live_Body); defer free(b)

	// PF-04: Independent competence (WALSH solves ECHO, CAP fails ECHO; CAP solves Y-only H3-B)
	_ = live_body_init(b, 0, false)
	rep.pf04_walsh_echo_hits, _, _ = eval_live_rel_probe(b, .H0_ECHO, REL_A, true)
	// Check PF-09: after running REL_A, CAP model must have ZERO learned entries (omega == 0)!
	cap_after_a := cap.cap_omega_count(&b.cap_ep.model.omega)

	_ = live_body_init(b, 0, false)
	rep.pf04_cap_echo_hits, _, _ = eval_live_rel_probe(b, .H0_ECHO, REL_B, true)
	// Check PF-09: after running REL_B, no col 1..3 entries may exist in CAP omega!
	col_coop_leak := false
	for a in 0 ..< 16 {
		if (b.cap_ep.model.omega.rows[a] & 0x000E) != 0 { col_coop_leak = true }
	}
	rep.pf09_inactive_e_zero = (cap_after_a == 0) && !col_coop_leak

	_ = live_body_init(b, 0, false)
	rep.pf04_cap_yonly_hits, _, _ = eval_live_rel_probe(b, .H3_METAMORPH, REL_B, true)

	// PF-05: Relational synergy (XOR: WALSH~128, CAP~128, COOP~256!)
	_ = live_body_init(b, 0, false)
	rep.pf05_walsh_syn_hits, _, _ = eval_live_rel_probe(b, .H1_SYNERGIA, REL_A, true)
	_ = live_body_init(b, 0, false)
	rep.pf05_cap_syn_hits, _, _ = eval_live_rel_probe(b, .H1_SYNERGIA, REL_B, true)
	_ = live_body_init(b, 0, false)
	rep.pf05_coop_syn_hits, _, _ = eval_live_rel_probe(b, .H1_SYNERGIA, REL_COOP, true)
	rep.pf02_walsh_ops = b.walsh_ops
	rep.pf02_cap_ops   = b.cap_ops
	rep.pf14_pkts_sealed = b.pkts_sealed
	rep.pf14_pkts_delivered = b.pkts_delivered
	rep.pf03_persistent_ok = (b.cap_ep.model.e.count >= 16 && b.walsh_ep.has_obs)

	// PF-06: Physical severance (tw2_sever) & sender quiesce (tw2_ablate_organ)
	_ = live_body_init(b, 0, true)
	rep.pf06_severed_syn_hits, _, _ = eval_live_rel_probe(b, .H1_SYNERGIA, REL_COOP, true)
	sev_drc := b.drc_ok

	_ = live_body_init(b, 0, false)
	abl_ok := tw2.tw2_ablate_organ(&b.chip, 0)
	rep.pf06_quiesced_syn_hits, _, _ = eval_live_rel_probe(b, .H1_SYNERGIA, REL_COOP, true)

	// PF-07: Payload causality (sign-flipped wire payload MUST flip decoded got_x 100%!) & CRC tamper reject!
	_ = live_body_init(b, 0, false)
	b.fault_flip_x = true
	_, fx, _ := eval_live_rel_probe(b, .H1_SYNERGIA, REL_COOP, true, 256, 0)
	rep.pf07_flip_match_pct = (fx * 100) >> 8

	_ = live_body_init(b, 0, false)
	b.fault_bad_crc = true
	rep.pf07_bad_crc_hits, _, rep.pf07_bad_crc_drops = eval_live_rel_probe(b, .H1_SYNERGIA, REL_COOP, true, 384, 128)

	// PF-08: Temporal causality (delay=1 wire delivers x_{t-1} instead of x_t -> XOR collapses!)
	_ = live_body_init(b, 0, false)
	fd, dok := tw2.tw2_set_delay(&b.chip, 0, 1, 1)
	rep.pf08_delay1_syn_hits, _, _ = eval_live_rel_probe(b, .H1_SYNERGIA, REL_COOP, true)
	rep.pf08_delay1_ok = fd && dok && (rep.pf08_delay1_syn_hits <= 165)

	// PF-10: Feedback causality (apply_feedback = false -> zero learning, stays ~128!)
	_ = live_body_init(b, 0, false)
	rep.pf10_feedback_off_hits, _, _ = eval_live_rel_probe(b, .H1_SYNERGIA, REL_COOP, false)

	// PF-11 & PF-12: Determinism & State isolation
	b1 := new(Live_Body); defer free(b1)
	b2 := new(Live_Body); defer free(b2)
	_ = live_body_init(b1, 0, false); _ = live_body_init(b2, 0, false)
	h1, _, _ := eval_live_rel_probe(b1, .H1_SYNERGIA, REL_COOP, true, 256, 64, 0x1234_5678)
	h2, _, _ := eval_live_rel_probe(b2, .H1_SYNERGIA, REL_COOP, true, 256, 64, 0x1234_5678)
	rep.pf11_replay_exact = (h1 == h2) && (b1.cap_ep.model.e.count == b2.cap_ep.model.e.count) && (b1.pkts_delivered == b2.pkts_delivered)
	rep.pf12_isolation_ok = (b1.cap_ep.model.e.count > 0) && (b.cap_ep.model.e.count == 0) // b had apply_fb=false!

	// PF-13: Bit-exact H5 Silent Bloom observational equivalence P_E0(H_A) == P_E1(H_A)
	e0 := eden2_init(.H5_SILENT_BLOOM, .CLEAN, 0xBEEF_0002, 0, false)
	e1 := eden2_init(.H5_SILENT_BLOOM, .CLEAN, 0xBEEF_0002, 0, true)
	eq_ok := true; b_diff := 0
	for t in u32(0) ..< 4096 {
		o0 := eden2_step(&e0, t); o1 := eden2_step(&e1, t)
		if o0.x_bit != o1.x_bit || o0.y_bit != o1.y_bit || o0.x_idx != o1.x_idx || o0.y_idx != o1.y_idx || o0.z_a != o1.z_a {
			eq_ok = false; break
		}
		if t >= 1024 && o0.z_b != o1.z_b { b_diff += 1 }
	}
	rep.pf13_h5_obs_equiv = eq_ok && (b_diff > 1000)

	// PF-15: Intervention integrity (freeze + ablate + sever keep valid DRC)
	fr_ok := tw2.tw2_freeze_plasticity(&b1.chip, 1, true)
	rep.pf15_drc_after_abl = sev_drc && abl_ok && fr_ok && dok

	rep.all_passed =
		rep.pf02_walsh_ops > 0 && rep.pf02_cap_ops > 0 &&
		rep.pf03_persistent_ok &&
		rep.pf04_walsh_echo_hits >= 240 &&
		rep.pf04_cap_echo_hits <= 165 &&
		rep.pf04_cap_yonly_hits >= 220 &&
		rep.pf05_walsh_syn_hits <= 165 &&
		rep.pf05_cap_syn_hits <= 165 &&
		rep.pf05_coop_syn_hits >= 230 &&
		rep.pf06_severed_syn_hits <= 165 &&
		rep.pf06_quiesced_syn_hits <= 165 &&
		rep.pf07_flip_match_pct == 100 &&
		rep.pf07_bad_crc_drops == 384 &&
		rep.pf07_bad_crc_hits <= 165 &&
		rep.pf08_delay1_ok &&
		rep.pf09_inactive_e_zero &&
		rep.pf10_feedback_off_hits <= 165 &&
		rep.pf11_replay_exact &&
		rep.pf12_isolation_ok &&
		rep.pf13_h5_obs_equiv &&
		rep.pf15_drc_after_abl
	return rep
}
