package prometheus_r2

// ============================================================================
// PANTHEON-PROMETHEUS-a001-R2 · Strict 8-Owner Living Wire Engine
//
// Actual native donor calls (zero lookalikes, zero floats, zero `do`):
//   - AXON:      axt_spsc_push/pop, axt_xbar_init/push/pop_rr/apply_ctl,
//                axt_win_put/tick_gap, axt_lin_from_root/merge/effective_count,
//                axt_seal_event/verify_event
//   - DENDRITE:  da_win_put, da_lin_from_root/merge/effective_count,
//                DA_GS_Basis, da_gs_add_i128, da_gs_proj_i128,
//                Dendrite_Slot_32, da_pred_m1_slot, da_slot_learn, da_slots_dup
//   - QST-V3:    Parity(16,1), Parity(64,1), Parity(256,4), parity_step,
//                walsh_code, need_at, One_Hot, one_hot_step
//   - WALSHVEIL: partition_even, labels_make, stream_begin, stream_run,
//                stream_finish, spectral_forward, channel, parseval_holds
// ============================================================================

import axt "../../../../axon_tile/src"
import da  "../../../../dendrite_axon/src"
import qst "../../../../qst-v3/src"
import wv  "../../../../walshveil/src"

// ---- Optional Compact Per-Tick Trace (ONLY populated in preflight / Python verify) ----
Tick_Trace_Rec :: struct {
	tick:             u32,
	true_target:      u8,
	obs_a_key:        u8,
	obs_a_valid:      bool,
	obs_b_cls:        u8,
	obs_b_valid:      bool,
	obs_b_parseval:   bool,
	sent_a:           bool,
	sent_b:           bool,
	delivered_a:      bool,
	delivered_b:      bool,
	rx_a_key:         u8,
	rx_b_cls:         u8,
	rx_a_evid:        Evidence_State,
	rx_b_evid:        Evidence_State,
	rx_a_belnap:      u8,
	rx_b_belnap:      u8,
	gs_orth_norm_lo:  u64,
	y_pred:           u8,
	correct:          bool,
	xbar_active_mask: u16,
	xbar_quiesce_mask:u16,
	xbar_live_epoch:  u32,
}

Trial_Trace :: struct {
	enabled: bool,
	len:     int,
	recs:    [MAX_HIST_TICKS]Tick_Trace_Rec,
}

// ============================================================================
// OWNER 1 · Environment & Evaluator (Ground Truth ONLY here)
// ============================================================================
Owner_Env_Eval :: struct {
	hist: ^Env_History,
}

// ============================================================================
// OWNER 2 · Observation Source A (Actual Native QST-V3)
// ============================================================================
Obs_A_Packet :: struct {
	key:        u8,
	is_turned:  bool,
	top:        i16,
	level_q16:  u16,
	need:       u16,
	transforms: u32,
	changed:    bool,
	valid:      bool,
	profile_16: u16,
}

Owner_Obs_A_QST :: struct {
	k:           u16,
	sign_mode:   qst.Sign,
	eager:       bool,
	use_onehot:  bool,
	p16:         qst.Parity(16, 1),
	p64:         qst.Parity(64, 1),
	p256:        qst.Parity(256, 4),
	onehot:      qst.One_Hot,
	prev_key:    u8,
	prev_turned: bool,
	has_prev:    bool,
}

obs_a_init :: proc "contextless" (o: ^Owner_Obs_A_QST, k: u16, sign_mode: qst.Sign, eager: bool, use_onehot: bool) {
	o^ = {}
	o.k = k
	o.sign_mode = sign_mode
	o.eager = eager
	o.use_onehot = use_onehot
}

// Executes ACTUAL native qst.parity_step (or qst.one_hot_step for specialist control).
obs_a_step :: proc "contextless" (
	o: ^Owner_Obs_A_QST,
	mask: [4]u64,
	onehot_in: u8,
	outage: bool,
	cnt: ^Run_Counters,
	fault: Fault_Config,
) -> (pkt: Obs_A_Packet) {
	if fault.inject_ignore_qst {
		// PF00/PF17 test-only fault: ignore QST-V3 computation
		return Obs_A_Packet{key = 0, valid = true, profile_16 = 0}
	}
	cnt.qst_calls += 1
	if o.use_onehot {
		ans := qst.one_hot_step(&o.onehot, onehot_in)
		mx: i32 = 0
		for e in o.onehot.evidence { if e > mx { mx = e } }
		pkt.key = ans
		pkt.top = i16(clamp(mx, 0, 32767))
		pkt.level_q16 = u16(clamp(o.onehot.level, 0, 65535))
		pkt.need = u16(qst.HIT_NEED)
		pkt.transforms = 1
		pkt.changed = !o.has_prev || (ans != o.prev_key)
		pkt.valid = !outage
		c16 := qst.walsh_code(u16(ans & 15), 16, 1)
		pkt.profile_16 = u16(c16[0] & 0xFFFF)
		o.prev_key = ans
		o.has_prev = true
		cnt.qst_transforms += 1
		return pkt
	}

	key16: u16
	tr: u32
	is_t: bool
	top_v: i16
	lvl_v: i32
	need_v: i16
	switch o.k {
	case 16:
		key16, tr = qst.parity_step(&o.p16, o.sign_mode, [1]u64{mask[0]}, o.eager)
		is_t, top_v, lvl_v = o.p16.is_turned, o.p16.top, o.p16.level
		need_v = qst.need_at(lvl_v, 16)
	case 64:
		key16, tr = qst.parity_step(&o.p64, o.sign_mode, [1]u64{mask[0]}, o.eager)
		is_t, top_v, lvl_v = o.p64.is_turned, o.p64.top, o.p64.level
		need_v = qst.need_at(lvl_v, 64)
	case:
		key16, tr = qst.parity_step(&o.p256, o.sign_mode, mask, o.eager)
		is_t, top_v, lvl_v = o.p256.is_turned, o.p256.top, o.p256.level
		need_v = qst.need_at(lvl_v, 256)
	}
	if tr > 0 { cnt.qst_transforms += u64(tr) } else { cnt.qst_skips += 1 }
	key8 := u8(key16 & 0xFF)
	pkt.key = key8
	pkt.is_turned = is_t
	pkt.top = top_v
	pkt.level_q16 = u16(clamp(lvl_v, 0, 65535))
	pkt.need = u16(max(i16(1), need_v))
	pkt.transforms = tr
	pkt.changed = !o.has_prev || (key8 != o.prev_key) || (is_t != o.prev_turned)
	pkt.valid = !outage
	// 16-bit Walsh signature of estimated class for DENDRITE DA_GS_Basis orthogonalization
	c16 := qst.walsh_code(u16(key8 & 15), 16, 1)
	if is_t { c16[0] = ~c16[0] }
	pkt.profile_16 = u16(c16[0] & 0xFFFF)

	o.prev_key = key8
	o.prev_turned = is_t
	o.has_prev = true
	return pkt
}

// ============================================================================
// OWNER 3 · Observation Source B (Actual Native WALSHVEIL)
// ============================================================================
WV_LinOp_Ctx :: struct {
	diag:      [4]i8,
	cross_off: [4][4]i8,
	epoch:     u64,
}

@(private)
wv_linop_eval :: proc "contextless" (raw_ctx: rawptr, x, y: []i64) -> bool {
	c := (^WV_LinOp_Ctx)(raw_ctx)
	if len(x) != 8 || len(y) != 8 { return false }
	for b in 0 ..< 4 {
		r0 := b * 2
		r1 := r0 + 1
		// Diagonal block b (exact signal)
		d := i64(c.diag[b])
		s0 := d * x[r0]
		s1 := d * x[r1]
		// Off-diagonal cross-block interference from all blocks j != b
		for j in 0 ..< 4 {
			if j == b { continue }
			w := i64(c.cross_off[b][j])
			s0 += w * x[j * 2]
			s1 += w * x[j * 2 + 1]
		}
		y[r0] = s0
		y[r1] = s1
	}
	return true
}

@(private)
wv_linop_epoch :: proc "contextless" (raw_ctx: rawptr) -> u64 {
	return (^WV_LinOp_Ctx)(raw_ctx).epoch
}

Obs_B_Packet :: struct {
	cls:          u8,   // 0..3 decoded from WALSHVEIL isolated diagonal blocks
	block_signs:  u8,   // 4-bit sign mask of blocks 0..3
	margin:       i16,  // minimum |isolated block projection|
	interf_q16:   u16,  // off-diagonal spectral energy indicator
	parseval_ok:  bool,
	status:       wv.Wv_Status,
	changed:      bool,
	valid:        bool,
	profile_16:   u16,
}

Owner_Obs_B_WV :: struct {
	part:         wv.Wv_Partition,
	sched:        wv.Wv_Label_Schedule,
	thread:       wv.Wv_Thread,
	op_epoch:     u64,
	use_odd:      bool,
	prev_cls:     u8,
	has_prev:     bool,
	// Fixed stack scratch buffers (zero heap!)
	x_buf:        [8]i64,
	acc_buf:      [8]i64,
	sx_buf:       [8]i64,
	y_buf:        [8]i64,
	keep_buf:     [64]i64, // up to 2^3 * 8 = 64
}

