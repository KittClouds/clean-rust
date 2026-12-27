package goov3_four_minds_a001

// ============================================================================
// GOOV3-FOUR-MINDS-A001 · Core Types, Deterministic Helpers & Live GOO V3 Bus
//
// Combines the 4 live unmodified donors from the picture:
//   - GW: glasswing-phoenix-a001 (`PHX_WingV3`)
//   - PW: phantomwing-a003       (`pw4_compile_6wire`)
//   - MM: mimesis                (`mim.meet`, `mim.answer`, `mim.face`)
//   - SL: synapse_law/a002       (`synapse_a002` certified bitplane laws)
// INSIDE live unmodified GOO V3 (`tilewires-a003` + `gmn-a001` + `tilewires`)!
//
// Zero floats, zero `do`, zero `/` or `%` in src/*.odin.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import tw  "../../tilewires/src"
import tw2 "../../tilewires-a002/src"
import tw3 "../../tilewires-a003/src"
import gmn "../../gmn-a001/src"

G4_MAGIC :: u32(0x4734_4D33) // "G4M3"
G4_QUEUE_CAP :: 256

// Exact integer permille without `/` or `%` (binary search over [0, 1000]).
g4_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 || num == 0 { return 0 }
	scaled := num * 1000
	if scaled >= den * 1000 { return 1000 }
	lo: u64 = 0
	hi: u64 = 1000
	for lo < hi {
		mid := (lo + hi + 1) >> 1
		if mid * den <= scaled {
			lo = mid
		} else {
			hi = mid - 1
		}
	}
	return u32(lo)
}

g4_fnv_init :: #force_inline proc "contextless" () -> u64 {
	return 0xcbf2_9ce4_8422_2325
}

g4_fnv_u64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01b3
}

g4_abs_i64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

g4_abs_int :: #force_inline proc "contextless" (x: int) -> int {
	return -x if x < 0 else x
}

// Deterministic SplitMix64 PRNG (zero floats, zero division).
G4_Rng :: struct {
	s: u64,
}

g4_rng_seed :: #force_inline proc "contextless" (seed: u64) -> G4_Rng {
	x := seed + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	x = x ~ (x >> 31)
	if x == 0 { x = 1 }
	return G4_Rng{s = x}
}

g4_rng_next :: #force_inline proc "contextless" (r: ^G4_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

// ============================================================================
// Live GOO V3 Endpoint Pair: TX Queue Tile -> Physical Tw3_Chip Wire -> RX Tile
//   Carries real payloads `[2]i64` (payload[0] = voltage/meta, payload[1] = data)
//   physically through GOO_CLAD_LANE, GOO_SELECTIVE_PORE, GOO_RELAY_TRUNK,
//   CHIRAL_FLOQUET, HOLONOMIA_GAUGE, or AXON_V2.
//   If the physical medium drops/blocks a packet, RX genuinely never sees it!
// ============================================================================

G4_Tx_Ep :: struct {
	head:    tw2.Tw2_Ep_Head,
	id:      tw.Node_Id,
	p0:      [G4_QUEUE_CAP]i64,
	p1:      [G4_QUEUE_CAP]i64,
	n_items: int,
	cursor:  int,
	emitted: u32,
}

G4_Rx_Ep :: struct {
	head:     tw2.Tw2_Ep_Head,
	id:       tw.Node_Id,
	p0:       [G4_QUEUE_CAP]i64,
	p1:       [G4_QUEUE_CAP]i64,
	e_rx:     [G4_QUEUE_CAP]u16,
	n_recv:   int,
	total_rx: u32,
}

g4_tx_reset :: proc "contextless" (tx: ^G4_Tx_Ep, id: tw.Node_Id) {
	tx^ = {}
	tx.id = id
	tx.head = tw2.Tw2_Ep_Head{
		magic        = tw2.TW2_EP_MAGIC,
		id           = id,
		accept_ports = tw2.TW2_PORTS_CLASSICAL,
		emit_port    = .SCALAR_PRED,
		epoch        = 1,
	}
}

g4_tx_push :: proc "contextless" (tx: ^G4_Tx_Ep, a, b: i64) -> bool {
	if tx.n_items >= G4_QUEUE_CAP { return false }
	tx.p0[tx.n_items] = a
	tx.p1[tx.n_items] = b
	tx.n_items += 1
	return true
}

