package tilewires_a003

// ============================================================================
// TILEWIRES-A003 Module 5 · Unified Execution Loop, New V3 Endpoints
//   (`Tw3_Chiralia_Ep`, `Tw3_Holonomia_Ep`) & V2 + V3 Native Ablations
//
// Execution parity guarantee:
//   - If `!c.has_v3_media`, `tw3_run` delegates DIRECTLY to `tw.tw_run(&c.chip, ticks)`
//     guaranteeing 100% BIT-EXACT V2 compatibility!
//   - If `c.has_v3_media`, `tw3_run` runs the exact same clock-stepped pipeline as
//     `tw.tw_run`, routing every V3 wire through its live physical substrate
//     (`CHIRALIA`, `HOLONOMIA`, or `GMN/GOO`) before pushing into V1 `Axon_Fabric`!
//
// Zero floats, zero `do`, zero `/` or `%`, zero heap allocations.
// ============================================================================

import tw  "../../tilewires/src"
import tw2 "../../tilewires-a002/src"
import chi "../../chiralia-a001/src"
import hol "../../holonomia-a001/src"
import gmn "../../gmn-a001/src"

// ---- Unified Clock-Stepped Execution ----

tw3_run :: proc "contextless" (c: ^Tw3_Chip, ticks: u32) -> (rc: Tw3_Receipt_64) {
	rc.magic_v3 = TW3_MAGIC
	rc.v3_drc_errors = c.drc3.errors
	rc.has_v3_media = 1 if c.has_v3_media else 0

	if !c.chip.compiled || !c.drc3.ok {
		rc.base = tw.TileWires_Receipt_64{
			magic_ver    = tw.TW_MAGIC,
			n_tiles      = c.chip.n_tiles,
			n_wires      = c.chip.n_wires,
			drc_errors   = c.chip.drc.errors,
			drc_warnings = c.chip.drc.warnings,
			origin_root  = c.chip.root,
		}
		rc.v3_root = c.v3_root
		return rc
	}

	// Fast path: pure V2 chip -> delegate directly to frozen `tw.tw_run` for 100% BIT-EXACT V2 parity!
	if !c.has_v3_media {
		rc.base = tw.tw_run(&c.chip, ticks)
		c.v3_root = tw.tw_hash_chain(c.v3_root, u64(ticks), u64(rc.base.delivered), rc.base.origin_root)
		rc.v3_root = c.v3_root
		return rc
	}

	// V3 hybrid execution loop: mirrors `tw.tw_run` verbatim, routing V3 wires through live physical media!
	emit_buf: [4]tw.Axon_Packet_64
	for _ in u32(0) ..< ticks {
		c.chip.tick += 1
		// 1. Emit outgoing packets from every tile into all outgoing wires
		for u in u16(0) ..< c.chip.n_tiles {
			ep := &c.chip.tiles[u]
			if ep.on_tick == nil { continue }
			n_em := ep.on_tick(ep.user, c.chip.tick, emit_buf[:])
			if n_em <= 0 { continue }
			for wi in u16(0) ..< c.chip.n_wires {
				w := &c.chip.wires[wi]
				if w.src != u { continue }
				ext := &c.exts[wi]
				for ln in u8(0) ..< w.width {
					p := emit_buf[0]
					p.src_id = w.src
					p.dst_id = w.dst
					p.seq = c.chip.fabric.tx_seq[w.src][w.dst]
					c.chip.fabric.tx_seq[w.src][w.dst] += 1
					p.wire_kind = w.kind
					p.lane = ln
					p.vc = tw.TW_VC_CTRL if (w.kind == .DENDRITE_CREDIT && ln == 0) else tw.TW_VC_DATA
					tw.tw_packet_seal(&p)

					// Route through V3 physical wire medium if configured!
					transit_ok := true
					switch ext.medium {
					case .AXON_V2:
					case .CHIRAL_FLOQUET:
						if ext.slot >= 0 && int(ext.slot) < c.n_chiral {
							transit_ok = tw3_chiral_bus_transit(&c.chiral_buses[ext.slot], &p)
						}
					case .HOLONOMIA_GAUGE:
						if ext.slot >= 0 && int(ext.slot) < c.n_gauge {
							transit_ok = tw3_gauge_bus_transit(&c.gauge_buses[ext.slot], &p)
						}
					case .GOO_CLAD_LANE, .GOO_SELECTIVE_PORE, .GOO_RELAY_TRUNK:
						if ext.slot >= 0 && int(ext.slot) < c.n_goo {
							transit_ok = tw3_goo_bus_transit(&c.goo_buses[ext.slot], &p)
						}
					}
					if !transit_ok { continue }

					pipe := &c.chip.pipes[wi]
					nxt := (pipe.head + 1) & (tw.TW_PIPE_CAP - 1)
					if nxt != pipe.tail {
						pipe.slots[pipe.head] = tw.Tw_Delay_Slot{pkt = p, ready = c.chip.tick + u64(w.delay), valid = true}
						pipe.head = nxt
					} else {
						c.chip.refused_backp += 1
					}
				}
			}
		}

		// 2. Drain ready delay-pipeline slots through LIVE V1 Axon_Fabric!
		for wi in u16(0) ..< c.chip.n_wires {
			pipe := &c.chip.pipes[wi]
			for pipe.tail != pipe.head {
				sl := &pipe.slots[pipe.tail]
				if !sl.valid || sl.ready > c.chip.tick { break }
				st := tw.tw_fabric_push(&c.chip.fabric, &sl.pkt)
				switch st {
				case .OK_DELIVERED:            c.chip.delivered += 1
				case .DROPPED_DORMANT_ZERO_BW: c.chip.dropped_dormant += 1
				case .REFUSED_CRC:             c.chip.refused_crc += 1
				case .REFUSED_STALE_FENCE:     c.chip.refused_fence += 1
				case .REFUSED_DUPLICATE:       c.chip.refused_dup += 1
				case .REFUSED_BACKPRESSURE, .REFUSED_CONTAM_LINEAGE, .REFUSED_QUANT_DOMAIN, .REFUSED_INVALID_NODE, .REFUSED_CAPACITY:
					c.chip.refused_backp += 1
				}
				sl.valid = false
				pipe.tail = (pipe.tail + 1) & (tw.TW_PIPE_CAP - 1)
			}
		}

		// 3. Deliver packets via Dally-Seitz 3-VC Round-Robin to destination Axon_Endpoints!
		out_p: tw.Axon_Packet_64
		for {
			ok, _ := tw.tw_fabric_pop_rr(&c.chip.fabric, &out_p)
			if !ok { break }
			if out_p.dst_id < c.chip.n_tiles {
				ep := &c.chip.tiles[out_p.dst_id]
				if out_p.op == .DATA && ep.on_recv != nil {
					_ = ep.on_recv(ep.user, &out_p)
				} else if ep.on_ctl != nil {
					_ = ep.on_ctl(ep.user, out_p.op, out_p.epoch)
				}
			}
		}
		c.chip.root = tw.tw_hash_chain(c.chip.root, c.chip.tick, u64(c.chip.delivered), u64(c.chip.drc.digest))
	}

	// Aggregate V3 telemetry cleanly
	for i in 0 ..< c.n_chiral {
		rc.chiral_delivered += c.chiral_buses[i].packets_delivered
		rc.chiral_uturns += c.chiral_buses[i].guillotine_uturns
	}
	for i in 0 ..< c.n_gauge {
		rc.gauge_delivered += c.gauge_buses[i].packets_delivered
		rc.gauge_healed += c.gauge_buses[i].forgeries_healed
	}
	for i in 0 ..< c.n_goo {
		rc.goo_delivered += c.goo_buses[i].packets_delivered
		rc.goo_blocked_subthr += c.goo_buses[i].subthresh_blocked
		if c.goo_buses[i].max_abs_lerr > rc.goo_max_lerr {
			rc.goo_max_lerr = c.goo_buses[i].max_abs_lerr
		}
	}

	rc.base = tw.TileWires_Receipt_64{
		magic_ver       = tw.TW_MAGIC,
		n_tiles         = c.chip.n_tiles,
		n_wires         = c.chip.n_wires,
		drc_errors      = c.chip.drc.errors,
		drc_warnings    = c.chip.drc.warnings,
		ticks_run       = ticks,
		delivered       = c.chip.delivered,
		dropped_dormant = c.chip.dropped_dormant,
		refused_crc     = c.chip.refused_crc,
		refused_fence   = c.chip.refused_fence,
		refused_dup     = c.chip.refused_dup,
		refused_backp   = c.chip.refused_backp,
		origin_root     = c.chip.root,
	}
	c.v3_root = tw.tw_hash_chain(c.v3_root, rc.base.origin_root, u64(rc.chiral_delivered + rc.gauge_delivered + rc.goo_delivered), u64(rc.gauge_healed + rc.chiral_uturns))
	rc.v3_root = c.v3_root
	return rc
}

