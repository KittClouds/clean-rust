package tilewires_a003

// ============================================================================
// TILEWIRES-A003 (TileWires V3) · Types, Drop-In V2 Compatibility & Static DRC
//
// Strictly INHERITS frozen V1 (`tilewires/src`), V2 (`tilewires-a002/src`),
// `chiralia-a001/src`, `holonomia-a001/src`, and `gmn-a001/src` with ZERO edits
// to any prior frozen lab!
//
// Design guarantees:
//   1. Exact V2 parity: `Tw3_Chip` embeds `chip: tw.TileChip` directly. When all
//      wires use `.AXON_V2`, `tw3_compile` and `tw3_run` produce BIT-IDENTICAL
//      DRC digests, deliveries, refusals, and `origin_root` as V2!
//   2. Four V3 physical wire substrates unified under one declarative schematic API:
//        - `.CHIRAL_FLOQUET`     (live CHIRALIA-A001 32x32 crater-proof wire)
//        - `.HOLONOMIA_GAUGE`    (live HOLONOMIA-A001 zero-key camouflaged Z_256/Q_8 bus)
//        - `.GOO_CLAD_LANE`      (live GMN-A001 w=1 K=2-cladded stealth/impulse lane)
//        - `.GOO_SELECTIVE_PORE` (live STEM-CELL-A003 conserved voltage-gated membrane pore)
//        - `.GOO_RELAY_TRUNK`    (live GMN-A001 1D cold->warm adaptive relay trunk)
//   3. Compile-time GOOnomics + Topological Static DRC encoding every empirically
//      discovered trap from MYCELIUM-SIGNAL-A001, GMN-A001, STEM-CELL-A003,
//      CHIRALIA-A001, and HOLONOMIA-A001!
//
// Zero floats, zero `do`, zero `/` or `%`, zero heap allocations.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import tw  "../../tilewires/src"
import tw2 "../../tilewires-a002/src"
import chi "../../chiralia-a001/src"
import hol "../../holonomia-a001/src"
import gmn "../../gmn-a001/src"

TW3_MAGIC           :: u32(0x5457_5233) // "TWR3"
TW3_MAX_CHIRAL_BUS  :: 4
TW3_MAX_GAUGE_BUS   :: 4
TW3_MAX_GOO_BUS     :: 4
TW3_PORE_THETA_DEF  :: u32(80)
TW3_PORE_K_OPEN     :: u32(64)
TW3_HYBRID_SAFE_TQ  :: u32(56) // > (112 * 252) >> 9 = 55 (GMN-A001 hybrid stealth boundary!)

Tw3_Medium_Kind :: enum u8 {
	AXON_V2            = 0, // Pure V1/V2 inherited Axon_Fabric wire (zero overhead, exact V2 parity)
	CHIRAL_FLOQUET     = 1, // Live CHIRALIA-A001 32x32 crater-proof chiral highway
	HOLONOMIA_GAUGE    = 2, // Live HOLONOMIA-A001 32x32 zero-key camouflaged Z_256/Q_8 gauge bus
	GOO_CLAD_LANE      = 3, // Live GMN-A001 2D w=1 K=2-cladded fiber-optic GOO lane
	GOO_SELECTIVE_PORE = 4, // Live STEM-CELL-A003 conserved voltage-gated membrane pore (K=2 -> K=64)
	GOO_RELAY_TRUNK    = 5, // Live GMN-A001 1D cold(r=6)->warm(r=3) adaptive relay trunk
}