g4_rx_reset :: proc "contextless" (rx: ^G4_Rx_Ep, id: tw.Node_Id) {
	rx^ = {}
	rx.id = id
	rx.head = tw2.Tw2_Ep_Head{
		magic        = tw2.TW2_EP_MAGIC,
		id           = id,
		accept_ports = tw2.TW2_PORTS_CLASSICAL,
		emit_port    = .SCALAR_PRED,
		epoch        = 1,
	}
}

@(private)
g4_tx_on_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []tw.Axon_Packet_64) -> int {
	tx := (^G4_Tx_Ep)(user)
	if tx == nil || len(out_buf) == 0 || tx.cursor >= tx.n_items { return 0 }
	idx := tx.cursor
	tx.cursor += 1
	tx.emitted += 1
	p := tw.Axon_Packet_64{
		seq       = u32(tick & 0xFFFF_FFFF),
		epoch     = 1,
		src_id    = tx.id,
		vc        = tw.TW_VC_DATA,
		op        = .DATA,
		belnap    = tw.TW_BELNAP_TRUE,
		wire_kind = .AXON_CRC,
		payload   = {tx.p0[idx], tx.p1[idx]},
	}
	tw.tw_packet_seal(&p)
	out_buf[0] = p
	return 1
}

@(private)
g4_rx_on_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	rx := (^G4_Rx_Ep)(user)
	if rx == nil || pkt == nil { return .REFUSED_INVALID_NODE }
	if rx.n_recv < G4_QUEUE_CAP {
		rx.p0[rx.n_recv] = pkt.payload[0]
		rx.p1[rx.n_recv] = pkt.payload[1]
		rx.e_rx[rx.n_recv] = pkt.ref_count
		rx.n_recv += 1
	}
	rx.total_rx += 1
	return .OK_DELIVERED
}

g4_make_tx_ep :: proc "contextless" (tx: ^G4_Tx_Ep, id: tw.Node_Id, name: string) -> tw.Axon_Endpoint {
	tx.id = id
	tx.head.id = id
	tx.head.magic = tw2.TW2_EP_MAGIC
	tx.head.accept_ports = tw2.TW2_PORTS_CLASSICAL
	tx.head.emit_port = .SCALAR_PRED
	tx.head.epoch = 1
	return tw.Axon_Endpoint{
		user    = tx,
		name    = name,
		flags   = {},
		on_tick = g4_tx_on_tick,
	}
}

g4_make_rx_ep :: proc "contextless" (rx: ^G4_Rx_Ep, id: tw.Node_Id, name: string) -> tw.Axon_Endpoint {
	rx.id = id
	rx.head.id = id
	rx.head.magic = tw2.TW2_EP_MAGIC
	rx.head.accept_ports = tw2.TW2_PORTS_CLASSICAL
	rx.head.emit_port = .SCALAR_PRED
	rx.head.epoch = 1
	return tw.Axon_Endpoint{
		user    = rx,
		name    = name,
		flags   = {},
		on_recv = g4_rx_on_recv,
	}
}

// Relay endpoint (can both receive AND forward packets in multi-hop diamonds!).
G4_Relay_Ep :: struct {
	head:    tw2.Tw2_Ep_Head,
	id:      tw.Node_Id,
	tx_p0:   [G4_QUEUE_CAP]i64,
	tx_p1:   [G4_QUEUE_CAP]i64,
	tx_n:    int,
	tx_cur:  int,
	rx_p0:   [G4_QUEUE_CAP]i64,
	rx_p1:   [G4_QUEUE_CAP]i64,
	rx_n:    int,
	emitted: u32,
	recvd:   u32,
}

g4_relay_reset :: proc "contextless" (ep: ^G4_Relay_Ep, id: tw.Node_Id) {
	ep^ = {}
	ep.id = id
	ep.head = tw2.Tw2_Ep_Head{
		magic        = tw2.TW2_EP_MAGIC,
		id           = id,
		accept_ports = tw2.TW2_PORTS_CLASSICAL,
		emit_port    = .SCALAR_PRED,
		epoch        = 1,
	}
}

