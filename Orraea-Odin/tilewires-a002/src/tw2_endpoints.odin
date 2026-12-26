package tilewires_a002

// ============================================================================
// TILEWIRES-A002 · Functional Mathematical Endpoints (8 Lean Typed Adapters)
//
// Embeds `Tw2_Ep_Head` (32 B) at offset 0 of every typed endpoint struct:
//   - Functional ports (`emit_port`, `accept_ports`) validated by `tw2_compile`.
//   - Native ablation controls (`plastic_frozen`, `repair_disabled`, `quiesced`).
//   - Zero discarded inference results, zero pass-through predictions, zero
//     unused received state, honest UNKNOWN/CONTESTED outputs, honest `on_ctl`,
//     and lean per-organ state (72 B..4,264 B vs 7,744 B monolithic a001).
//   - Syncs `Tubulina_Core.epoch -> head.epoch` on catastrophe so post-catastrophe
//     packets never get falsely fenced as stale!
//
// Zero floats, zero `do`, zero `/` or `%`, zero heap allocations.
// ============================================================================

import tw  "../../tilewires/src"
import cap "../../cap-frozen/src"
import wv  "../../walshveil/src"
import hl  "../../holo/src"
import q3  "../../qst-v3/src"
import ht  "../../holotsugi/src"
import pal "../../palindromia/src"
import tb  "../../tubulina/src"
import tb2 "../../tubulina-v2/src"
import phy "../../physis/src"

@(private)
tw2_init_head :: #force_inline proc "contextless" (h: ^Tw2_Ep_Head, id: u16, emit_p: Port_Kind, accept_p: Port_Set) {
	h^ = Tw2_Ep_Head{
		magic        = TW2_EP_MAGIC,
		id           = id,
		accept_ports = accept_p,
		emit_port    = emit_p,
		epoch        = 1,
	}
}

@(private)
tw2_base_ctl :: #force_inline proc "contextless" (h: ^Tw2_Ep_Head, op: tw.Axon_Op, epoch: u32) -> bool {
	if h == nil { return false }
	#partial switch op {
	case .QUIESCE:
		h.quiesced = true
		return true
	case .WAKE:
		h.quiesced = false
		return true
	case .FENCE:
		if epoch > h.epoch { h.epoch = epoch }
		return true
	}
	return false
}

@(private)
tw2_emit_pkt :: #force_inline proc "contextless" (
	h: ^Tw2_Ep_Head,
	tick: u64,
	out_buf: []tw.Axon_Packet_64,
	p0, p1: i64,
	wk: tw.Wire_Kind,
	belnap: u8,
	flags: u16 = 0,
	op: tw.Axon_Op = .DATA,
) -> int {
	if h.quiesced || len(out_buf) == 0 { return 0 }
	p := tw.Axon_Packet_64{
		seq       = u32(tick & 0xFFFF_FFFF),
		epoch     = max(h.epoch, 1),
		src_id    = h.id,
		dst_id    = 0,
		vc        = tw.TW_VC_DATA if op == .DATA else tw.TW_VC_CTRL,
		op        = op,
		belnap    = belnap,
		wire_kind = wk,
		payload   = {p0, p1},
		flags     = flags,
	}
	tw.tw_packet_seal(&p)
	out_buf[0] = p
	h.emit_count += 1
	return 1
}

@(private)
tw2_reject_unmeasured_quant :: #force_inline proc "contextless" (h: ^Tw2_Ep_Head, pkt: ^tw.Axon_Packet_64) -> bool {
	if (pkt.flags & TW2_PF_QUANT_PHASE) != 0 || pkt.wire_kind == .QUANT_PHASE {
		h.recv_refused += 1
		h.last_status = .REFUSED_QUANT_DOMAIN
		return true
	}
	return false
}

// ============================================================================
// 1. CAP (`cap-frozen` 080) — Supports 3 Distinct Functional Output Ports:
//    `.SCALAR_PRED` (prediction), `.FACTOR_LAW` (acquired factor), `.RESIDUAL_ERR`!
// ============================================================================
Tw2_Cap_Ep :: struct {
	head:      Tw2_Ep_Head,
	model:     cap.Cap_Model,
	query_a:   u8,
	query_b:   u8,
	has_obs:   bool,
	_pad0:     u8,
	last_pred: i32,
	crystals:  u32,
	reversals: u32,
}