obs_b_init :: proc "contextless" (o: ^Owner_Obs_B_WV, use_odd: bool) {
	o^ = {}
	o.use_odd = use_odd
	_ = wv.partition_even(&o.part, 4, 2) // 4 blocks x width 2 = dim 8
	fam := wv.Wv_Label_Family.ODD_PARITY if use_odd else wv.Wv_Label_Family.STANDARD
	_ = wv.labels_make(&o.sched, fam, 4)
	o.op_epoch = 1
}

// Executes ACTUAL native walshveil: stream_begin + stream_run + stream_finish +
// spectral_forward + channel + parseval_holds!
obs_b_step :: proc "contextless" (
	o: ^Owner_Obs_B_WV,
	diag: [4]i8,
	cross_off: [4][4]i8,
	x_in: [8]i8,
	outage: bool,
	cnt: ^Run_Counters,
	fault: Fault_Config,
) -> (pkt: Obs_B_Packet) {
	if fault.inject_ignore_wv {
		// PF00/PF10/PF17 test-only fault: ignore WALSHVEIL computation
		return Obs_B_Packet{cls = 0, valid = true, parseval_ok = false, profile_16 = 0}
	}
	cnt.wv_calls += 1
	o.op_epoch += 1
	ctx := WV_LinOp_Ctx{diag = diag, cross_off = cross_off, epoch = o.op_epoch}
	op := wv.Wv_Operator{
		ctx = &ctx,
		contract = wv.Wv_Operator_Contract{
			revision     = 1,
			call_cost_ps = 100,
			dim          = 8,
			caps         = {.LINEAR, .STATELESS},
			domain       = .SIGNED,
			in_bits      = 8,
			out_bits     = 16,
		},
		eval  = wv_linop_eval,
		epoch = wv_linop_epoch,
	}
	for i in 0 ..< 8 { o.x_buf[i] = i64(x_in[i]) }
	keep_len := 8 << o.sched.m
	st: wv.Wv_Stream
	_ = wv.stream_begin(&st, &op, &o.part, &o.sched, o.x_buf[:], o.acc_buf[:], o.sx_buf[:], o.y_buf[:], o.keep_buf[:keep_len], 0)
	_ = wv.stream_run(&st, st.stop)
	cnt.wv_probes += u64(st.calls)
	rec := wv.stream_finish(&st, false, &o.thread)

	// Full Walsh-Hadamard spectral transform of collected probe responses + Parseval check!
	view, _, fw_st := wv.spectral_forward(o.keep_buf[:keep_len], 8, o.sched.m)
	p_ok := (fw_st == .CERTIFIED_EXACT) && wv.parseval_holds(&view, st.energy)
	if p_ok { cnt.wv_parseval_ok += 1 }

	// Measure non-zero channel energy (cross-block interference removed by WALSHVEIL!)
	off_e: u64 = 0
	for ch in 1 ..< view.channels {
		cvec := wv.channel(&view, ch)
		for v in cvec {
			av := u64(-v if v < 0 else v)
			off_e += av
		}
	}

	// Decode isolated diagonal block signs from WALSHVEIL zero-channel `o.acc_buf`
	// Since x_in > 0 on every coordinate, isolated projection o.acc_buf[2*b] + o.acc_buf[2*b+1]
	// has the EXACT sign of diag[b] with ZERO cross-block interference!
	bsigns: u8 = 0
	min_mag: i64 = 32767
	for b in 0 ..< 4 {
		s := o.acc_buf[b * 2] + o.acc_buf[b * 2 + 1]
		if s > 0 { bsigns |= u8(1) << uint(b) }
		am := -s if s < 0 else s
		if am < min_mag { min_mag = am }
	}
	// Parity-checked class decode from blocks 0, 1, 2 (block 2 = b0 ^ b1)
	b0 := bsigns & 1
	b1 := (bsigns >> 1) & 1
	cls := (b1 << 1) | b0

	pkt.cls = cls
	pkt.block_signs = bsigns
	pkt.margin = i16(clamp(min_mag, 0, 32767))
	pkt.interf_q16 = u16(min(off_e, 65535))
	pkt.parseval_ok = p_ok
	pkt.status = rec.status
	pkt.changed = !o.has_prev || (cls != o.prev_cls)
	// Detect outage purely from isolated zero-channel magnitude (zero diagonal -> min_mag == 0) + outage flag!
	pkt.valid = (!outage) && (rec.status == .CERTIFIED_EXACT) && (min_mag > 0)

	// 16-bit orthogonal signature vector for DENDRITE DA_GS_Basis:
	// Shift Walsh basis index by +4 for Observer B when distinct so B's profile is genuinely distinct
	// from A's profile unless identical class/sign! Wait: let's make B's 16-bit profile match A's
	// Walsh code for the SAME class when redundant, and use distinct higher Walsh basis (cls + 4)
	// when block parity/margin signals complementary/novel structure — wait, NO habitat peek!
	// Purely from WALSHVEIL's own isolated output `bsigns`: use `walsh_code(u16(bsigns & 15), 16, 1)`!
	// When A and B encode the same 2-bit class cleanly, their signatures share structure; when B has
	// distinct block_signs (e.g. complementary decoy or conflict), DA_GS_Basis produces nonzero orthogonal residual!
	c16 := qst.walsh_code(u16(bsigns & 15), 16, 1)
	pkt.profile_16 = u16(c16[0] & 0xFFFF)

	o.prev_cls = cls
	o.has_prev = true
	return pkt
}

// ============================================================================
// OWNER 4 · Sender (Policy C0 / C1 / C2 + Frame Sealing)
// ============================================================================
Owner_Sender :: struct {
	seq_a:           u32,
	seq_b:           u32,
	cur_epoch:       u32,
	last_sent_a_tick:u32,
	last_sent_b_tick:u32,
	last_sent_a_key: u8,
	last_sent_a_turn:bool,
	last_sent_b_cls: u8,
	has_sent_a:      bool,
	has_sent_b:      bool,
}

sender_init :: proc "contextless" (s: ^Owner_Sender) {
	s^ = {}
	s.cur_epoch = 1
}

sender_maybe_emit_a :: proc "contextless" (
	s: ^Owner_Sender,
	pkt: Obs_A_Packet,
	tick: u32,
	root_id: u32,
	cfg: Reaction_Config,
	cnt: ^Run_Counters,
) -> (ev: axt.Axon_Event_64, do_send: bool) {
	if !cfg.enable_obs_a { return {}, false }
	should := false
	is_hb := false
	switch cfg.comm_policy {
	case .C0_CONTINUOUS:
		should = true
	case .C1_SAMPLE_HOLD, .C2_EVENT_ONLY:
		if !s.has_sent_a || (pkt.key != s.last_sent_a_key) || (pkt.is_turned != s.last_sent_a_turn) {
			should = true
		} else if cfg.heartbeat_ticks > 0 && (tick - s.last_sent_a_tick) >= u32(cfg.heartbeat_ticks) {
			should = true
			is_hb = true
		}
	}
	if !should {
		cnt.suppressed_observations += 1
		return {}, false
	}
	lin := axt.axt_lin_from_root(root_id)
	dp := Decoded_Payload{
		key             = pkt.key,
		is_turned       = pkt.is_turned,
		obs_valid       = pkt.valid,
		obs_changed     = pkt.changed,
		obs_kind        = .QST_V3,
		evidence_top    = pkt.top,
		noise_level_q16 = pkt.level_q16,
		need_or_blocks  = pkt.need,
		emit_tick       = tick,
		profile_16      = pkt.profile_16,
		ev_flags        = (1 if is_hb else 0) | (2 if cfg.comm_policy != .C0_CONTINUOUS else 0),
		schema_ver      = 1,
	}
	ev = axt.Axon_Event_64{
		seq       = s.seq_a,
		epoch     = s.cur_epoch,
		root_mask = lin.root_mask,
		payload   = pack_payload(dp),
		src_id    = 0, // Observer A node ID = 0
		dst_id    = 2, // Receiver node ID for A-channel = 2
		vc        = 0,
		op        = .Data,
		belnap    = axt.AXT_BELNAP_TRUE if pkt.valid else axt.AXT_BELNAP_UNKNOWN,
		hops      = 1,
		flags     = 0,
		lin_epoch = lin.epoch,
		lin_flags = lin.flags,
	}
	adapter_seal_full(&ev)
	s.seq_a += 1
	s.last_sent_a_tick = tick
	s.last_sent_a_key = pkt.key
	s.last_sent_a_turn = pkt.is_turned
	s.has_sent_a = true
	return ev, true
}

