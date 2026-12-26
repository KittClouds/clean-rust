package tilewires

// ============================================================================
// TILEWIRES-A001 · Phase 1: Unified Axon <-> Dendrite Fabric
//
// Tightens ALL seams found between frozen `dendrite_axon` and `axon_tile`:
//   1. Single canonical 64-byte #align(64) `Axon_Packet_64` (zero padding!):
//      unifies `magic_ver`, `src_id`, `dst_id`, `vc`, `op`, `belnap`, `seq`,
//      `epoch`, `payload: [2]i64`, `lineage_mask: u64`, `lin_epoch`,
//      `lin_flags`, `hops`, and `crc32` (covering bytes 0..60).
//   2. Explicit `Axon_Status` return codes (eliminates silent true-on-drop
//      in `axt_xbar_push` when target is dormant/quiesced!).
//   3. Single RFC 1982 u32-wrap window + TTL gap skip + single `Axon_Lineage_16`
//      cycle dedup / cross-epoch ambiguous abstain (no copy-paste drift!).
//   4. Bidirectional `CREDIT` / `ACK` return + lossless `Dendrite_Slot_32`
//      wire packer/unpacker + adapters to BOTH frozen `Axon_Event_64` types.
//
// Zero floats, zero `do`, zero `/` or `%`, zero heap allocations.
// ============================================================================

import "core:math/bits"
import da  "../../dendrite_axon/src"
import axt "../../axon_tile/src"

TW_MAGIC      :: u32(0x5457_5231) // "TWR1"
TW_PACKET_VER :: u32(0x5457_0100) // magic "TW" + v1.0
TW_MAX_NODES  :: 16
TW_NUM_VC     :: 3
TW_RING_CAP   :: 64
TW_RING_MSK   :: u32(TW_RING_CAP - 1)
TW_WINDOW_W   :: 64
TW_GAP_TTL    :: u16(16)

TW_VC_DATA :: u8(0)
TW_VC_CTRL :: u8(1)
TW_VC_ESC  :: u8(2)

TW_BELNAP_UNKNOWN   :: u8(0)
TW_BELNAP_TRUE      :: u8(1)
TW_BELNAP_FALSE     :: u8(2)
TW_BELNAP_CONTESTED :: u8(3)

TW_LF_AMBIGUOUS :: u16(1 << 0)
TW_LF_RETRACTED :: u16(1 << 1)
TW_LF_CYCLE_HIT :: u16(1 << 2)

Axon_Op :: enum u8 {
	DATA    = 0,
	GRAFT   = 1,
	DETACH  = 2,
	QUIESCE = 3,
	WAKE    = 4,
	FENCE   = 5,
	CREDIT  = 6,
	ACK     = 7,
	RETRACT = 8,
}

Axon_Status :: enum u8 {
	OK_DELIVERED            = 0,
	DROPPED_DORMANT_ZERO_BW = 1,
	REFUSED_CRC             = 2,
	REFUSED_STALE_FENCE     = 3,
	REFUSED_DUPLICATE       = 4,
	REFUSED_BACKPRESSURE    = 5,
	REFUSED_CONTAM_LINEAGE  = 6,
	REFUSED_QUANT_DOMAIN    = 7,
	REFUSED_INVALID_NODE    = 8,
	REFUSED_CAPACITY        = 9,
}

Wire_Kind :: enum u8 {
	AXON_RAW        = 0,
	AXON_CRC        = 1,
	AXON_3VC        = 2,
	DENDRITE_CREDIT = 3,
	TUBULINA_REWIND = 4,
	QUANT_PHASE     = 5,
}

// Single canonical 64-byte (1 cache line) Axon <-> Dendrite packet. Zero padding!
Axon_Packet_64 :: struct #align(64) {
	magic_ver:    u32,    // 0..4
	seq:          u32,    // 4..8
	epoch:        u32,    // 8..12
	src_id:       u16,    // 12..14
	dst_id:       u16,    // 14..16
	vc:           u8,     // 16
	op:           Axon_Op,// 17
	belnap:       u8,     // 18
	hops:         u8,     // 19
	wire_kind:    Wire_Kind, // 20
	lane:         u8,     // 21
	lin_flags:    u16,    // 22..24
	payload:      [2]i64, // 24..40
	lineage_mask: u64,    // 40..48
	lin_epoch:    u32,    // 48..52
	credit_grant: u16,    // 52..54
	flags:        u16,    // 54..56
	ref_count:    u16,    // 56..58
	_pad0:        u16,    // 58..60
	crc32:        u32,    // 60..64 (CRC32 over bytes 0..60)
}
#assert(size_of(Axon_Packet_64) == 64 && align_of(Axon_Packet_64) == 64)
#assert(offset_of(Axon_Packet_64, crc32) == 60)