// ---- Full V2 Native Ablation Parity + New V3 Physical-Medium Ablations ----

tw3_ablate_organ :: proc "contextless" (c: ^Tw3_Chip, node: tw.Node_Id) -> bool {
	return tw2.tw2_ablate_organ(&c.chip, node)
}

tw3_freeze_plasticity :: proc "contextless" (c: ^Tw3_Chip, node: tw.Node_Id, frozen: bool = true) -> bool {
	return tw2.tw2_freeze_plasticity(&c.chip, node, frozen)
}

tw3_disable_repair :: proc "contextless" (c: ^Tw3_Chip, node: tw.Node_Id, disabled: bool = true) -> bool {
	return tw2.tw2_disable_repair(&c.chip, node, disabled)
}

tw3_replace_organ :: proc "contextless" (c: ^Tw3_Chip, node: tw.Node_Id, new_ep: tw.Axon_Endpoint) -> bool {
	if node >= c.chip.n_tiles { return false }
	c.chip.tiles[node] = new_ep
	c.chip.compiled = false
	return tw3_compile(c)
}

tw3_sever :: proc "contextless" (c: ^Tw3_Chip, src, dst: tw.Node_Id) -> (severed: bool, drc_ok: bool) {
	dst_i: u16 = 0
	for i in u16(0) ..< c.chip.n_wires {
		w := c.chip.wires[i]
		if w.src == src && w.dst == dst {
			severed = true
			continue
		}
		c.chip.wires[dst_i] = w
		c.exts[dst_i] = c.exts[i]
		dst_i += 1
	}
	if !severed { return false, c.chip.compiled && c.drc3.ok }
	c.chip.n_wires = dst_i
	c.chip.compiled = false
	return true, tw3_compile(c)
}