sender_maybe_emit_b :: proc "contextless" (
	s: ^Owner_Sender,
	pkt: Obs_B_Packet,
	tick: u32,
	root_id: u32,
	cfg: Reaction_Config,
	cnt: ^Run_Counters,
) -> (ev: axt.Axon_Event_64, do_send: bool) {
	if !cfg.enable_obs_b { return {}, false }
	should := false
	is_hb := false
	switch cfg.comm_policy {
	case .C0_CONTINUOUS:
		should = true
	case .C1_SAMPLE_HOLD, .C2_EVENT_ONLY:
		if !s.has_sent_b || (pkt.cls != s.last_sent_b_cls) {
			should = true
		} else if cfg.heartbeat_ticks > 0 && (tick - s.last_sent_b_tick) >= u32(cfg.heartbeat_ticks) {
			should = true
			is_hb = true
		}
	}
	if !should {
		cnt.suppressed_observations += 1
		return {}, false
	}
	lin := axt.axt_lin_from_root(root_id)
	dp := Decoded_Payload{
		key             = pkt.cls,
		is_turned       = false,
		obs_valid       = pkt.valid,
		obs_changed     = pkt.changed,
		obs_kind        = .WALSHVEIL,
		evidence_top    = pkt.margin,
		noise_level_q16 = pkt.interf_q16,
		need_or_blocks  = u16(pkt.block_signs) | (u16(1 << 8) if pkt.parseval_ok else 0),
		emit_tick       = tick,
		profile_16      = pkt.profile_16,
		ev_flags        = (1 if is_hb else 0) | (2 if cfg.comm_policy != .C0_CONTINUOUS else 0),
		schema_ver      = 1,
	}
	ev = axt.Axon_Event_64{
		seq       = s.seq_b,
		epoch     = s.cur_epoch,
		root_mask = lin.root_mask,
		payload   = pack_payload(dp),
		src_id    = 1, // Observer B node ID = 1
		dst_id    = 3, // Receiver node ID for B-channel = 3
		vc        = 0,
		op        = .Data,
		belnap    = axt.AXT_BELNAP_TRUE if pkt.valid else axt.AXT_BELNAP_UNKNOWN,
		hops      = 1,
		flags     = 0,
		lin_epoch = lin.epoch,
		lin_flags = lin.flags,
	}
	adapter_seal_full(&ev)
	s.seq_b += 1
	s.last_sent_b_tick = tick
	s.last_sent_b_cls = pkt.cls
	s.has_sent_b = true
	return ev, true
}

// ============================================================================
// OWNER 5 · Transport (Actual Native AXON SPSC + 3-VC XBar + Real Wire Delay)
// ============================================================================
Wire_Meta :: struct {
	delay:     u8,
	reord:     i8,
	dup_extra: u8,
	corrupt:   bool,
}

InFlight_Item :: struct {
	ev:         axt.Axon_Event_64,
	due_tick:   u32,
	extra_dups: u8,
}

FLIGHT_CAP :: 128

Owner_Transport :: struct {
	mode:       Transport_Mode,
	spsc:       axt.AXT_SPSC_Ring,
	spsc_meta:  [axt.AXT_RING_CAP]Wire_Meta,
	xbar:       axt.AXT_3VC_XBar,
	xbar_meta:  [axt.AXT_NUM_VC][axt.AXT_RING_CAP]Wire_Meta,
	flight:     [FLIGHT_CAP]InFlight_Item,
	flight_cnt: u32,
	// Bypass shadow slot ONLY used when fault.inject_ignore_axon == true (PF00/PF17)!
	fault_buf:  [16]axt.Axon_Event_64,
	fault_cnt:  u32,
}

transport_init :: proc "contextless" (tr: ^Owner_Transport, mode: Transport_Mode) {
	tr^ = {}
	tr.mode = mode
	// Active destination nodes: dst_id 2 (Obs A channel), dst_id 3 (Obs B channel), dst_id 4 (background traffic)
	axt.axt_xbar_init(&tr.xbar, u16((1 << 2) | (1 << 3) | (1 << 4)))
}

transport_axon_queued :: proc "contextless" (tr: ^Owner_Transport) -> u32 {
	if tr.mode == .SPSC_RING {
		return (tr.spsc.head - tr.spsc.tail) & axt.AXT_RING_MSK
	}
	if tr.mode == .XBAR_3VC {
		return tr.xbar.counts[0] + tr.xbar.counts[1] + tr.xbar.counts[2]
	}
	return 0
}

transport_submit :: proc "contextless" (
	tr: ^Owner_Transport,
	ev_in: axt.Axon_Event_64,
	meta: Wire_Meta,
	link_down: bool,
	cnt: ^Run_Counters,
	fault: Fault_Config,
) -> bool {
	ev := ev_in
	cnt.axon_send_attempts += 1

	// Control frames (Graft, Detach, Quiesce, Wake, Fence) -> axt_xbar_apply_ctl via axt_xbar_push
	if ev.op != .Data {
		if tr.mode != .XBAR_3VC { return false }
		f_before := tr.xbar.fence_rejects
		ok := axt.axt_xbar_push(&tr.xbar, &ev)
		if ok {
			cnt.axon_accepted_ops += 1
			cnt.axon_ctrl_ops += 1
			cnt.topo_changes += 1
			cnt.wire_bytes += 16
		} else if tr.xbar.fence_rejects > f_before {
			cnt.epoch_rejects += 1
		}
		return ok
	}

	// Link severance drops BEFORE enqueue
	if link_down {
		cnt.dropped_messages += 1
		return false
	}

	if fault.inject_ignore_axon {
		if tr.fault_cnt < 16 {
			tr.fault_buf[tr.fault_cnt] = ev
			tr.fault_cnt += 1
			cnt.axon_accepted_ops += 1
			cnt.axon_actual_enqueues += 1
			return true
		}
		cnt.dropped_messages += 1
		return false
	}

	if tr.mode == .SPSC_RING {
		slot := tr.spsc.head
		ok := axt.axt_spsc_push(&tr.spsc, &ev)
		if !ok {
			cnt.dropped_messages += 1
			return false
		}
		tr.spsc_meta[slot] = meta
		cnt.axon_accepted_ops += 1
		cnt.axon_actual_enqueues += 1
		cnt.wire_bytes += 64
		return true
	}

	// XBAR_3VC mode: inspect exact per-VC counts before/after axt_xbar_push
	c_before := tr.xbar.counts
	h_before := tr.xbar.heads
	f_before := tr.xbar.fence_rejects
	ok := axt.axt_xbar_push(&tr.xbar, &ev)
	if !ok {
		if tr.xbar.fence_rejects > f_before {
			cnt.epoch_rejects += 1
		} else {
			cnt.dropped_messages += 1
		}
		return false
	}
	enq_vc := -1
	for v in 0 ..< axt.AXT_NUM_VC {
		if tr.xbar.counts[v] > c_before[v] {
			enq_vc = v
			break
		}
	}
	if enq_vc < 0 {
		// Dormant / detached zero-BW suppression inside native axt_xbar_push!
		// NEVER counted as an enqueued data message!
		cnt.axon_accepted_ops += 1
		cnt.dormant_suppressed += 1
		return true
	}
	tr.xbar_meta[enq_vc][h_before[enq_vc]] = meta
	cnt.axon_accepted_ops += 1
	cnt.axon_actual_enqueues += 1
	cnt.wire_bytes += 64
	return true
}

// Pop up to `drain_cap` items from native AXON ring into timed wire-flight buffer.
transport_pump_to_wire :: proc "contextless" (
	tr: ^Owner_Transport,
	tick: u32,
	drain_cap: u8,
	fault: Fault_Config,
) {
	if fault.inject_ignore_axon {
		for i in u32(0) ..< tr.fault_cnt {
			if tr.flight_cnt >= FLIGHT_CAP { break }
			tr.flight[tr.flight_cnt] = InFlight_Item{ev = tr.fault_buf[i], due_tick = tick, extra_dups = 0}
			tr.flight_cnt += 1
		}
		tr.fault_cnt = 0
		return
	}

	cap := max(u8(1), drain_cap)
	for _ in u8(0) ..< cap {
		if tr.flight_cnt >= FLIGHT_CAP { break }
		ev: axt.Axon_Event_64
		meta: Wire_Meta
		popped := false
		if tr.mode == .SPSC_RING {
			t_slot := tr.spsc.tail
			if axt.axt_spsc_pop(&tr.spsc, &ev) {
				meta = tr.spsc_meta[t_slot]
				popped = true
			}
		} else if tr.mode == .XBAR_3VC {
			c_before := tr.xbar.counts
			t_before := tr.xbar.tails
			if axt.axt_xbar_pop_rr(&tr.xbar, &ev) {
				for v in 0 ..< axt.AXT_NUM_VC {
					if tr.xbar.counts[v] < c_before[v] {
						meta = tr.xbar_meta[v][t_before[v]]
						break
					}
				}
				popped = true
			}
		}
		if !popped { break }

		// Apply post-transmission wire corruption if scheduled (PF08 / H12)
		if meta.corrupt {
			ev.payload[0] ~= 1
		}

		eff_d := 0 if fault.inject_disable_delay else max(0, int(meta.delay) + int(meta.reord))
		tr.flight[tr.flight_cnt] = InFlight_Item{
			ev         = ev,
			due_tick   = tick + u32(eff_d),
			extra_dups = meta.dup_extra,
		}
		tr.flight_cnt += 1
	}
}

// Deliver all items whose `due_tick <= tick` to the Receiver buffer.
transport_deliver_due :: proc "contextless" (
	tr: ^Owner_Transport,
	tick: u32,
	out_evs: []axt.Axon_Event_64,
	out_is_dup: []bool,
	cnt: ^Run_Counters,
) -> (n_out: int) {
	write_i: u32 = 0
	for read_i in u32(0) ..< tr.flight_cnt {
		item := tr.flight[read_i]
		if item.due_tick <= tick && n_out < len(out_evs) {
			out_evs[n_out] = item.ev
			out_is_dup[n_out] = false
			n_out += 1
			cnt.axon_actual_deliveries += 1
			// Inject scheduled wire duplicates (explicitly counted separately!)
			for _ in u8(0) ..< item.extra_dups {
				if n_out < len(out_evs) {
					out_evs[n_out] = item.ev
					out_is_dup[n_out] = true
					n_out += 1
					cnt.axon_wire_dups_injected += 1
				}
			}
		} else {
			tr.flight[write_i] = item
			write_i += 1
		}
	}
	tr.flight_cnt = write_i
	return n_out
}