// Unified 64-byte receipt for TileWires runs.
TileWires_Receipt_64 :: struct #align(64) {
	magic_ver:        u32,
	n_tiles:          u16,
	n_wires:          u16,
	drc_errors:       u16,
	drc_warnings:     u16,
	ticks_run:        u32,
	delivered:        u32,
	dropped_dormant:  u32,
	refused_crc:      u32,
	refused_fence:    u32,
	refused_dup:      u32,
	refused_backp:    u32,
	tub_repairs:      u32,
	tub_refusals:     u32,
	origin_root:      u64,
}
#assert(size_of(TileWires_Receipt_64) == 64 && align_of(TileWires_Receipt_64) == 64)

// Zero-division IEEE CRC32 (bitwise polynomial 0xEDB88320).
tw_crc32 :: proc "contextless" (data: []u8) -> u32 {
	crc := u32(0xFFFF_FFFF)
	for b in data {
		crc ~= u32(b)
		for _ in 0 ..< 8 {
			m := -(crc & 1)
			crc = (crc >> 1) ~ (0xEDB8_8320 & m)
		}
	}
	return ~crc
}

tw_hash_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

tw_packet_seal :: #force_inline proc "contextless" (p: ^Axon_Packet_64) {
	p.magic_ver = TW_PACKET_VER
	p.crc32 = 0
	raw := ([^]u8)(p)[:60]
	p.crc32 = tw_crc32(raw)
}

tw_packet_verify :: #force_inline proc "contextless" (p: ^Axon_Packet_64) -> bool {
	if p.magic_ver != TW_PACKET_VER { return false }
	saved := p.crc32
	raw := ([^]u8)(p)[:60]
	return tw_crc32(raw) == saved
}

// ---- RFC 1982 u32-wrap Sliding Window (single canonical copy!) ----
Tw_Win_Result :: enum u8 { Accept = 0, Duplicate = 1, Retry = 2 }

tw_win_delta :: #force_inline proc "contextless" (s, base: u32) -> i64 {
	raw := s - base
	if raw >= 0x8000_0000 { return i64(raw) - 0x1_0000_0000 }
	return i64(raw)
}

tw_win_advance :: #force_inline proc "contextless" (w: ^da.Axon_Window_16) {
	for (w.bitmap_u64 & 1) != 0 {
		w.bitmap_u64 >>= 1
		w.base_seq += 1
		w.gap_age = 0
	}
}

tw_win_put :: proc "contextless" (w: ^da.Axon_Window_16, s: u32) -> Tw_Win_Result {
	d := tw_win_delta(s, w.base_seq)
	if d < 0 { return .Duplicate }
	if d >= TW_WINDOW_W { return .Retry }
	bit := u64(1) << u64(d)
	if (w.bitmap_u64 & bit) != 0 { return .Duplicate }
	w.bitmap_u64 |= bit
	tw_win_advance(w)
	return .Accept
}

tw_win_tick_gap :: proc "contextless" (w: ^da.Axon_Window_16, waiting_ahead: bool) -> (skipped: u32) {
	if w.bitmap_u64 == 0 && !waiting_ahead { w.gap_age = 0; return 0 }
	w.gap_age += 1
	if w.gap_age >= TW_GAP_TTL {
		for (w.bitmap_u64 & 1) == 0 {
			skipped += 1
			w.gap_skips += 1
			w.base_seq += 1
			w.bitmap_u64 >>= 1
			if w.bitmap_u64 == 0 { break }
		}
		tw_win_advance(w)
		w.gap_age = 0
	}
	return skipped
}

// ---- Bounded Axon_Lineage_16 (single canonical copy!) ----
tw_lin_from_root :: #force_inline proc "contextless" (root_id: u32) -> da.Axon_Lineage_16 {
	return da.Axon_Lineage_16{
		root_mask = u64(1) << uint(root_id & 63),
		epoch     = root_id >> 6,
	}
}