Tw3_Drc_Code :: enum u8 {
	OK                         = 0,
	ERR_V2_BASE_FAIL           = 1, // Delegated tw2_compile failed (quantum boundary / port / loop)
	ERR_CHIRAL_PARITY_MISMATCH = 2, // Launch port does not sit on active RLBL chiral sublattice parity
	ERR_CHIRAL_DEAD_PORT       = 3, // Launch or sink cell lies inside a dead crater (domain == 0)
	ERR_GOO_STEALTH_AMP_UNSAFE = 4, // STEALTH_FLAT drive_amp >= 256 (violates theta_write = 256)
	ERR_GOO_HYBRID_STEALTH_TRAP = 5, // strict_zero_scar on HYBRID with theta_q <= 55 (GMN-A001 self-refresh trap)
	ERR_GOO_CLAD_WIDTH_DILUTION = 6, // Cladded GOO lane requires lane_width == 1 and clad_k <= 2
	ERR_GOO_RELAY_CLIFF        = 7, // 1D trunk relay spacing >= 8 or thr >= 8 or cool >= 8 (S4 dead cliff)
	ERR_GOO_MEMBRANE_BLOCKED   = 8, // Crossing acquired K=2 membrane without open selective pore (SC3-G3)
	ERR_MEDIUM_CAPACITY        = 9, // Exceeded static slot bank for Chiral / Gauge / Goo medium
}

Tw3_Drc_Report :: struct {
	ok:         bool,
	v2_ok:      bool,
	errors:     u16,
	codes:      [16]Tw3_Drc_Code,
	code_count: u8,
	digest:     u64,
}

// Per-wire V3 physical-medium descriptor (stored parallel to chip.wires so tw.Wire_Spec is untouched!).
Tw3_Wire_Ext :: struct {
	medium:             Tw3_Medium_Kind,
	slot:               i8, // index into chiral_buses / gauge_buses / goo_buses (-1 for AXON_V2)
	// Chiral Floquet configuration
	chiral_h:           u8, // active slab height (16 or 32)
	chiral_w:           u8, // active slab width (24 or 32)
	chiral_src_r:       u8,
	chiral_src_c:       u8,
	chiral_dst_r:       u8,
	chiral_dst_c:       u8,
	chiral_ret_r:       i8, // optional guillotine U-turn detector row (-1 = disabled)
	chiral_ret_c:       i8,
	chiral_dom_id:      i8, // +1 (CW) or -1 (CCW)
	chiral_is_interior: bool, // true if painted as a +1/-1 interior domain wall!
	// Holonomia Gauge configuration
	gauge_camouflage:   bool,
	gauge_auto_heal:    bool,
	gauge_use_q8:       bool,
	// GOOnomics configuration
	goo_chem:           gmn.Goo_Chemistry,
	goo_drive:          gmn.Drive_Mode,
	goo_drive_amp:      u32,
	goo_strict_zero_scar: bool,
	goo_theta_q:        u32,
	goo_lane_width:     u8,
	goo_clad_k:         u32,
	goo_pore_enabled:   bool,
	goo_pore_theta:     u32,
	goo_relay_spacing:  u8,
	goo_relay_thr:      u8,
	goo_relay_cool:     u8,
}

Tw3_Chiral_Bus :: struct {
	active:             bool,
	wire_idx:           u16,
	h:                  int,
	w:                  int,
	src_r, src_c:       int,
	dst_r, dst_c:       int,
	ret_r, ret_c:       int,
	dom:                chi.Domain_Map,
	baseline_latency:   int,
	last_latency:       int,
	estimated_crater_d: int, // receiver-side automatic crater-depth sensor = last_latency - baseline_latency!
	packets_delivered:  u32,
	guillotine_uturns:  u32,
	craters_injected:   u32,
}

Tw3_Gauge_Bus :: struct {
	active:               bool,
	wire_idx:             u16,
	camouflage:           bool,
	auto_heal:            bool,
	use_q8:               bool,
	rng_seed:             u64,
	gz:                   hol.Gauge_Z256,
	gq:                   hol.Gauge_Q8,
	expected_flux:        [hol.HOLO_N][hol.HOLO_N]u8,
	// Pending fault injection flags (applied mid-flight after camouflage!)
	pending_forge:        bool,
	forge_is_vert:        bool,
	forge_r, forge_c:     int,
	forge_delta:          u8,
	pending_crater_wipe:  bool,
	crater_r0, crater_r1: int,
	crater_c0, crater_c1: int,
	// Telemetry
	packets_delivered:    u32,
	camouflage_ticks:     u32,
	last_ram_mutated:     u32,
	forgeries_healed:     u32,
	forgeries_refused:    u32,
	stokes_crater_reads:  u32,
}