@(private)
tw2_cap_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	s := (^Tw2_Cap_Ep)(user)
	if s == nil || pkt == nil { return .REFUSED_INVALID_NODE }
	if tw2_reject_unmeasured_quant(&s.head, pkt) { return .REFUSED_QUANT_DOMAIN }
	if pkt.belnap == tw.TW_BELNAP_CONTESTED {
		s.head.recv_refused += 1
		s.head.last_status = .REFUSED_CONTAM_LINEAGE
		return .REFUSED_CONTAM_LINEAGE
	}
	if pkt.belnap == tw.TW_BELNAP_UNKNOWN {
		s.head.last_status = .OK_DELIVERED
		return .OK_DELIVERED
	}
	a := int(pkt.payload[1] & 15)
	b := int((pkt.payload[1] >> 4) & 15)
	s.query_a = u8(a)
	s.query_b = u8(b)
	s.head.recv_count += 1
	// Ablation: if plasticity is frozen, query still updates coordinate but model does NOT mutate!
	if !s.head.plastic_frozen {
		target := i32(pkt.payload[0])
		cap.cap_observe_online(&s.model, a, b, target, true)
		s.has_obs = true
		if (s.head.recv_count & 15) == 0 && cap.cap_omega_count(&s.model.omega) >= 96 {
			if cap.cap_try_crystallize_step(&s.model, true, true) {
				s.crystals += 1
			}
		}
	}
	s.last_pred = cap.cap_pred(&s.model, a, b)
	s.head.last_status = .OK_DELIVERED
	return .OK_DELIVERED
}

@(private)
tw2_cap_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []tw.Axon_Packet_64) -> int {
	s := (^Tw2_Cap_Ep)(user)
	if s == nil { return 0 }
	if !s.has_obs {
		return tw2_emit_pkt(&s.head, tick, out_buf, 0, 0, .AXON_CRC, tw.TW_BELNAP_UNKNOWN)
	}
	#partial switch s.head.emit_port {
	case .FACTOR_LAW:
		for slot := cap.CAP_MAX_F - 1; slot >= 0; slot -= 1 {
			f := &s.model.factors[slot]
			if f.state == u8(cap.Cap_Factor_State.ACTIVE) {
				packed := u64(f.u_bits) | (u64(f.v_bits) << 16) | (u64(f.u_mask) << 32) | (u64(f.v_mask) << 48)
				return tw2_emit_pkt(&s.head, tick, out_buf, i64(packed), i64(f.scale) | (i64(slot) << 16), .AXON_CRC, tw.TW_BELNAP_TRUE)
			}
		}
		return tw2_emit_pkt(&s.head, tick, out_buf, 0, 0, .AXON_CRC, tw.TW_BELNAP_UNKNOWN)
	case .RESIDUAL_ERR:
		l1 := cap.cap_e_l1_omega(&s.model)
		return tw2_emit_pkt(&s.head, tick, out_buf, l1, i64(s.model.e.count), .AXON_CRC, tw.TW_BELNAP_TRUE)
	}
	qa := int(s.query_a)
	qb := int(s.query_b)
	pred := cap.cap_pred(&s.model, qa, qb)
	s.last_pred = pred
	meta := i64(qa) | (i64(qb) << 4) | (i64(s.crystals) << 16)
	return tw2_emit_pkt(&s.head, tick, out_buf, i64(pred), meta, .AXON_CRC, tw.TW_BELNAP_TRUE)
}

@(private)
tw2_cap_ctl :: proc "contextless" (user: rawptr, op: tw.Axon_Op, epoch: u32) -> bool {
	s := (^Tw2_Cap_Ep)(user)
	if s == nil { return false }
	if tw2_base_ctl(&s.head, op, epoch) { return true }
	if op == .RETRACT && !s.head.plastic_frozen {
		for slot := cap.CAP_MAX_F - 1; slot >= 0; slot -= 1 {
			if s.model.factors[slot].state == u8(cap.Cap_Factor_State.ACTIVE) {
				if cap.cap_reverse_factor(&s.model, slot) {
					s.reversals += 1
					return true
				}
			}
		}
		return false
	}
	return false
}

tw2_ep_cap :: proc "contextless" (s: ^Tw2_Cap_Ep, id: u16, emit_port: Port_Kind = .SCALAR_PRED) -> tw.Axon_Endpoint {
	s^ = {}
	tw2_init_head(&s.head, id, emit_port, TW2_PORTS_CLASSICAL)
	return tw.Axon_Endpoint{
		user = s, name = "CAP", flags = {.PLASTIC},
		on_recv = tw2_cap_recv, on_tick = tw2_cap_tick, on_ctl = tw2_cap_ctl,
	}
}

// ============================================================================
// 2. WALSH (`walshveil` 067) — Lean 16-pt Exact Integer FWHT
// ============================================================================
Tw2_Walsh_Ep :: struct {
	head:       Tw2_Ep_Head,
	samples:    [16]i64,
	spectrum:   [16]i64,
	write_idx:  u8,
	has_obs:    bool,
	spec_dirty: bool,
	dom_bin:    u8,
	_pad0:      [4]u8,
}

@(private)
tw2_walsh_refresh :: proc "contextless" (s: ^Tw2_Walsh_Ep) {
	s.spectrum = s.samples
	wv.fwht_column(s.spectrum[:])
	best_abs: i64 = -1
	best_i: u8 = 0
	for i in 0 ..< 16 {
		v := s.spectrum[i]
		av := -v if v < 0 else v
		if av > best_abs { best_abs = av; best_i = u8(i) }
	}
	s.dom_bin = best_i
	s.spec_dirty = false
}