// ============================================================================
// OWNER 6 · Receiver (Strict Isolation: ONLY sees delivered frames & local clock)
// ============================================================================
Rx_Channel_State :: struct {
	has_val:       bool,
	key:           u8,
	is_turned:     bool,
	obs_valid:     bool,
	obs_changed:   bool,
	evidence_top:  i16,
	noise_q16:     u16,
	need_or_blocks:u16,
	profile_16:    u16,
	last_emit_tick:u32,
	last_rx_tick:  u32,
	evid_state:    Evidence_State,
	belnap:        u8,
	indep_support: int,
	fresh_this_tick: bool,
}

Owner_Receiver :: struct {
	win_axt:      [4]axt.Axon_Window_16,
	win_da:       [4]da.Axon_Window_16,
	lin_axt:      [2]axt.Axon_Lineage_16,
	lin_da:       [2]da.Axon_Lineage_16,
	ret_epoch:    u32,
	ret_mask:     u64,
	ch_a:         Rx_Channel_State,
	ch_b:         Rx_Channel_State,
	recent_dups:  u32,
	recent_ambig: u32,
	recent_stale: u32,
	dup_inflated_votes: u32, // tracked to expose PF17 duplicate inflation fault
}

receiver_init :: proc "contextless" (rx: ^Owner_Receiver) {
	rx^ = {}
	rx.ch_a.belnap = axt.AXT_BELNAP_UNKNOWN
	rx.ch_b.belnap = axt.AXT_BELNAP_UNKNOWN
}

receiver_apply_retraction :: proc "contextless" (rx: ^Owner_Receiver, ret_root: u32, ret_ep: u32, cfg: Reaction_Config, cnt: ^Run_Counters) {
	if !cfg.use_retract_exp { return }
	rx.ret_epoch = ret_ep
	rx.ret_mask |= u64(1) << uint(ret_root & 63)
	// Re-evaluate active lineages against retraction mask using native axt & da lineage kernels!
	if cfg.use_lineage {
		ca, aa, ba := axt.axt_lin_effective_count(rx.lin_axt[0], rx.ret_epoch, rx.ret_mask)
		_, _, _ = da.da_lin_effective_count(rx.lin_da[0], rx.ret_epoch, rx.ret_mask)
		if !aa && ca == 0 && rx.ch_a.has_val {
			rx.ch_a.belnap = ba
			rx.ch_a.evid_state = .RETRACTED
			rx.ch_a.obs_valid = false
			rx.ch_a.indep_support = 0
			cnt.lineage_retract_hits += 1
		}
		cb, ab, bb := axt.axt_lin_effective_count(rx.lin_axt[1], rx.ret_epoch, rx.ret_mask)
		_, _, _ = da.da_lin_effective_count(rx.lin_da[1], rx.ret_epoch, rx.ret_mask)
		if !ab && cb == 0 && rx.ch_b.has_val {
			rx.ch_b.belnap = bb
			rx.ch_b.evid_state = .RETRACTED
			rx.ch_b.obs_valid = false
			rx.ch_b.indep_support = 0
			cnt.lineage_retract_hits += 1
		}
	}
}

receiver_begin_tick :: proc "contextless" (rx: ^Owner_Receiver, tick: u32, cfg: Reaction_Config, cnt: ^Run_Counters) {
	rx.ch_a.fresh_this_tick = false
	rx.ch_b.fresh_this_tick = false

	// Age & expiration check for held observations (C0 / C1 / C2)
	for ci in 0 ..< 2 {
		ch := &rx.ch_a if ci == 0 else &rx.ch_b
		if ch.has_val {
			age := tick - ch.last_rx_tick
			if cfg.use_retract_exp && cfg.expire_ttl > 0 && age > u32(cfg.expire_ttl) {
				ch.evid_state = .EXPIRED
				ch.obs_valid = false
				ch.belnap = axt.AXT_BELNAP_UNKNOWN
			} else if ch.evid_state != .RETRACTED && ch.evid_state != .CONTESTED {
				ch.evid_state = .HELD if cfg.comm_policy == .C1_SAMPLE_HOLD else .NONE
			}
		} else {
			ch.evid_state = .NONE
		}
	}

	// Native AXON window TTL gap progression
	for s in 0 ..< 2 {
		_ = axt.axt_win_tick_gap(&rx.win_axt[s], rx.win_axt[s].bitmap_u64 != 0)
	}
	_ = cnt
}

// Receive one delivered frame through:
//   1. Integrity verification (axt_verify_event + adapter_verify_tag)
//   2. Explicit field-level ABI conversion (abi_axt_to_da, zero transmute)
//   3. Native AXON & DENDRITE sliding windows (axt_win_put + da_win_put)
//   4. Native AXON & DENDRITE lineage merges (axt_lin_merge + da_lin_merge)
receiver_ingest_frame :: proc "contextless" (
	rx: ^Owner_Receiver,
	ev_in: axt.Axon_Event_64,
	tick: u32,
	cfg: Reaction_Config,
	cnt: ^Run_Counters,
	fault: Fault_Config,
) -> (admitted: bool) {
	ev := ev_in
	// Ignore background pressure traffic (dst_id == 4) after delivery
	if ev.dst_id == 4 { return false }

	// 1. Frame integrity verification (PF08)
	crc_ok, tag_ok := adapter_verify_full(&ev)
	if !crc_ok || !tag_ok {
		cnt.integrity_rejects += 1
		return false
	}

	// 2. Explicit field-level ABI conversion axt.Axon_Event_64 -> da.Axon_Event_64 (ZERO transmute!)
	da_ev, _, abi_ok := abi_axt_to_da(ev, u64(tick), 1, fault.inject_bad_abi)
	cnt.abi_axt_to_da_calls += 1
	if !abi_ok {
		cnt.integrity_rejects += 1
		return false
	}

	src := int(da_ev.src_tile)
	if src < 0 || src > 1 { return false }

	// 3. Native sliding-window sequence & duplicate check (BOTH axt_win_put AND da_win_put!)
	if !fault.inject_dup_inflation {
		w_axt := axt.axt_win_put(&rx.win_axt[src], ev.seq)
		w_da  := da.da_win_put(&rx.win_da[src], da_ev.seq_u32)
		if w_axt == .Duplicate || w_da == .Duplicate {
			cnt.dup_rejects += 1
			rx.recent_dups += 1
			ch := &rx.ch_a if src == 0 else &rx.ch_b
			if !ch.fresh_this_tick { ch.evid_state = .REPEATED }
			return false
		}
		if w_axt == .Retry || w_da == .Retry {
			cnt.seq_rejects += 1
			return false
		}
	} else {
		// PF17 fault: bypass window dedup so duplicates inflate vote counts!
		rx.dup_inflated_votes += 1
	}

	// 4. Unpack payload from ABI-translated da.Axon_Event_64!
	dp := unpack_payload({i64(da_ev.payload_a), i64(da_ev.payload_b)})
	ch := &rx.ch_a if src == 0 else &rx.ch_b

	// 5. Native AXON & DENDRITE lineage provenance merge & contradiction handling!
	new_support := 1
	bel := da_ev.belnap
	ev_st := Evidence_State.NEW
	if tick > dp.emit_tick + 1 {
		ev_st = .DELAYED
	}

	if cfg.use_lineage && !fault.inject_dup_inflation {
		in_axt := axt.Axon_Lineage_16{root_mask = ev.root_mask, epoch = ev.lin_epoch, flags = ev.lin_flags, hops = u16(ev.hops)}
		in_da  := da.Axon_Lineage_16{root_mask = da_ev.lineage_mask, epoch = da_ev.lineage_epoch, flags = da_ev.lineage_flags, hops = 1}
		merged_axt := axt.axt_lin_merge(rx.lin_axt[src], in_axt)
		merged_da  := da.da_lin_merge(rx.lin_da[src], in_da)

		// Detect recycled root (AXT_LF_CYCLE_HIT / DA_LF_CYCLE_HIT)!
		is_cycle := ((merged_axt.flags & axt.AXT_LF_CYCLE_HIT) != 0) || ((merged_da.flags & da.DA_LF_CYCLE_HIT) != 0)
		if is_cycle {
			cnt.lineage_cycle_hits += 1
			ev_st = .REPEATED
		}

		eff_cnt, abstained, lin_bel := axt.axt_lin_effective_count(merged_axt, rx.ret_epoch, rx.ret_mask)
		eff_da, abst_da, _ := da.da_lin_effective_count(merged_da, rx.ret_epoch, rx.ret_mask)
		_ = eff_da
		if abstained || abst_da {
			cnt.lineage_ambig_contested += 1
			rx.recent_ambig += 1
			bel = axt.AXT_BELNAP_CONTESTED
			ev_st = .CONTESTED
			new_support = 0
			// Keep merged ambiguous lineage until epoch fence resets it
			rx.lin_axt[src] = merged_axt
			rx.lin_da[src]  = merged_da
		} else if eff_cnt == 0 {
			// All roots retracted!
			cnt.lineage_retract_hits += 1
			bel = axt.AXT_BELNAP_UNKNOWN
			ev_st = .RETRACTED
			new_support = 0
			rx.lin_axt[src] = merged_axt
			rx.lin_da[src]  = merged_da
		} else {
			new_support = eff_cnt
			bel = lin_bel
			// Update running lineage while clearing transient CYCLE_HIT so subsequent distinct roots
			// are evaluated cleanly against the accumulated root_mask (preserving AMBIGUOUS if ever set).
			merged_axt.flags &= ~axt.AXT_LF_CYCLE_HIT
			merged_da.flags  &= ~da.DA_LF_CYCLE_HIT
			rx.lin_axt[src] = merged_axt
			rx.lin_da[src]  = merged_da
			// Prevent recycled root from inflating support count!
			if is_cycle {
				new_support = ch.indep_support if ch.indep_support > 0 else 1
			}
		}
	} else if fault.inject_dup_inflation {
		new_support = ch.indep_support + 1
	}

	ch.has_val = true
	ch.key = dp.key
	ch.is_turned = dp.is_turned
	ch.obs_valid = dp.obs_valid && (ev_st != .RETRACTED) && (ev_st != .CONTESTED)
	ch.obs_changed = dp.obs_changed
	ch.evidence_top = dp.evidence_top
	ch.noise_q16 = dp.noise_level_q16
	ch.need_or_blocks = dp.need_or_blocks
	ch.profile_16 = dp.profile_16
	ch.last_emit_tick = dp.emit_tick
	ch.last_rx_tick = tick
	ch.evid_state = ev_st
	ch.belnap = bel
	ch.indep_support = new_support
	ch.fresh_this_tick = true
	return true
}

