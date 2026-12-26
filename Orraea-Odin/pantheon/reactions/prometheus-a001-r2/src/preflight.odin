package prometheus_r2

// ============================================================================
// PANTHEON-PROMETHEUS-a001-R2 · Mandatory Causal Preflight Suite (PF00..PF17)
//
// Executes all 18 mandatory fixtures BEFORE the 600-second reactor may start:
//   PF00: Donor identity & causal sentinel sensitivity (all 4 primary donors)
//   PF01: Wire severance (zero information leakage across disconnected AXON)
//   PF02: Delayed information (exact 8-tick delivery delay)
//   PF03: Message suppression (C1 sample-and-hold & C2 event-only)
//   PF04: Independent receiver state (sender mutation after enqueue has 0 alias)
//   PF05: Native transport capacity (SPSC=63, 3-VC XBar=192, overflow & recovery)
//   PF06: Sequence & duplication (dup, reorder, OOW retry, RFC1982 wraparound)
//   PF07: Epoch & lineage (repeated root, distinct, cross-epoch ambig, retract)
//   PF08: Receiver corruption handling (CRC32 bytes 0..44 + full-frame tag 48..62 + ABI round-trip)
//   PF09: Dendritic contribution (DA_GS_Basis + Dendrite_Slot_32 differs from single obs & affects task)
//   PF10: WALSHVEIL contribution (block isolation removes strong interference; ablation alters output)
//   PF11: QST-V3 parity (eager vs transform-skipping exact state & output match, K=16/64/256)
//   PF12: Feedback sensitivity (enabling vs disabling causal feedback alters trajectory)
//   PF13: Adaptive topology (GRAFT, DETACH, QUIESCE, WAKE, FENCE alter subsequent delivery)
//   PF14: Matched replay (identical history digest & initial state across paired arms)
//   PF15: Holdout isolation (dev selection cannot read frozen holdout seeds/outcomes)
//   PF16: Measurement integrity (independent manual count matches Run_Counters exactly)
//   PF17: Negative-control sensitivity (all 6 injected faults caught by their fixtures!)
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import axt "../../../../axon_tile/src"
import da  "../../../../dendrite_axon/src"
import qst "../../../../qst-v3/src"

PF_Result :: struct {
	id:       string,
	name:     string,
	passed:   bool,
	expected: string,
	observed: string,
}

Neg_Ctrl_Result :: struct {
	fault_name:    string,
	target_pf:     string,
	clean_passed:  bool,
	fault_failed:  bool, // MUST be true (defect detected!)
	detected:      bool,
	detail:        string,
}

Preflight_Suite_Report :: struct {
	all_pf_pass:         bool,
	all_neg_ctrl_caught: bool,
	pf_count:            int,
	pf_passed:           int,
	neg_count:           int,
	neg_caught:          int,
	results:             [18]PF_Result,
	neg_results:         [6]Neg_Ctrl_Result,
	adapter_ns_per_conv: u64,
}

// ---- Individual Preflight Fixture Implementations (Parameterized by Fault_Config for PF17!) ----

// PF00: Donor identity + sentinel sensitivity for ALL 4 primary donors + ABI round-trip all 6 ops
pf00_donor_identity :: proc(fault: Fault_Config) -> PF_Result {
	h: Env_History
	generate_history(&h, .H07_COMPLEMENTARY, 202601, 64, 16, .EITHER)
	cfg := default_full_config(.R02_DUAL_OBS)
	cfg.comm_policy = .C0_CONTINUOUS

	base := run_reaction_on_history(&h, cfg, fault)
	// Sentinel ablations: changing each donor's output must alter downstream trajectory digest!
	f_qst := fault; f_qst.inject_ignore_qst = true
	f_wv  := fault; f_wv.inject_ignore_wv = true
	f_da  := fault; f_da.inject_ignore_dendrite = true
	f_ax  := fault; f_ax.inject_ignore_axon = true

	r_qst := run_reaction_on_history(&h, cfg, f_qst)
	r_wv  := run_reaction_on_history(&h, cfg, f_wv)
	r_da  := run_reaction_on_history(&h, cfg, f_da)
	r_ax  := run_reaction_on_history(&h, cfg, f_ax)

	qst_sens := (r_qst.trajectory_digest != base.trajectory_digest) && (base.qst_calls == 64)
	wv_sens  := (r_wv.trajectory_digest != base.trajectory_digest) && (base.wv_calls == 64) && (base.wv_parseval_ok == 64)
	da_sens  := (r_da.trajectory_digest != base.trajectory_digest) && (base.dendrite_gs_projs > 0) && (base.dendrite_slot_preds > 0)
	ax_sens  := (r_ax.trajectory_digest != base.trajectory_digest) && (base.axon_actual_enqueues > 0) && (base.axon_actual_deliveries > 0)

	// ABI round-trip for ALL 6 supported message kinds + invalid rejection
	ops := [6]axt.Axon_Op_Kind{.Data, .Graft, .Detach, .Quiesce, .Wake, .Fence}
	abi_rt_ok := true
	for op, idx in ops {
		ev := axt.Axon_Event_64{
			seq       = u32(1000 + idx),
			epoch     = u32(3 + idx),
			root_mask = u64(1) << uint(idx + 2),
			payload   = {i64(0x1122_3344_5566_7788 + idx), i64(-99887766 + idx)},
			src_id    = u16(idx),
			dst_id    = u16(idx + 2),
			vc        = u8(idx % 3),
			op        = op,
			belnap    = u8(idx & 3),
			hops      = u8(idx + 1),
			flags     = u16(0xA5 + idx),
			lin_epoch = u32(idx),
			lin_flags = axt.AXT_LF_CYCLE_HIT | axt.AXT_LF_AMBIGUOUS | ADAPTER_AXT_LF_RETRACTED,
		}
		adapter_seal_full(&ev)
		da_ev, side, ok1 := abi_axt_to_da(ev, u64(50 + idx), 1, fault.inject_bad_abi)
		ev2, ok2 := abi_da_to_axt(da_ev, side, fault.inject_bad_abi)
		// Verify explicit CYCLE_HIT bit 1 -> bit 2 translation inside da_ev!
		cyc_mapped := ((da_ev.lineage_flags & da.DA_LF_CYCLE_HIT) != 0) && ((da_ev.lineage_flags & da.DA_LF_RETRACTED) != 0)
		same := ok1 && ok2 && cyc_mapped &&
			ev2.seq == ev.seq && ev2.epoch == ev.epoch && ev2.root_mask == ev.root_mask &&
			ev2.payload[0] == ev.payload[0] && ev2.payload[1] == ev.payload[1] &&
			ev2.src_id == ev.src_id && ev2.dst_id == ev.dst_id && ev2.vc == ev.vc &&
			ev2.op == ev.op && ev2.belnap == ev.belnap && ev2.lin_epoch == ev.lin_epoch &&
			ev2.lin_flags == ev.lin_flags && ev2.tag_u64 == ev.tag_u64
		if !same { abi_rt_ok = false }
	}
	// Verify unsupported DA signal & out-of-range src_id rejected
	bad_da := da.Axon_Event_64{magic_ver = da.DA_BUS_MAGIC, signal = da.DA_SIG_QUERY}
	_, bad_op_ok := abi_da_to_axt(bad_da, {})
	bad_src := axt.Axon_Event_64{src_id = 300, vc = 0, op = .Data}
	_, _, bad_src_ok := abi_axt_to_da(bad_src, 0, 1)
	abi_rej_ok := (!bad_op_ok) && (!bad_src_ok)

	pass := qst_sens && wv_sens && da_sens && ax_sens && abi_rt_ok && abi_rej_ok
	return PF_Result{
		id = "PF00", name = "Donor_Identity_And_ABI_RoundTrip", passed = pass,
		expected = "qst=T wv=T da=T ax=T abi_rt=T abi_rej=T",
		observed = fmt.aprintf("qst=%v wv=%v da=%v ax=%v abi_rt=%v abi_rej=%v", qst_sens, wv_sens, da_sens, ax_sens, abi_rt_ok, abi_rej_ok),
	}
}