@(private)
tw2_walsh_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	s := (^Tw2_Walsh_Ep)(user)
	if s == nil || pkt == nil { return .REFUSED_INVALID_NODE }
	if tw2_reject_unmeasured_quant(&s.head, pkt) { return .REFUSED_QUANT_DOMAIN }
	if pkt.belnap == tw.TW_BELNAP_CONTESTED {
		s.head.recv_refused += 1
		s.head.last_status = .REFUSED_CONTAM_LINEAGE
		return .REFUSED_CONTAM_LINEAGE
	}
	if pkt.belnap == tw.TW_BELNAP_UNKNOWN {
		s.head.last_status = .OK_DELIVERED
		return .OK_DELIVERED
	}
	s.head.recv_count += 1
	if !s.head.plastic_frozen {
		s.samples[s.write_idx & 15] = pkt.payload[0]
		s.write_idx = (s.write_idx + 1) & 15
		s.has_obs = true
		s.spec_dirty = true
		tw2_walsh_refresh(s)
	}
	s.head.last_status = .OK_DELIVERED
	return .OK_DELIVERED
}

@(private)
tw2_walsh_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []tw.Axon_Packet_64) -> int {
	s := (^Tw2_Walsh_Ep)(user)
	if s == nil { return 0 }
	if !s.has_obs {
		return tw2_emit_pkt(&s.head, tick, out_buf, 0, 0, .AXON_CRC, tw.TW_BELNAP_UNKNOWN)
	}
	if s.spec_dirty { tw2_walsh_refresh(s) }
	bin := int(tick & 15)
	val := s.spectrum[bin]
	meta := (i64(s.dom_bin) << 8) | i64(bin)
	return tw2_emit_pkt(&s.head, tick, out_buf, val, meta, .AXON_CRC, tw.TW_BELNAP_TRUE)
}

@(private)
tw2_walsh_ctl :: proc "contextless" (user: rawptr, op: tw.Axon_Op, epoch: u32) -> bool {
	s := (^Tw2_Walsh_Ep)(user)
	if s == nil { return false }
	return tw2_base_ctl(&s.head, op, epoch)
}

tw2_ep_walsh :: proc "contextless" (s: ^Tw2_Walsh_Ep, id: u16) -> tw.Axon_Endpoint {
	s^ = {}
	tw2_init_head(&s.head, id, .SPECTRUM_COEFF, TW2_PORTS_CLASSICAL)
	return tw.Axon_Endpoint{
		user = s, name = "WALSH", flags = {.REVERSIBLE},
		on_recv = tw2_walsh_recv, on_tick = tw2_walsh_tick, on_ctl = tw2_walsh_ctl,
	}
}

// ============================================================================
// 3. HOLO (`holo` 019) — Real GF(2) Bind + VdC Decay + Associative Recall
// ============================================================================
Tw2_Holo_Ep :: struct {
	head:        Tw2_Ep_Head,
	acc:         [hl.HOLO_DIM]i32,
	probe_key:   hl.Holo_Vec,
	has_obs:     bool,
	_pad0:       [3]u8,
	last_key_id: u32,
	last_score:  i64,
}

tw2_holo_make_hv :: proc "contextless" (seed_id: u64) -> (hv: hl.Holo_Vec) {
	z := seed_id ~ 0x9E37_79B9_7F4A_7C15
	for w in 0 ..< hl.HOLO_WORDS {
		z += 0x9E37_79B9_7F4A_7C15
		x := z
		x = (x ~ (x >> 30)) * 0xBF58_476D_1CE4_E5B9
		x = (x ~ (x >> 27)) * 0x94D0_49BB_1331_11EB
		hv[w] = x ~ (x >> 31)
	}
	return hv
}

@(private)
tw2_holo_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	s := (^Tw2_Holo_Ep)(user)
	if s == nil || pkt == nil { return .REFUSED_INVALID_NODE }
	if tw2_reject_unmeasured_quant(&s.head, pkt) { return .REFUSED_QUANT_DOMAIN }
	if pkt.belnap == tw.TW_BELNAP_CONTESTED {
		s.head.recv_refused += 1
		s.head.last_status = .REFUSED_CONTAM_LINEAGE
		return .REFUSED_CONTAM_LINEAGE
	}
	if pkt.belnap == tw.TW_BELNAP_UNKNOWN {
		s.head.last_status = .OK_DELIVERED
		return .OK_DELIVERED
	}
	key_id := u64(pkt.src_id) | ((u64(pkt.payload[1]) & 0xFF) << 16)
	key_hv := tw2_holo_make_hv(key_id)
	s.probe_key = key_hv
	s.last_key_id = u32(key_id & 0xFFFF_FFFF)
	s.head.recv_count += 1
	if !s.head.plastic_frozen {
		cls := u64(pkt.payload[0] & 15)
		val_hv := tw2_holo_make_hv(cls | 0xA500_0000)
		rk := hl.holo_rot_left_16(key_hv, 1)
		bound: hl.Holo_Vec
		for w in 0 ..< hl.HOLO_WORDS { bound[w] = rk[w] ~ val_hv[w] }
		hl.holo_decay_vdc_i32(s.acc[:], s.head.recv_count - 1, 6)
		hl.holo_add_hv_i32(s.acc[:], bound[:], 16)
		s.has_obs = true
	}
	s.head.last_status = .OK_DELIVERED
	return .OK_DELIVERED
}

