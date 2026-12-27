package gmn_a001

// ============================================================================
// GMN-A001 · TileWires-Style Declarative Wiring API, Static DRC,
//            Fault-Tolerant Delivery (Hot-Standby Failover + CAP Self-Heal),
//            & Fano PG(2,2) Mesh Builder
//
// Zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

import tw "../../tilewires/src"
import ex "../../cap-hildi-ex-nihilo-a001/src"

gmn_init :: proc "contextless" (m: ^Gmn_Mesh, name: string) {
	m^ = {}
	m.name = name
	m.root = 0x474D_4E31_0001
	m.cap_genome = ex.ex_default_genome(0x3F)
	m.cap_genome.enable_lifecycle = true
}

gmn_add_pool :: proc "contextless" (
	m: ^Gmn_Mesh,
	dim: Pool_Dim,
	chem: Goo_Chemistry,
	nx, ny, nz: u8,
	s_u: u32 = 7,
) -> Gmn_Pool_Id {
	if int(m.n_pools) >= GMN_MAX_POOLS { return 0xFFFF }
	id := m.n_pools
	m.n_pools += 1
	p := &m.pools[id]
	p^ = Gmn_Pool{
		id             = id,
		active         = true,
		dim            = dim,
		chem           = chem,
		nx             = nx,
		ny             = ny,
		nz             = nz,
		s_u            = s_u,
		k_min          = 2 if dim != .DIM_1D_TRUNK else 4,
		k_max          = 112,
		relax_mask     = 15 if dim != .DIM_1D_TRUNK else 3,
		theta_write    = GMN_THETA_STEALTH if dim != .DIM_1D_TRUNK else 16,
		theta_q        = 2,
		k_hybrid       = 24,
		relay_spacing  = 6 if dim == .DIM_1D_TRUNK else 0, // optimal cold-carving spacing!
		relay_thr      = 1 if dim == .DIM_1D_TRUNK else 0,
		relay_cool_cfg = 4,
	}
	pool_init_edges(p, p.k_min)
	return id
}

gmn_add_node :: proc "contextless" (
	m: ^Gmn_Mesh,
	pool_id: Gmn_Pool_Id,
	x, y, z: u8,
	emit_p: Gmn_Port_Kind = .SCALAR_PRED,
	accept_mask: u8 = 0x0F,
) -> Gmn_Node_Id {
	if int(m.n_nodes) >= GMN_MAX_NODES { return 0xFFFF }
	id := m.n_nodes
	m.n_nodes += 1
	m.nodes[id] = Gmn_Node{
		id          = id,
		pool_id     = pool_id,
		x           = x,
		y           = y,
		z           = z,
		port_emit   = emit_p,
		port_accept = accept_mask,
		epoch       = 1,
		used        = true,
	}
	return id
}

// Declarative TileWires-style connection with optional fault-tolerant hot-standby backup lane!
gmn_connect :: proc "contextless" (
	m: ^Gmn_Mesh,
	src, dst: Gmn_Node_Id,
	kind: Gmn_Wire_Kind,
	drive: Drive_Mode = .STEALTH_FLAT,
	width: u8 = 1,
	amp_cap: u32 = GMN_STEALTH_CAP,
	backup: bool = true,
) -> Gmn_Wire_Id {
	if int(m.n_wires) >= GMN_MAX_WIRES { return 0xFFFF }
	id := m.n_wires
	m.n_wires += 1
	m.wires[id] = Gmn_Wire{
		id         = id,
		src        = src,
		dst        = dst,
		kind       = kind,
		drive      = drive,
		width      = width,
		amp_cap    = amp_cap,
		has_backup = backup,
		used       = true,
	}
	return id
}

@(private)
drc_push :: proc "contextless" (r: ^Gmn_Drc_Report, code: Gmn_Drc_Code) {
	r.errors += 1
	if int(r.code_count) < len(r.codes) {
		r.codes[r.code_count] = code
		r.code_count += 1
	}
}