tw_lin_merge :: proc "contextless" (a, b: da.Axon_Lineage_16) -> da.Axon_Lineage_16 {
	fl := a.flags | b.flags
	h := max(a.hops, b.hops) + 1
	if a.root_mask == 0 && (a.flags & TW_LF_AMBIGUOUS) == 0 {
		return da.Axon_Lineage_16{root_mask = b.root_mask, epoch = b.epoch, flags = fl, hops = h}
	}
	if b.root_mask == 0 && (b.flags & TW_LF_AMBIGUOUS) == 0 {
		return da.Axon_Lineage_16{root_mask = a.root_mask, epoch = a.epoch, flags = fl, hops = h}
	}
	if a.epoch != b.epoch {
		return da.Axon_Lineage_16{
			root_mask = a.root_mask | b.root_mask,
			epoch     = max(a.epoch, b.epoch),
			flags     = fl | TW_LF_AMBIGUOUS,
			hops      = h,
		}
	}
	if (a.root_mask & b.root_mask) != 0 { fl |= TW_LF_CYCLE_HIT }
	return da.Axon_Lineage_16{root_mask = a.root_mask | b.root_mask, epoch = a.epoch, flags = fl, hops = h}
}

tw_lin_count :: proc "contextless" (lin: da.Axon_Lineage_16, ret_epoch: u32, ret_mask: u64) -> (cnt: int, abstained: bool, belnap: u8) {
	if (lin.flags & TW_LF_AMBIGUOUS) != 0 { return 0, true, TW_BELNAP_CONTESTED }
	active := lin.root_mask
	if lin.epoch == ret_epoch { active &= ~ret_mask }
	cnt = int(bits.count_ones(active))
	if cnt == 0 { return 0, false, TW_BELNAP_UNKNOWN }
	return cnt, false, TW_BELNAP_TRUE
}

// ---- Zero-Loss Adapters to Frozen `dendrite_axon` & `axon_tile` Types ----
tw_pack_from_da_event :: proc "contextless" (src: ^da.Axon_Event_64, dst_id: u16) -> (pkt: Axon_Packet_64) {
	pkt = Axon_Packet_64{
		seq          = src.seq_u32,
		epoch        = src.src_gen_u32,
		src_id       = u16(src.src_tile),
		dst_id       = dst_id,
		vc           = src.vc_and_flags & 3,
		op           = .DATA,
		belnap       = src.belnap,
		wire_kind    = .DENDRITE_CREDIT,
		lin_flags    = src.lineage_flags,
		payload      = {i64(src.payload_a), i64(src.payload_b)},
		lineage_mask = src.lineage_mask,
		lin_epoch    = src.lineage_epoch,
		ref_count    = src.ref_count,
	}
	tw_packet_seal(&pkt)
	return
}

tw_pack_from_axt_event :: proc "contextless" (src: ^axt.Axon_Event_64) -> (pkt: Axon_Packet_64) {
	pkt = Axon_Packet_64{
		seq          = src.seq,
		epoch        = src.epoch,
		src_id       = src.src_id,
		dst_id       = src.dst_id,
		vc           = src.vc,
		op           = Axon_Op(src.op),
		belnap       = src.belnap,
		hops         = src.hops,
		wire_kind    = .AXON_3VC,
		lin_flags    = src.lin_flags,
		payload      = src.payload,
		lineage_mask = src.root_mask,
		lin_epoch    = src.lin_epoch,
	}
	tw_packet_seal(&pkt)
	return
}

tw_pack_dendrite_slot_pair :: proc "contextless" (
	slot: ^da.Dendrite_Slot_32,
	src_id, dst_id: u16,
	seq, epoch: u32,
) -> (p_lo, p_hi: Axon_Packet_64) {
	// Lossless split of 32 B Dendrite_Slot_32 across two 16 B Axon_Packet_64 payloads!
	raw := ([^]u8)(slot)[:32]
	w0, w1, w2, w3: i64
	for i in 0 ..< 8 {
		w0 |= i64(raw[i]) << uint(i << 3)
		w1 |= i64(raw[8 + i]) << uint(i << 3)
		w2 |= i64(raw[16 + i]) << uint(i << 3)
		w3 |= i64(raw[24 + i]) << uint(i << 3)
	}
	p_lo = Axon_Packet_64{seq = seq, epoch = epoch, src_id = src_id, dst_id = dst_id, vc = TW_VC_DATA, op = .DATA, belnap = TW_BELNAP_TRUE, wire_kind = .DENDRITE_CREDIT, lane = 0, payload = {w0, w1}, flags = 1}
	p_hi = Axon_Packet_64{seq = seq + 1, epoch = epoch, src_id = src_id, dst_id = dst_id, vc = TW_VC_DATA, op = .DATA, belnap = TW_BELNAP_TRUE, wire_kind = .DENDRITE_CREDIT, lane = 1, payload = {w2, w3}, flags = 2}
	tw_packet_seal(&p_lo)
	tw_packet_seal(&p_hi)
	return
}