g4_relay_push :: proc "contextless" (ep: ^G4_Relay_Ep, a, b: i64) -> bool {
	if ep.tx_n >= G4_QUEUE_CAP { return false }
	ep.tx_p0[ep.tx_n] = a
	ep.tx_p1[ep.tx_n] = b
	ep.tx_n += 1
	return true
}

@(private)
g4_relay_on_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []tw.Axon_Packet_64) -> int {
	ep := (^G4_Relay_Ep)(user)
	if ep == nil || len(out_buf) == 0 || ep.tx_cur >= ep.tx_n { return 0 }
	idx := ep.tx_cur
	ep.tx_cur += 1
	ep.emitted += 1
	p := tw.Axon_Packet_64{
		seq       = u32(tick & 0xFFFF_FFFF),
		epoch     = 1,
		src_id    = ep.id,
		vc        = tw.TW_VC_DATA,
		op        = .DATA,
		belnap    = tw.TW_BELNAP_TRUE,
		wire_kind = .AXON_CRC,
		payload   = {ep.tx_p0[idx], ep.tx_p1[idx]},
	}
	tw.tw_packet_seal(&p)
	out_buf[0] = p
	return 1
}

@(private)
g4_relay_on_recv :: proc "contextless" (user: rawptr, pkt: ^tw.Axon_Packet_64) -> tw.Axon_Status {
	ep := (^G4_Relay_Ep)(user)
	if ep == nil || pkt == nil { return .REFUSED_INVALID_NODE }
	if ep.rx_n < G4_QUEUE_CAP {
		ep.rx_p0[ep.rx_n] = pkt.payload[0]
		ep.rx_p1[ep.rx_n] = pkt.payload[1]
		ep.rx_n += 1
	}
	ep.recvd += 1
	return .OK_DELIVERED
}

g4_make_relay_ep :: proc "contextless" (ep: ^G4_Relay_Ep, id: tw.Node_Id, name: string) -> tw.Axon_Endpoint {
	ep.id = id
	ep.head.id = id
	ep.head.magic = tw2.TW2_EP_MAGIC
	ep.head.accept_ports = tw2.TW2_PORTS_CLASSICAL
	ep.head.emit_port = .SCALAR_PRED
	ep.head.epoch = 1
	return tw.Axon_Endpoint{
		user    = ep,
		name    = name,
		flags   = {},
		on_tick = g4_relay_on_tick,
		on_recv = g4_relay_on_recv,
	}
}

// Helper: ship a batch of (p0, p1) packets across a single live Tw3_Chip physical wire!
G4_Bus_Stats :: struct {
	drc_ok:          bool,
	delivered:       u32,
	blocked_subthr:  u32,
	scars:           u64,
	max_abs_lerr:    i64,
	warm_promotions: u32,
	relay_failovers: u32,
	chiral_crater_d: int,
	gauge_healed:    u32,
	v3_root:         u64,
}