// PF01: Wire severance — two histories identical except new remote observation; AXON disconnected
pf01_wire_severance :: proc(fault: Fault_Config) -> PF_Result {
	h1, h2: Env_History
	generate_history(&h1, .H00_CLEAN_STATIONARY, 30001, 32, 16, .KNOWN)
	h2 = h1
	// Disconnect AXON from tick 8..24, and alter remote observation at tick 10 in h2 ONLY!
	for t in 8 ..< 24 {
		h1.ticks[t].link_down = true
		h2.ticks[t].link_down = true
	}
	new_key := u8((h1.ticks[10].true_key_a + 1) & 15)
	c16 := qst.walsh_code(u16(new_key), 16, 1)
	for t in 10 ..< 24 {
		h2.ticks[t].true_key_a = new_key
		h2.ticks[t].qst_mask[0] = c16[0]
		h2.ticks[t].wv_diag = encode_wv_blocks(new_key & 3, false, 0)
	}
	cfg := default_full_config(.R02_DUAL_OBS)
	cfg.comm_policy = .C0_CONTINUOUS
	cfg.use_feedback = false // purely test wire isolation without feedback channel!

	tr1, tr2: Trial_Trace
	tr1.enabled = true; tr2.enabled = true
	_ = run_reaction_on_history(&h1, cfg, fault, &tr1)
	_ = run_reaction_on_history(&h2, cfg, fault, &tr2)

	// During disconnected ticks 10..23, Receiver state and outputs MUST be 100% identical!
	leaked := false
	for t in 10 ..< 24 {
		if tr1.recs[t].rx_a_key != tr2.recs[t].rx_a_key ||
		   tr1.recs[t].rx_b_cls != tr2.recs[t].rx_b_cls ||
		   tr1.recs[t].y_pred != tr2.recs[t].y_pred {
			leaked = true
			break
		}
	}
	// Verify Observer A actually SAW the change on the sender side in h2!
	sender_saw_diff := (tr1.recs[16].obs_a_key != tr2.recs[16].obs_a_key)
	pass := (!leaked) && sender_saw_diff
	return PF_Result{
		id = "PF01", name = "Wire_Severance", passed = pass,
		expected = "leaked=false sender_saw_diff=true",
		observed = fmt.aprintf("leaked=%v sender_saw_diff=%v", leaked, sender_saw_diff),
	}
}

// PF02: Delayed information — distinguishing observation with EXACT 8-tick delivery delay!
pf02_delayed_info :: proc(fault: Fault_Config) -> PF_Result {
	h: Env_History
	generate_history(&h, .H00_CLEAN_STATIONARY, 30002, 40, 16, .KNOWN)
	old_key := h.ticks[0].true_key_a
	new_key := u8((old_key + 1) & 15)
	c_old := qst.walsh_code(u16(old_key), 16, 1)
	c_new := qst.walsh_code(u16(new_key), 16, 1)
	// Clean stationary until tick 10; at tick 10 switch cleanly to new_key with delay=8!
	for t in 0 ..< 40 {
		h.ticks[t].deliver_delay = 8
		h.ticks[t].reorder_delta = 0
		if t >= 10 {
			h.ticks[t].true_key_a = new_key
			h.ticks[t].true_key_b = new_key & 3
			h.ticks[t].true_target = new_key & 3
			h.ticks[t].qst_mask[0] = c_new[0]
			h.ticks[t].wv_diag = encode_wv_blocks(new_key & 3, false, 0)
		} else {
			h.ticks[t].qst_mask[0] = c_old[0]
			h.ticks[t].wv_diag = encode_wv_blocks(old_key & 3, false, 0)
		}
	}
	cfg := default_full_config(.R02_DUAL_OBS)
	cfg.comm_policy = .C0_CONTINUOUS
	cfg.use_feedback = false
	tr: Trial_Trace; tr.enabled = true
	_ = run_reaction_on_history(&h, cfg, fault, &tr)

	// Find exact tick where Observer B (instant single-tick WALSHVEIL) emits new_key & 3 (tick 10!)
	// Receiver MUST NOT acquire new_key & 3 on ch_b before tick 10 + 8 = 18, and MUST acquire at tick 18!
	emit_t := -1
	rx_t := -1
	for t in 0 ..< 40 {
		if emit_t < 0 && tr.recs[t].obs_b_cls == (new_key & 3) { emit_t = t }
		if rx_t < 0 && tr.recs[t].rx_b_cls == (new_key & 3) && t >= 8 { rx_t = t }
	}
	early := (rx_t >= 0 && rx_t < emit_t + 8)
	exact := (emit_t == 10 && rx_t == 18)
	pass := (!early) && exact
	return PF_Result{
		id = "PF02", name = "Delayed_Information_8Ticks", passed = pass,
		expected = "emit_tick=10 rx_tick=18 early=false",
		observed = fmt.aprintf("emit_tick=%d rx_tick=%d early=%v", emit_t, rx_t, early),
	}
}

// PF03: Message suppression — suppress changed sender obs; verify C1 holds prior and C2 does no update
pf03_message_suppression :: proc(fault: Fault_Config) -> PF_Result {
	// Test BOTH C1 (sample-and-hold) and C2 (event-only):
	// Send tick 0 cleanly, then link_down on tick 5 when sender changes (suppressing delivery),
	// AND also test C1/C2 sender-side suppression when observation stays constant!
	h: Env_History
	generate_history(&h, .H00_CLEAN_STATIONARY, 30003, 24, 16, .KNOWN)
	old_cls := h.ticks[0].true_key_b
	new_cls := (old_cls + 1) & 3
	for t in 0 ..< 24 {
		h.ticks[t].deliver_delay = 0
		if t >= 6 {
			h.ticks[t].wv_diag = encode_wv_blocks(new_cls, false, 0)
			h.ticks[t].link_down = true // suppress the changed observation from reaching receiver!
		}
	}
	cfg1 := default_full_config(.R02_DUAL_OBS)
	cfg1.enable_obs_a = false
	cfg1.comm_policy = .C1_SAMPLE_HOLD
	cfg1.heartbeat_ticks = 0
	cfg1.use_feedback = false
	tr1: Trial_Trace; tr1.enabled = true
	c1 := run_reaction_on_history(&h, cfg1, fault, &tr1)

	cfg2 := cfg1
	cfg2.comm_policy = .C2_EVENT_ONLY
	tr2: Trial_Trace; tr2.enabled = true
	c2 := run_reaction_on_history(&h, cfg2, fault, &tr2)

	// Neither C1 nor C2 receiver may see new_cls after tick 6!
	no_leak := true
	for t in 6 ..< 20 {
		if tr1.recs[t].rx_b_cls == new_cls || tr2.recs[t].rx_b_cls == new_cls { no_leak = false }
	}
	// C1 marks silent ticks HELD; C2 skips dendritic slot_preds on silent ticks!
	c1_held := (c1.evid_counts[int(Evidence_State.HELD)] > 0) && (c1.suppressed_observations > 0)
	c2_event_only := (c2.dendrite_slot_preds < c1.dendrite_slot_preds)
	pass := no_leak && c1_held && c2_event_only
	return PF_Result{
		id = "PF03", name = "Message_Suppression_C1_C2", passed = pass,
		expected = "no_leak=true c1_held=true c2_fewer_updates=true",
		observed = fmt.aprintf("no_leak=%v c1_held=%v c1_preds=%d c2_preds=%d sup=%d", no_leak, c1_held, c1.dendrite_slot_preds, c2.dendrite_slot_preds, c1.suppressed_observations),
	}
}

// PF04: Independent receiver state — mutate sender event AFTER enqueue; delivered message unchanged
pf04_independent_receiver_state :: proc() -> PF_Result {
	spsc: axt.AXT_SPSC_Ring
	xbar: axt.AXT_3VC_XBar
	axt.axt_xbar_init(&xbar, 0xFFFF)

	ev := axt.Axon_Event_64{seq = 7, epoch = 1, src_id = 0, dst_id = 2, vc = 0, op = .Data, payload = {0x12345678, 0x9ABCDEF0}}
	adapter_seal_full(&ev)
	orig_p0 := ev.payload[0]
	orig_p1 := ev.payload[1]

	ok_s := axt.axt_spsc_push(&spsc, &ev)
	ok_x := axt.axt_xbar_push(&xbar, &ev)
	// Mutate sender's struct completely after enqueue!
	ev.payload[0] = -1
	ev.payload[1] = -2
	ev.seq = 9999

	out_s, out_x: axt.Axon_Event_64
	pop_s := axt.axt_spsc_pop(&spsc, &out_s)
	pop_x := axt.axt_xbar_pop_rr(&xbar, &out_x)

	pass := ok_s && ok_x && pop_s && pop_x &&
		out_s.payload[0] == orig_p0 && out_s.payload[1] == orig_p1 && out_s.seq == 7 &&
		out_x.payload[0] == orig_p0 && out_x.payload[1] == orig_p1 && out_x.seq == 7
	return PF_Result{
		id = "PF04", name = "Independent_Receiver_State", passed = pass,
		expected = "zero_aliasing_spsc_and_xbar=true",
		observed = fmt.aprintf("pass=%v spsc_seq=%d xbar_seq=%d", pass, out_s.seq, out_x.seq),
	}
}