tw3_set_delay :: proc "contextless" (c: ^Tw3_Chip, src, dst: tw.Node_Id, new_delay: u8) -> (found: bool, drc_ok: bool) {
	for i in u16(0) ..< c.chip.n_wires {
		if c.chip.wires[i].src == src && c.chip.wires[i].dst == dst {
			c.chip.wires[i].delay = new_delay
			found = true
		}
	}
	if !found { return false, c.chip.compiled && c.drc3.ok }
	c.chip.compiled = false
	return true, tw3_compile(c)
}

// V3 Spatial Ablation 1: Blow a live dead crater [r0, r1) x [c0, c1) into a running CHIRALIA wire!
tw3_ablate_crater :: proc "contextless" (c: ^Tw3_Chip, wire_idx: u16, r0, r1, c0, c1: int) -> bool {
	if wire_idx >= c.chip.n_wires { return false }
	ext := &c.exts[wire_idx]
	if ext.medium != .CHIRAL_FLOQUET || ext.slot < 0 || int(ext.slot) >= c.n_chiral { return false }
	b := &c.chiral_buses[ext.slot]
	chi.domain_fill_rect(&b.dom, r0, r1, c0, c1, 0)
	b.craters_injected += 1
	return true
}

// V3 Fault Ablation 2: Inject a Byzantine single-edge forgery onto a live HOLONOMIA gauge bus!
tw3_ablate_gauge_forge :: proc "contextless" (c: ^Tw3_Chip, wire_idx: u16, is_vert: bool, r, col: int, delta: u8) -> bool {
	if wire_idx >= c.chip.n_wires || delta == 0 { return false }
	ext := &c.exts[wire_idx]
	if ext.medium != .HOLONOMIA_GAUGE || ext.slot < 0 || int(ext.slot) >= c.n_gauge { return false }
	b := &c.gauge_buses[ext.slot]
	b.pending_forge = true
	b.forge_is_vert = is_vert
	b.forge_r = r
	b.forge_c = col
	b.forge_delta = delta
	return true
}