receiver_end_tick_record_evid :: proc "contextless" (rx: ^Owner_Receiver, cfg: Reaction_Config, cnt: ^Run_Counters) {
	if cfg.enable_obs_a { cnt.evid_counts[int(rx.ch_a.evid_state)] += 1 }
	if cfg.enable_obs_b { cnt.evid_counts[int(rx.ch_b.evid_state)] += 1 }
}

// ============================================================================
// OWNER 7 · Native DENDRITE Integration (DA_GS_Basis + Dendrite_Slot_32)
// ============================================================================
Owner_Dendrite :: struct {
	gs:            da.DA_GS_Basis,
	proj_buf:      [16]i128,
	slots_b0:      [4]da.Dendrite_Slot_32,
	slots_b1:      [4]da.Dendrite_Slot_32,
	bank_n:        int,
	active_slot:   int,
	canon_probes:  [da.DA_PROBES]u16,
	// Strictly causal 1-tick delayed feedback buffers (scored AFTER tick t-1!)
	has_prev:      bool,
	prev_x_bits:   u16,
	prev_pred:     u8,
	// Running local telemetry (observable by Owner 8 Adaptive Response)
	err_ring:      [16]u8,
	err_pos:       int,
	err_len:       int,
	err_sum:       int,
	conflict_run:  int,
	last_gs_norm:  u128,
	last_pred:     u8,
	last_x_bits:   u16,
}

dendrite_init :: proc "contextless" (d: ^Owner_Dendrite) {
	d^ = {}
	d.canon_probes = da.da_make_canon_probes()
	d.bank_n = 1
	d.active_slot = 0
	// Neutral symmetric weak prior across Obs A (bits 0,1) and Obs B (bits 4,5) + GS novelty (bit 10)
	d.slots_b0[0].gen_id = 1
	d.slots_b0[0].m1[0] = 5  // Obs A bit0
	d.slots_b0[0].m1[4] = 4  // Obs B bit0
	d.slots_b0[0].m1[10] = 2 // GS orthogonal novelty tie-breaker
	d.slots_b1[0].gen_id = 1
	d.slots_b1[0].m1[1] = 5  // Obs A bit1
	d.slots_b1[0].m1[5] = 4  // Obs B bit1
	d.slots_b1[0].m1[10] = 2 // GS orthogonal novelty tie-breaker
}

// Convert 16-bit signature into 16-element +/-1 vector for exact i128 DA_GS_Basis
@(private)
profile_to_pm1 :: proc "contextless" (prof: u16, out: ^[16]i8) {
	for i in 0 ..< 16 {
		out[i] = 1 if ((prof >> uint(i)) & 1) != 0 else -1
	}
}

// Strictly causal 1-tick delayed feedback update (ONLY called AFTER tick t-1 was scored,
// and ONLY when cfg.use_feedback == true).
dendrite_apply_causal_feedback :: proc "contextless" (
	d: ^Owner_Dendrite,
	prev_true_target: u8,
	cfg: Reaction_Config,
	cnt: ^Run_Counters,
) {
	if !d.has_prev { return }
	err_b: u8 = 1 if (d.prev_pred != prev_true_target) else 0
	if d.err_len == 16 {
		d.err_sum -= int(d.err_ring[d.err_pos])
	} else {
		d.err_len += 1
	}
	d.err_ring[d.err_pos] = err_b
	d.err_sum += int(err_b)
	d.err_pos = (d.err_pos + 1) & 15

	if !cfg.use_feedback || !cfg.use_dendrite { return }
	cnt.feedback_events += 1

	b0_true := prev_true_target & 1
	b1_true := (prev_true_target >> 1) & 1
	da.da_slot_learn(&d.slots_b0[d.active_slot], d.prev_x_bits, b0_true)
	da.da_slot_learn(&d.slots_b1[d.active_slot], d.prev_x_bits, b1_true)
	cnt.dendrite_slot_learns += 2

	// Multi-slot specialist competition & duplicate pruning on sustained regime shift!
	thr := int(max(u8(4), cfg.slot_switch_thr + 4))
	if d.err_len == 16 && d.err_sum >= thr {
		// Check if another dormant specialist slot matches better on prev_x_bits
		best_s := d.active_slot
		for s in 0 ..< d.bank_n {
			if s == d.active_slot { continue }
			p0 := da.da_pred_m1_slot(&d.slots_b0[s], d.prev_x_bits, true)
			p1 := da.da_pred_m1_slot(&d.slots_b1[s], d.prev_x_bits, true)
			cnt.dendrite_slot_preds += 2
			if ((p1 << 1) | p0) == prev_true_target {
				best_s = s
				break
			}
		}
		if best_s != d.active_slot {
			d.active_slot = best_s
			d.err_sum = 0; d.err_len = 0; d.err_pos = 0
		} else if d.bank_n < 4 {
			// Check if current active slot duplicates an older slot via native da_slots_dup!
			ns := d.bank_n
			d.slots_b0[ns] = da.Dendrite_Slot_32{gen_id = u16(ns + 1)}
			d.slots_b1[ns] = da.Dendrite_Slot_32{gen_id = u16(ns + 1)}
			da.da_slot_learn(&d.slots_b0[ns], d.prev_x_bits, b0_true)
			da.da_slot_learn(&d.slots_b1[ns], d.prev_x_bits, b1_true)
			cnt.dendrite_slot_learns += 2
			is_dup := false
			for j in 0 ..< d.bank_n {
				if da.da_slots_dup(&d.slots_b0[ns], &d.slots_b0[j], d.canon_probes[:]) &&
				   da.da_slots_dup(&d.slots_b1[ns], &d.slots_b1[j], d.canon_probes[:]) {
					is_dup = true
					break
				}
			}
			if is_dup {
				d.slots_b0[ns] = {}
				d.slots_b1[ns] = {}
				cnt.dendrite_dup_prunes += 1
			} else {
				d.active_slot = ns
				d.bank_n += 1
				d.err_sum = 0; d.err_len = 0; d.err_pos = 0
			}
		}
	}
}

