package tilewires

// ============================================================================
// TILEWIRES-A001 · Phase 4: Declarative Chip-Design Netlist DSL & Static DRC
//
// Super-simple "schematic in Odin" API:
//   tw_init(&chip, "MY_CHIP")
//   a := tw_add_tile(&chip, tw_ep_walsh(&sa, 0))
//   b := tw_add_tile(&chip, tw_ep_qst(&sb, 1))
//   c := tw_add_tile(&chip, tw_ep_holo(&sc, 2))
//   d := tw_add_tile(&chip, tw_ep_cap(&sd, 3))
//   tw_serpent(&chip, {a, b, c, d}, .AXON_CRC, .DENDRITE_CREDIT, .AXON_3VC)
//   ok := tw_compile(&chip) // runs full static Design Rule Check (DRC)!
//   rc := tw_run(&chip, 32) // deterministic clock-stepped execution!
//
// Zero floats, zero `do`, zero `/` or `%`, zero heap allocations.
// ============================================================================

TW_MAX_WIRES :: 128
TW_MAX_DELAY :: 8
TW_MAX_LANES :: 4
TW_PIPE_CAP  :: 16

Node_Id :: u16

Drc_Code :: enum u8 {
	OK                       = 0,
	ERR_ZERO_DELAY_LOOP      = 1,
	ERR_QUANT_DOMAIN         = 2,
	ERR_BAD_WIDTH            = 3,
	ERR_BAD_DELAY            = 4,
	ERR_DUPLICATE_WIRE       = 5,
	ERR_INVALID_NODE         = 6,
	ERR_CAPACITY             = 7,
	WARN_FLOATING_TILE       = 8,
}

Wire_Spec :: struct {
	src:   Node_Id,
	dst:   Node_Id,
	kind:  Wire_Kind,
	width: u8, // parallel lanes: 1..4
	delay: u8, // register pipeline stages: 0..8 (feedback loops MUST have delay >= 1!)
	used:  bool,
}

Drc_Report :: struct {
	ok:         bool,
	errors:     u16,
	warnings:   u16,
	codes:      [16]Drc_Code,
	code_count: u8,
	digest:     u64,
}

Tw_Delay_Slot :: struct {
	pkt:   Axon_Packet_64,
	ready: u64, // tick on which packet becomes deliverable
	valid: bool,
}

Tw_Wire_Pipe :: struct {
	slots: [TW_PIPE_CAP]Tw_Delay_Slot,
	head:  u8,
	tail:  u8,
}

TileChip :: struct {
	name:     string,
	tiles:    [TW_MAX_NODES]Axon_Endpoint,
	n_tiles:  u16,
	wires:    [TW_MAX_WIRES]Wire_Spec,
	n_wires:  u16,
	pipes:    [TW_MAX_WIRES]Tw_Wire_Pipe,
	fabric:   Axon_Fabric,
	drc:      Drc_Report,
	compiled: bool,
	tick:     u64,
	seq_gen:  u32,
	// Telemetry
	delivered:       u32,
	dropped_dormant: u32,
	refused_crc:     u32,
	refused_fence:   u32,
	refused_dup:     u32,
	refused_backp:   u32,
	root:            u64,
}

// Exact Fano plane PG(2,2) / STS(7): 7 triadic lines over 7 nodes!
TW_FANO_LINES :: [7][3]int{
	{0, 1, 3}, {1, 2, 4}, {2, 3, 5}, {3, 4, 6}, {4, 5, 0}, {5, 6, 1}, {6, 0, 2},
}

tw_init :: proc "contextless" (c: ^TileChip, name: string) {
	c^ = {}
	c.name = name
	c.root = 0x5457_5231_0001
	tw_fabric_init(&c.fabric, 0)
}

tw_add_tile :: proc "contextless" (c: ^TileChip, ep: Axon_Endpoint) -> (id: Node_Id, ok: bool) {
	if c.n_tiles >= TW_MAX_NODES { return 0, false }
	id = c.n_tiles
	c.tiles[id] = ep
	c.n_tiles += 1
	c.fabric.active_mask |= u16(1) << uint(id)
	c.compiled = false
	return id, true
}

tw_wire :: proc "contextless" (c: ^TileChip, src, dst: Node_Id, kind: Wire_Kind, width: u8 = 1, delay: u8 = 0) -> bool {
	if c.n_wires >= TW_MAX_WIRES {
		tw_drc_push(&c.drc, .ERR_CAPACITY, true)
		return false
	}
	c.wires[c.n_wires] = Wire_Spec{src = src, dst = dst, kind = kind, width = width, delay = delay, used = true}
	c.n_wires += 1
	c.compiled = false
	return true
}