// V3 Spatial Ablation 3: Wipe all interior edges inside [r0, r1) x [c0, c1) of a HOLONOMIA bus (Stokes test)!
tw3_ablate_gauge_crater :: proc "contextless" (c: ^Tw3_Chip, wire_idx: u16, r0, r1, c0, c1: int) -> bool {
	if wire_idx >= c.chip.n_wires { return false }
	ext := &c.exts[wire_idx]
	if ext.medium != .HOLONOMIA_GAUGE || ext.slot < 0 || int(ext.slot) >= c.n_gauge { return false }
	b := &c.gauge_buses[ext.slot]
	b.pending_crater_wipe = true
	b.crater_r0 = r0; b.crater_r1 = r1
	b.crater_c0 = c0; b.crater_c1 = c1
	return true
}

// V3 Fault Ablation 4: Kill a mid-trunk relay on a live GMN 1D GOO trunk!
tw3_ablate_goo_relay :: proc "contextless" (c: ^Tw3_Chip, wire_idx: u16, relay_pos: int) -> bool {
	if wire_idx >= c.chip.n_wires || relay_pos < 0 || relay_pos >= gmn.GMN_MAX_1D_CELLS { return false }
	ext := &c.exts[wire_idx]
	if ext.medium != .GOO_RELAY_TRUNK || ext.slot < 0 || int(ext.slot) >= c.n_goo { return false }
	c.goo_buses[ext.slot].pool.relay_dead[relay_pos] = true
	return true
}

// ---- Two New Lean V3 Typed Endpoints (Drop-In Compatible with V2 `Tw2_Ep_Head`!) ----

// 1. `Tw3_Holonomia_Ep`: Self-Camouflaging Gauge Memory Organ (2,128 B)!
//    Stores received 8-byte secrets as Z_256 plaquette fluxes, re-scrambles ALL 2,048 RAM bytes
//    with fresh random vertex gauges EVERY TICK, and emits exact Wilson-loop readbacks (zero key!).
Tw3_Holonomia_Ep :: struct {
	head:          tw2.Tw2_Ep_Head, // offset 0 -> 100% V2 DRC & ablation compatible!
	gz:            hol.Gauge_Z256,  // 2,048 B self-camouflaging memory!
	rng:           u64,
	stored_word:   u64,
	has_secret:    bool,
	_pad0:         [7]u8,
	camo_ticks:          u32,
	last_mutated:        u32,
	last_readback:       u64,
	readback_matches:    u32,
	readback_mismatches: u32,
}

@(private)
tw3_hol_ep_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	s := (^Tw3_Holonomia_Ep)(user)
	if s == nil || pkt == nil { return .REFUSED_INVALID_NODE }
	if (pkt.flags & tw2.TW2_PF_QUANT_PHASE) != 0 || pkt.wire_kind == .QUANT_PHASE {
		s.head.recv_refused += 1
		s.head.last_status = .REFUSED_QUANT_DOMAIN
		return .REFUSED_QUANT_DOMAIN
	}
	if pkt.belnap == tw.TW_BELNAP_CONTESTED {
		s.head.recv_refused += 1
		s.head.last_status = .REFUSED_CONTAM_LINEAGE
		return .REFUSED_CONTAM_LINEAGE
	}
	s.head.recv_count += 1
	if !s.head.plastic_frozen {
		s.gz = {}
		w := u64(pkt.payload[0])
		for bi in u32(0) ..< 8 {
			hol.z256_plant_flux(&s.gz, 8 + int(bi), 10, 30, u8((w >> (bi * 8)) & 0xFF))
		}
		s.stored_word = w
		s.has_secret = true
		hol.z256_camouflage_tick(&s.gz, &s.rng)
		s.camo_ticks += 1
	}
	s.head.last_status = .OK_DELIVERED
	return .OK_DELIVERED
}

