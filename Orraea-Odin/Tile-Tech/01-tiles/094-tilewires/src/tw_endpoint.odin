package tilewires

// ============================================================================
// TILEWIRES-A001 · Phase 3: Universal `Axon_Endpoint` Port Contract
//   + 8 Ready-Made Reference Adapters for Live Frozen Tile-Tech Organs!
//
// Any tile plugs into TileWires by exposing one tiny `Axon_Endpoint`.
// Exact quantum/cyclotomic/qubit tiles carry `.QUANT` ("quant").
// Quantum->classical boundary converters carry `.QUANT_BRIDGE`.
// Classical quantum-inspired tiles (e.g., QST) DO NOT carry `.QUANT`!
// ============================================================================

import cap "../../cap-frozen/src"
import wv  "../../walshveil/src"
import hl  "../../holo/src"
import q3  "../../qst-v3/src"
import ht  "../../holotsugi/src"
import pal "../../palindromia/src"
import phy "../../physis/src"

Tile_Flag :: enum u8 {
	QUANT        = 0, // Exact quantum / cyclotomic / qubit tile ("quant")
	QUANT_BRIDGE = 1, // Authorized measurement / decoherence boundary converter
	REVERSIBLE   = 2, // Supports time-rewind (Palindromia / Tubulina-v2 / Janus)
	SELF_MENDING = 3, // Supports autonomous spatial repair (Holotsugi / Kintsugi-Fano)
	PLASTIC      = 4, // Supports live graft / detach / quiesce
}

Tile_Flags :: bit_set[Tile_Flag; u32]

Axon_Endpoint :: struct {
	user:    rawptr,
	name:    string,
	flags:   Tile_Flags,
	on_recv: proc "contextless" (user: rawptr, pkt: ^Axon_Packet_64) -> Axon_Status,
	on_tick: proc "contextless" (user: rawptr, tick: u64, out_buf: []Axon_Packet_64) -> int,
	on_ctl:  proc "contextless" (user: rawptr, op: Axon_Op, epoch: u32) -> bool,
}

// ---- Minimal Live Wrapper Structs (zero heap, fixed size) ----
Tw_Adapter_State :: struct {
	id:          u16,
	recv_count:  u32,
	emit_count:  u32,
	last_val:    i64,
	sum_val:     i64,
	epoch:       u32,
	quiesced:    bool,
	// Optional live tile payloads
	cap_m:       cap.Cap_Model,
	wv_buf:      [16]i64,
	holo_acc:    [hl.HOLO_DIM]i32,
	q3_tr:       q3.Tracker,
	q3_ch:       q3.Chain,
	ht_eight:    ht.Eight,
	pal_planes:  pal.Planes,
	tub:         Tubulina_Core,
	phy_octant:  int,
}

@(private)
tw_adp_ctl :: proc "contextless" (user: rawptr, op: Axon_Op, epoch: u32) -> bool {
	s := (^Tw_Adapter_State)(user)
	if s == nil { return false }
	switch op {
	case .QUIESCE: s.quiesced = true
	case .WAKE:    s.quiesced = false
	case .FENCE:   if epoch > s.epoch { s.epoch = epoch }
	case .GRAFT, .DETACH, .DATA, .CREDIT, .ACK, .RETRACT:
	}
	return true
}

@(private)
tw_adp_emit :: #force_inline proc "contextless" (s: ^Tw_Adapter_State, tick: u64, out_buf: []Axon_Packet_64, val: i64, wk: Wire_Kind, belnap: u8 = TW_BELNAP_TRUE) -> int {
	if s.quiesced || len(out_buf) == 0 { return 0 }
	p := Axon_Packet_64{
		seq = u32(tick & 0xFFFF_FFFF), epoch = max(s.epoch, 1),
		src_id = s.id, dst_id = 0, vc = TW_VC_DATA, op = .DATA,
		belnap = belnap, wire_kind = wk, payload = {val, i64(s.id)},
	}
	tw_packet_seal(&p)
	out_buf[0] = p
	s.emit_count += 1
	return 1
}

// 1. CAP (cap-frozen 080)
@(private)
tw_cap_recv :: proc "contextless" (user: rawptr, pkt: ^Axon_Packet_64) -> Axon_Status {
	s := (^Tw_Adapter_State)(user)
	s.recv_count += 1; s.last_val = pkt.payload[0]; s.sum_val += pkt.payload[0]
	a := int(s.recv_count & 15); b := int((s.recv_count >> 4) & 15)
	cap.cap_observe_online(&s.cap_m, a, b, i32(pkt.payload[0]), true)
	return .OK_DELIVERED
}
@(private)
tw_cap_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []Axon_Packet_64) -> int {
	s := (^Tw_Adapter_State)(user)
	return tw_adp_emit(s, tick, out_buf, s.last_val, .AXON_CRC)
}
tw_ep_cap :: proc "contextless" (s: ^Tw_Adapter_State, id: u16) -> Axon_Endpoint {
	s.id = id; s.epoch = 1
	return Axon_Endpoint{user = s, name = "CAP", flags = {.PLASTIC}, on_recv = tw_cap_recv, on_tick = tw_cap_tick, on_ctl = tw_adp_ctl}
}