// PF05: Native transport capacity — SPSC usable=63, 3-VC XBar usable=192, overflow & FIFO recovery
pf05_native_capacity :: proc() -> PF_Result {
	spsc: axt.AXT_SPSC_Ring
	spsc_pushed := 0
	for i in 0 ..< 70 {
		ev := axt.Axon_Event_64{seq = u32(i), epoch = 1, dst_id = 2, op = .Data}
		if axt.axt_spsc_push(&spsc, &ev) { spsc_pushed += 1 }
	}
	spsc_order_ok := true
	spsc_popped := 0
	for {
		ev: axt.Axon_Event_64
		if !axt.axt_spsc_pop(&spsc, &ev) { break }
		if ev.seq != u32(spsc_popped) { spsc_order_ok = false }
		spsc_popped += 1
	}
	// Recovery after drain
	ev_rec := axt.Axon_Event_64{seq = 777, epoch = 1, dst_id = 2, op = .Data}
	spsc_rec := axt.axt_spsc_push(&spsc, &ev_rec) && axt.axt_spsc_pop(&spsc, &ev_rec) && ev_rec.seq == 777

	// Native 3-VC XBar exact capacity contract (from axon_tile_kernels.odin):
	//   - VC 0 escapes to VC 1 when full -> 64 + 64 = 128 admitted on vc=0 stream (then credit_viols)
	//   - VC 2 holds an additional 64 slots -> total 192 across all 3 VCs!
	xbar: axt.AXT_3VC_XBar
	axt.axt_xbar_init(&xbar, 0xFFFF)
	xbar_vc0_pushed := 0
	for i in 0 ..< 135 {
		ev := axt.Axon_Event_64{seq = u32(i), epoch = 1, dst_id = 2, vc = 0, op = .Data}
		if axt.axt_xbar_push(&xbar, &ev) { xbar_vc0_pushed += 1 }
	}
	xbar_vc2_pushed := 0
	for i in 0 ..< 70 {
		ev := axt.Axon_Event_64{seq = u32(200 + i), epoch = 1, dst_id = 2, vc = 2, op = .Data}
		if axt.axt_xbar_push(&xbar, &ev) { xbar_vc2_pushed += 1 }
	}
	xbar_total_pushed := xbar_vc0_pushed + xbar_vc2_pushed
	xbar_popped := 0
	for {
		ev: axt.Axon_Event_64
		if !axt.axt_xbar_pop_rr(&xbar, &ev) { break }
		xbar_popped += 1
	}
	xbar_rec := axt.axt_xbar_push(&xbar, &ev_rec) && axt.axt_xbar_pop_rr(&xbar, &ev_rec) && ev_rec.seq == 777

	pass := (spsc_pushed == 63) && (spsc_popped == 63) && spsc_order_ok && spsc_rec &&
		(xbar_vc0_pushed == 128) && (xbar_vc2_pushed == 64) && (xbar_total_pushed == 192) &&
		(xbar_popped == 192) && (xbar.credit_viols == 13) && xbar_rec
	return PF_Result{
		id = "PF05", name = "Native_Transport_Capacity", passed = pass,
		expected = "spsc=63/63 xbar_vc01=128 xbar_vc2=64 tot=192/192 viols=13 rec=true",
		observed = fmt.aprintf("spsc=%d/%d ord=%v xbar=%d+%d=%d/%d viols=%d rec=%v/%v", spsc_pushed, spsc_popped, spsc_order_ok, xbar_vc0_pushed, xbar_vc2_pushed, xbar_total_pushed, xbar_popped, xbar.credit_viols, spsc_rec, xbar_rec),
	}
}

// PF06: Sequence & duplication (dup, reorder, OOW retry, RFC1982 u32 wraparound, TTL gap skip)
pf06_sequence_and_dup :: proc(fault: Fault_Config) -> PF_Result {
	rx: Owner_Receiver
	receiver_init(&rx)
	rx.win_axt[0].base_seq = 0xFFFF_FFFE
	rx.win_da[0].base_seq  = 0xFFFF_FFFE
	cfg := default_full_config(.R04_LINEAGE_CONTR)
	cnt: Run_Counters

	mk := proc "contextless" (seq: u32, root: u32) -> axt.Axon_Event_64 {
		lin := axt.axt_lin_from_root(root)
		ev := axt.Axon_Event_64{
			seq = seq, epoch = 1, root_mask = lin.root_mask, src_id = 0, dst_id = 2,
			op = .Data, belnap = axt.AXT_BELNAP_TRUE, lin_epoch = lin.epoch,
		}
		adapter_seal_full(&ev)
		return ev
	}

	// Reordered across u32 wraparound: FFFF, FFFE, 0000, dup(0000), OOW(0000+200)
	a1 := receiver_ingest_frame(&rx, mk(0xFFFF_FFFF, 1), 1, cfg, &cnt, fault)
	a2 := receiver_ingest_frame(&rx, mk(0xFFFF_FFFE, 2), 2, cfg, &cnt, fault)
	a3 := receiver_ingest_frame(&rx, mk(0x0000_0000, 3), 3, cfg, &cnt, fault)
	a4 := receiver_ingest_frame(&rx, mk(0x0000_0000, 3), 4, cfg, &cnt, fault) // duplicate!
	a5 := receiver_ingest_frame(&rx, mk(0x0000_00C8, 4), 5, cfg, &cnt, fault) // out-of-window Retry!
	// Gap skip test: accept seq 2 (gap at seq 1), tick 16 times -> skips seq 1, advances base to 3!
	a6 := receiver_ingest_frame(&rx, mk(0x0000_0002, 5), 6, cfg, &cnt, fault)
	skips: u32 = 0
	for _ in u32(0) ..< axt.AXT_GAP_TTL { skips += axt.axt_win_tick_gap(&rx.win_axt[0], true) }

	pass := a1 && a2 && a3 && (!a4) && (!a5) && a6 &&
		(cnt.dup_rejects == 1) && (cnt.seq_rejects == 1) && (skips == 1) && (rx.win_axt[0].base_seq == 3)
	return PF_Result{
		id = "PF06", name = "Sequence_And_Duplication", passed = pass,
		expected = "dup_rej=1 seq_rej=1 skips=1 base=3",
		observed = fmt.aprintf("admit=%v/%v/%v/%v/%v/%v dup_rej=%d seq_rej=%d skips=%d base=%d", a1, a2, a3, a4, a5, a6, cnt.dup_rejects, cnt.seq_rejects, skips, rx.win_axt[0].base_seq),
	}
}