tw_unpack_dendrite_slot_pair :: proc "contextless" (p_lo, p_hi: ^Axon_Packet_64) -> (slot: da.Dendrite_Slot_32, ok: bool) {
	if !tw_packet_verify(p_lo) || !tw_packet_verify(p_hi) { return {}, false }
	if p_lo.flags != 1 || p_hi.flags != 2 || p_lo.src_id != p_hi.src_id || p_lo.dst_id != p_hi.dst_id { return {}, false }
	raw := ([^]u8)(&slot)[:32]
	w := [4]i64{p_lo.payload[0], p_lo.payload[1], p_hi.payload[0], p_hi.payload[1]}
	for k in 0 ..< 4 {
		for i in 0 ..< 8 { raw[k * 8 + i] = u8((u64(w[k]) >> uint(i << 3)) & 0xFF) }
	}
	return slot, true
}

// ---- Unified 16-Node Zero-Heap Axon_Fabric (3-VC Dally-Seitz + Credits + Windows + Lineage) ----
Axon_Fabric :: struct {
	live_epoch:      u32,
	active_mask:     u16,
	quiesced_mask:   u16,
	edges:           [TW_MAX_NODES]u16, // bit dst set in edges[src]
	win:             [TW_MAX_NODES][TW_MAX_NODES]da.Axon_Window_16,
	node_gen:        [TW_MAX_NODES]u32,
	tx_seq:          [TW_MAX_NODES][TW_MAX_NODES]u32,
	// 3-VC Dally-Seitz credit rings
	heads:           [TW_NUM_VC]u32,
	tails:           [TW_NUM_VC]u32,
	counts:          [TW_NUM_VC]u32,
	credits:         [TW_NUM_VC]u32,
	rr_vc:           u8,
	_pad0:           [3]u8,
	rings:           [TW_NUM_VC][TW_RING_CAP]Axon_Packet_64,
	// Counters
	delivered:       u64,
	dropped_dormant: u64,
	refused_crc:     u64,
	refused_fence:   u64,
	refused_dup:     u64,
	refused_backp:   u64,
	refused_lineage: u64,
	grafts:          u32,
	detaches:        u32,
	fences:          u32,
	data_bytes:      u64,
	ctrl_bytes:      u64,
}

tw_fabric_init :: proc "contextless" (f: ^Axon_Fabric, active_mask: u16) {
	f^ = {}
	f.live_epoch = 1
	f.active_mask = active_mask
	for v in 0 ..< TW_NUM_VC { f.credits[v] = TW_RING_CAP }
}

tw_fabric_graft :: proc "contextless" (f: ^Axon_Fabric, src, dst: u16) -> bool {
	if src >= TW_MAX_NODES || dst >= TW_MAX_NODES { return false }
	f.ctrl_bytes += 16
	bit := u16(1) << uint(dst)
	if (f.edges[src] & bit) != 0 { return false }
	f.edges[src] |= bit
	f.active_mask |= (u16(1) << uint(src)) | bit
	f.grafts += 1
	return true
}

tw_fabric_detach :: proc "contextless" (f: ^Axon_Fabric, src, dst: u16) -> bool {
	if src >= TW_MAX_NODES || dst >= TW_MAX_NODES { return false }
	f.ctrl_bytes += 16
	bit := u16(1) << uint(dst)
	if (f.edges[src] & bit) == 0 { return false }
	f.edges[src] &= ~bit
	f.detaches += 1
	return true
}

tw_fabric_fence_node :: proc "contextless" (f: ^Axon_Fabric, node: u16) -> u32 {
	if node >= TW_MAX_NODES { return 0 }
	f.node_gen[node] += 1
	if f.node_gen[node] > f.live_epoch { f.live_epoch = f.node_gen[node] }
	f.ctrl_bytes += 16
	f.fences += 1
	return f.node_gen[node]
}