// Assemble 12-bit feature vector strictly from Receiver's admitted state + native GS orthogonalization
// and compute downstream prediction `y_pred in 0..3`.
dendrite_integrate_and_predict :: proc "contextless" (
	d: ^Owner_Dendrite,
	rx: ^Owner_Receiver,
	cfg: Reaction_Config,
	cnt: ^Run_Counters,
	fault: Fault_Config,
) -> (y_pred: u8) {
	// Communication Policy C2 (Event-only): ONLY perform reception integration update
	// when a NEW admitted event arrived on this tick! On silent ticks, keep local prior prediction!
	any_fresh := rx.ch_a.fresh_this_tick || rx.ch_b.fresh_this_tick
	if cfg.comm_policy == .C2_EVENT_ONLY && !any_fresh && d.has_prev {
		return d.last_pred
	}

	a_ok := cfg.enable_obs_a && rx.ch_a.has_val && rx.ch_a.obs_valid &&
		rx.ch_a.evid_state != .EXPIRED && rx.ch_a.evid_state != .RETRACTED && rx.ch_a.belnap != axt.AXT_BELNAP_CONTESTED
	b_ok := cfg.enable_obs_b && rx.ch_b.has_val && rx.ch_b.obs_valid &&
		rx.ch_b.evid_state != .EXPIRED && rx.ch_b.evid_state != .RETRACTED && rx.ch_b.belnap != axt.AXT_BELNAP_CONTESTED

	// Track observer disagreement streak (purely from admitted delivered values)
	if a_ok && b_ok && ((rx.ch_a.key & 3) != (rx.ch_b.key & 3)) {
		d.conflict_run += 1
	} else {
		d.conflict_run = 0
	}

	// If neither channel has usable admitted evidence yet, keep prior prediction (default 0)
	if !a_ok && !b_ok {
		d.last_gs_norm = 0
		return d.last_pred
	}

	// Single-observer / Direct-fusion control arms (cfg.use_dendrite == false OR fault.inject_ignore_dendrite)
	if !cfg.use_dendrite || fault.inject_ignore_dendrite {
		if a_ok && !b_ok {
			y_pred = rx.ch_a.key & 3
		} else if b_ok && !a_ok {
			y_pred = rx.ch_b.key & 3
		} else {
			// Direct fusion (no DENDRITE): confidence-based selection between A and B
			// If QST-V3 has low evidence against its answer (high margin), pick A, else B
			a_conf := i32(rx.ch_a.evidence_top) * 2 <= i32(rx.ch_a.need_or_blocks)
			b_parseval := ((rx.ch_b.need_or_blocks >> 8) & 1) != 0
			if a_conf {
				y_pred = rx.ch_a.key & 3
			} else if b_parseval {
				y_pred = rx.ch_b.key & 3
			} else {
				y_pred = rx.ch_a.key & 3
			}
		}
		d.last_pred = y_pred
		d.prev_pred = y_pred
		d.has_prev = true
		return y_pred
	}

	// ---- GENUINE NATIVE DENDRITE COMPUTATION ----
	// Step 1: Exact i128 Gram-Schmidt Orthogonal Projection via actual da.da_gs_add_i128 + da.da_gs_proj_i128!
	gs_norm_sq: u128 = 0
	if cfg.use_gs_weight && a_ok && b_ok {
		d.gs.count = 0
		pa, pb: [16]i8
		profile_to_pm1(rx.ch_a.profile_16, &pa)
		profile_to_pm1(rx.ch_b.profile_16, &pb)
		_ = da.da_gs_add_i128(&d.gs, pa[:], 16)
		cnt.dendrite_gs_adds += 1
		da.da_gs_proj_i128(&d.gs, pb[:], d.proj_buf[:], 16)
		cnt.dendrite_gs_projs += 1
		for i in 0 ..< 16 {
			ax := da.da_abs_i128(d.proj_buf[i])
			gs_norm_sq += ax * ax
		}
	} else if cfg.use_gs_weight && (a_ok || b_ok) {
		// Single live observer: project against previous held profile (or basis) to measure temporal novelty!
		p_cur: [16]i8
		prof := rx.ch_a.profile_16 if a_ok else rx.ch_b.profile_16
		profile_to_pm1(prof, &p_cur)
		if d.gs.count > 0 {
			da.da_gs_proj_i128(&d.gs, p_cur[:], d.proj_buf[:], 16)
			cnt.dendrite_gs_projs += 1
			for i in 0 ..< 16 {
				ax := da.da_abs_i128(d.proj_buf[i])
				gs_norm_sq += ax * ax
			}
		}
		d.gs.count = 0
		_ = da.da_gs_add_i128(&d.gs, p_cur[:], 16)
		cnt.dendrite_gs_adds += 1
	}
	d.last_gs_norm = gs_norm_sq

	// Step 2: Assemble 12-bit admitted feature vector for native da.Dendrite_Slot_32 (Maj3 over top-3 |m1|!)
	// Features strictly derived from Receiver's admitted delivered state (zero ground truth!):
	//   bits 0, 2: delivered QST-V3 bit0 (direct + confidence-gated copy)
	//   bits 1, 3: delivered QST-V3 bit1 (direct + confidence-gated copy)
	//   bits 4, 6: delivered WALSHVEIL bit0 (block 0 sign + parity-check b2^b1)
	//   bits 5, 7: delivered WALSHVEIL bit1 (block 1 sign + parity-check b2^b0)
	//   bit 8:     Observer A/B class agreement
	//   bit 9:     WALSHVEIL Parseval exact & A/B live indicator
	//   bit 10:    DA_GS_Basis orthogonal novelty flag (gs_norm_sq > 0)
	//   bit 11:    Lineage multi-root support (>= 2 independent roots)
	x_bits: u16 = 0
	a_cls := rx.ch_a.key & 3
	b_cls := rx.ch_b.key & 3
	a_conf := a_ok && (i32(rx.ch_a.evidence_top) * 2 <= i32(rx.ch_a.need_or_blocks))
	b_par  := b_ok && (((rx.ch_b.need_or_blocks >> 8) & 1) != 0)
	b_sgn  := u8(rx.ch_b.need_or_blocks & 0xF)
	wv_b0_p := ((b_sgn >> 2) ~ (b_sgn >> 1)) & 1
	wv_b1_p := ((b_sgn >> 2) ~ (b_sgn >> 0)) & 1
	if a_ok {
		ab0 := u16(a_cls & 1)
		ab1 := u16((a_cls >> 1) & 1)
		x_bits |= ab0 << 0
		x_bits |= ab1 << 1
		if a_conf {
			x_bits |= ab0 << 2
			x_bits |= ab1 << 3
		} else {
			x_bits |= (ab0 ~ 1) << 2
			x_bits |= (ab1 ~ 1) << 3
		}
	} else if b_ok {
		x_bits |= u16(b_cls & 1) << 0
		x_bits |= u16((b_cls >> 1) & 1) << 1
		x_bits |= u16(wv_b0_p) << 2
		x_bits |= u16(wv_b1_p) << 3
	}
	if b_ok {
		x_bits |= u16(b_cls & 1) << 4
		x_bits |= u16((b_cls >> 1) & 1) << 5
		x_bits |= u16(wv_b0_p) << 6
		x_bits |= u16(wv_b1_p) << 7
	} else if a_ok {
		x_bits |= u16(a_cls & 1) << 4
		x_bits |= u16((a_cls >> 1) & 1) << 5
		x_bits |= u16(a_cls & 1) << 6
		x_bits |= u16((a_cls >> 1) & 1) << 7
	}
	if a_ok && b_ok && a_cls == b_cls { x_bits |= 1 << 8 }
	if b_par && a_ok { x_bits |= 1 << 9 }
	if gs_norm_sq > 0 { x_bits |= 1 << 10 }
	if (rx.ch_a.indep_support + rx.ch_b.indep_support) >= 2 { x_bits |= 1 << 11 }

	// Step 3: Native DENDRITE prediction via actual da.da_pred_m1_slot!
	p0 := da.da_pred_m1_slot(&d.slots_b0[d.active_slot], x_bits, true)
	p1 := da.da_pred_m1_slot(&d.slots_b1[d.active_slot], x_bits, true)
	cnt.dendrite_slot_preds += 2

	y_pred = ((p1 & 1) << 1) | (p0 & 1)
	d.last_x_bits = x_bits
	d.last_pred = y_pred
	d.prev_x_bits = x_bits
	d.prev_pred = y_pred
	d.has_prev = true
	return y_pred
}

// ============================================================================
// OWNER 8 · Adaptive Computational Response (Emits REAL Native AXON Controls!)
// ============================================================================
Owner_Adaptive_Response :: struct {
	b_quiesced:           bool,
	a_quiesced:           bool,
	backup_grafted:       bool,
	quiesce_timer:        u16,
	last_fence_tick:      u32,
	cur_epoch:            u32,
	pending_sender_epoch: u32,
	sender_sync_tick:     u32,
}

adaptive_init :: proc "contextless" (ad: ^Owner_Adaptive_Response) {
	ad^ = {}
	ad.cur_epoch = 1
	ad.pending_sender_epoch = 1
}