// 2. WALSH (walshveil 067)
@(private)
tw_wv_recv :: proc "contextless" (user: rawptr, pkt: ^Axon_Packet_64) -> Axon_Status {
	s := (^Tw_Adapter_State)(user)
	s.recv_count += 1; s.last_val = pkt.payload[0]; s.sum_val += pkt.payload[0]
	s.wv_buf[s.recv_count & 15] = pkt.payload[0]
	if (s.recv_count & 7) == 0 { wv.fwht_column(s.wv_buf[:]) }
	return .OK_DELIVERED
}
@(private)
tw_wv_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []Axon_Packet_64) -> int {
	s := (^Tw_Adapter_State)(user)
	return tw_adp_emit(s, tick, out_buf, s.wv_buf[tick & 15], .AXON_CRC)
}
tw_ep_walsh :: proc "contextless" (s: ^Tw_Adapter_State, id: u16) -> Axon_Endpoint {
	s.id = id; s.epoch = 1
	return Axon_Endpoint{user = s, name = "WALSH", flags = {.REVERSIBLE}, on_recv = tw_wv_recv, on_tick = tw_wv_tick, on_ctl = tw_adp_ctl}
}

// 3. HOLO (holo 019)
@(private)
tw_holo_recv :: proc "contextless" (user: rawptr, pkt: ^Axon_Packet_64) -> Axon_Status {
	s := (^Tw_Adapter_State)(user)
	s.recv_count += 1; s.last_val = pkt.payload[0]; s.sum_val += pkt.payload[0]
	hl.holo_decay_vdc_i32(s.holo_acc[:], s.recv_count, 6)
	return .OK_DELIVERED
}
@(private)
tw_holo_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []Axon_Packet_64) -> int {
	s := (^Tw_Adapter_State)(user)
	return tw_adp_emit(s, tick, out_buf, s.last_val, .AXON_3VC)
}
tw_ep_holo :: proc "contextless" (s: ^Tw_Adapter_State, id: u16) -> Axon_Endpoint {
	s.id = id; s.epoch = 1
	return Axon_Endpoint{user = s, name = "HOLO", flags = {.PLASTIC}, on_recv = tw_holo_recv, on_tick = tw_holo_tick, on_ctl = tw_adp_ctl}
}

// 4. QST (qst-v3 075 — CLASSICAL quantum-inspired, intentionally NO .QUANT flag!)
@(private)
tw_qst_recv :: proc "contextless" (user: rawptr, pkt: ^Axon_Packet_64) -> Axon_Status {
	s := (^Tw_Adapter_State)(user)
	s.recv_count += 1; s.last_val = pkt.payload[0]; s.sum_val += pkt.payload[0]
	_ = q3.step(&s.q3_tr, &s.q3_ch, u64(pkt.payload[0] & 15))
	return .OK_DELIVERED
}
@(private)
tw_qst_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []Axon_Packet_64) -> int {
	s := (^Tw_Adapter_State)(user)
	return tw_adp_emit(s, tick, out_buf, s.last_val, .AXON_CRC)
}
tw_ep_qst :: proc "contextless" (s: ^Tw_Adapter_State, id: u16) -> Axon_Endpoint {
	s.id = id; s.epoch = 1; s.q3_tr = q3.Tracker{mode = .ONE_HOT}
	return Axon_Endpoint{user = s, name = "QST", flags = {.PLASTIC}, on_recv = tw_qst_recv, on_tick = tw_qst_tick, on_ctl = tw_adp_ctl}
}