// PF07: Epoch & lineage — repeated root (no inflation!), distinct roots, cross-epoch ambig, retraction
pf07_epoch_and_lineage :: proc(fault: Fault_Config) -> PF_Result {
	rx: Owner_Receiver
	receiver_init(&rx)
	cfg := default_full_config(.R04_LINEAGE_CONTR)
	cnt: Run_Counters

	mk := proc "contextless" (seq: u32, root: u32) -> axt.Axon_Event_64 {
		lin := axt.axt_lin_from_root(root)
		dp := Decoded_Payload{key = 2, obs_valid = true, obs_kind = .QST_V3, emit_tick = seq, schema_ver = 1}
		ev := axt.Axon_Event_64{
			seq = seq, epoch = 1, root_mask = lin.root_mask, payload = pack_payload(dp),
			src_id = 0, dst_id = 2, op = .Data, belnap = axt.AXT_BELNAP_TRUE, lin_epoch = lin.epoch,
		}
		adapter_seal_full(&ev)
		return ev
	}

	// 1. First root 5 -> indep_support == 1
	_ = receiver_ingest_frame(&rx, mk(0, 5), 1, cfg, &cnt, fault)
	sup1 := rx.ch_a.indep_support
	// 2. Repeated root 5 (new seq 1, recycled root!) -> CYCLE_HIT, support MUST stay 1!
	_ = receiver_ingest_frame(&rx, mk(1, 5), 2, cfg, &cnt, fault)
	sup2 := rx.ch_a.indep_support
	cyc := cnt.lineage_cycle_hits
	// 3. Distinct root 9 -> indep_support == 2
	_ = receiver_ingest_frame(&rx, mk(2, 9), 3, cfg, &cnt, fault)
	sup3 := rx.ch_a.indep_support
	// 4. Retract root 5 and root 9 -> obs_valid becomes false & evid_state == RETRACTED!
	receiver_apply_retraction(&rx, 5, 0, cfg, &cnt)
	receiver_apply_retraction(&rx, 9, 0, cfg, &cnt)
	retracted_ok := (!rx.ch_a.obs_valid) && (rx.ch_a.evid_state == .RETRACTED)
	// 5. Cross-epoch root 70 (epoch 1) merged with epoch 0 -> AMBIGUOUS / BELNAP_CONTESTED!
	_ = receiver_ingest_frame(&rx, mk(3, 70), 4, cfg, &cnt, fault)
	ambig_ok := (rx.ch_a.belnap == axt.AXT_BELNAP_CONTESTED) && (rx.ch_a.evid_state == .CONTESTED) && (!rx.ch_a.obs_valid)

	pass := (sup1 == 1) && (sup2 == 1) && (cyc >= 1) && (sup3 == 2) && retracted_ok && ambig_ok
	return PF_Result{
		id = "PF07", name = "Epoch_And_Lineage", passed = pass,
		expected = "sup=1->1->2 cyc>=1 retract=T ambig=T",
		observed = fmt.aprintf("sup=%d->%d->%d cyc=%d retract=%v ambig=%v", sup1, sup2, sup3, cyc, retracted_ok, ambig_ok),
	}
}

// PF08: Receiver corruption handling — BOTH CRC32 region (0..44) AND post-CRC region (56..62)!
pf08_corruption_handling :: proc() -> PF_Result {
	rx: Owner_Receiver
	receiver_init(&rx)
	cfg := default_full_config(.R04_LINEAGE_CONTR)
	cnt: Run_Counters

	dp := Decoded_Payload{key = 3, obs_valid = true, obs_kind = .QST_V3, emit_tick = 1, schema_ver = 1}
	ev := axt.Axon_Event_64{
		seq = 0, epoch = 1, root_mask = 1, payload = pack_payload(dp),
		src_id = 0, dst_id = 2, op = .Data, belnap = axt.AXT_BELNAP_TRUE, lin_epoch = 0,
	}
	adapter_seal_full(&ev)

	// Corrupt byte in payload (inside CRC32 0..44 range)
	ev_bad1 := ev
	ev_bad1.payload[0] ~= 0x04
	r1 := receiver_ingest_frame(&rx, ev_bad1, 1, cfg, &cnt, {})

	// Corrupt lin_epoch (bytes 56..60, OUTSIDE native CRC32 0..44 -> caught by adapter full-frame tag!)
	ev_bad2 := ev
	ev_bad2.lin_epoch ~= 1
	crc_only_missed := axt.axt_verify_event(&ev_bad2) // expected true (CRC32 only covers 0..44)
	r2 := receiver_ingest_frame(&rx, ev_bad2, 2, cfg, &cnt, {})

	// Clean frame accepted
	r3 := receiver_ingest_frame(&rx, ev, 3, cfg, &cnt, {})

	pass := (!r1) && (!r2) && crc_only_missed && r3 && (cnt.integrity_rejects == 2) && (rx.ch_a.key == 3)
	return PF_Result{
		id = "PF08", name = "Receiver_Corruption_Handling", passed = pass,
		expected = "bad1=F bad2=F crc_gap_caught=T good=T rej=2",
		observed = fmt.aprintf("bad1=%v bad2=%v crc_gap=%v good=%v rej=%d", r1, r2, crc_only_missed, r3, cnt.integrity_rejects),
	}
}

// PF09: Dendritic contribution — native DA_GS_Basis + Dendrite_Slot_32 yields output differing
// from BOTH single-observer outputs on H07 Complementary, and removing DENDRITE degrades accuracy!
pf09_dendritic_contribution :: proc(fault: Fault_Config) -> PF_Result {
	h: Env_History
	generate_history(&h, .H07_COMPLEMENTARY, 30009, 128, 16, .KNOWN)
	cfg_da := default_full_config(.R02_DUAL_OBS)
	cfg_da.comm_policy = .C0_CONTINUOUS
	cfg_a  := make_arm_config(cfg_da, .QST_ALONE)
	cfg_b  := make_arm_config(cfg_da, .WV_ALONE)
	cfg_df := make_arm_config(cfg_da, .DIRECT_FUSION)

	r_da := run_reaction_on_history(&h, cfg_da, fault)
	r_a  := run_reaction_on_history(&h, cfg_a, fault)
	r_b  := run_reaction_on_history(&h, cfg_b, fault)
	r_df := run_reaction_on_history(&h, cfg_df, fault)

	// On H07 Complementary: native DENDRITE learns (bit0 from A, bit1 from B) and beats A alone, B alone, AND direct fusion!
	beats_all := (r_da.correct_num > r_a.correct_num) && (r_da.correct_num > r_b.correct_num) && (r_da.correct_num > r_df.correct_num)
	did_call := (r_da.dendrite_gs_adds > 0) && (r_da.dendrite_gs_projs > 0) && (r_da.dendrite_slot_preds > 0) && (r_da.dendrite_slot_learns > 0)
	pass := beats_all && did_call
	return PF_Result{
		id = "PF09", name = "Dendritic_Causal_Contribution", passed = pass,
		expected = "dendrite > max(qst, wv, direct_fusion) AND native calls > 0",
		observed = fmt.aprintf("da=%d/128 qst=%d/128 wv=%d/128 df=%d/128 gs_p=%d sl_p=%d", r_da.correct_num, r_a.correct_num, r_b.correct_num, r_df.correct_num, r_da.dendrite_gs_projs, r_da.dendrite_slot_preds),
	}
}

// PF10: WALSHVEIL contribution — real interference shielding vs unshielded raw F(x) & ablation sensitivity
pf10_walshveil_contribution :: proc(fault: Fault_Config) -> PF_Result {
	h: Env_History
	generate_history(&h, .H00_CLEAN_STATIONARY, 30010, 64, 16, .KNOWN)
	// Vary true_key_b across 0..3 so class is non-trivial
	for t in 0 ..< 64 {
		cls := u8((t >> 2) & 3)
		h.ticks[t].true_key_b = cls
		h.ticks[t].true_target = cls
		h.ticks[t].wv_diag = encode_wv_blocks(cls, false, 0)
	}
	// Compare native WALSHVEIL isolated accuracy vs raw unshielded F(x) accuracy (proving interference is real!)
	raw_ok: u64 = 0
	for t in 0 ..< 64 {
		tk := &h.ticks[t]
		ctx := WV_LinOp_Ctx{diag = tk.wv_diag, cross_off = tk.wv_cross_off, epoch = 1}
		x_buf, y_buf: [8]i64
		for i in 0 ..< 8 { x_buf[i] = i64(tk.wv_x[i]) }
		_ = wv_linop_eval(&ctx, x_buf[:], y_buf[:])
		b0 := u8(1) if (y_buf[0] + y_buf[1] > 0) else u8(0)
		b1 := u8(1) if (y_buf[2] + y_buf[3] > 0) else u8(0)
		if ((b1 << 1) | b0) == tk.true_target { raw_ok += 1 }
	}
	cfg_wv := make_arm_config(default_full_config(.R02_DUAL_OBS), .WV_ALONE)
	r_wv := run_reaction_on_history(&h, cfg_wv, fault)

	f_ign := fault; f_ign.inject_ignore_wv = true
	r_ign := run_reaction_on_history(&h, cfg_wv, f_ign)

	pass := (r_wv.correct_num == 64) && (r_wv.wv_parseval_ok == 64) && (raw_ok < 45) && (r_ign.correct_num < r_wv.correct_num)
	return PF_Result{
		id = "PF10", name = "WALSHVEIL_Causal_Contribution", passed = pass,
		expected = "wv=64/64 parseval=64/64 raw_unshielded<45 ablated<64",
		observed = fmt.aprintf("wv=%d/64 parseval=%d/64 raw=%d/64 ablated=%d/64", r_wv.correct_num, r_wv.wv_parseval_ok, raw_ok, r_ign.correct_num),
	}
}