@(private)
tw2_holo_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []tw.Axon_Packet_64) -> int {
	s := (^Tw2_Holo_Ep)(user)
	if s == nil { return 0 }
	if !s.has_obs {
		return tw2_emit_pkt(&s.head, tick, out_buf, 0, 0, .AXON_3VC, tw.TW_BELNAP_UNKNOWN)
	}
	unbound: [hl.HOLO_DIM]i32
	hl.holo_unbind_i32_gf2(s.acc[:], s.probe_key, unbound[:])
	best_cls: i64 = -1
	best_score: i64 = -1_000_000_000
	tied := false
	for c in 0 ..< 16 {
		cand_hv := tw2_holo_make_hv(u64(c) | 0xA500_0000)
		sc := hl.holo_dot_i32_hv_gf2(unbound[:], cand_hv[:])
		if sc > best_score {
			best_score = sc; best_cls = i64(c); tied = false
		} else if sc == best_score {
			tied = true
		}
	}
	s.last_score = best_score
	if tied || best_score <= 0 || best_cls < 0 {
		return tw2_emit_pkt(&s.head, tick, out_buf, 0, i64(s.last_key_id), .AXON_3VC, tw.TW_BELNAP_UNKNOWN)
	}
	return tw2_emit_pkt(&s.head, tick, out_buf, best_cls, (best_score << 8) | i64(s.last_key_id & 0xFF), .AXON_3VC, tw.TW_BELNAP_TRUE)
}

@(private)
tw2_holo_ctl :: proc "contextless" (user: rawptr, op: tw.Axon_Op, epoch: u32) -> bool {
	s := (^Tw2_Holo_Ep)(user)
	if s == nil { return false }
	return tw2_base_ctl(&s.head, op, epoch)
}

tw2_ep_holo :: proc "contextless" (s: ^Tw2_Holo_Ep, id: u16) -> tw.Axon_Endpoint {
	s^ = {}
	tw2_init_head(&s.head, id, .ASSOC_CLASS, TW2_PORTS_CLASSICAL)
	return tw.Axon_Endpoint{
		user = s, name = "HOLO", flags = {.PLASTIC},
		on_recv = tw2_holo_recv, on_tick = tw2_holo_tick, on_ctl = tw2_holo_ctl,
	}
}

// ============================================================================
// 4. QST (`qst-v3` — CLASSICAL `quant-inspired`, NO `.QUANT`!)
// ============================================================================
Tw2_Qst_Ep :: struct {
	head:         Tw2_Ep_Head,
	tr:           q3.Tracker,
	ch:           q3.Chain,
	last_rc:      q3.Receipt_64,
	has_obs:      bool,
	strict_range: bool,
	_pad0:        [6]u8,
}

@(private)
tw2_qst_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	s := (^Tw2_Qst_Ep)(user)
	if s == nil || pkt == nil { return .REFUSED_INVALID_NODE }
	if tw2_reject_unmeasured_quant(&s.head, pkt) { return .REFUSED_QUANT_DOMAIN }
	if pkt.belnap == tw.TW_BELNAP_CONTESTED {
		s.head.recv_refused += 1
		s.head.last_status = .REFUSED_CONTAM_LINEAGE
		return .REFUSED_CONTAM_LINEAGE
	}
	if pkt.belnap == tw.TW_BELNAP_UNKNOWN {
		s.head.last_status = .OK_DELIVERED
		return .OK_DELIVERED
	}
	s.head.recv_count += 1
	if !s.head.plastic_frozen {
		raw_sym := u64(pkt.payload[0]) if s.strict_range else u64(pkt.payload[0] & 15)
		rc := q3.step(&s.tr, &s.ch, raw_sym)
		s.last_rc = rc
		s.has_obs = true
		if rc.status == .REFUSED {
			s.head.recv_refused += 1
			s.head.last_status = .REFUSED_CONTAM_LINEAGE
			return .REFUSED_CONTAM_LINEAGE
		}
	}
	s.head.last_status = .OK_DELIVERED
	return .OK_DELIVERED
}