Tw3_Goo_Bus :: struct {
	active:             bool,
	wire_idx:           u16,
	medium:             Tw3_Medium_Kind,
	pool:               gmn.Gmn_Pool,
	drive:              gmn.Drive_Mode,
	drive_amp:          u32,
	pore_theta:         u32,
	// Membrane edge mask for GOO_SELECTIVE_PORE (vertical seam between row 3 and row 4 on 8x8!)
	membrane_row:       int,
	// Telemetry
	packets_delivered:  u32,
	subthresh_blocked:  u32,
	pore_openings:      u32,
	warm_promotions:    u32,
	relay_failovers:    u32,
	total_e_in:         u64,
	total_e_rx:         u64,
	total_scars:        u64,
	max_abs_lerr:       i64,
}

Tw3_Receipt_64 :: struct #align(64) {
	base:                tw.TileWires_Receipt_64, // exact V1/V2 64-byte receipt at offset 0!
	magic_v3:            u32,
	v3_drc_errors:       u16,
	has_v3_media:        u8,
	_pad0:               u8,
	chiral_delivered:    u32,
	chiral_uturns:       u32,
	gauge_delivered:     u32,
	gauge_healed:        u32,
	goo_delivered:       u32,
	goo_blocked_subthr:  u32,
	goo_max_lerr:        i64,
	v3_root:             u64,
	_pad1:               [8]u8,
}
#assert(size_of(Tw3_Receipt_64) == 128 && align_of(Tw3_Receipt_64) == 64)

Tw3_Chip :: struct {
	chip:         tw.TileChip, // Embedded V1/V2 TileChip at offset 0 (100% compatible with V2!)
	exts:         [tw.TW_MAX_WIRES]Tw3_Wire_Ext,
	has_v3_media: bool,
	drc3:         Tw3_Drc_Report,
	chiral_buses: [TW3_MAX_CHIRAL_BUS]Tw3_Chiral_Bus,
	n_chiral:     int,
	gauge_buses:  [TW3_MAX_GAUGE_BUS]Tw3_Gauge_Bus,
	n_gauge:      int,
	goo_buses:    [TW3_MAX_GOO_BUS]Tw3_Goo_Bus,
	n_goo:        int,
	v3_root:      u64,
}

@(private)
tw3_drc_push :: proc "contextless" (r: ^Tw3_Drc_Report, code: Tw3_Drc_Code) {
	r.errors += 1
	if int(r.code_count) < len(r.codes) {
		r.codes[r.code_count] = code
		r.code_count += 1
	}
	r.ok = false
}

// Check if (r, c) sits on the active RLBL chiral edge sublattice parity for a given domain & boundary!
//   - Top outer edge (r == 0, dom == +1): active Westbound lane is B-sites ((r + c) & 1 == 1)
//   - Bottom outer edge (r == h-1, dom == +1): active Eastbound lane is A-sites ((r + c) & 1 == 0)
//   - Interior domain wall (dom == +1 bottom edge OR dom == -1 top edge): active Eastbound lane is A-sites ((r + c) & 1 == 0)!
tw3_chiral_port_parity_ok :: proc "contextless" (r, c, h: int, dom_id: i8, is_interior: bool) -> bool {
	if is_interior {
		return ((r + c) & 1) == 0
	}
	if dom_id >= 0 {
		if r == 0 { return ((r + c) & 1) == 1 }
		if r == h - 1 { return ((r + c) & 1) == 0 }
		// Left or right boundary of CW domain
		if c == 0 { return ((r + c) & 1) == 0 }
		if c == h - 1 { return ((r + c) & 1) == 1 }
	} else {
		if r == 0 { return ((r + c) & 1) == 0 }
		if r == h - 1 { return ((r + c) & 1) == 1 }
	}
	return ((r + c) & 1) == 0
}