g4_ship_over_tw3 :: proc(
	medium:    tw3.Tw3_Medium_Kind,
	tx:        ^G4_Tx_Ep,
	rx:        ^G4_Rx_Ep,
	pore_thr:  u32 = tw3.TW3_PORE_THETA_DEF,
	inject_fault: bool = false,
) -> (st: G4_Bus_Stats) {
	chip := new(tw3.Tw3_Chip); defer free(chip)
	tw3.tw3_init(chip, "G4_BUS")
	n0, _ := tw3.tw3_add_tile(chip, g4_make_tx_ep(tx, 0, "G4_TX"))
	n1, _ := tw3.tw3_add_tile(chip, g4_make_rx_ep(rx, 1, "G4_RX"))
	wi: u16 = 0
	switch medium {
	case .AXON_V2:
		_ = tw3.tw3_wire(chip, n0, n1, .AXON_CRC, 1, 1)
	case .GOO_CLAD_LANE:
		wi, _ = tw3.tw3_wire_goo_clad(chip, n0, n1, 1, .PHYSIS, .STEALTH_FLAT, gmn.GMN_STEALTH_CAP, true, 2, 1, 2)
	case .GOO_SELECTIVE_PORE:
		wi, _ = tw3.tw3_wire_goo_pore(chip, n0, n1, 1, true, pore_thr)
	case .GOO_RELAY_TRUNK:
		wi, _ = tw3.tw3_wire_goo_trunk(chip, n0, n1, 1, 6, 1, 4)
	case .CHIRAL_FLOQUET:
		wi, _ = tw3.tw3_wire_chiral(chip, n0, n1, 1, 16, 24, 0, 21, 0, 3)
	case .HOLONOMIA_GAUGE:
		wi, _ = tw3.tw3_wire_holonomia(chip, n0, n1, 1, true, true, true)
	}
	st.drc_ok = tw3.tw3_compile(chip)
	if !st.drc_ok { return st }

	if inject_fault {
		switch medium {
		case .GOO_RELAY_TRUNK:
			// Kill two consecutive r=6 relays (12 & 18) to force autonomous r=6->r=3 bypass failover!
			_ = tw3.tw3_ablate_goo_relay(chip, wi, 12)
			_ = tw3.tw3_ablate_goo_relay(chip, wi, 18)
		case .CHIRAL_FLOQUET:
			// Blow a d=15 deep crater (leaving 1-cell chiral bridge at row 15!)
			_ = tw3.tw3_ablate_crater(chip, wi, 0, 15, 10, 14)
		case .HOLONOMIA_GAUGE:
			_ = tw3.tw3_ablate_gauge_forge(chip, wi, false, 10, 12, 73)
		case .AXON_V2, .GOO_CLAD_LANE, .GOO_SELECTIVE_PORE:
		}
	}

	ticks := u32(tx.n_items) + 4
	rc := tw3.tw3_run(chip, ticks)
	st.delivered = rc.base.delivered
	st.blocked_subthr = rc.goo_blocked_subthr
	st.max_abs_lerr = rc.goo_max_lerr
	st.v3_root = rc.v3_root
	for i in 0 ..< chip.n_goo {
		st.scars += chip.goo_buses[i].total_scars
		st.warm_promotions += chip.goo_buses[i].warm_promotions
		st.relay_failovers += chip.goo_buses[i].relay_failovers
	}
	if chip.n_chiral > 0 {
		st.chiral_crater_d = chip.chiral_buses[0].estimated_crater_d
	}
	if chip.n_gauge > 0 {
		st.gauge_healed = chip.gauge_buses[0].forgeries_healed
	}
	return st
}

// ============================================================================
// Combo Report Structures (C01..C15)
// ============================================================================

C01_Gw_Pw_Report :: struct {
	gw_bank_n:       u32,
	gw_true_tt:      u64,
	pw_clean_err:    u32,
	pw_poison_err:   u32,
	goo_delivered:   u32,
	goo_scars:       u64,
	goo_max_lerr:    i64,
	ok:              bool,
}

C02_Gw_Mm_Report :: struct {
	pore_delivered:  u32,
	pore_blocked:    u32,
	mim_sure_wires:  u32,
	mim_mistakes:    u32,
	mim_pokes:       u32,
	mim_face:        u64,
	goo_max_lerr:    i64,
	ok:              bool,
}

C03_Gw_Sl_Report :: struct {
	// Raw majority-triple Glasswing -> SL (direct without Mimesis)
	raw_sl_status:       u8,
	raw_sl_holdout_base: i64,
	raw_sl_holdout_err:  i64,
	// Structured XOR-trained Glasswing -> SL (direct without Mimesis)
	gw_xor_train_acc_pm: u32,
	xor_sl_status:       u8,
	xor_sl_fresh_acc_pm: u32,
	goo_delivered:       u32,
	goo_scars:           u64,
	goo_max_lerr:        i64,
	ok:                  bool,
}

C04_Pw_Mm_Report :: struct {
	bent_true_tt:        u64,
	// Forward: PW (repairs 1-bit poison) -> GOO_RELAY_TRUNK -> MM
	fwd_pw_err:          u32,
	fwd_mim_sure:        bool,
	fwd_mim_mistakes:    u32,
	fwd_mim_pokes:       u32,
	fwd_mim_face:        u64,
	trunk_delivered:     u32,
	trunk_warm_promos:   u32,
	trunk_max_lerr:      i64,
	// Reverse: MM (clones hidden bent) -> GOO_CLAD_LANE -> PW
	rev_mim_sure:        bool,
	rev_mim_face:        u64,
	rev_pw_err:          u32,
	clad_delivered:      u32,
	clad_scars:          u64,
	symmetry_exact:      bool,
	ok:                  bool,
}