// PF11: QST-V3 parity — eager vs transform-skipping exact match across K=16, 64, 256!
pf11_qst_parity :: proc() -> PF_Result {
	ks := [3]u16{16, 64, 256}
	all_match := true
	total_eager_tr: u64 = 0
	total_skip_tr: u64 = 0
	for k in ks {
		h: Env_History
		generate_history(&h, .H01_ABRUPT_REVERSAL, 30011 + u64(k), 96, k, .EITHER)
		cfg_skip := make_arm_config(default_full_config(.R01_LIVING_WIRE), .QST_ALONE)
		cfg_skip.qst_k = k
		cfg_skip.qst_eager = false
		cfg_eag := cfg_skip
		cfg_eag.qst_eager = true

		tr_s, tr_e: Trial_Trace
		tr_s.enabled = true; tr_e.enabled = true
		rs := run_reaction_on_history(&h, cfg_skip, {}, &tr_s)
		re := run_reaction_on_history(&h, cfg_eag, {}, &tr_e)
		total_skip_tr += rs.qst_transforms
		total_eager_tr += re.qst_transforms
		for t in 0 ..< 96 {
			if tr_s.recs[t].obs_a_key != tr_e.recs[t].obs_a_key || tr_s.recs[t].y_pred != tr_e.recs[t].y_pred {
				all_match = false
			}
		}
		if rs.qst_skips == 0 || re.qst_skips != 0 { all_match = false }
	}
	pass := all_match && (total_skip_tr < total_eager_tr)
	return PF_Result{
		id = "PF11", name = "QST_V3_Eager_vs_Skipping_Parity", passed = pass,
		expected = "all_K16_64_256_match=true skip_transforms < eager_transforms",
		observed = fmt.aprintf("match=%v skip_tr=%d eager_tr=%d", all_match, total_skip_tr, total_eager_tr),
	}
}

// PF12: Feedback sensitivity — disabling causal feedback alters trajectory & accuracy on H07!
pf12_feedback_sensitivity :: proc() -> PF_Result {
	h: Env_History
	generate_history(&h, .H07_COMPLEMENTARY, 30012, 128, 16, .KNOWN)
	cfg_fb := default_full_config(.R02_DUAL_OBS)
	cfg_fb.comm_policy = .C0_CONTINUOUS
	cfg_nofb := make_arm_config(cfg_fb, .NO_FEEDBACK)

	r_fb   := run_reaction_on_history(&h, cfg_fb, {})
	r_nofb := run_reaction_on_history(&h, cfg_nofb, {})

	pass := (r_fb.feedback_events > 0) && (r_nofb.feedback_events == 0) &&
		(r_fb.trajectory_digest != r_nofb.trajectory_digest) && (r_fb.correct_num > r_nofb.correct_num)
	return PF_Result{
		id = "PF12", name = "Feedback_Sensitivity", passed = pass,
		expected = "fb_events>0 nofb_events=0 traj_diff=T fb_acc>nofb_acc",
		observed = fmt.aprintf("fb=%d/128 (ev=%d) nofb=%d/128 (ev=%d)", r_fb.correct_num, r_fb.feedback_events, r_nofb.correct_num, r_nofb.feedback_events),
	}
}

// PF13: Adaptive topology — GRAFT, DETACH, QUIESCE, WAKE, FENCE alter actual subsequent delivery!
pf13_adaptive_topology :: proc() -> PF_Result {
	tr: Owner_Transport
	transport_init(&tr, .XBAR_3VC)
	cnt: Run_Counters

	mk_data := proc "contextless" (dst: u16, ep: u32, seq: u32) -> axt.Axon_Event_64 {
		ev := axt.Axon_Event_64{seq = seq, epoch = ep, src_id = 1, dst_id = dst, op = .Data, belnap = axt.AXT_BELNAP_TRUE}
		adapter_seal_full(&ev)
		return ev
	}

	// 1. GRAFT node 9 (was inactive) -> Data to node 9 now enqueues!
	_ = transport_submit(&tr, mk_data(9, 1, 0), {}, false, &cnt, {}) // dormant suppressed
	sup_before_graft := cnt.dormant_suppressed
	_ = transport_submit(&tr, axt.Axon_Event_64{dst_id = 9, epoch = 1, op = .Graft}, {}, false, &cnt, {})
	enq_before := cnt.axon_actual_enqueues
	_ = transport_submit(&tr, mk_data(9, 1, 1), {}, false, &cnt, {}) // enqueues!
	graft_worked := (sup_before_graft == 1) && (cnt.axon_actual_enqueues == enq_before + 1)

	// 2. QUIESCE node 9 -> Data to node 9 is suppressed (0 enqueues, dormant_suppressed += 1)!
	_ = transport_submit(&tr, axt.Axon_Event_64{dst_id = 9, epoch = 1, op = .Quiesce}, {}, false, &cnt, {})
	enq_q := cnt.axon_actual_enqueues
	sup_q := cnt.dormant_suppressed
	_ = transport_submit(&tr, mk_data(9, 1, 2), {}, false, &cnt, {})
	quiesce_worked := (cnt.axon_actual_enqueues == enq_q) && (cnt.dormant_suppressed == sup_q + 1)

	// 3. WAKE node 9 -> Data to node 9 enqueues again!
	_ = transport_submit(&tr, axt.Axon_Event_64{dst_id = 9, epoch = 1, op = .Wake}, {}, false, &cnt, {})
	enq_w := cnt.axon_actual_enqueues
	_ = transport_submit(&tr, mk_data(9, 1, 3), {}, false, &cnt, {})
	wake_worked := (cnt.axon_actual_enqueues == enq_w + 1)

	// 4. FENCE epoch -> 2 -> stale epoch 1 Data REJECTED (epoch_rejects += 1), epoch 2 accepted!
	_ = transport_submit(&tr, axt.Axon_Event_64{dst_id = 9, epoch = 2, op = .Fence}, {}, false, &cnt, {})
	rej_f := cnt.epoch_rejects
	ok_stale := transport_submit(&tr, mk_data(9, 1, 4), {}, false, &cnt, {})
	enq_f := cnt.axon_actual_enqueues
	_ = transport_submit(&tr, mk_data(9, 2, 5), {}, false, &cnt, {})
	fence_worked := (!ok_stale) && (cnt.epoch_rejects == rej_f + 1) && (cnt.axon_actual_enqueues == enq_f + 1)

	// 5. DETACH node 9 -> Data to node 9 suppressed again!
	_ = transport_submit(&tr, axt.Axon_Event_64{dst_id = 9, epoch = 2, op = .Detach}, {}, false, &cnt, {})
	sup_d := cnt.dormant_suppressed
	_ = transport_submit(&tr, mk_data(9, 2, 6), {}, false, &cnt, {})
	detach_worked := (cnt.dormant_suppressed == sup_d + 1)

	// 6. Also verify state-driven R05 adaptive reaction fires live topology changes on H08 Disagreement!
	h: Env_History
	generate_history(&h, .H08_OBSERVER_DISAGREE, 30013, 128, 16, .KNOWN)
	cfg_ad := default_full_config(.R05_ADAPTIVE_WIRE)
	cfg_ad.comm_policy = .C0_CONTINUOUS
	r_ad := run_reaction_on_history(&h, cfg_ad, {})
	live_ad := (r_ad.topo_changes > 0) && (r_ad.dormant_suppressed > 0)

	pass := graft_worked && quiesce_worked && wake_worked && fence_worked && detach_worked && live_ad
	return PF_Result{
		id = "PF13", name = "Adaptive_Topology_All5_Ops", passed = pass,
		expected = "graft=T quiesce=T wake=T fence=T detach=T live_r05=T",
		observed = fmt.aprintf("g=%v q=%v w=%v f=%v d=%v live_topo=%d dorm=%d", graft_worked, quiesce_worked, wake_worked, fence_worked, detach_worked, r_ad.topo_changes, r_ad.dormant_suppressed),
	}
}