// ---- Drop-In V2-Compatible Declarative Schematic API ----

tw3_init :: proc "contextless" (c: ^Tw3_Chip, name: string) {
	c^ = {}
	tw.tw_init(&c.chip, name)
	for i in 0 ..< tw.TW_MAX_WIRES {
		c.exts[i].slot = -1
	}
	c.v3_root = 0x5457_5233_0001
}

tw3_add_tile :: proc "contextless" (c: ^Tw3_Chip, ep: tw.Axon_Endpoint) -> (id: tw.Node_Id, ok: bool) {
	return tw.tw_add_tile(&c.chip, ep)
}

// Standard V1/V2 wire (100% identical to tw.tw_wire!)
tw3_wire :: proc "contextless" (c: ^Tw3_Chip, src, dst: tw.Node_Id, kind: tw.Wire_Kind, width: u8 = 1, delay: u8 = 0) -> bool {
	idx := c.chip.n_wires
	if !tw.tw_wire(&c.chip, src, dst, kind, width, delay) { return false }
	c.exts[idx] = Tw3_Wire_Ext{medium = .AXON_V2, slot = -1}
	return true
}

tw3_chain :: proc "contextless" (c: ^Tw3_Chip, nodes: []tw.Node_Id, kind: tw.Wire_Kind, width: u8 = 1, delay: u8 = 0) -> bool {
	ok := true
	for i in 0 ..< len(nodes) - 1 {
		ok &= tw3_wire(c, nodes[i], nodes[i + 1], kind, width, delay)
	}
	return ok
}

tw3_loop :: proc "contextless" (c: ^Tw3_Chip, src, dst: tw.Node_Id, kind: tw.Wire_Kind, delay: u8 = 1, width: u8 = 1) -> bool {
	return tw3_wire(c, src, dst, kind, width, delay)
}

tw3_serpent :: proc "contextless" (c: ^Tw3_Chip, q: [4]tw.Node_Id, spine_kind, inner_kind, outer_kind: tw.Wire_Kind, width: u8 = 1) -> bool {
	ok := true
	ok &= tw3_wire(c, q[0], q[1], spine_kind, width, 0)
	ok &= tw3_wire(c, q[1], q[2], spine_kind, width, 0)
	ok &= tw3_wire(c, q[2], q[3], spine_kind, width, 0)
	ok &= tw3_loop(c, q[2], q[1], inner_kind, 1, width)
	ok &= tw3_loop(c, q[3], q[0], outer_kind, 1, width)
	return ok
}

tw3_spider :: proc "contextless" (c: ^Tw3_Chip, q: [4]tw.Node_Id, kind: tw.Wire_Kind, width: u8 = 1) -> bool {
	ok := true
	pairs := [6][2]int{{0, 1}, {1, 3}, {3, 2}, {2, 0}, {0, 3}, {1, 2}}
	for p in pairs {
		ok &= tw3_wire(c, q[p[0]], q[p[1]], kind, width, 1)
		ok &= tw3_wire(c, q[p[1]], q[p[0]], kind, width, 1)
	}
	return ok
}

tw3_fano :: proc "contextless" (c: ^Tw3_Chip, n: [7]tw.Node_Id, kind: tw.Wire_Kind, width: u8 = 1) -> bool {
	ok := true
	lines := tw.TW_FANO_LINES
	for l in lines {
		ok &= tw3_wire(c, n[l[0]], n[l[1]], kind, width, 1)
		ok &= tw3_wire(c, n[l[1]], n[l[2]], kind, width, 1)
	}
	return ok
}

// ---- V3 Physical Wire Declarative Builders ----