C05_Pw_Sl_Report :: struct {
	// (a) PW-repaired 2-wire XOR -> GOO_CLAD -> SL 2-layer XOR fit
	pw_xor_err:          u32,
	sl_xor_status:       u8,
	sl_xor_fresh_acc_pm: u32,
	sl_xor_box_lo:       i64,
	sl_xor_box_hi:       i64,
	// (b) PW-repaired 4-wire bent ((a&b)^(c&d)) -> GOO_CLAD -> SL (honest grammar wall!)
	pw_bent4_err:        u32,
	sl_bent4_status:     u8,
	sl_bent4_fresh_pm:   u32,
	goo_delivered:       u32,
	goo_scars:           u64,
	goo_max_lerr:        i64,
	ok:                  bool,
}

C06_Mm_Sl_Report :: struct {
	// Forward: MM distills XOR + oblique gated law -> GOO_CLAD -> SL
	fwd_mm_xor_sure:     bool,
	fwd_sl_xor_status:   u8,
	fwd_sl_xor_fresh_pm: u32,
	fwd_sl_ob_status:    u8,
	fwd_sl_ob_fresh_pm:  u32,
	compact_before:      u32,
	compact_after:       u32,
	lora_before:         u32,
	lora_after:          u32,
	// Reverse: live certified SL 2-layer XOR wrapped in Mimesis Box -> MM clones SL!
	rev_mm_sure:         bool,
	rev_mm_mistakes:     u32,
	rev_mm_pokes:        u32,
	rev_mm_face:         u64,
	roundtrip_exact:     bool,
	goo_max_lerr:        i64,
	ok:                  bool,
}

C07_Gw_Pw_Mm_Report :: struct {
	// Top triangle: (GW + PW) -> GOO_CLAD x2 -> MM with vs without PW mask borrowing!
	pokes_no_borrow:     u32,
	pokes_with_borrow:   u32,
	wires_borrowed:      u32,
	sure_wires:          u32,
	mistakes:            u32,
	goo_delivered:       u32,
	goo_scars:           u64,
	goo_max_lerr:        i64,
	ok:                  bool,
}

C08_Gw_Mm_Sl_Report :: struct {
	// No PW: GW (12.5% noisy stream!) -> GOO_PORE -> MM -> GOO_CLAD -> SL
	gw_noisy_acc_pm:     u32,
	pore_blocked:        u32,
	mm_sure:             bool,
	mm_mistakes:         u32,
	sl_status:           u8,
	sl_fresh_acc_pm:     u32,
	goo_max_lerr:        i64,
	ok:                  bool,
}

C09_Pw_Mm_Sl_Report :: struct {
	// No GW: Poisoned XOR -> WITH PW vs WITHOUT PW -> MM -> SL
	with_pw_err:         u32,
	with_pw_sl_status:   u8,
	with_pw_sl_fresh_pm: u32,
	no_pw_mm_mistakes:   u32,
	no_pw_sl_status:     u8,
	no_pw_sl_fresh_pm:   u32,
	goo_max_lerr:        i64,
	ok:                  bool,
}

C10_Gw_Pw_Sl_Moe_Report :: struct {
	// No MM: (GW + PW) -> GOO_CLAD x2 -> SL Certified Top-2 Law-MoE Router (8 experts)
	queries:             u32,
	exact_matches:       u32,
	planes_used:         u64,
	planes_total:        u64,
	plane_saved_pm:      u32,
	interval_audit_ok:   bool,
	goo_max_lerr:        i64,
	ok:                  bool,
}

C11_Diamond_Report :: struct {
	// Canonical 4-tile picture LIVE on one Tw3_Chip with 4 GOO V3 physical wires!
	drc_ok:              bool,
	chip_delivered:      u32,
	pore_blocked:        u32,
	clad_scars:          u64,
	trunk_carves:        u64,
	goo_max_lerr:        i64,
	gw_acc_pm:           u32,
	pw_repaired_err:     u32,
	mm_sure:             bool,
	mm_borrowed:         u32,
	mm_face:             u64,
	sl_xor_status:       u8,
	sl_xor_fresh_pm:     u32,
	sl_ob_status:        u8,
	sl_ob_fresh_pm:      u32,
	sl_compact_before:   u32,
	sl_compact_after:    u32,
	sl_feistel_ok:       bool,
	feedback_verified:   bool,
	v3_root:             u64,
	ok:                  bool,
}