// Sequential pipeline A -> B -> C -> D
tw_chain :: proc "contextless" (c: ^TileChip, nodes: []Node_Id, kind: Wire_Kind, width: u8 = 1, delay: u8 = 0) -> bool {
	ok := true
	for i in 0 ..< len(nodes) - 1 {
		ok &= tw_wire(c, nodes[i], nodes[i + 1], kind, width, delay)
	}
	return ok
}

// Explicit feedback loop (defaults to delay=1 register stage so DRC accepts cleanly!)
tw_loop :: proc "contextless" (c: ^TileChip, src, dst: Node_Id, kind: Wire_Kind, delay: u8 = 1, width: u8 = 1) -> bool {
	return tw_wire(c, src, dst, kind, width, delay)
}

// Spatial recurrence Spider: 4 perimeter + 2 diagonals (symmetric registered peer mesh!)
tw_spider :: proc "contextless" (c: ^TileChip, q: [4]Node_Id, kind: Wire_Kind, width: u8 = 1) -> bool {
	ok := true
	pairs := [6][2]int{{0, 1}, {1, 3}, {3, 2}, {2, 0}, {0, 3}, {1, 2}}
	for p in pairs {
		ok &= tw_wire(c, q[p[0]], q[p[1]], kind, width, 1)
		ok &= tw_wire(c, q[p[1]], q[p[0]], kind, width, 1)
	}
	return ok
}

// Sequential recurrence Serpent: A->B->C->D spine + C->B inner loop + D->A outer loop
tw_serpent :: proc "contextless" (
	c: ^TileChip,
	q: [4]Node_Id,
	spine_kind, inner_kind, outer_kind: Wire_Kind,
	width: u8 = 1,
) -> bool {
	ok := true
	ok &= tw_wire(c, q[0], q[1], spine_kind, width, 0)
	ok &= tw_wire(c, q[1], q[2], spine_kind, width, 0)
	ok &= tw_wire(c, q[2], q[3], spine_kind, width, 0)
	ok &= tw_loop(c, q[2], q[1], inner_kind, 1, width) // inner loop C ~> B (registered!)
	ok &= tw_loop(c, q[3], q[0], outer_kind, 1, width) // outer loop D -> A (registered!)
	return ok
}

// Exact Fano PG(2,2) / STS(7): 7 projective lines of 3 nodes (14 registered directed edges!)
tw_fano :: proc "contextless" (c: ^TileChip, n: [7]Node_Id, kind: Wire_Kind, width: u8 = 1) -> bool {
	ok := true
	lines := TW_FANO_LINES
	for l in lines {
		ok &= tw_wire(c, n[l[0]], n[l[1]], kind, width, 1)
		ok &= tw_wire(c, n[l[1]], n[l[2]], kind, width, 1)
	}
	return ok
}

// Sparse Ring (directed or bidirectional)
tw_ring :: proc "contextless" (c: ^TileChip, nodes: []Node_Id, kind: Wire_Kind, bidir: bool = false, width: u8 = 1) -> bool {
	ok := true
	n := len(nodes)
	if n < 2 { return false }
	for i in 0 ..< n {
		nxt := i + 1; if nxt == n { nxt = 0 }
		ok &= tw_wire(c, nodes[i], nodes[nxt], kind, width, 1)
		if bidir { ok &= tw_wire(c, nodes[nxt], nodes[i], kind, width, 1) }
	}
	return ok
}

// Hub-and-spoke Star
tw_star :: proc "contextless" (c: ^TileChip, hub: Node_Id, spokes: []Node_Id, kind: Wire_Kind, bidir: bool = true, width: u8 = 1) -> bool {
	ok := true
	for sp in spokes {
		ok &= tw_wire(c, hub, sp, kind, width, 0)
		if bidir { ok &= tw_wire(c, sp, hub, kind, width, 1) }
	}
	return ok
}

// Shared 3-VC Dally-Seitz Crossbar Bus
tw_bus :: proc "contextless" (c: ^TileChip, nodes: []Node_Id, kind: Wire_Kind = .AXON_3VC, width: u8 = 1) -> bool {
	ok := true
	for i in 0 ..< len(nodes) {
		for j in 0 ..< len(nodes) {
			if i == j { continue }
			ok &= tw_wire(c, nodes[i], nodes[j], kind, width, 1)
		}
	}
	return ok
}