// 5. HOLOTSUGI (self-mending 64 B Eight sheet)
@(private)
tw_ht_recv :: proc "contextless" (user: rawptr, pkt: ^Axon_Packet_64) -> Axon_Status {
	s := (^Tw_Adapter_State)(user)
	s.recv_count += 1; s.last_val = pkt.payload[0]; s.sum_val += pkt.payload[0]
	idx := s.recv_count & 7
	s.ht_eight[idx] = ht.sow(u8(pkt.payload[0] & 0xFF))
	return .OK_DELIVERED
}
@(private)
tw_ht_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []Axon_Packet_64) -> int {
	s := (^Tw_Adapter_State)(user)
	v, ok := ht.read(s.ht_eight[tick & 7])
	return tw_adp_emit(s, tick, out_buf, i64(v) if ok else 0, .AXON_CRC)
}
tw_ep_holotsugi :: proc "contextless" (s: ^Tw_Adapter_State, id: u16) -> Axon_Endpoint {
	s.id = id; s.epoch = 1
	return Axon_Endpoint{user = s, name = "HOLOTSUGI", flags = {.SELF_MENDING, .QUANT_BRIDGE}, on_recv = tw_ht_recv, on_tick = tw_ht_tick, on_ctl = tw_adp_ctl}
}

// 6. PALINDROMIA (060 — exact reversible 256-bit cellular world)
@(private)
tw_pal_recv :: proc "contextless" (user: rawptr, pkt: ^Axon_Packet_64) -> Axon_Status {
	s := (^Tw_Adapter_State)(user)
	s.recv_count += 1; s.last_val = pkt.payload[0]; s.sum_val += pkt.payload[0]
	s.pal_planes[s.recv_count & 3] ~= u64(pkt.payload[0])
	s.pal_planes = pal.evolve_planes(.BBM, s.pal_planes, u64(s.recv_count), 1)
	return .OK_DELIVERED
}
@(private)
tw_pal_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []Axon_Packet_64) -> int {
	s := (^Tw_Adapter_State)(user)
	return tw_adp_emit(s, tick, out_buf, i64(s.pal_planes[0] & 0x7FFF), .AXON_CRC)
}
tw_ep_palindromia :: proc "contextless" (s: ^Tw_Adapter_State, id: u16) -> Axon_Endpoint {
	s.id = id; s.epoch = 1
	return Axon_Endpoint{user = s, name = "PALINDROMIA", flags = {.REVERSIBLE}, on_recv = tw_pal_recv, on_tick = tw_pal_tick, on_ctl = tw_adp_ctl}
}

// 7. TUBULINA-V2 (EXACT quantum-walk waveguide + measurement bridge + reversible log!)
@(private)
tw_tub_recv :: proc "contextless" (user: rawptr, pkt: ^Axon_Packet_64) -> Axon_Status {
	s := (^Tw_Adapter_State)(user)
	s.recv_count += 1; s.last_val = pkt.payload[0]; s.sum_val += pkt.payload[0]
	return .OK_DELIVERED
}
@(private)
tw_tub_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []Axon_Packet_64) -> int {
	s := (^Tw_Adapter_State)(user)
	n_ctl, _ := tw_tub_step(&s.tub, {credit = 1}, 0, out_buf)
	if n_ctl > 0 { return n_ctl }
	return tw_adp_emit(s, tick, out_buf, i64(s.tub.tip.tip_len), .TUBULINA_REWIND)
}
tw_ep_tubulina :: proc "contextless" (s: ^Tw_Adapter_State, id: u16) -> Axon_Endpoint {
	s.id = id; s.epoch = 1
	tw_tub_init(&s.tub, id, 0)
	return Axon_Endpoint{user = s, name = "TUBULINA-V2", flags = {.QUANT, .QUANT_BRIDGE, .REVERSIBLE, .PLASTIC}, on_recv = tw_tub_recv, on_tick = tw_tub_tick, on_ctl = tw_adp_ctl}
}

// 8. PHYSIS (071 — EXACT Z[zeta_8, 1/sqrt(2)] quantum interferometry tile, "quant"!)
@(private)
tw_phy_recv :: proc "contextless" (user: rawptr, pkt: ^Axon_Packet_64) -> Axon_Status {
	s := (^Tw_Adapter_State)(user)
	s.recv_count += 1; s.phy_octant = int(pkt.payload[0] & 7); s.last_val = pkt.payload[0]; s.sum_val += pkt.payload[0]
	return .OK_DELIVERED
}
@(private)
tw_phy_tick :: proc "contextless" (user: rawptr, tick: u64, out_buf: []Axon_Packet_64) -> int {
	s := (^Tw_Adapter_State)(user)
	p0_u, _, _, _, _ := phy.mz_run_octant(false, int(tick & 7))
	return tw_adp_emit(s, tick, out_buf, p0_u, .QUANT_PHASE)
}
tw_ep_physis :: proc "contextless" (s: ^Tw_Adapter_State, id: u16) -> Axon_Endpoint {
	s.id = id; s.epoch = 1
	return Axon_Endpoint{user = s, name = "PHYSIS", flags = {.QUANT, .REVERSIBLE}, on_recv = tw_phy_recv, on_tick = tw_phy_tick, on_ctl = tw_adp_ctl}
}