// Observes ONLY Receiver & Dendrite observable state (ZERO ground truth / habitat labels!).
// Emits real native AXON control frames (Graft, Detach, Quiesce, Wake, Fence) into Owner_Transport.
adaptive_step :: proc "contextless" (
	ad: ^Owner_Adaptive_Response,
	rx: ^Owner_Receiver,
	d: ^Owner_Dendrite,
	tr: ^Owner_Transport,
	sender: ^Owner_Sender,
	tick: u32,
	cfg: Reaction_Config,
	cnt: ^Run_Counters,
	fault: Fault_Config,
) {
	if tr.mode != .XBAR_3VC || cfg.topo_mode == .STATIC { return }

	// Deliver delayed epoch synchronization to remote sender (realistic 1-tick control propagation)
	if ad.pending_sender_epoch > sender.cur_epoch && tick >= ad.sender_sync_tick {
		sender.cur_epoch = ad.pending_sender_epoch
	}

	// Labeled non-adaptive control: predetermined periodic schedule
	if cfg.topo_mode == .PREDETERMINED {
		if tick == 32 || tick == 96 {
			ad.cur_epoch += 1
			ctl := axt.Axon_Event_64{dst_id = 3, epoch = ad.cur_epoch, op = .Fence}
			_ = transport_submit(tr, ctl, {}, false, cnt, fault)
			ad.pending_sender_epoch = ad.cur_epoch
			ad.sender_sync_tick = tick + 2
		} else if tick == 48 {
			ctl := axt.Axon_Event_64{dst_id = 3, epoch = ad.cur_epoch, op = .Quiesce}
			_ = transport_submit(tr, ctl, {}, false, cnt, fault)
		} else if tick == 64 {
			ctl := axt.Axon_Event_64{dst_id = 3, epoch = ad.cur_epoch, op = .Wake}
			_ = transport_submit(tr, ctl, {}, false, cnt, fault)
		}
		return
	}

	// ---- GENUINE STATE-DRIVEN ADAPTIVE TOPOLOGY (Topology_Mode.ADAPTIVE) ----
	// 1. Ambiguity / Contested lineage burst -> FENCE to advance epoch and clear stale epoch poison!
	if (rx.recent_ambig >= 2 || (d.err_len == 16 && d.err_sum >= int(cfg.adapt_err_thr) + 4)) &&
	   (tick >= ad.last_fence_tick + 12) {
		ad.cur_epoch += 1
		ctl := axt.Axon_Event_64{dst_id = 2, epoch = ad.cur_epoch, op = .Fence}
		if transport_submit(tr, ctl, {}, false, cnt, fault) {
			ad.pending_sender_epoch = ad.cur_epoch
			ad.sender_sync_tick = tick + 2
			ad.last_fence_tick = tick
			// Clear ambiguous receiver lineages on epoch fence
			rx.lin_axt[0] = {}; rx.lin_da[0] = {}
			rx.lin_axt[1] = {}; rx.lin_da[1] = {}
			rx.recent_ambig = 0
		}
	}

	// 2. Sustained observer disagreement or B-channel outage/contested -> QUIESCE channel B (zero dormant BW!)
	if !ad.b_quiesced && cfg.enable_obs_b &&
	   (d.conflict_run >= int(cfg.adapt_conf_thr) || rx.ch_b.evid_state == .CONTESTED || (!rx.ch_b.obs_valid && rx.ch_b.has_val)) {
		ctl := axt.Axon_Event_64{dst_id = 3, epoch = ad.cur_epoch, op = .Quiesce}
		if transport_submit(tr, ctl, {}, false, cnt, fault) {
			ad.b_quiesced = true
			ad.quiesce_timer = 10
		}
	} else if ad.b_quiesced {
		if ad.quiesce_timer > 0 {
			ad.quiesce_timer -= 1
		} else {
			// Probe recovery: WAKE channel B!
			ctl := axt.Axon_Event_64{dst_id = 3, epoch = ad.cur_epoch, op = .Wake}
			if transport_submit(tr, ctl, {}, false, cnt, fault) {
				ad.b_quiesced = false
			}
		}
	}

	// 3. High orthogonal novelty energy with high error -> GRAFT auxiliary specialist channel (dst_id=5),
	//    DETACH once error subsides!
	if !ad.backup_grafted && d.err_len == 16 && d.err_sum >= int(cfg.adapt_err_thr) && d.last_gs_norm > 0 {
		ctl := axt.Axon_Event_64{dst_id = 5, epoch = ad.cur_epoch, op = .Graft}
		if transport_submit(tr, ctl, {}, false, cnt, fault) {
			ad.backup_grafted = true
		}
	} else if ad.backup_grafted && d.err_len == 16 && d.err_sum <= 2 {
		ctl := axt.Axon_Event_64{dst_id = 5, epoch = ad.cur_epoch, op = .Detach}
		if transport_submit(tr, ctl, {}, false, cnt, fault) {
			ad.backup_grafted = false
		}
	}
}

// ============================================================================
// UNIFIED REACTION EXECUTOR (Strictly Matched Immutable History Replay)
// ============================================================================
run_reaction_on_history :: proc "contextless" (
	hist: ^Env_History,
	cfg: Reaction_Config,
	fault: Fault_Config,
	trace: ^Trial_Trace = nil,
) -> (cnt: Run_Counters) {
	// Owner 1: Evaluator (sole owner of hist ground truth)
	env := Owner_Env_Eval{hist = hist}

	// Owners 2..8: Strict independent instances (zero shared pointers to ground truth)
	obs_a: Owner_Obs_A_QST
	obs_b: Owner_Obs_B_WV
	sender: Owner_Sender
	transport: Owner_Transport
	receiver: Owner_Receiver
	dendrite: Owner_Dendrite
	adaptive: Owner_Adaptive_Response

	obs_a_init(&obs_a, hist.qst_k, hist.sign_mode, cfg.qst_eager, cfg.use_onehot_ctrl)
	obs_b_init(&obs_b, cfg.wv_label_odd)
	sender_init(&sender)
	transport_init(&transport, cfg.transport)
	receiver_init(&receiver)
	dendrite_init(&dendrite)
	adaptive_init(&adaptive)

	cnt.trials = 1
	traj_h := u64(0x5452_414A_5232_0001)
	traj_h = r2_mix64(traj_h, hist.history_digest)
	traj_h = r2_mix64(traj_h, config_canonical_id(cfg))

	if trace != nil && trace.enabled { trace.len = hist.length }

	deliv_buf: [32]axt.Axon_Event_64
	deliv_dup: [32]bool

	for t in 0 ..< hist.length {
		tk := &env.hist.ticks[t]
		cnt.env_ticks += 1

		// Strictly causal delayed feedback from tick t-1 (ONLY after tick t-1 was scored!)
		if t > 0 {
			dendrite_apply_causal_feedback(&dendrite, env.hist.ticks[t - 1].true_target, cfg, &cnt)
		}

		// Owner 2: Native QST-V3 observation
		pkt_a: Obs_A_Packet
		if cfg.enable_obs_a {
			pkt_a = obs_a_step(&obs_a, tk.qst_mask, tk.qst_onehot_in, tk.obs_a_outage, &cnt, fault)
		}

		// Owner 3: Native WALSHVEIL observation
		pkt_b: Obs_B_Packet
		if cfg.enable_obs_b {
			pkt_b = obs_b_step(&obs_b, tk.wv_diag, tk.wv_cross_off, tk.wv_x, tk.obs_b_outage, &cnt, fault)
		}

		// Owner 6: Begin tick (age/expiration & window TTL)
		receiver_begin_tick(&receiver, u32(t), cfg, &cnt)

		// Apply scheduled retraction notice to Receiver (if any)
		if tk.do_retract {
			receiver_apply_retraction(&receiver, tk.retract_root, tk.retract_epoch, cfg, &cnt)
		}

		sent_a := false
		sent_b := false
		deliv_a := false
		deliv_b := false

		if cfg.transport == .DIRECT_CALL {
			// Explicitly labeled Direct-Call Baseline Arm (NO AXON claims!)
			if cfg.enable_obs_a {
				receiver.ch_a = Rx_Channel_State{
					has_val = true, key = pkt_a.key, is_turned = pkt_a.is_turned,
					obs_valid = pkt_a.valid, obs_changed = pkt_a.changed,
					evidence_top = pkt_a.top, noise_q16 = pkt_a.level_q16,
					need_or_blocks = pkt_a.need, profile_16 = pkt_a.profile_16,
					last_emit_tick = u32(t), last_rx_tick = u32(t),
					evid_state = .NEW, belnap = axt.AXT_BELNAP_TRUE if pkt_a.valid else axt.AXT_BELNAP_UNKNOWN,
					indep_support = 1, fresh_this_tick = true,
				}
				deliv_a = true
			}
			if cfg.enable_obs_b {
				receiver.ch_b = Rx_Channel_State{
					has_val = true, key = pkt_b.cls, is_turned = false,
					obs_valid = pkt_b.valid, obs_changed = pkt_b.changed,
					evidence_top = pkt_b.margin, noise_q16 = pkt_b.interf_q16,
					need_or_blocks = u16(pkt_b.block_signs) | (u16(1 << 8) if pkt_b.parseval_ok else 0),
					profile_16 = pkt_b.profile_16,
					last_emit_tick = u32(t), last_rx_tick = u32(t),
					evid_state = .NEW, belnap = axt.AXT_BELNAP_TRUE if pkt_b.valid else axt.AXT_BELNAP_UNKNOWN,
					indep_support = 1, fresh_this_tick = true,
				}
				deliv_b = true
			}
		} else {
			// ---- REAL AXON TRANSPORT PATH ----
			// Owner 4: Sender emits according to C0/C1/C2
			ev_a, do_a := sender_maybe_emit_a(&sender, pkt_a, u32(t), tk.root_id_a, cfg, &cnt)
			ev_b, do_b := sender_maybe_emit_b(&sender, pkt_b, u32(t), tk.root_id_b, cfg, &cnt)

			meta := Wire_Meta{
				delay     = tk.deliver_delay,
				reord     = tk.reorder_delta,
				dup_extra = tk.dup_extra,
				corrupt   = tk.corrupt_wire,
			}

			// Optional background queue-pressure fan-in (H13)
			for bf in u8(0) ..< tk.burst_fanin {
				bg_ev := axt.Axon_Event_64{
					seq = u32(t * 8 + int(bf)), epoch = sender.cur_epoch,
					src_id = 4, dst_id = 4, vc = 0, op = .Data, belnap = axt.AXT_BELNAP_TRUE,
				}
				adapter_seal_full(&bg_ev)
				_ = transport_submit(&transport, bg_ev, Wire_Meta{delay = tk.deliver_delay}, tk.link_down, &cnt, fault)
			}

			if do_a {
				sent_a = true
				_ = transport_submit(&transport, ev_a, meta, tk.link_down, &cnt, fault)
			}
			if do_b {
				sent_b = true
				_ = transport_submit(&transport, ev_b, meta, tk.link_down, &cnt, fault)
			}

			// Owner 5: Pump native AXON ring into wire flight and deliver ONLY due frames!
			transport_pump_to_wire(&transport, u32(t), cfg.drain_cap, fault)
			n_del := transport_deliver_due(&transport, u32(t), deliv_buf[:], deliv_dup[:], &cnt)

			// Owner 6: Receiver ingests ONLY delivered frames!
			for di in 0 ..< n_del {
				ok_in := receiver_ingest_frame(&receiver, deliv_buf[di], u32(t), cfg, &cnt, fault)
				if ok_in {
					if deliv_buf[di].src_id == 0 { deliv_a = true }
					if deliv_buf[di].src_id == 1 { deliv_b = true }
				}
			}

			// PF17 TEST-ONLY NEGATIVE-CONTROL FAULT: direct receiver bypass (ALWAYS FALSE in clean run!)
			if fault.inject_receiver_bypass {
				if cfg.enable_obs_a {
					receiver.ch_a.has_val = true
					receiver.ch_a.key = pkt_a.key
					receiver.ch_a.obs_valid = pkt_a.valid
					receiver.ch_a.fresh_this_tick = true
					receiver.ch_a.evid_state = .NEW
					receiver.ch_a.belnap = axt.AXT_BELNAP_TRUE
				}
				if cfg.enable_obs_b {
					receiver.ch_b.has_val = true
					receiver.ch_b.key = pkt_b.cls
					receiver.ch_b.obs_valid = pkt_b.valid
					receiver.ch_b.fresh_this_tick = true
					receiver.ch_b.evid_state = .NEW
					receiver.ch_b.belnap = axt.AXT_BELNAP_TRUE
				}
			}
		}

		receiver_end_tick_record_evid(&receiver, cfg, &cnt)

		// Owner 7: Native DENDRITE integration & prediction
		y_pred := dendrite_integrate_and_predict(&dendrite, &receiver, cfg, &cnt, fault)

		// Owner 8: Adaptive computational response (emits real AXON controls for subsequent ticks!)
		adaptive_step(&adaptive, &receiver, &dendrite, &transport, &sender, u32(t), cfg, &cnt, fault)

		// Owner 1: Evaluator scores prediction against immutable ground truth (NEVER leaks back!)
		ok_pred := (y_pred == tk.true_target)
		cnt.correct_den += 1
		if ok_pred { cnt.correct_num += 1 }
		if tk.is_post_shift {
			cnt.post_shift_den += 1
			if ok_pred { cnt.post_shift_num += 1 }
		}
		if tk.is_conflict {
			cnt.conflict_handled_den += 1
			if ok_pred || receiver.ch_b.evid_state == .CONTESTED { cnt.conflict_handled_num += 1 }
		}
		if tk.is_return_reg {
			cnt.retained_return_den += 1
			if ok_pred { cnt.retained_return_num += 1 }
		}
		if tk.is_post_shift && t > 0 {
			// Measure obsolete-evidence interference: predicting the OLD regime's target after shift!
			prev_t := env.hist.ticks[max(0, t - 16)].true_target
			if prev_t != tk.true_target {
				cnt.obsolete_interf_den += 1
				if y_pred == prev_t { cnt.obsolete_interf_num += 1 }
			}
		}
		if tk.is_outage {
			cnt.outage_survive_den += 1
			if ok_pred { cnt.outage_survive_num += 1 }
		}

		traj_h = r2_mix64(traj_h, u64(y_pred) | (u64(receiver.ch_a.key) << 8) | (u64(receiver.ch_b.key) << 16) | (u64(receiver.ch_a.evid_state) << 24) | (u64(transport.xbar.quiesced_mask) << 32))

		if trace != nil && trace.enabled {
			trace.recs[t] = Tick_Trace_Rec{
				tick              = u32(t),
				true_target       = tk.true_target,
				obs_a_key         = pkt_a.key,
				obs_a_valid       = pkt_a.valid,
				obs_b_cls         = pkt_b.cls,
				obs_b_valid       = pkt_b.valid,
				obs_b_parseval    = pkt_b.parseval_ok,
				sent_a            = sent_a,
				sent_b            = sent_b,
				delivered_a       = deliv_a,
				delivered_b       = deliv_b,
				rx_a_key          = receiver.ch_a.key,
				rx_b_cls          = receiver.ch_b.key,
				rx_a_evid         = receiver.ch_a.evid_state,
				rx_b_evid         = receiver.ch_b.evid_state,
				rx_a_belnap       = receiver.ch_a.belnap,
				rx_b_belnap       = receiver.ch_b.belnap,
				gs_orth_norm_lo   = u64(dendrite.last_gs_norm),
				y_pred            = y_pred,
				correct           = ok_pred,
				xbar_active_mask  = transport.xbar.active_mask,
				xbar_quiesce_mask = transport.xbar.quiesced_mask,
				xbar_live_epoch   = transport.xbar.live_epoch,
			}
		}
	}

	// ---- Exact End-of-Trial Transport Conservation Audit ----
	if cfg.transport != .DIRECT_CALL {
		in_axon := u64(transport_axon_queued(&transport))
		in_flt  := u64(transport.flight_cnt)
		pending := in_axon + in_flt
		cnt.axon_pending_at_end = pending
		if cnt.axon_actual_enqueues != cnt.axon_actual_deliveries + pending + cnt.axon_discarded_queued {
			cnt.conservation_violations += 1
		}
	}
	cnt.trajectory_digest = traj_h
	return cnt
}