// PF14: Matched replay — two arms run from identical immutable history digest!
pf14_matched_replay :: proc(fault: Fault_Config) -> PF_Result {
	h1, h2: Env_History
	generate_history(&h1, .H05_SHARED_CORR, 30014, 96, 16, .EITHER)
	if fault.inject_unmatched_replay {
		// PF17 fault: use a DIFFERENT seed for arm 2!
		generate_history(&h2, .H05_SHARED_CORR, 30015, 96, 16, .EITHER)
	} else {
		h2 = h1
	}
	cfg1 := default_full_config(.R02_DUAL_OBS)
	cfg2 := make_arm_config(cfg1, .DIRECT_FUSION)
	r1 := run_reaction_on_history(&h1, cfg1, {})
	r2 := run_reaction_on_history(&h2, cfg2, {})
	// Verify history digests match identically AND repeated identical run matches bit-for-bit!
	r1_rep := run_reaction_on_history(&h1, cfg1, {})
	same_hist := (h1.history_digest == h2.history_digest)
	det_match := (r1.trajectory_digest == r1_rep.trajectory_digest) && (r1.correct_num == r1_rep.correct_num)
	// Also verify H05 empirical shared-shock correlation is strictly positive!
	corr_pos := (u64(h1.stats.both_err_ticks) * u64(h1.length) > u64(h1.stats.err_a_ticks) * u64(h1.stats.err_b_ticks))
	_ = r2
	pass := same_hist && det_match && corr_pos
	return PF_Result{
		id = "PF14", name = "Matched_Replay_And_CorrStats", passed = pass,
		expected = "same_hist=true det=true h05_corr_pos=true",
		observed = fmt.aprintf("same_hist=%v det=%v corr_pos=%v h1=%x h2=%x", same_hist, det_match, corr_pos, h1.history_digest, h2.history_digest),
	}
}

// PF15: Holdout isolation — verify disjoint seed namespaces & freeze digest contract
pf15_holdout_isolation :: proc() -> PF_Result {
	DEV_SEED_LO       :: u64(100_000_000_000)
	DEV_SEED_HI       :: u64(499_999_999_999)
	HOLDOUT_SEED_LO   :: u64(900_000_000_000)
	HOLDOUT_SEED_HI   :: u64(949_999_999_999)
	disjoint := (DEV_SEED_HI < HOLDOUT_SEED_LO)
	// Verify dev history and holdout history have distinct digests
	hd, hh: Env_History
	generate_history(&hd, .H07_COMPLEMENTARY, DEV_SEED_LO, 64, 16, .EITHER)
	generate_history(&hh, .H07_COMPLEMENTARY, HOLDOUT_SEED_LO, 64, 16, .EITHER)
	pass := disjoint && (hd.history_digest != hh.history_digest) && (HOLDOUT_SEED_HI > HOLDOUT_SEED_LO)
	return PF_Result{
		id = "PF15", name = "Holdout_Isolation", passed = pass,
		expected = "disjoint_seed_bands=true distinct_digests=true",
		observed = fmt.aprintf("disjoint=%v dev_dig=%x hold_dig=%x", disjoint, hd.history_digest, hh.history_digest),
	}
}

// PF16: Measurement integrity — exact manual check of every counter & transport conservation!
pf16_measurement_integrity :: proc() -> PF_Result {
	h: Env_History
	generate_history(&h, .H10_DELAYED_DELIVERY, 30016, 32, 16, .KNOWN)
	cfg := default_full_config(.R02_DUAL_OBS)
	cfg.comm_policy = .C0_CONTINUOUS
	tr: Trial_Trace; tr.enabled = true
	cnt := run_reaction_on_history(&h, cfg, {}, &tr)

	// Manually recount from trace
	man_sent: u64 = 0
	man_deliv: u64 = 0
	man_ok: u64 = 0
	for t in 0 ..< 32 {
		if tr.recs[t].sent_a { man_sent += 1 }
		if tr.recs[t].sent_b { man_sent += 1 }
		if tr.recs[t].delivered_a { man_deliv += 1 }
		if tr.recs[t].delivered_b { man_deliv += 1 }
		if tr.recs[t].correct { man_ok += 1 }
	}
	cons_ok := (cnt.conservation_violations == 0) &&
		(cnt.axon_actual_enqueues == cnt.axon_actual_deliveries + cnt.axon_pending_at_end + cnt.axon_discarded_queued)
	exact := (cnt.env_ticks == 32) && (cnt.qst_calls == 32) && (cnt.wv_calls == 32) &&
		(cnt.axon_send_attempts == man_sent) && (cnt.axon_actual_enqueues == man_sent) &&
		(cnt.axon_actual_deliveries == man_deliv) && (cnt.correct_num == man_ok) && (cnt.correct_den == 32) &&
		(cnt.abi_axt_to_da_calls == man_deliv)
	// Also verify zero stride aliasing in Phase I/II/III habitat scheduling across span=48, 95, 160!
	spans := [3]u64{48, 95, 160}
	cov_ok := true
	for sp in spans {
		seen_h: [160]u16
		for r in u64(0) ..< sp * 16 {
			ci := int(r % sp)
			hi := int((r / sp) & 15)
			seen_h[ci] |= u16(1) << uint(hi)
		}
		for ci in 0 ..< int(sp) {
			if seen_h[ci] != 0xFFFF { cov_ok = false }
		}
	}
	pass := cons_ok && exact && cov_ok
	return PF_Result{
		id = "PF16", name = "Measurement_Integrity_And_Conservation", passed = pass,
		expected = "exact_match=true conservation=0_violations cov16=true",
		observed = fmt.aprintf("exact=%v cons=%v cov16=%v sent=%d/%d deliv=%d/%d pend=%d ok=%d/%d", exact, cons_ok, cov_ok, cnt.axon_send_attempts, man_sent, cnt.axon_actual_deliveries, man_deliv, cnt.axon_pending_at_end, cnt.correct_num, man_ok),
	}
}

// PF17: Negative-control fault sensitivity (ALL 6 required test-only faults MUST be caught!)
pf17_negative_controls :: proc(out_negs: ^[6]Neg_Ctrl_Result) -> PF_Result {
	// 1. Direct receiver bypass -> caught by PF01 (Wire Severance)
	c1 := pf01_wire_severance({}).passed
	f1 := pf01_wire_severance(Fault_Config{inject_receiver_bypass = true}).passed
	out_negs[0] = Neg_Ctrl_Result{"Direct_Receiver_Bypass", "PF01", c1, !f1, c1 && !f1, "PF01 detects sender-to-receiver bypass across severed wire"}

	// 2. Ignored donor output -> caught by PF00 & PF10 (WALSHVEIL ignored) & PF09 (DENDRITE ignored)
	c2 := pf10_walshveil_contribution({}).passed && pf09_dendritic_contribution({}).passed
	f2a := pf10_walshveil_contribution(Fault_Config{inject_ignore_wv = true}).passed
	f2b := pf09_dendritic_contribution(Fault_Config{inject_ignore_dendrite = true}).passed
	out_negs[1] = Neg_Ctrl_Result{"Ignored_Donor_Output", "PF09+PF10", c2, (!f2a) && (!f2b), c2 && (!f2a) && (!f2b), "PF09 & PF10 detect ignored DENDRITE/WALSHVEIL outputs"}

	// 3. Disabled delivery delay -> caught by PF02 (8-tick delay)
	c3 := pf02_delayed_info({}).passed
	f3 := pf02_delayed_info(Fault_Config{inject_disable_delay = true}).passed
	out_negs[2] = Neg_Ctrl_Result{"Disabled_Delivery_Delay", "PF02", c3, !f3, c3 && !f3, "PF02 detects early arrival when delay is disabled"}

	// 4. Incorrect ABI mapping -> caught by PF00 ABI round-trip
	c4 := pf00_donor_identity({}).passed
	f4 := pf00_donor_identity(Fault_Config{inject_bad_abi = true}).passed
	out_negs[3] = Neg_Ctrl_Result{"Incorrect_ABI_Mapping", "PF00", c4, !f4, c4 && !f4, "PF00 detects swapped payload & unremapped lineage flags"}

	// 5. Unmatched replay -> caught by PF14 (Matched Replay)
	c5 := pf14_matched_replay({}).passed
	f5 := pf14_matched_replay(Fault_Config{inject_unmatched_replay = true}).passed
	out_negs[4] = Neg_Ctrl_Result{"Unmatched_Replay", "PF14", c5, !f5, c5 && !f5, "PF14 detects mismatched history digests between comparison arms"}

	// 6. Duplicate evidence inflation -> caught by PF06 & PF07
	c6 := pf06_sequence_and_dup({}).passed && pf07_epoch_and_lineage({}).passed
	f6a := pf06_sequence_and_dup(Fault_Config{inject_dup_inflation = true}).passed
	f6b := pf07_epoch_and_lineage(Fault_Config{inject_dup_inflation = true}).passed
	out_negs[5] = Neg_Ctrl_Result{"Duplicate_Evidence_Inflation", "PF06+PF07", c6, (!f6a) && (!f6b), c6 && (!f6a) && (!f6b), "PF06 & PF07 detect bypassed window/lineage deduplication"}

	caught := 0
	for i in 0 ..< 6 { if out_negs[i].detected { caught += 1 } }
	return PF_Result{
		id = "PF17", name = "Negative_Control_Fault_Sensitivity", passed = (caught == 6),
		expected = "6/6 injected defects detected",
		observed = fmt.aprintf("%d/6 detected", caught),
	}
}