@(private)
tw2_qst_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []tw.Axon_Packet_64) -> int {
	s := (^Tw2_Qst_Ep)(user)
	if s == nil { return 0 }
	if !s.has_obs {
		return tw2_emit_pkt(&s.head, tick, out_buf, 0, 0, .AXON_CRC, tw.TW_BELNAP_UNKNOWN)
	}
	if s.last_rc.status == .REFUSED {
		return tw2_emit_pkt(&s.head, tick, out_buf, 0, i64(s.last_rc.root & 0xFFFF), .AXON_CRC, tw.TW_BELNAP_CONTESTED)
	}
	ans := i64(s.last_rc.answer)
	meta := (s.last_rc.evidence << 16) | (s.last_rc.level & 0xFFFF)
	return tw2_emit_pkt(&s.head, tick, out_buf, ans, meta, .AXON_CRC, tw.TW_BELNAP_TRUE)
}

@(private)
tw2_qst_ctl :: proc "contextless" (user: rawptr, op: tw.Axon_Op, epoch: u32) -> bool {
	s := (^Tw2_Qst_Ep)(user)
	if s == nil { return false }
	return tw2_base_ctl(&s.head, op, epoch)
}

tw2_ep_qst :: proc "contextless" (s: ^Tw2_Qst_Ep, id: u16, mode: q3.Mode = .ONE_HOT) -> tw.Axon_Endpoint {
	s^ = {}
	tw2_init_head(&s.head, id, .SYMBOL_TRACK, TW2_PORTS_CLASSICAL)
	s.tr = q3.Tracker{mode = mode}
	return tw.Axon_Endpoint{
		user = s, name = "QST", flags = {.PLASTIC}, // quant-inspired: NEVER `.QUANT`!
		on_recv = tw2_qst_recv, on_tick = tw2_qst_tick, on_ctl = tw2_qst_ctl,
	}
}

// ============================================================================
// 5. HOLOTSUGI (`holotsugi` — 64 B Self-Mending Eight Sheet, NOT `.QUANT_BRIDGE`)
// ============================================================================
Tw2_Holotsugi_Ep :: struct {
	head:          Tw2_Ep_Head,
	eight:         ht.Eight,
	written_mask:  u8,
	write_slot:    u8,
	_pad0:         [2]u8,
	healed_count:  u32,
	corrupt_count: u32,
}

@(private)
tw2_ht_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	s := (^Tw2_Holotsugi_Ep)(user)
	if s == nil || pkt == nil { return .REFUSED_INVALID_NODE }
	if tw2_reject_unmeasured_quant(&s.head, pkt) { return .REFUSED_QUANT_DOMAIN }
	if pkt.belnap == tw.TW_BELNAP_CONTESTED {
		s.head.recv_refused += 1
		s.head.last_status = .REFUSED_CONTAM_LINEAGE
		return .REFUSED_CONTAM_LINEAGE
	}
	if pkt.belnap == tw.TW_BELNAP_UNKNOWN {
		s.head.last_status = .OK_DELIVERED
		return .OK_DELIVERED
	}
	s.head.recv_count += 1
	if !s.head.plastic_frozen {
		slot := s.write_slot & 7
		s.eight[slot] = ht.sow(u8(pkt.payload[0] & 0xFF))
		s.written_mask |= u8(1) << uint(slot)
		s.write_slot = (slot + 1) & 7
	}
	s.head.last_status = .OK_DELIVERED
	return .OK_DELIVERED
}

@(private)
tw2_ht_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []tw.Axon_Packet_64) -> int {
	s := (^Tw2_Holotsugi_Ep)(user)
	if s == nil { return 0 }
	slot := u8(tick & 7)
	if (s.written_mask & (u8(1) << uint(slot))) == 0 {
		if s.written_mask == 0 {
			return tw2_emit_pkt(&s.head, tick, out_buf, 0, i64(slot), .AXON_CRC, tw.TW_BELNAP_UNKNOWN)
		}
		slot = (s.write_slot - 1) & 7
	}
	v, ok := ht.read(s.eight[slot])
	if !ok && !s.head.repair_disabled {
		mended, sound := ht.doubt(s.eight[slot])
		if sound {
			s.eight[slot] = mended
			s.healed_count += 1
			v, ok = ht.read(mended)
		}
	}
	if !ok {
		s.corrupt_count += 1
		return tw2_emit_pkt(&s.head, tick, out_buf, 0, i64(slot), .AXON_CRC, tw.TW_BELNAP_CONTESTED)
	}
	return tw2_emit_pkt(&s.head, tick, out_buf, i64(v), i64(slot) | (i64(s.head.emit_count & 15) << 4) | (i64(s.healed_count) << 8), .AXON_CRC, tw.TW_BELNAP_TRUE)
}

@(private)
tw2_ht_ctl :: proc "contextless" (user: rawptr, op: tw.Axon_Op, epoch: u32) -> bool {
	s := (^Tw2_Holotsugi_Ep)(user)
	if s == nil { return false }
	return tw2_base_ctl(&s.head, op, epoch)
}

tw2_ep_holotsugi :: proc "contextless" (s: ^Tw2_Holotsugi_Ep, id: u16) -> tw.Axon_Endpoint {
	s^ = {}
	tw2_init_head(&s.head, id, .SELF_MENDING_BYTE, TW2_PORTS_CLASSICAL)
	return tw.Axon_Endpoint{
		user = s, name = "HOLOTSUGI", flags = {.SELF_MENDING},
		on_recv = tw2_ht_recv, on_tick = tw2_ht_tick, on_ctl = tw2_ht_ctl,
	}
}