// Static Design Rule Check (DRC) + Automatic Cladding/Backup Provisioning + Pool Autoscaling!
gmn_compile :: proc "contextless" (m: ^Gmn_Mesh) -> bool {
	r := Gmn_Drc_Report{ok = true, digest = 0x474D_4E44_5243}
	mix :: #force_inline proc "contextless" (h: ^u64, v: u64) { h^ ~= v; h^ *= 0x100000001b3 }

	// 1. Validate every node against its pool bounds (triggering 2D pool autoscaling if needed!)
	for i := 0; i < int(m.n_nodes); i += 1 {
		nd := &m.nodes[i]
		if int(nd.pool_id) >= int(m.n_pools) { drc_push(&r, .ERR_INVALID_POOL); continue }
		p := &m.pools[nd.pool_id]
		if p.dim == .DIM_2D && (nd.x >= p.nx || nd.y >= p.ny) && nd.x < 16 && nd.y < 16 {
			// Autoscale 2D pool upward to accommodate node coordinates cleanly!
			nw := u8(12) if (nd.x < 12 && nd.y < 12 && p.nx <= 12 && p.ny <= 12) else u8(16)
			if nw < p.nx { nw = p.nx }
			if gmn_pool_autoscale_2d(p, nw, nw) { m.total_autoscales += 1 }
		}
		if nd.x >= p.nx || nd.y >= p.ny || nd.z >= p.nz { drc_push(&r, .ERR_OUT_OF_BOUNDS) }
		mix(&r.digest, u64(nd.pool_id) | (u64(nd.x) << 8) | (u64(nd.y) << 16) | (u64(nd.z) << 24))
	}

	// 2. Validate every wire (ports, duplicates, stealth ceiling safety, 3D Z-bridge dim, width)
	for i := 0; i < int(m.n_wires); i += 1 {
		w := &m.wires[i]
		if int(w.src) >= int(m.n_nodes) || int(w.dst) >= int(m.n_nodes) { drc_push(&r, .ERR_INVALID_NODE); continue }
		if w.src == w.dst { drc_push(&r, .ERR_SELF_LOOP); continue }
		if w.width == 0 || w.width > 4 { drc_push(&r, .ERR_BAD_WIDTH); continue }
		ns := &m.nodes[w.src]; nd := &m.nodes[w.dst]
		if (nd.port_accept & (u8(1) << uint(ns.port_emit))) == 0 { drc_push(&r, .ERR_PORT_MISMATCH); continue }
		if w.drive == .STEALTH_FLAT && w.amp_cap >= GMN_THETA_STEALTH { drc_push(&r, .ERR_STEALTH_AMP_UNSAFE); continue }
		for j := 0; j < i; j += 1 {
			if m.wires[j].src == w.src && m.wires[j].dst == w.dst && m.wires[j].kind == w.kind {
				drc_push(&r, .ERR_DUPLICATE_WIRE)
			}
		}
		ps := &m.pools[ns.pool_id]
		if w.kind == .CAP_Z_BRIDGE && ps.dim != .DIM_3D { drc_push(&r, .ERR_ZBRIDGE_NEEDS_3D); continue }

		// Provision optimal K=104 w=1 cladded lanes + hot-standby backup lane (sep=2, zero crosstalk!)
		if w.kind == .GOO_CLAD_LANE && ps.dim == .DIM_2D && ns.pool_id == nd.pool_id {
			if ns.y == nd.y {
				pool_carve_2d_lane(ps, int(ns.y), int(ns.x), int(nd.x), 104)
				ps.lanes_allocated += 1
				if w.has_backup {
					by := int(ns.y) + 2
					if by >= int(ps.ny) {
						// Autoscale 2D pool if backup lane needs extra height!
						if by < 16 {
							nw := u8(12) if (by < 12 && ps.nx <= 12) else u8(16)
							if gmn_pool_autoscale_2d(ps, nw, nw) { m.total_autoscales += 1 }
						}
					}
					if by < int(ps.ny) {
						w.backup_y = u8(by)
						// Strictly isolated hot-standby backup lane at sep=2 (K=2 cladding between primary & backup, 0 crosstalk!)
						pool_carve_2d_lane(ps, by, int(ns.x), int(nd.x), 104)
					} else {
						w.has_backup = false
					}
				}
			} else if ns.x == nd.x {
				pool_carve_2d_col(ps, int(ns.x), int(ns.y), int(nd.y), 104)
				ps.lanes_allocated += 1
			}
		}
		mix(&r.digest, u64(w.src) | (u64(w.dst) << 12) | (u64(w.kind) << 24) | (u64(w.drive) << 32))
	}

	r.ok = (r.errors == 0)
	m.drc = r
	m.compiled = r.ok
	return r.ok
}