C12_Order_Reversal_Report :: struct {
	// Law #1 Non-Commutative Pipeline: Canonical (GW+PW)->MM->SL vs Reversed SL->MM->PW->GW on poisoned+noisy stream!
	canon_sl_status:     u8,
	canon_fresh_pm:      u32,
	rev_sl_status:       u8,
	rev_fresh_pm:        u32,
	rev_delta_pm:        i32,
	non_commutative:     bool,
	ok:                  bool,
}

C13_Ouroboros_Report :: struct {
	// Closed loop: Virgin GW student trained on raw 25%-noisy world vs SL-crystallized GOO_RELAY_TRUNK feedback!
	teacher_acc_pm:      u32,
	teacher_sl_status:   u8,
	cert_tt:             u64,
	raw_student_acc_pm:  u32,
	sl_student_acc_pm:   u32,
	gain_pm:             i32,
	trunk_delivered:     u32,
	trunk_warm_promos:   u32,
	goo_max_lerr:        i64,
	ok:                  bool,
}

C14_Media_Fault_Report :: struct {
	axon_v2_delivered:   u32,
	clad_delivered:      u32,
	clad_scars:          u64,
	pore_delivered:      u32,
	pore_blocked:        u32,
	trunk_fault_deliv:   u32,
	trunk_failovers:     u32,
	chiral_fault_deliv:  u32,
	chiral_crater_d:     int,
	gauge_fault_deliv:   u32,
	gauge_healed:        u32,
	feistel_repair_ok:   bool,
	feistel_repaired_id: u32, // (block<<8)|coord
	max_abs_lerr:        i64,
	ok:                  bool,
}

C15_Walls_Report :: struct {
	// 6 honest boundaries & discovered GOO V3 seams!
	wall1_noise_mm_sure:      bool,
	wall1_noise_sl_status:    u8,   // expect ST_REFUSED_PURE_NOISE (7)
	wall2_mealy_mm_sure:      bool,
	wall2_mealy_mm_kind:      u8,   // expect MACHINE (2)
	wall2_mealy_sl_status:    u8,   // stateless SL fails/refuses stateful Mealy!
	wall2_mealy_sl_fresh_pm:  u32,
	wall3_bent4_pw_err:       u32,  // PW cracks 4-wire bent = 0 err
	wall3_bent4_mm_sure:      bool, // MM cracks 4-wire bent = SURE
	wall3_bent4_sl_status:    u8,   // SL 2-layer XOR hits structural grammar wall!
	wall3_bent4_sl_fresh_pm:  u32,
	wall4_drc_rejected_cnt:   u32,  // expect 3/3 illegal GOO V3 configs rejected!
	wall5_stealth_evap_pkts:  u32,  // discovered GOO_CLAD_LANE stealth evaporation horizon (~18 of 64)!
	wall6_pore_window_deliv:  u32,  // discovered GOO_SELECTIVE_PORE RFC-1982 seq-gap window cap (<64 of 80)!
	ok:                       bool,
}

G4_Full_Report :: struct {
	magic:        u32,
	c01:          C01_Gw_Pw_Report,
	c02:          C02_Gw_Mm_Report,
	c03:          C03_Gw_Sl_Report,
	c04:          C04_Pw_Mm_Report,
	c05:          C05_Pw_Sl_Report,
	c06:          C06_Mm_Sl_Report,
	c07:          C07_Gw_Pw_Mm_Report,
	c08:          C08_Gw_Mm_Sl_Report,
	c09:          C09_Pw_Mm_Sl_Report,
	c10:          C10_Gw_Pw_Sl_Moe_Report,
	c11:          C11_Diamond_Report,
	c12:          C12_Order_Reversal_Report,
	c13:          C13_Ouroboros_Report,
	c14:          C14_Media_Fault_Report,
	c15:          C15_Walls_Report,
	combos_ok:    u32,
	max_abs_lerr: i64,
	origin_root:  u64,
	all_ok:       bool,
}