// ============================================================================
// 6. PALINDROMIA (`palindromia` 060) — Exact Reversible 256-bit CA
// ============================================================================
Tw2_Palindromia_Ep :: struct {
	head:    Tw2_Ep_Head,
	planes:  pal.Planes,
	step_t:  u64,
	rewinds: u32,
	has_obs: bool,
	_pad0:   [3]u8,
}

@(private)
tw2_pal_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	s := (^Tw2_Palindromia_Ep)(user)
	if s == nil || pkt == nil { return .REFUSED_INVALID_NODE }
	if tw2_reject_unmeasured_quant(&s.head, pkt) { return .REFUSED_QUANT_DOMAIN }
	if pkt.belnap == tw.TW_BELNAP_CONTESTED {
		s.head.recv_refused += 1
		s.head.last_status = .REFUSED_CONTAM_LINEAGE
		return .REFUSED_CONTAM_LINEAGE
	}
	if pkt.belnap == tw.TW_BELNAP_UNKNOWN {
		s.head.last_status = .OK_DELIVERED
		return .OK_DELIVERED
	}
	s.head.recv_count += 1
	if !s.head.plastic_frozen {
		lane := (s.head.recv_count - 1) & 3
		s.planes[lane] ~= u64(pkt.payload[0])
		s.planes = pal.evolve_planes(.BBM, s.planes, s.step_t, 1)
		s.step_t += 1
		s.has_obs = true
	}
	s.head.last_status = .OK_DELIVERED
	return .OK_DELIVERED
}

@(private)
tw2_pal_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []tw.Axon_Packet_64) -> int {
	s := (^Tw2_Palindromia_Ep)(user)
	if s == nil { return 0 }
	if !s.has_obs {
		return tw2_emit_pkt(&s.head, tick, out_buf, 0, 0, .AXON_CRC, tw.TW_BELNAP_UNKNOWN)
	}
	dig := pal.planes_digest(s.planes)
	return tw2_emit_pkt(&s.head, tick, out_buf, i64(dig & 0x7FFF_FFFF), i64(s.step_t), .AXON_CRC, tw.TW_BELNAP_TRUE)
}

@(private)
tw2_pal_ctl :: proc "contextless" (user: rawptr, op: tw.Axon_Op, epoch: u32) -> bool {
	s := (^Tw2_Palindromia_Ep)(user)
	if s == nil { return false }
	if tw2_base_ctl(&s.head, op, epoch) { return true }
	if op == .RETRACT && !s.head.repair_disabled && s.step_t > 0 {
		s.planes = pal.reverse_planes(.BBM, s.planes, s.step_t, 1)
		s.step_t -= 1
		s.rewinds += 1
		return true
	}
	return false
}

tw2_ep_palindromia :: proc "contextless" (s: ^Tw2_Palindromia_Ep, id: u16) -> tw.Axon_Endpoint {
	s^ = {}
	tw2_init_head(&s.head, id, .REVERSIBLE_DIGEST, TW2_PORTS_CLASSICAL)
	return tw.Axon_Endpoint{
		user = s, name = "PALINDROMIA", flags = {.REVERSIBLE},
		on_recv = tw2_pal_recv, on_tick = tw2_pal_tick, on_ctl = tw2_pal_ctl,
	}
}

// ============================================================================
// 7. TUBULINA-V2 (`tubulina` + `tubulina-v2` + inherited `tw.Tubulina_Core`)
// ============================================================================
Tw2_Tubulina_Ep :: struct {
	head:           Tw2_Ep_Head,
	core:           tw.Tubulina_Core,
	pending_cmd:    tb.Command,
	has_pending:    bool,
	last_decohered: bool,
	last_octant:    u8,
	_pad0:          u8,
	last_p0_u:      i64,
	last_p1_u:      i64,
	last_route:     tb2.Route,
	_pad1:          [7]u8,
	quant_measured: u32,
	quant_refused:  u32,
	dst_map:        [4]u16,
}