// ============================================================================
// FAULT-TOLERANT TRANSMISSION ACROSS A GMN WIRE
//   - Verifies TileWires CRC + Belnap lineage before touching the goo!
//   - Drives optimal waveform (STEALTH_FLAT <= 252, IMPULSE_CEIL, or RESID_BOOST)
//   - On primary failure (e.g. severed edge!), AUTOMATICALLY fails over to
//     hot-standby backup lane (zero oracle knowledge — detects rx == 0!)
//     AND triggers CAP C=G+E self-healing re-carve!
// ============================================================================
Gmn_Tx_Result :: struct {
	delivered:      bool,
	e_in:           u64,
	e_rx:           u64,
	d_meas:         u64,
	t_arr:          u32,
	used_backup:    bool,
	healed_edges:   u32,
	crc_rejected:   bool,
	belnap_quar:    bool,
}

gmn_transmit_packet :: proc "contextless" (
	m: ^Gmn_Mesh,
	wid: Gmn_Wire_Id,
	pkt: ^Gmn_Packet_64,
	e_budget: u64 = 2048,
	auto_heal: bool = true,
) -> (res: Gmn_Tx_Result) {
	if !m.compiled || int(wid) >= int(m.n_wires) { return res }
	w := &m.wires[wid]
	ns := &m.nodes[w.src]; nd := &m.nodes[w.dst]

	// 1. TileWires Byzantine CRC & Belnap Quarantine Gate!
	if !gmn_verify_packet(pkt) {
		m.crc_refused += 1
		nd.rx_refused += 1
		w.dropped_pkts += 1
		res.crc_rejected = true
		return res
	}
	if pkt.belnap == tw.TW_BELNAP_CONTESTED {
		m.belnap_quarant += 1
		nd.rx_refused += 1
		w.dropped_pkts += 1
		res.belnap_quar = true
		return res
	}
	ns.tx_packets += 1

	// Direct TileWires CRC wire
	if w.kind == .AXON_CRC_DIRECT {
		m.crc_delivered += 1
		nd.rx_packets += 1
		nd.last_val = i32(pkt.payload[0])
		w.delivered_pkts += 1
		res.delivered = true
		res.t_arr = 1
		return res
	}

	p := &m.pools[ns.pool_id]

	// Helper: run a single conserved 2D propagation attempt from (tx_x, tx_y) -> (rx_x, rx_y)
	run_2d_lane :: proc "contextless" (
		p: ^Gmn_Pool, tx_x, tx_y, rx_x, rx_y: int, cap_v: u32, budget: u64,
	) -> (e_in, e_rx, d_meas: u64, t_arr: u32) {
		pool_flush_wave(p) // strict silent-rest fairness before probe!
		W := int(p.nx)
		tx_i := tx_y * W + tx_x
		rx_i := rx_y * W + rx_x
		d0 := p.ledger.d_meas_write
		for t := u32(0); t < 256; t += 1 {
			rem := budget - e_in
			if rem > 0 && p.u[tx_i] < cap_v {
				add := cap_v - p.u[tx_i]
				if u64(add) > rem { add = u32(rem) }
				p.u[tx_i] += add
				p.ledger.e_tx_in += u64(add)
				e_in += u64(add)
			}
			got := pool_step_2d(p, rx_i, t)
			if got > 0 {
				e_rx += u64(got)
				if t_arr == 0 { t_arr = t + 1 }
			}
		}
		pool_sync_resid(p)
		d_meas = p.ledger.d_meas_write - d0
		return e_in, e_rx, d_meas, t_arr
	}

	if w.kind == .GOO_CLAD_LANE && p.dim == .DIM_2D {
		cap_v := GMN_STEALTH_CAP if (w.drive == .STEALTH_FLAT || w.drive == .RESID_BOOST) else w.amp_cap
		tx_y := int(w.backup_y) if w.on_backup else int(ns.y)
		rx_y := int(w.backup_y) if w.on_backup else int(nd.y)
		// If primary was previously severed AND we haven't failed over yet, try primary FIRST (zero oracle!)
		ei, er, dm, ta := run_2d_lane(p, int(ns.x), tx_y, int(nd.x), rx_y, cap_v, e_budget)
		res.e_in += ei; res.e_rx += er; res.d_meas += dm; res.t_arr = ta

		// AUTONOMOUS FAULT DETECTION & FAILOVER (purely from rx == 0, ZERO oracle knowledge!)
		if er == 0 && !w.on_backup && w.has_backup {
			w.on_backup = true
			w.failover_count += 1
			m.total_failovers += 1
			res.used_backup = true
			ei2, er2, dm2, ta2 := run_2d_lane(p, int(ns.x), int(w.backup_y), int(nd.x), int(w.backup_y), cap_v, e_budget)
			res.e_in += ei2; res.e_rx += er2; res.d_meas += dm2; res.t_arr = ta2
			// Trigger CAP self-healing re-carve of the damaged primary lane if crystal snapshot exists!
			if auto_heal && p.cap_snapshot_ok {
				healed := gmn_cap_rehydrate_2d_pool(m, p.id)
				if healed > 0 {
					w.heal_count += 1
					m.total_heals += 1
					res.healed_edges = healed
					w.on_backup = false // primary healed & restored to service!
				}
			}
		}
		if res.e_rx > 0 {
			res.delivered = true
			m.crc_delivered += 1
			nd.rx_packets += 1
			nd.last_val = i32(pkt.payload[0])
			w.delivered_e += res.e_rx
			w.delivered_pkts += 1
		} else {
			w.dropped_pkts += 1
		}
		return res
	}

	if w.kind == .GOO_RELAY_TRUNK && p.dim == .DIM_1D_TRUNK {
		pool_flush_wave(p)
		rx_i := int(nd.x)
		// Switch to warm dense relay mode (r=3, thr=2) automatically once carved, or on relay fault bypass!
		run_1d_pass :: proc "contextless" (p: ^Gmn_Pool, rx_i: int) -> (e_tx, e_rx: u64, t_arr: u32) {
			for i := 0; i < GMN_MAX_1D_CELLS; i += 1 { p.relay_cool[i] = 0 }
			for t := u32(0); t < 360; t += 1 {
				if (t & 3) == 0 && t_arr == 0 {
					p.u[0] += 128
					p.ledger.e_tx_in += 128
					e_tx += 128
				}
				got := pool_step_1d(p, rx_i, t)
				if got > 0 {
					e_rx += u64(got)
					if t_arr == 0 { t_arr = t + 1; break }
				}
			}
			pool_sync_resid(p)
			return e_tx, e_rx, t_arr
		}
		e0, r0, t0 := run_1d_pass(p, rx_i)
		res.e_in = e0; res.e_rx = r0; res.t_arr = t0
		if r0 == 0 && p.relay_spacing > 3 {
			// AUTONOMOUS RELAY FAULT BYPASS: tighten spacing 6 -> 3 to jump around dead relay!
			p.relay_spacing = 3
			p.relay_thr = 2
			p.relay_autoscales += 1
			m.total_autoscales += 1
			m.total_failovers += 1
			w.failover_count += 1
			pool_flush_wave(p)
			e1, r1, t1 := run_1d_pass(p, rx_i)
			res.e_in += e1; res.e_rx += r1; res.t_arr = t1
		}
		if res.e_rx > 0 {
			// Automatically promote trunk to optimal warm spacing (r=3, thr=2) for future transmissions!
			if !p.relay_warm_mode {
				p.relay_warm_mode = true
				p.relay_spacing = 3
				p.relay_thr = 2
				p.relay_autoscales += 1
				m.total_autoscales += 1
			}
			res.delivered = true
			m.crc_delivered += 1
			nd.rx_packets += 1
			nd.last_val = i32(pkt.payload[0])
			w.delivered_e += res.e_rx
			w.delivered_pkts += 1
		} else {
			w.dropped_pkts += 1
		}
		return res
	}

	if w.kind == .CAP_Z_BRIDGE && p.dim == .DIM_3D {
		pool_flush_wave(p)
		tx_i := (int(ns.z) << 4) | (int(ns.y) << 2) | int(ns.x)
		rx_i := (int(nd.z) << 4) | (int(nd.y) << 2) | int(nd.x)
		// Bridge midpoint: (z=ns.z, y=ns.y, x=2) -> (z=nd.z, y=nd.y, x=2) conservatively!
		src_b := (int(ns.z) << 4) | (int(ns.y) << 2) | 2
		dst_b := (int(nd.z) << 4) | (int(nd.y) << 2) | 2
		cap_v := w.amp_cap
		e_in: u64 = 0
		for t := u32(0); t < 256; t += 1 {
			rem := e_budget - e_in
			if rem > 0 && p.u[tx_i] < cap_v {
				add := cap_v - p.u[tx_i]
				if u64(add) > rem { add = u32(rem) }
				p.u[tx_i] += add; p.ledger.e_tx_in += u64(add); e_in += u64(add)
			}
			if p.u[src_b] > 0 {
				mv := p.u[src_b]; p.u[src_b] = 0; p.u[dst_b] += mv // exact conserved Z-jump!
			}
			got := pool_step_3d(p, rx_i, t)
			if got > 0 {
				res.e_rx += u64(got)
				if res.t_arr == 0 { res.t_arr = t + 1 }
			}
		}
		pool_sync_resid(p)
		res.e_in = e_in
		if res.e_rx > 0 {
			res.delivered = true
			m.crc_delivered += 1
			nd.rx_packets += 1
			nd.last_val = i32(pkt.payload[0])
			w.delivered_e += res.e_rx
			w.delivered_pkts += 1
		}
		return res
	}

	return res
}