@(private)
tw3_hol_ep_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []tw.Axon_Packet_64) -> int {
	s := (^Tw3_Holonomia_Ep)(user)
	if s == nil || s.head.quiesced || len(out_buf) == 0 { return 0 }
	if !s.has_secret {
		p := tw.Axon_Packet_64{
			seq = u32(tick & 0xFFFF_FFFF), epoch = max(s.head.epoch, 1), src_id = s.head.id,
			vc = tw.TW_VC_DATA, op = .DATA, belnap = tw.TW_BELNAP_UNKNOWN, wire_kind = .AXON_CRC,
		}
		tw.tw_packet_seal(&p)
		out_buf[0] = p
		s.head.emit_count += 1
		return 1
	}
	// Continuous zero-key RAM camouflage on EVERY tick!
	before := s.gz
	hol.z256_camouflage_tick(&s.gz, &s.rng)
	s.last_mutated = u32(hol.z256_count_changed_edges(&before, &s.gz))
	s.camo_ticks += 1

	rec: u64 = 0
	for bi in u32(0) ..< 8 {
		rec |= u64(hol.z256_plaquette(&s.gz, 8 + int(bi), 10)) << (bi * 8)
	}
	s.last_readback = rec
	if rec == s.stored_word { s.readback_matches += 1 } else { s.readback_mismatches += 1 }
	p := tw.Axon_Packet_64{
		seq = u32(tick & 0xFFFF_FFFF), epoch = max(s.head.epoch, 1), src_id = s.head.id,
		vc = tw.TW_VC_DATA, op = .DATA, belnap = tw.TW_BELNAP_TRUE, wire_kind = .AXON_CRC,
		payload = {i64(rec), i64(s.last_mutated)},
	}
	tw.tw_packet_seal(&p)
	out_buf[0] = p
	s.head.emit_count += 1
	return 1
}

@(private)
tw3_hol_ep_ctl :: proc "contextless" (user: rawptr, op: tw.Axon_Op, epoch: u32) -> bool {
	s := (^Tw3_Holonomia_Ep)(user)
	if s == nil { return false }
	#partial switch op {
	case .QUIESCE: s.head.quiesced = true; return true
	case .WAKE:    s.head.quiesced = false; return true
	case .FENCE:   if epoch > s.head.epoch { s.head.epoch = epoch }; return true
	}
	return false
}

tw3_ep_holonomia :: proc "contextless" (s: ^Tw3_Holonomia_Ep, id: u16, seed: u64 = 0x5151_7373_9911) -> tw.Axon_Endpoint {
	s^ = {}
	s.head = tw2.Tw2_Ep_Head{
		magic        = tw2.TW2_EP_MAGIC,
		id           = id,
		accept_ports = tw2.TW2_PORTS_CLASSICAL,
		emit_port    = .SELF_MENDING_BYTE,
		epoch        = 1,
	}
	s.rng = seed
	return tw.Axon_Endpoint{
		user = s, name = "HOLONOMIA", flags = {.PLASTIC, .REVERSIBLE},
		on_recv = tw3_hol_ep_recv, on_tick = tw3_hol_ep_tick, on_ctl = tw3_hol_ep_ctl,
	}
}

// 2. `Tw3_Signal_Src_Ep` & `Tw3_Sink_Ep`: Clean deterministic signal driver & observer endpoints
//    for verifying V3 physical wire transport (carrying exact Tw2_Ep_Head!).
Tw3_Pulse_Src_Ep :: struct {
	head:        tw2.Tw2_Ep_Head,
	seq_vals:    [16]i64,
	seq_len:     u32,
	cursor:      u32,
}

@(private)
tw3_src_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	s := (^Tw3_Pulse_Src_Ep)(user)
	if s == nil || pkt == nil { return .REFUSED_INVALID_NODE }
	s.head.recv_count += 1
	s.head.last_status = .OK_DELIVERED
	return .OK_DELIVERED
}