@(private)
tw2_tub_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	s := (^Tw2_Tubulina_Ep)(user)
	if s == nil || pkt == nil { return .REFUSED_INVALID_NODE }

	if pkt.wire_kind == .QUANT_PHASE || (pkt.flags & TW2_PF_QUANT_PHASE) != 0 {
		v, sde, oct_r, ok := tw2_unpack_phase(pkt)
		if !ok {
			s.quant_refused += 1
			s.head.recv_refused += 1
			s.head.last_status = .REFUSED_QUANT_DOMAIN
			return .REFUSED_QUANT_DOMAIN
		}
		p0_u, p0_v := phy.oct_norm_sq(v[0])
		p1_u, p1_v := phy.oct_norm_sq(v[1])
		s.last_p0_u = p0_u
		s.last_p1_u = p1_u
		s.last_octant = oct_r
		cmp := phy.cmp_zsqrt2(p0_u, p0_v, p1_u, p1_v)
		s.last_decohered = (cmp == 0)
		if !s.head.plastic_frozen {
			if cmp > 0 {
				s.pending_cmd = tb.Command{credit = 1, plant_island = (oct_r == 0)}
			} else if cmp < 0 {
				s.pending_cmd = tb.Command{credit = -1}
			} else {
				s.pending_cmd = tb.Command{credit = 0}
			}
			s.core.lat[0] ~= u64(pkt.payload[0]) ~ (u64(sde) << 56)
			s.has_pending = true
		}
		s.quant_measured += 1
		s.head.recv_count += 1
		s.head.last_status = .OK_DELIVERED
		return .OK_DELIVERED
	}

	if pkt.belnap == tw.TW_BELNAP_CONTESTED {
		if !s.head.plastic_frozen { s.pending_cmd = tb.Command{credit = -1}; s.has_pending = true }
		s.last_decohered = true
	} else if pkt.belnap == tw.TW_BELNAP_UNKNOWN {
		if !s.head.plastic_frozen { s.pending_cmd = tb.Command{credit = 0}; s.has_pending = true }
		s.last_decohered = true
	} else {
		if !s.head.plastic_frozen { s.pending_cmd = tb.Command{credit = 1 if pkt.payload[0] >= 0 else -1}; s.has_pending = true }
		s.last_octant = u8(pkt.payload[0] & 7)
		s.last_decohered = false
	}
	s.head.recv_count += 1
	s.head.last_status = .OK_DELIVERED
	return .OK_DELIVERED
}

@(private)
tw2_tub_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []tw.Axon_Packet_64) -> int {
	s := (^Tw2_Tubulina_Ep)(user)
	if s == nil || s.head.quiesced || len(out_buf) == 0 { return 0 }
	cmd := s.pending_cmd if s.has_pending else tb.Command{credit = 0}
	s.has_pending = false
	seam_r := int(s.last_octant & 3)
	n_ctl, _ := tw.tw_tub_step(&s.core, cmd, seam_r, out_buf)
	// Keep endpoint header epoch synchronized with Tubulina_Core catastrophe epoch!
	if s.core.epoch > s.head.epoch { s.head.epoch = s.core.epoch }
	if n_ctl > 0 {
		out_buf[0].flags |= TW2_PF_MEASURED
		tw.tw_packet_seal(&out_buf[0])
		s.head.emit_count += 1
		return n_ctl
	}
	rt, rp := tw.tw_tub_route_to_axon(&s.core, seam_r, s.last_decohered, s.dst_map)
	s.last_route = rt
	val := (i64(s.core.tip.tip_len) & 0x3F) | (i64(u8(rt)) << 6) | ((s.last_p0_u & 0xFF) << 10) | (i64(s.last_octant) << 18)
	meta := (i64(rp.dst_id) << 16) | i64(s.quant_measured & 0xFFFF)
	return tw2_emit_pkt(&s.head, tick, out_buf, val, meta, .TUBULINA_REWIND, rp.belnap, TW2_PF_MEASURED)
}

@(private)
tw2_tub_ctl :: proc "contextless" (user: rawptr, op: tw.Axon_Op, epoch: u32) -> bool {
	s := (^Tw2_Tubulina_Ep)(user)
	if s == nil { return false }
	pkts: [2]tw.Axon_Packet_64
	#partial switch op {
	case .QUIESCE:
		s.head.quiesced = true
		_, _ = tw.tw_tub_step(&s.core, tb.Command{deploy_tau_quiesce = true}, 0, pkts[:])
		return true
	case .WAKE:
		s.head.quiesced = false
		_, _ = tw.tw_tub_step(&s.core, tb.Command{deploy_tau_quiesce = false}, 0, pkts[:])
		return true
	case .DETACH:
		_, _ = tw.tw_tub_step(&s.core, tb.Command{force_catastrophe = true}, 0, pkts[:])
		if s.core.epoch > s.head.epoch { s.head.epoch = s.core.epoch }
		return true
	case .FENCE:
		if epoch > s.head.epoch { s.head.epoch = epoch }
		if epoch > s.core.epoch { s.core.epoch = epoch }
		return true
	case .RETRACT:
		if s.head.repair_disabled { return false }
		ok, _, _ := tw.tw_tub_repair_with_alert(&s.core)
		return ok
	}
	return false
}

tw2_ep_tubulina :: proc "contextless" (s: ^Tw2_Tubulina_Ep, id: u16, alert_dst: u16 = 0) -> tw.Axon_Endpoint {
	s^ = {}
	tw2_init_head(&s.head, id, .MEASURED_ROUTE, TW2_PORTS_CLASSICAL | Port_Set{.QUANT_PHASE})
	s.dst_map = {10, 11, 12, 13}
	tw.tw_tub_init(&s.core, id, alert_dst)
	return tw.Axon_Endpoint{
		user = s, name = "TUBULINA-V2", flags = {.QUANT, .QUANT_BRIDGE, .REVERSIBLE, .PLASTIC},
		on_recv = tw2_tub_recv, on_tick = tw2_tub_tick, on_ctl = tw2_tub_ctl,
	}
}