// 1. Live CHIRALIA-A001 Crater-Proof Floquet Chiral Wire (outer edge OR 1-bit +1/-1 interior domain wall!)
tw3_wire_chiral :: proc "contextless" (
	c:             ^Tw3_Chip,
	src, dst:      tw.Node_Id,
	delay:         u8   = 1,
	h:             u8   = 16,
	w:             u8   = 24,
	src_r:         u8   = 0,
	src_c:         u8   = 21,
	dst_r:         u8   = 0,
	dst_c:         u8   = 3,
	ret_r:         i8   = 15,
	ret_c:         i8   = 21,
	dom_id:        i8   = 1,
	is_interior:   bool = false,
) -> (wire_idx: u16, ok: bool) {
	wire_idx = c.chip.n_wires
	if !tw.tw_wire(&c.chip, src, dst, .AXON_CRC, 1, delay) { return 0, false }
	c.exts[wire_idx] = Tw3_Wire_Ext{
		medium             = .CHIRAL_FLOQUET,
		slot               = -1,
		chiral_h           = h,
		chiral_w           = w,
		chiral_src_r       = src_r,
		chiral_src_c       = src_c,
		chiral_dst_r       = dst_r,
		chiral_dst_c       = dst_c,
		chiral_ret_r       = ret_r,
		chiral_ret_c       = ret_c,
		chiral_dom_id      = dom_id,
		chiral_is_interior = is_interior,
	}
	c.has_v3_media = true
	return wire_idx, true
}

// 2. Live HOLONOMIA-A001 Zero-Key Camouflaged Z_256 + Q_8 Gauge Bus!
tw3_wire_holonomia :: proc "contextless" (
	c:          ^Tw3_Chip,
	src, dst:   tw.Node_Id,
	delay:      u8   = 1,
	camouflage: bool = true,
	auto_heal:  bool = true,
	use_q8:     bool = true,
) -> (wire_idx: u16, ok: bool) {
	wire_idx = c.chip.n_wires
	if !tw.tw_wire(&c.chip, src, dst, .AXON_CRC, 1, delay) { return 0, false }
	c.exts[wire_idx] = Tw3_Wire_Ext{
		medium           = .HOLONOMIA_GAUGE,
		slot             = -1,
		gauge_camouflage = camouflage,
		gauge_auto_heal  = auto_heal,
		gauge_use_q8     = use_q8,
	}
	c.has_v3_media = true
	return wire_idx, true
}

// 3. Live GMN-A001 / MYCELIUM-SIGNAL-A001 w=1 K=2-Cladded Stealth/Impulse GOO Lane!
tw3_wire_goo_clad :: proc "contextless" (
	c:                ^Tw3_Chip,
	src, dst:         tw.Node_Id,
	delay:            u8               = 1,
	chem:             gmn.Goo_Chemistry = .PHYSIS,
	drive:            gmn.Drive_Mode   = .STEALTH_FLAT,
	drive_amp:        u32              = gmn.GMN_STEALTH_CAP,
	strict_zero_scar: bool             = true,
	theta_q:          u32              = 2,
	lane_width:       u8               = 1,
	clad_k:           u32              = 2,
) -> (wire_idx: u16, ok: bool) {
	wire_idx = c.chip.n_wires
	if !tw.tw_wire(&c.chip, src, dst, .AXON_CRC, 1, delay) { return 0, false }
	c.exts[wire_idx] = Tw3_Wire_Ext{
		medium               = .GOO_CLAD_LANE,
		slot                 = -1,
		goo_chem             = chem,
		goo_drive            = drive,
		goo_drive_amp        = drive_amp,
		goo_strict_zero_scar = strict_zero_scar,
		goo_theta_q          = theta_q,
		goo_lane_width       = lane_width,
		goo_clad_k           = clad_k,
	}
	c.has_v3_media = true
	return wire_idx, true
}