@(private)
tw3_src_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []tw.Axon_Packet_64) -> int {
	s := (^Tw3_Pulse_Src_Ep)(user)
	if s == nil || s.head.quiesced || len(out_buf) == 0 || s.cursor >= s.seq_len { return 0 }
	val := s.seq_vals[s.cursor & 15]
	s.cursor += 1
	p := tw.Axon_Packet_64{
		seq = u32(tick & 0xFFFF_FFFF), epoch = max(s.head.epoch, 1), src_id = s.head.id,
		vc = tw.TW_VC_DATA, op = .DATA, belnap = tw.TW_BELNAP_TRUE, wire_kind = .AXON_CRC,
		payload = {val, i64(s.cursor)},
	}
	tw.tw_packet_seal(&p)
	out_buf[0] = p
	s.head.emit_count += 1
	return 1
}

@(private)
tw3_src_ctl :: proc "contextless" (user: rawptr, op: tw.Axon_Op, epoch: u32) -> bool {
	s := (^Tw3_Pulse_Src_Ep)(user)
	if s == nil { return false }
	#partial switch op {
	case .QUIESCE: s.head.quiesced = true; return true
	case .WAKE:    s.head.quiesced = false; return true
	case .FENCE:   if epoch > s.head.epoch { s.head.epoch = epoch }; return true
	}
	return false
}

tw3_ep_pulse_src :: proc "contextless" (s: ^Tw3_Pulse_Src_Ep, id: u16, vals: []i64) -> tw.Axon_Endpoint {
	s^ = {}
	s.head = tw2.Tw2_Ep_Head{
		magic        = tw2.TW2_EP_MAGIC,
		id           = id,
		accept_ports = tw2.TW2_PORTS_CLASSICAL,
		emit_port    = .SCALAR_PRED,
		epoch        = 1,
	}
	n := len(vals)
	if n > 16 { n = 16 }
	s.seq_len = u32(n)
	for i in 0 ..< n { s.seq_vals[i] = vals[i] }
	return tw.Axon_Endpoint{
		user = s, name = "PULSE_SRC", flags = {},
		on_recv = tw3_src_recv, on_tick = tw3_src_tick, on_ctl = tw3_src_ctl,
	}
}

Tw3_Sink_Ep :: struct {
	head:         tw2.Tw2_Ep_Head,
	rx_vals:      [32]i64,
	rx_meta:      [32]u16,
	rx_count:     u32,
	last_payload: i64,
}

@(private)
tw3_sink_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	s := (^Tw3_Sink_Ep)(user)
	if s == nil || pkt == nil { return .REFUSED_INVALID_NODE }
	if s.rx_count < 32 {
		s.rx_vals[s.rx_count] = pkt.payload[0]
		s.rx_meta[s.rx_count] = pkt.ref_count
	}
	s.rx_count += 1
	s.last_payload = pkt.payload[0]
	s.head.recv_count += 1
	s.head.last_status = .OK_DELIVERED
	return .OK_DELIVERED
}

@(private)
tw3_sink_ctl :: proc "contextless" (user: rawptr, op: tw.Axon_Op, epoch: u32) -> bool {
	s := (^Tw3_Sink_Ep)(user)
	if s == nil { return false }
	#partial switch op {
	case .QUIESCE: s.head.quiesced = true; return true
	case .WAKE:    s.head.quiesced = false; return true
	case .FENCE:   if epoch > s.head.epoch { s.head.epoch = epoch }; return true
	}
	return false
}

tw3_ep_sink :: proc "contextless" (s: ^Tw3_Sink_Ep, id: u16) -> tw.Axon_Endpoint {
	s^ = {}
	s.head = tw2.Tw2_Ep_Head{
		magic        = tw2.TW2_EP_MAGIC,
		id           = id,
		accept_ports = tw2.TW2_PORTS_CLASSICAL,
		emit_port    = .SCALAR_PRED,
		epoch        = 1,
	}
	return tw.Axon_Endpoint{
		user = s, name = "SINK", flags = {},
		on_recv = tw3_sink_recv, on_tick = nil, on_ctl = tw3_sink_ctl,
	}
}