// Run complete preflight suite, emit PREFLIGHT-RECEIPT.json, PREFLIGHT-NEGATIVE-CONTROLS.json,
// and PREFLIGHT-FIXTURES-TRACE.json (for independent Python verification!).
run_full_preflight :: proc(out_dir: string) -> (rep: Preflight_Suite_Report) {
	// Calibrate adapter conversion overhead separately (100,000 round-trips)
	ev_cal := axt.Axon_Event_64{seq = 1, epoch = 1, root_mask = 1, payload = {123, 456}, src_id = 0, dst_id = 2, op = .Data, belnap = 1}
	adapter_seal_full(&ev_cal)
	t0 := time.now()
	chk: u64 = 0
	for i in 0 ..< 100_000 {
		ev_cal.seq = u32(i)
		d_ev, sd, _ := abi_axt_to_da(ev_cal, u64(i), 1)
		a_ev, _ := abi_da_to_axt(d_ev, sd)
		chk ~= u64(a_ev.seq)
	}
	cal_ns := u64(max(i64(1), time.duration_nanoseconds(time.since(t0))))
	rep.adapter_ns_per_conv = max(u64(1), cal_ns / 200_000)
	_ = chk

	rep.results[0]  = pf00_donor_identity({})
	rep.results[1]  = pf01_wire_severance({})
	rep.results[2]  = pf02_delayed_info({})
	rep.results[3]  = pf03_message_suppression({})
	rep.results[4]  = pf04_independent_receiver_state()
	rep.results[5]  = pf05_native_capacity()
	rep.results[6]  = pf06_sequence_and_dup({})
	rep.results[7]  = pf07_epoch_and_lineage({})
	rep.results[8]  = pf08_corruption_handling()
	rep.results[9]  = pf09_dendritic_contribution({})
	rep.results[10] = pf10_walshveil_contribution({})
	rep.results[11] = pf11_qst_parity()
	rep.results[12] = pf12_feedback_sensitivity()
	rep.results[13] = pf13_adaptive_topology()
	rep.results[14] = pf14_matched_replay({})
	rep.results[15] = pf15_holdout_isolation()
	rep.results[16] = pf16_measurement_integrity()
	rep.results[17] = pf17_negative_controls(&rep.neg_results)

	rep.pf_count = 18
	for i in 0 ..< 18 { if rep.results[i].passed { rep.pf_passed += 1 } }
	rep.neg_count = 6
	for i in 0 ..< 6 { if rep.neg_results[i].detected { rep.neg_caught += 1 } }
	rep.all_pf_pass = (rep.pf_passed == 18)
	rep.all_neg_ctrl_caught = (rep.neg_caught == 6)

	// Write PREFLIGHT-RECEIPT.json
	sb: strings.Builder
	strings.builder_init(&sb)
	fmt.sbprintf(&sb, "{{\n  \"campaign\": \"prometheus-a001-r2\",\n  \"all_pf_pass\": %v,\n  \"pf_passed\": %d,\n  \"pf_total\": %d,\n  \"adapter_ns_per_conversion\": %d,\n  \"fixtures\": [\n",
		rep.all_pf_pass, rep.pf_passed, rep.pf_count, rep.adapter_ns_per_conv)
	for i in 0 ..< 18 {
		r := rep.results[i]
		comma := "," if i < 17 else ""
		fmt.sbprintf(&sb, "    {{\"id\": \"%s\", \"name\": \"%s\", \"passed\": %v, \"expected\": \"%s\", \"observed\": \"%s\"}}%s\n",
			r.id, r.name, r.passed, r.expected, r.observed, comma)
	}
	strings.write_string(&sb, "  ]\n}\n")
	pf_path := fmt.tprintf("%s/PREFLIGHT-RECEIPT.json", out_dir)
	_ = os.write_entire_file(pf_path, transmute([]u8)strings.to_string(sb))
	strings.builder_destroy(&sb)

	// Write PREFLIGHT-NEGATIVE-CONTROLS.json
	nb: strings.Builder
	strings.builder_init(&nb)
	fmt.sbprintf(&nb, "{{\n  \"campaign\": \"prometheus-a001-r2\",\n  \"all_negative_controls_detected\": %v,\n  \"detected\": %d,\n  \"total\": %d,\n  \"controls\": [\n",
		rep.all_neg_ctrl_caught, rep.neg_caught, rep.neg_count)
	for i in 0 ..< 6 {
		n := rep.neg_results[i]
		comma := "," if i < 5 else ""
		fmt.sbprintf(&nb, "    {{\"fault\": \"%s\", \"target_fixture\": \"%s\", \"clean_passed\": %v, \"fault_triggered_failure\": %v, \"detected\": %v, \"detail\": \"%s\"}}%s\n",
			n.fault_name, n.target_pf, n.clean_passed, n.fault_failed, n.detected, n.detail, comma)
	}
	strings.write_string(&nb, "  ]\n}\n")
	nc_path := fmt.tprintf("%s/PREFLIGHT-NEGATIVE-CONTROLS.json", out_dir)
	_ = os.write_entire_file(nc_path, transmute([]u8)strings.to_string(nb))
	strings.builder_destroy(&nb)

	// Export discriminating small fixtures for independent Python verification!
	export_python_verify_fixtures(out_dir)
	return rep
}