// ============================================================================
// 8. PHYSIS (`physis` 071 — EXACT Z[zeta_8, 1/sqrt(2)] `quant` tile)
// ============================================================================
Tw2_Physis_Ep :: struct {
	head:         Tw2_Ep_Head,
	state:        [2]phy.Octava,
	sde:          i32,
	octant_r:     u8,
	last_delta_r: u8,
	use_sym:      bool,
	_pad0:        u8,
	rewinds:      u32,
	_pad1:        u32,
}

@(private)
tw2_phy_eval :: proc "contextless" (s: ^Tw2_Physis_Ep) {
	v := [2]phy.Octava{phy.OCT_ONE, phy.OCT_ZERO}
	sde: i32 = 0
	if s.use_sym {
		sde = phy.bs_optical_sym(&v, sde)
		v[1] = phy.oct_mul_z_pow(v[1], int(s.octant_r & 7))
		sde = phy.bs_optical_sym_inv(&v, sde)
	} else {
		sde = phy.bs_hadamard(&v, sde)
		v[1] = phy.oct_mul_z_pow(v[1], int(s.octant_r & 7))
		sde = phy.bs_hadamard(&v, sde)
	}
	s.state = v
	s.sde = sde
}

@(private)
tw2_phy_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	s := (^Tw2_Physis_Ep)(user)
	if s == nil || pkt == nil { return .REFUSED_INVALID_NODE }
	if pkt.wire_kind == .QUANT_PHASE || (pkt.flags & TW2_PF_QUANT_PHASE) != 0 {
		v, sde, oct_r, ok := tw2_unpack_phase(pkt)
		if !ok {
			s.head.recv_refused += 1
			s.head.last_status = .REFUSED_QUANT_DOMAIN
			return .REFUSED_QUANT_DOMAIN
		}
		if !s.head.plastic_frozen {
			s.state = v; s.sde = sde
			s.last_delta_r = oct_r & 7
			s.octant_r = (s.octant_r + s.last_delta_r) & 7
		}
		s.head.recv_count += 1
		s.head.last_status = .OK_DELIVERED
		return .OK_DELIVERED
	}
	if pkt.belnap == tw.TW_BELNAP_CONTESTED {
		s.head.recv_refused += 1
		s.head.last_status = .REFUSED_CONTAM_LINEAGE
		return .REFUSED_CONTAM_LINEAGE
	}
	if !s.head.plastic_frozen {
		delta := u8(pkt.payload[0] & 7)
		s.last_delta_r = delta
		s.octant_r = (s.octant_r + delta) & 7
		tw2_phy_eval(s)
	}
	s.head.recv_count += 1
	s.head.last_status = .OK_DELIVERED
	return .OK_DELIVERED
}

@(private)
tw2_phy_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []tw.Axon_Packet_64) -> int {
	s := (^Tw2_Physis_Ep)(user)
	if s == nil { return 0 }
	tw2_phy_eval(s)
	p0, p1, pf, ok := tw2_pack_phase(s.state, s.sde, s.octant_r)
	if !ok {
		return tw2_emit_pkt(&s.head, tick, out_buf, 0, 0, .QUANT_PHASE, tw.TW_BELNAP_CONTESTED)
	}
	return tw2_emit_pkt(&s.head, tick, out_buf, p0, p1, .QUANT_PHASE, tw.TW_BELNAP_TRUE, pf)
}

@(private)
tw2_phy_ctl :: proc "contextless" (user: rawptr, op: tw.Axon_Op, epoch: u32) -> bool {
	s := (^Tw2_Physis_Ep)(user)
	if s == nil { return false }
	if tw2_base_ctl(&s.head, op, epoch) { return true }
	if op == .RETRACT && !s.head.repair_disabled {
		s.octant_r = (s.octant_r + 8 - (s.last_delta_r & 7)) & 7
		tw2_phy_eval(s)
		s.rewinds += 1
		return true
	}
	return false
}

tw2_ep_physis :: proc "contextless" (s: ^Tw2_Physis_Ep, id: u16, init_octant: u8 = 0, use_sym: bool = false) -> tw.Axon_Endpoint {
	s^ = {}
	tw2_init_head(&s.head, id, .QUANT_PHASE, Port_Set{.QUANT_PHASE, .SCALAR_PRED})
	s.octant_r = init_octant & 7
	s.use_sym = use_sym
	tw2_phy_eval(s)
	return tw.Axon_Endpoint{
		user = s, name = "PHYSIS", flags = {.QUANT, .REVERSIBLE},
		on_recv = tw2_phy_recv, on_tick = tw2_phy_tick, on_ctl = tw2_phy_ctl,
	}
}