// Inject a physical edge cut fault on a 2D lane (sets K = 2 mid-lane -> kills unbacked w=1 wire!)
gmn_inject_edge_cut_2d :: proc "contextless" (p: ^Gmn_Pool, row, col: int) {
	if p.dim != .DIM_2D { return }
	W := int(p.nx)
	if row >= 0 && row < int(p.ny) && col >= 0 && col < W - 1 {
		p.kh[row * (W - 1) + col] = p.k_min
	}
}

// Inject a dead relay fault on a 1D trunk
gmn_inject_relay_kill :: proc "contextless" (p: ^Gmn_Pool, pos: int) {
	if p.dim == .DIM_1D_TRUNK && pos >= 0 && pos < GMN_MAX_1D_CELLS {
		p.relay_dead[pos] = true
	}
}

// TileWires-style topology helpers: declarative chain & Fano PG(2,2) 7-node goo mesh!
gmn_wire_chain :: proc "contextless" (
	m: ^Gmn_Mesh, nodes: []Gmn_Node_Id, kind: Gmn_Wire_Kind, drive: Drive_Mode = .STEALTH_FLAT, backup: bool = true,
) {
	for i := 0; i + 1 < len(nodes); i += 1 {
		_ = gmn_connect(m, nodes[i], nodes[i + 1], kind, drive, 1, GMN_STEALTH_CAP, backup)
	}
}