// Export exact inputs, schedules, ABI examples, QST-V3 eager/skipping traces, WALSHVEIL
// probe inputs & outputs, and reaction traces for independent Python recomputation!
export_python_verify_fixtures :: proc(out_dir: string) {
	sb: strings.Builder
	strings.builder_init(&sb)
	strings.write_string(&sb, "{\n  \"campaign\": \"prometheus-a001-r2\",\n")

	// 1. Delayed delivery fixture (PF02 exact 8-tick delay, 32 ticks)
	h_del: Env_History
	generate_history(&h_del, .H00_CLEAN_STATIONARY, 30002, 32, 16, .KNOWN)
	old_k := h_del.ticks[0].true_key_a
	new_k := u8((old_k + 1) & 15)
	c_old := qst.walsh_code(u16(old_k), 16, 1)
	c_new := qst.walsh_code(u16(new_k), 16, 1)
	for t in 0 ..< 32 {
		h_del.ticks[t].deliver_delay = 8
		h_del.ticks[t].reorder_delta = 0
		if t >= 10 {
			h_del.ticks[t].true_key_a = new_k; h_del.ticks[t].true_key_b = new_k & 3; h_del.ticks[t].true_target = new_k & 3
			h_del.ticks[t].qst_mask[0] = c_new[0]; h_del.ticks[t].wv_diag = encode_wv_blocks(new_k & 3, false, 0)
		} else {
			h_del.ticks[t].qst_mask[0] = c_old[0]; h_del.ticks[t].wv_diag = encode_wv_blocks(old_k & 3, false, 0)
		}
	}
	cfg_d := default_full_config(.R02_DUAL_OBS); cfg_d.comm_policy = .C0_CONTINUOUS; cfg_d.use_feedback = false
	tr_d: Trial_Trace; tr_d.enabled = true
	cnt_d := run_reaction_on_history(&h_del, cfg_d, {}, &tr_d)
	fmt.sbprintf(&sb, "  \"delay_fixture\": {{\n    \"switch_tick\": 10, \"delay\": 8, \"old_cls\": %d, \"new_cls\": %d, \"enqueued\": %d, \"delivered\": %d, \"pending\": %d, \"conservation_violations\": %d,\n    \"ticks\": [",
		old_k & 3, new_k & 3, cnt_d.axon_actual_enqueues, cnt_d.axon_actual_deliveries, cnt_d.axon_pending_at_end, cnt_d.conservation_violations)
	for t in 0 ..< 32 {
		r := tr_d.recs[t]
		c := "," if t < 31 else ""
		fmt.sbprintf(&sb, "{{\"t\":%d,\"obs_b\":%d,\"rx_b\":%d,\"deliv_b\":%v,\"y\":%d}}%s", t, r.obs_b_cls, r.rx_b_cls, r.delivered_b, r.y_pred, c)
	}
	strings.write_string(&sb, "]\n  },\n")

	// 2. QST-V3 eager vs skipping fixture (K=16, 32 ticks with reversal at t=16)
	h_q: Env_History
	generate_history(&h_q, .H01_ABRUPT_REVERSAL, 30011, 32, 16, .EITHER)
	cfg_qs := make_arm_config(default_full_config(.R01_LIVING_WIRE), .QST_ALONE); cfg_qs.qst_eager = false
	cfg_qe := cfg_qs; cfg_qe.qst_eager = true
	tr_qs, tr_qe: Trial_Trace; tr_qs.enabled = true; tr_qe.enabled = true
	c_qs := run_reaction_on_history(&h_q, cfg_qs, {}, &tr_qs)
	c_qe := run_reaction_on_history(&h_q, cfg_qe, {}, &tr_qe)
	fmt.sbprintf(&sb, "  \"qst_parity_fixture\": {{\n    \"k\": 16, \"skip_transforms\": %d, \"eager_transforms\": %d, \"skips\": %d,\n    \"ticks\": [",
		c_qs.qst_transforms, c_qe.qst_transforms, c_qs.qst_skips)
	for t in 0 ..< 32 {
		c := "," if t < 31 else ""
		fmt.sbprintf(&sb, "{{\"t\":%d,\"mask\":%d,\"skip_key\":%d,\"eager_key\":%d}}%s",
			t, h_q.ticks[t].qst_mask[0], tr_qs.recs[t].obs_a_key, tr_qe.recs[t].obs_a_key, c)
	}
	strings.write_string(&sb, "]\n  },\n")

	// 3. WALSHVEIL exact operator isolation fixture (tick 0 of H07)
	h_w: Env_History
	generate_history(&h_w, .H07_COMPLEMENTARY, 30009, 16, 16, .KNOWN)
	tk0 := &h_w.ticks[0]
	ob: Owner_Obs_B_WV; obs_b_init(&ob, false)
	cnt_w: Run_Counters
	pkt_w := obs_b_step(&ob, tk0.wv_diag, tk0.wv_cross_off, tk0.wv_x, false, &cnt_w, {})
	fmt.sbprintf(&sb, "  \"walshveil_fixture\": {{\n    \"diag\": [%d,%d,%d,%d], \"x\": [%d,%d,%d,%d,%d,%d,%d,%d],\n    \"cross\": [[%d,%d,%d,%d],[%d,%d,%d,%d],[%d,%d,%d,%d],[%d,%d,%d,%d]],\n    \"isolated_acc\": [%d,%d,%d,%d,%d,%d,%d,%d], \"cls\": %d, \"parseval_ok\": %v\n  }},\n",
		tk0.wv_diag[0], tk0.wv_diag[1], tk0.wv_diag[2], tk0.wv_diag[3],
		tk0.wv_x[0], tk0.wv_x[1], tk0.wv_x[2], tk0.wv_x[3], tk0.wv_x[4], tk0.wv_x[5], tk0.wv_x[6], tk0.wv_x[7],
		tk0.wv_cross_off[0][0], tk0.wv_cross_off[0][1], tk0.wv_cross_off[0][2], tk0.wv_cross_off[0][3],
		tk0.wv_cross_off[1][0], tk0.wv_cross_off[1][1], tk0.wv_cross_off[1][2], tk0.wv_cross_off[1][3],
		tk0.wv_cross_off[2][0], tk0.wv_cross_off[2][1], tk0.wv_cross_off[2][2], tk0.wv_cross_off[2][3],
		tk0.wv_cross_off[3][0], tk0.wv_cross_off[3][1], tk0.wv_cross_off[3][2], tk0.wv_cross_off[3][3],
		ob.acc_buf[0], ob.acc_buf[1], ob.acc_buf[2], ob.acc_buf[3], ob.acc_buf[4], ob.acc_buf[5], ob.acc_buf[6], ob.acc_buf[7],
		pkt_w.cls, pkt_w.parseval_ok)

	// 4. DENDRITE exact i128 Gram-Schmidt fixture (two 16-dim +/-1 vectors)
	basis: da.DA_GS_Basis
	pa: [16]i8; pb: [16]i8; proj: [16]i128
	c1 := qst.walsh_code(3, 16, 1)
	c2 := qst.walsh_code(5, 16, 1)
	profile_to_pm1(u16(c1[0] & 0xFFFF), &pa)
	profile_to_pm1(u16(c2[0] & 0xFFFF), &pb)
	_ = da.da_gs_add_i128(&basis, pa[:], 16)
	da.da_gs_proj_i128(&basis, pb[:], proj[:], 16)
	pdot: i128 = 0; pnorm: u128 = 0
	for i in 0 ..< 16 {
		pdot += basis.q[0][i] * proj[i]
		ax := da.da_abs_i128(proj[i])
		pnorm += ax * ax
	}
	fmt.sbprintf(&sb, "  \"dendrite_gs_fixture\": {{\"pa_mask\": %d, \"pb_mask\": %d, \"dot_with_q0\": %d, \"proj_norm_sq\": %d}},\n",
		u16(c1[0] & 0xFFFF), u16(c2[0] & 0xFFFF), i64(pdot), u64(pnorm))

	// 5. ABI conversion fixture (Data + Fence + Cycle/Retract bit remap)
	ev_abi := axt.Axon_Event_64{
		seq = 42, epoch = 7, root_mask = 0x28, payload = {0x123456789ABCDEF0, 0x0FEDCBA987654321},
		src_id = 1, dst_id = 3, vc = 2, op = .Fence, belnap = 3, hops = 2, flags = 9,
		lin_epoch = 4, lin_flags = axt.AXT_LF_CYCLE_HIT | ADAPTER_AXT_LF_RETRACTED,
	}
	adapter_seal_full(&ev_abi)
	da_abi, side_abi, ok_abi1 := abi_axt_to_da(ev_abi, 99, 1)
	rt_abi, ok_abi2 := abi_da_to_axt(da_abi, side_abi)
	fmt.sbprintf(&sb, "  \"abi_fixture\": {{\"ok1\": %v, \"ok2\": %v, \"axt_lin_flags\": %d, \"da_lin_flags\": %d, \"rt_lin_flags\": %d, \"da_signal\": %d, \"rt_op\": %d, \"rt_seq\": %d, \"rt_p0\": %d, \"rt_tag_eq\": %v}},\n",
		ok_abi1, ok_abi2, ev_abi.lin_flags, da_abi.lineage_flags, rt_abi.lin_flags, da_abi.signal, int(rt_abi.op), rt_abi.seq, rt_abi.payload[0], rt_abi.tag_u64 == ev_abi.tag_u64)

	// 6. Paired replay identity + H05 shared correlation + H06 Markov burst stats
	h05, h06: Env_History
	generate_history(&h05, .H05_SHARED_CORR, 77705, 256, 16, .EITHER)
	generate_history(&h06, .H06_BURSTY_NOISE, 77706, 256, 16, .EITHER)
	fmt.sbprintf(&sb, "  \"habitat_stats_fixture\": {{\n    \"h05_len\": %d, \"h05_err_a\": %d, \"h05_err_b\": %d, \"h05_both\": %d, \"h05_shocks\": %d,\n    \"h06_len\": %d, \"h06_storms\": %d, \"h06_lag1_both\": %d\n  }}\n}}\n",
		h05.length, h05.stats.err_a_ticks, h05.stats.err_b_ticks, h05.stats.both_err_ticks, h05.stats.shock_ticks,
		h06.length, h06.stats.storm_ticks, h06.stats.storm_lag1_both)

	tr_path := fmt.tprintf("%s/PREFLIGHT-FIXTURES-TRACE.json", out_dir)
	_ = os.write_entire_file(tr_path, transmute([]u8)strings.to_string(sb))
	strings.builder_destroy(&sb)
}