// 4. Live STEM-CELL-A003 Conserved Voltage-Gated Selective Membrane Pore Wire!
tw3_wire_goo_pore :: proc "contextless" (
	c:            ^Tw3_Chip,
	src, dst:     tw.Node_Id,
	delay:        u8   = 1,
	pore_enabled: bool = true,
	pore_theta:   u32  = TW3_PORE_THETA_DEF,
) -> (wire_idx: u16, ok: bool) {
	wire_idx = c.chip.n_wires
	if !tw.tw_wire(&c.chip, src, dst, .AXON_CRC, 1, delay) { return 0, false }
	c.exts[wire_idx] = Tw3_Wire_Ext{
		medium           = .GOO_SELECTIVE_PORE,
		slot             = -1,
		goo_chem         = .PHYSIS,
		goo_pore_enabled = pore_enabled,
		goo_pore_theta   = pore_theta,
	}
	c.has_v3_media = true
	return wire_idx, true
}

// 5. Live GMN-A001 1D 31-Hop Adaptive Cold(r=6)->Warm(r=3) Relay Trunk!
tw3_wire_goo_trunk :: proc "contextless" (
	c:             ^Tw3_Chip,
	src, dst:      tw.Node_Id,
	delay:         u8 = 1,
	relay_spacing: u8 = 6,
	relay_thr:     u8 = 1,
	relay_cool:    u8 = 4,
) -> (wire_idx: u16, ok: bool) {
	wire_idx = c.chip.n_wires
	if !tw.tw_wire(&c.chip, src, dst, .AXON_CRC, 1, delay) { return 0, false }
	c.exts[wire_idx] = Tw3_Wire_Ext{
		medium            = .GOO_RELAY_TRUNK,
		slot              = -1,
		goo_chem          = .HYBRID,
		goo_relay_spacing = relay_spacing,
		goo_relay_thr     = relay_thr,
		goo_relay_cool    = relay_cool,
	}
	c.has_v3_media = true
	return wire_idx, true
}

// ---- V3 Static Design Rule Check (Delegates to V2 tw2_compile FIRST, then enforces V3 Topological + GOOnomics Laws!) ----