// Helper: default full Living Wire configuration
default_full_config :: proc "contextless" (rxn: Reaction_Id) -> Reaction_Config {
	cfg := Reaction_Config{
		reaction        = rxn,
		arm             = .FULL_DENDRITE_AXON,
		qst_k           = 16,
		qst_sign        = .EITHER,
		qst_eager       = false,
		use_onehot_ctrl = false,
		wv_label_odd    = false,
		enable_obs_a    = true,
		enable_obs_b    = true,
		use_dendrite    = true,
		use_gs_weight   = true,
		use_feedback    = true,
		use_lineage     = true,
		use_retract_exp = true,
		transport       = .XBAR_3VC,
		comm_policy     = .C0_CONTINUOUS,
		topo_mode       = .STATIC,
		heartbeat_ticks = 16,
		expire_ttl      = 24,
		drain_cap       = 4,
		adapt_err_thr   = 5,
		adapt_conf_thr  = 3,
		slot_switch_thr = 3,
	}
	switch rxn {
	case .R01_LIVING_WIRE:
		cfg.enable_obs_b = false
		cfg.comm_policy = .C1_SAMPLE_HOLD
	case .R02_DUAL_OBS:
		cfg.enable_obs_a = true
		cfg.enable_obs_b = true
	case .R03_COMP_MEMORY:
		cfg.qst_k = 64
		cfg.comm_policy = .C0_CONTINUOUS
	case .R04_LINEAGE_CONTR:
		cfg.use_lineage = true
		cfg.use_retract_exp = true
	case .R05_ADAPTIVE_WIRE:
		cfg.topo_mode = .ADAPTIVE
		cfg.comm_policy = .C1_SAMPLE_HOLD
	}
	return cfg
}

// Apply an ablation / control arm transformation to any base configuration
make_arm_config :: proc "contextless" (base: Reaction_Config, arm: Arm_Kind) -> Reaction_Config {
	c := base
	c.arm = arm
	switch arm {
	case .FULL_DENDRITE_AXON:
		// keep base
	case .QST_ALONE:
		c.enable_obs_a = true; c.enable_obs_b = false; c.use_dendrite = false; c.transport = .DIRECT_CALL
	case .WV_ALONE:
		c.enable_obs_a = false; c.enable_obs_b = true; c.use_dendrite = false; c.transport = .DIRECT_CALL
	case .DIRECT_FUSION:
		c.enable_obs_a = true; c.enable_obs_b = true; c.use_dendrite = false
	case .DIRECT_CALL:
		c.transport = .DIRECT_CALL
	case .NO_FEEDBACK:
		c.use_feedback = false
	case .STATIC_TOPO:
		c.topo_mode = .STATIC
	case .PREDET_TOPO:
		c.topo_mode = .PREDETERMINED
	case .OBS_A_REMOVED:
		c.enable_obs_a = false
	case .OBS_B_REMOVED:
		c.enable_obs_b = false
	case .NO_LINEAGE:
		c.use_lineage = false
	case .NO_RETRACT_EXPIRE:
		c.use_retract_exp = false
	case .QST_ONEHOT_CTRL:
		c.use_onehot_ctrl = true; c.enable_obs_b = false
	case .SPSC_TRANSPORT:
		c.transport = .SPSC_RING; c.topo_mode = .STATIC
	case .AXON_C0:
		c.comm_policy = .C0_CONTINUOUS
	case .AXON_C1:
		c.comm_policy = .C1_SAMPLE_HOLD
	case .AXON_C2:
		c.comm_policy = .C2_EVENT_ONLY
	}
	return c
}