gmn_wire_fano :: proc "contextless" (m: ^Gmn_Mesh, nodes: [7]Gmn_Node_Id, kind: Gmn_Wire_Kind = .AXON_CRC_DIRECT) {
	for line in tw.TW_FANO_LINES {
		_ = gmn_connect(m, nodes[line[0]], nodes[line[1]], kind, .STEALTH_FLAT, 1, GMN_STEALTH_CAP, false)
		_ = gmn_connect(m, nodes[line[1]], nodes[line[2]], kind, .STEALTH_FLAT, 1, GMN_STEALTH_CAP, false)
	}
}

// Simulate total relaxation famine (2,000 silent ticks -> K decays 100% back to k_min!)
gmn_inject_sleep_famine :: proc "contextless" (p: ^Gmn_Pool, ticks: u32 = 2000) {
	pool_flush_wave(p)
	saved_chem := p.chem
	saved_rm := p.relax_mask
	p.chem = .PHYSIS
	p.relax_mask = 3
	for t := u32(0); t < ticks; t += 1 {
		switch p.dim {
		case .DIM_1D_TRUNK: _ = pool_step_1d(p, -1, t)
		case .DIM_2D:       _ = pool_step_2d(p, -1, t)
		case .DIM_3D:       _ = pool_step_3d(p, -1, t)
		}
	}
	p.chem = saved_chem
	p.relax_mask = saved_rm
	pool_sync_resid(p)
}