tw3_compile :: proc "contextless" (c: ^Tw3_Chip) -> bool {
	c.drc3 = {}
	c.drc3.ok = true
	v2_ok := tw2.tw2_compile(&c.chip)
	c.drc3.v2_ok = v2_ok
	if !v2_ok {
		tw3_drc_push(&c.drc3, .ERR_V2_BASE_FAIL)
	}

	c.n_chiral = 0
	c.n_gauge = 0
	c.n_goo = 0
	c.has_v3_media = false
	dig := c.chip.drc.digest

	for i in u16(0) ..< c.chip.n_wires {
		ext := &c.exts[i]
		ext.slot = -1
		if ext.medium == .AXON_V2 { continue }
		c.has_v3_media = true
		dig = tw.tw_hash_chain(dig, u64(i), u64(ext.medium), u64(ext.goo_drive_amp))

		switch ext.medium {
		case .AXON_V2:
		case .CHIRAL_FLOQUET:
			if c.n_chiral >= TW3_MAX_CHIRAL_BUS {
				tw3_drc_push(&c.drc3, .ERR_MEDIUM_CAPACITY)
				continue
			}
			h := int(ext.chiral_h)
			w := int(ext.chiral_w)
			sr, sc := int(ext.chiral_src_r), int(ext.chiral_src_c)
			dr, dc := int(ext.chiral_dst_r), int(ext.chiral_dst_c)
			if h < 4 || h > chi.CHI_H || w < 4 || w > chi.CHI_W || sr >= h || sc >= w || dr >= h || dc >= w {
				tw3_drc_push(&c.drc3, .ERR_CHIRAL_DEAD_PORT)
				continue
			}
			if !tw3_chiral_port_parity_ok(sr, sc, h, ext.chiral_dom_id, ext.chiral_is_interior) ||
			   !tw3_chiral_port_parity_ok(dr, dc, h, ext.chiral_dom_id, ext.chiral_is_interior) {
				tw3_drc_push(&c.drc3, .ERR_CHIRAL_PARITY_MISMATCH)
				continue
			}
			slot := c.n_chiral
			c.n_chiral += 1
			ext.slot = i8(slot)
			tw3_chiral_bus_init(&c.chiral_buses[slot], i, ext)

		case .HOLONOMIA_GAUGE:
			if c.n_gauge >= TW3_MAX_GAUGE_BUS {
				tw3_drc_push(&c.drc3, .ERR_MEDIUM_CAPACITY)
				continue
			}
			slot := c.n_gauge
			c.n_gauge += 1
			ext.slot = i8(slot)
			tw3_gauge_bus_init(&c.gauge_buses[slot], i, ext)

		case .GOO_CLAD_LANE:
			if c.n_goo >= TW3_MAX_GOO_BUS {
				tw3_drc_push(&c.drc3, .ERR_MEDIUM_CAPACITY)
				continue
			}
			// Law S2 / GMN B0: STEALTH_FLAT must stay strictly < theta_write = 256!
			if ext.goo_drive == .STEALTH_FLAT && ext.goo_drive_amp >= gmn.GMN_THETA_STEALTH {
				tw3_drc_push(&c.drc3, .ERR_GOO_STEALTH_AMP_UNSAFE)
				continue
			}
			// Law GMN-A001 Negative Result: strict_zero_scar on HYBRID with theta_q <= 55 leaks self-refresh writes!
			if ext.goo_strict_zero_scar && ext.goo_chem == .HYBRID && ext.goo_theta_q < TW3_HYBRID_SAFE_TQ {
				tw3_drc_push(&c.drc3, .ERR_GOO_HYBRID_STEALTH_TRAP)
				continue
			}
			// Law S3: fixed-energy cladded lane requires w == 1 and K_clad <= 2!
			if ext.goo_lane_width != 1 || ext.goo_clad_k > 2 {
				tw3_drc_push(&c.drc3, .ERR_GOO_CLAD_WIDTH_DILUTION)
				continue
			}
			slot := c.n_goo
			c.n_goo += 1
			ext.slot = i8(slot)
			tw3_goo_bus_init(&c.goo_buses[slot], i, ext)

		case .GOO_SELECTIVE_PORE:
			if c.n_goo >= TW3_MAX_GOO_BUS {
				tw3_drc_push(&c.drc3, .ERR_MEDIUM_CAPACITY)
				continue
			}
			// Law SC3-G3: crossing an acquired K=2 membrane requires an active voltage-gated selective pore!
			if !ext.goo_pore_enabled || ext.goo_pore_theta < 32 {
				tw3_drc_push(&c.drc3, .ERR_GOO_MEMBRANE_BLOCKED)
				continue
			}
			slot := c.n_goo
			c.n_goo += 1
			ext.slot = i8(slot)
			tw3_goo_bus_init(&c.goo_buses[slot], i, ext)

		case .GOO_RELAY_TRUNK:
			if c.n_goo >= TW3_MAX_GOO_BUS {
				tw3_drc_push(&c.drc3, .ERR_MEDIUM_CAPACITY)
				continue
			}
			// Law S4: r >= 8, thr >= 8, or cool >= 8 all fall off the 1D relay dead cliff!
			if ext.goo_relay_spacing == 0 || ext.goo_relay_spacing >= 8 || ext.goo_relay_thr == 0 || ext.goo_relay_thr >= 8 || ext.goo_relay_cool >= 8 {
				tw3_drc_push(&c.drc3, .ERR_GOO_RELAY_CLIFF)
				continue
			}
			slot := c.n_goo
			c.n_goo += 1
			ext.slot = i8(slot)
			tw3_goo_bus_init(&c.goo_buses[slot], i, ext)
		}
	}

	c.drc3.digest = dig
	c.drc3.ok = (c.drc3.errors == 0)
	if !c.drc3.ok {
		c.chip.compiled = false
	}
	return c.drc3.ok
}