@(private)
tw_drc_push :: proc "contextless" (r: ^Drc_Report, code: Drc_Code, is_err: bool) {
	if is_err { r.errors += 1 } else { r.warnings += 1 }
	if int(r.code_count) < len(r.codes) {
		r.codes[r.code_count] = code
		r.code_count += 1
	}
}

@(private)
tw_dfs_zero_cycle :: proc "contextless" (adj: ^[TW_MAX_NODES]u16, n: u16, u: u16, color: ^[TW_MAX_NODES]u8) -> bool {
	color[u] = 1 // gray (on stack)
	mask := adj[u]
	for v in u16(0) ..< n {
		if (mask & (u16(1) << uint(v))) == 0 { continue }
		if color[v] == 1 { return true }
		if color[v] == 0 && tw_dfs_zero_cycle(adj, n, v, color) { return true }
	}
	color[u] = 2 // black (done)
	return false
}

// Static Design Rule Check (DRC) & netlist sealing!
tw_compile :: proc "contextless" (c: ^TileChip) -> bool {
	c.drc = {}
	c.compiled = false
	zero_adj: [TW_MAX_NODES]u16
	connected: u16 = 0
	dig: u64 = 0x5457_4452_0001

	// Rule checks per wire
	for i in u16(0) ..< c.n_wires {
		w := &c.wires[i]
		if w.src >= c.n_tiles || w.dst >= c.n_tiles {
			tw_drc_push(&c.drc, .ERR_INVALID_NODE, true)
			continue
		}
		if w.width == 0 || w.width > TW_MAX_LANES {
			tw_drc_push(&c.drc, .ERR_BAD_WIDTH, true)
		}
		if w.delay > TW_MAX_DELAY {
			tw_drc_push(&c.drc, .ERR_BAD_DELAY, true)
		}
		// Duplicate conflicting wire check (same src, dst, kind)
		for j in u16(0) ..< i {
			wj := &c.wires[j]
			if wj.src == w.src && wj.dst == w.dst && wj.kind == w.kind {
				tw_drc_push(&c.drc, .ERR_DUPLICATE_WIRE, true)
				break
			}
		}
		// Quantum domain isolation rule: .QUANT_PHASE requires (.QUANT or .QUANT_BRIDGE) on BOTH ends!
		if w.kind == .QUANT_PHASE {
			sf := c.tiles[w.src].flags
			df := c.tiles[w.dst].flags
			src_ok := (.QUANT in sf) || (.QUANT_BRIDGE in sf)
			dst_ok := (.QUANT in df) || (.QUANT_BRIDGE in df)
			if !src_ok || !dst_ok {
				tw_drc_push(&c.drc, .ERR_QUANT_DOMAIN, true)
			}
		}
		if w.delay == 0 {
			zero_adj[w.src] |= u16(1) << uint(w.dst)
		}
		connected |= (u16(1) << uint(w.src)) | (u16(1) << uint(w.dst))
		dig = tw_hash_chain(dig, (u64(w.src) << 16) | u64(w.dst), (u64(w.kind) << 16) | (u64(w.width) << 8) | u64(w.delay), u64(i))
	}

	// Rule: zero-delay combinational feedback loop -> FAIL!
	color: [TW_MAX_NODES]u8
	for u in u16(0) ..< c.n_tiles {
		if color[u] == 0 && tw_dfs_zero_cycle(&zero_adj, c.n_tiles, u, &color) {
			tw_drc_push(&c.drc, .ERR_ZERO_DELAY_LOOP, true)
			break
		}
	}

	// Warning: floating unconnected tile
	for u in u16(0) ..< c.n_tiles {
		if (connected & (u16(1) << uint(u))) == 0 {
			tw_drc_push(&c.drc, .WARN_FLOATING_TILE, false)
		}
	}

	// Graft compiled edges onto live Axon_Fabric!
	c.drc.digest = dig
	c.drc.ok = (c.drc.errors == 0)
	if c.drc.ok {
		tw_fabric_init(&c.fabric, (u16(1) << uint(c.n_tiles)) - 1 if c.n_tiles < 16 else 0xFFFF)
		for i in u16(0) ..< c.n_wires {
			_ = tw_fabric_graft(&c.fabric, c.wires[i].src, c.wires[i].dst)
		}
		c.pipes = {}
		c.compiled = true
	}
	return c.drc.ok
}