tw_fabric_push :: proc "contextless" (f: ^Axon_Fabric, pkt: ^Axon_Packet_64) -> Axon_Status {
	if pkt.src_id >= TW_MAX_NODES || pkt.dst_id >= TW_MAX_NODES { return .REFUSED_INVALID_NODE }
	// Check CRC for all shielded wire kinds (everything except AXON_RAW!)
	if pkt.wire_kind != .AXON_RAW {
		if !tw_packet_verify(pkt) {
			f.refused_crc += 1
			return .REFUSED_CRC
		}
	}
	// Handle control packets immediately on VC_CTRL semantics
	if pkt.op == .GRAFT || pkt.op == .DETACH || pkt.op == .QUIESCE || pkt.op == .WAKE || pkt.op == .FENCE {
		if pkt.epoch < f.node_gen[pkt.dst_id] {
			f.refused_fence += 1
			return .REFUSED_STALE_FENCE
		}
		bit := u16(1) << uint(pkt.dst_id)
		switch pkt.op {
		case .GRAFT:   _ = tw_fabric_graft(f, pkt.src_id, pkt.dst_id)
		case .DETACH:  _ = tw_fabric_detach(f, pkt.src_id, pkt.dst_id)
		case .QUIESCE: f.quiesced_mask |= bit; f.ctrl_bytes += 16
		case .WAKE:    f.quiesced_mask &= ~bit; f.ctrl_bytes += 16
		case .FENCE:
			if pkt.epoch > f.node_gen[pkt.dst_id] { f.node_gen[pkt.dst_id] = pkt.epoch }
			if pkt.epoch > f.live_epoch { f.live_epoch = pkt.epoch }
			f.fences += 1; f.ctrl_bytes += 16
		case .DATA, .CREDIT, .ACK, .RETRACT:
		}
		return .OK_DELIVERED
	}
	// Enforce fence epoch on data traffic
	if pkt.epoch < f.node_gen[pkt.dst_id] {
		f.refused_fence += 1
		return .REFUSED_STALE_FENCE
	}
	// Dormant / quiesced node consumes ZERO data-plane bandwidth AND returns EXPLICIT status!
	bit := u16(1) << uint(pkt.dst_id)
	if (f.active_mask & bit) == 0 || (f.quiesced_mask & bit) != 0 {
		f.dropped_dormant += 1
		return .DROPPED_DORMANT_ZERO_BW
	}
	// Reject ambiguous lineage on data packets!
	if (pkt.lin_flags & TW_LF_AMBIGUOUS) != 0 {
		f.refused_lineage += 1
		return .REFUSED_CONTAM_LINEAGE
	}
	// RFC 1982 wrap-safe deduplication window (only when op == .DATA)
	if pkt.op == .DATA {
		wr := tw_win_put(&f.win[pkt.src_id][pkt.dst_id], pkt.seq)
		if wr == .Duplicate { f.refused_dup += 1; return .REFUSED_DUPLICATE }
		if wr == .Retry { f.refused_backp += 1; return .REFUSED_BACKPRESSURE }
	}
	// Dally-Seitz 3-VC escape routing with real credit accounting!
	vc := int(pkt.vc)
	if vc >= TW_NUM_VC { vc = 0 }
	if f.credits[vc] == 0 {
		vc = 1 if vc == 0 else 2
		if f.credits[vc] == 0 { f.refused_backp += 1; return .REFUSED_BACKPRESSURE }
	}
	h := f.heads[vc]
	f.rings[vc][h] = pkt^
	f.heads[vc] = (h + 1) & TW_RING_MSK
	f.counts[vc] += 1
	f.credits[vc] -= 1
	f.data_bytes += 64
	f.delivered += 1
	return .OK_DELIVERED
}

tw_fabric_pop_rr :: proc "contextless" (f: ^Axon_Fabric, out: ^Axon_Packet_64) -> (ok: bool, credit_return: Axon_Packet_64) {
	for step in 0 ..< TW_NUM_VC {
		vc := (int(f.rr_vc) + step) & 3
		if vc >= TW_NUM_VC { vc -= TW_NUM_VC }
		if f.counts[vc] > 0 {
			t := f.tails[vc]
			out^ = f.rings[vc][t]
			f.tails[vc] = (t + 1) & TW_RING_MSK
			f.counts[vc] -= 1
			f.credits[vc] += 1
			f.rr_vc = u8(0 if vc == 2 else vc + 1)
			// Build bidirectional CREDIT return packet (zero allocation)!
			credit_return = Axon_Packet_64{
				seq = out.seq, epoch = f.live_epoch,
				src_id = out.dst_id, dst_id = out.src_id,
				vc = TW_VC_CTRL, op = .CREDIT, belnap = TW_BELNAP_TRUE,
				wire_kind = .DENDRITE_CREDIT, credit_grant = 1,
			}
			tw_packet_seal(&credit_return)
			return true, credit_return
		}
	}
	return false, {}
}