// Run `ticks` deterministic clock steps over the compiled chip!
tw_run :: proc "contextless" (c: ^TileChip, ticks: u32) -> (rc: TileWires_Receipt_64) {
	if !c.compiled {
		rc = TileWires_Receipt_64{magic_ver = TW_MAGIC, n_tiles = c.n_tiles, n_wires = c.n_wires, drc_errors = c.drc.errors, drc_warnings = c.drc.warnings, origin_root = c.root}
		return
	}
	emit_buf: [4]Axon_Packet_64
	for _ in u32(0) ..< ticks {
		c.tick += 1
		// 1. Emit outgoing packets from every tile into all its outgoing wires (respecting width & delay!)
		for u in u16(0) ..< c.n_tiles {
			ep := &c.tiles[u]
			if ep.on_tick == nil { continue }
			n_em := ep.on_tick(ep.user, c.tick, emit_buf[:])
			if n_em <= 0 { continue }
			for wi in u16(0) ..< c.n_wires {
				w := &c.wires[wi]
				if w.src != u { continue }
				for ln in u8(0) ..< w.width {
					src_p := emit_buf[0]
					p := src_p
					p.src_id = w.src
					p.dst_id = w.dst
					p.seq = c.fabric.tx_seq[w.src][w.dst]
					c.fabric.tx_seq[w.src][w.dst] += 1
					p.wire_kind = w.kind
					p.lane = ln
					p.vc = TW_VC_CTRL if (w.kind == .DENDRITE_CREDIT && ln == 0) else TW_VC_DATA
					tw_packet_seal(&p)
					pipe := &c.pipes[wi]
					nxt := (pipe.head + 1) & (TW_PIPE_CAP - 1)
					if nxt != pipe.tail {
						pipe.slots[pipe.head] = Tw_Delay_Slot{pkt = p, ready = c.tick + u64(w.delay), valid = true}
						pipe.head = nxt
					} else {
						c.refused_backp += 1
					}
				}
			}
		}

		// 2. Drain ready delay-pipeline slots through LIVE Axon_Fabric!
		for wi in u16(0) ..< c.n_wires {
			pipe := &c.pipes[wi]
			for pipe.tail != pipe.head {
				sl := &pipe.slots[pipe.tail]
				if !sl.valid || sl.ready > c.tick { break }
				st := tw_fabric_push(&c.fabric, &sl.pkt)
				switch st {
				case .OK_DELIVERED:            c.delivered += 1
				case .DROPPED_DORMANT_ZERO_BW: c.dropped_dormant += 1
				case .REFUSED_CRC:             c.refused_crc += 1
				case .REFUSED_STALE_FENCE:     c.refused_fence += 1
				case .REFUSED_DUPLICATE:       c.refused_dup += 1
				case .REFUSED_BACKPRESSURE, .REFUSED_CONTAM_LINEAGE, .REFUSED_QUANT_DOMAIN, .REFUSED_INVALID_NODE, .REFUSED_CAPACITY:
					c.refused_backp += 1
				}
				sl.valid = false
				pipe.tail = (pipe.tail + 1) & (TW_PIPE_CAP - 1)
			}
		}

		// 3. Deliver packets popped via Dally-Seitz 3-VC Round-Robin to destination Axon_Endpoints!
		out_p: Axon_Packet_64
		for {
			ok, _ := tw_fabric_pop_rr(&c.fabric, &out_p)
			if !ok { break }
			if out_p.dst_id < c.n_tiles {
				ep := &c.tiles[out_p.dst_id]
				if out_p.op == .DATA && ep.on_recv != nil {
					_ = ep.on_recv(ep.user, &out_p)
				} else if ep.on_ctl != nil {
					_ = ep.on_ctl(ep.user, out_p.op, out_p.epoch)
				}
			}
		}
		c.root = tw_hash_chain(c.root, c.tick, u64(c.delivered), u64(c.drc.digest))
	}

	rc = TileWires_Receipt_64{
		magic_ver       = TW_MAGIC,
		n_tiles         = c.n_tiles,
		n_wires         = c.n_wires,
		drc_errors      = c.drc.errors,
		drc_warnings    = c.drc.warnings,
		ticks_run       = ticks,
		delivered       = c.delivered,
		dropped_dormant = c.dropped_dormant,
		refused_crc     = c.refused_crc,
		refused_fence   = c.refused_fence,
		refused_dup     = c.refused_dup,
		refused_backp   = c.refused_backp,
		origin_root     = c.root,
	}
	return
}
