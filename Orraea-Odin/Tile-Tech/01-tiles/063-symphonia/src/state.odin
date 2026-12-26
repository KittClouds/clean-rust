package symphonia

import "core:mem"

// Cold image of the whole coprocessor: a 40-byte header and the native state bytes. Decoding checks
// everything first and writes the destination only when every check passed, so a refusal changes nothing.

STATE_MAGIC   :: u64(0x3130_4E4F_484D_5953) // "SYMHON01"
STATE_VERSION :: u32(1)

State_Header :: struct { magic: u64, version, size: u32, config, body: u64, check: u64 }
#assert(size_of(State_Header) == 40)

STATE_BYTES :: size_of(State_Header) + size_of(Symphonia)

fnv64 :: proc "contextless" (b: []u8) -> (h: u64) {
	h = 0xCBF2_9CE4_8422_2325
	for x in b { h = (h ~ u64(x)) * 0x0000_0100_0000_01B3 }
	return h
}

config_digest :: proc "contextless" (c: ^Sy_Config) -> u64 {
	// field by field, so struct padding can never enter the digest
	h: u64 = 0xCBF2_9CE4_8422_2325
	put :: proc "contextless" (h: ^u64, v: int) { for k in 0..<4 { h^ = (h^ ~ u64(u8(v >> uint(k * 8)))) * 0x0000_0100_0000_01B3 } }
	e, p, b, d := c.ent, c.cp, c.bus, c.cd
	for v in ([?]int{int(e.lo), int(e.hi), int(e.up), int(e.down), int(e.bar), int(e.bar_dense), int(e.keep), int(e.gain), int(e.loss), int(e.drift), int(e.sleep_after), int(e.cap), int(e.grid), int(e.prior),
		int(p.up), int(p.down), int(p.cap), int(p.bar), int(p.explain), int(b.gap), int(b.echo), int(b.lock_at), int(b.lose_at),
		int(d.slots), int(d.slot_bits), int(d.guard), int(d.resend), int(d.beat), int(d.tenure), int(c.quorum), int(c.lease), int(c.window), int(c.proof), int(c.odd_max), int(c.rules)}) { put(&h, v) }
	for r in c.rule { put(&h, int(r.a)); put(&h, int(r.b)); put(&h, int(r.node)); put(&h, int(r.authority)); put(&h, int(r.delay)) }
	return h
}

state_encode :: proc "contextless" (s: ^Symphonia, c: ^Sy_Config, out: []u8) -> Status {
	if len(out) != STATE_BYTES { return .REFUSED_CAPACITY }
	body := out[size_of(State_Header):]
	mem.copy_non_overlapping(raw_data(body), s, size_of(Symphonia))
	h := State_Header{STATE_MAGIC, STATE_VERSION, u32(size_of(Symphonia)), config_digest(c), fnv64(body), 0}
	raw := transmute([40]u8)h
	h.check = fnv64(raw[:32])
	raw = transmute([40]u8)h
	copy(out, raw[:])
	return .OK
}

State_Error :: enum u8 { NONE, LENGTH, HEADER, MAGIC, VERSION, CAPACITY, CONFIG, BODY, MEANING }

// `room` is a caller-owned second state; the image is unpacked and checked there before `s` is touched.
state_decode :: proc "contextless" (image: []u8, c: ^Sy_Config, room, s: ^Symphonia) -> State_Error {
	if len(image) < size_of(State_Header) { return .LENGTH }
	raw: [40]u8
	copy(raw[:], image)
	h := transmute(State_Header)raw
	if h.magic != STATE_MAGIC { return .MAGIC }
	if h.check != fnv64(raw[:32]) { return .HEADER }
	if h.version != STATE_VERSION { return .VERSION }
	if h.size != u32(size_of(Symphonia)) { return .CAPACITY }
	if len(image) != STATE_BYTES { return .LENGTH }
	if h.config != config_digest(c) { return .CONFIG }
	body := image[size_of(State_Header):]
	if h.body != fnv64(body) { return .BODY }
	mem.copy_non_overlapping(room, raw_data(body), size_of(Symphonia))
	if !state_valid(room, c) { return .MEANING }
	mem.copy_non_overlapping(s, room, size_of(Symphonia))
	return .NONE
}

// Every index and countdown the tick code trusts, checked against its range.
state_valid :: proc "contextless" (s: ^Symphonia, c: ^Sy_Config) -> bool {
	e := &s.ent
	for p in e.pred { if p.conf > 0 && (p.period < c.ent.lo || p.period > c.ent.hi || p.down >= p.period || p.conf > 63) { return false } }
	for q, k in e.phase { if q > 0 && int(q) >= k + ENT_LO { return false } }
	for ch in 0..<CP_C { if s.cp.period[ch] != 0 && s.cp.phase[ch] >= s.cp.period[ch] { return false } }
	if s.cp.live >= CP_CTX { return false }
	for t in s.task { if t.why > .READY || (t.why == .READY && (t.period == 0 || t.down >= t.period)) { return false } }
	for w in s.worker { if w.lease > 0 && (w.period == 0 || w.down >= 4096) { return false } }
	frame := u16(bus_frame_len(c.bus))
	if s.tx.at >= frame || s.rx.at >= frame || s.rx.locked > 1 || s.pack_at >= BUS_PACK || (c.rules > 0 && s.turn >= c.rules) { return false }
	x := &s.cd.net
	if x.count > CD_QUEUE || x.delay_hi < x.delay_lo { return false }
	for m in x.msg[:x.count] { if m.from >= CD_N || m.to >= CD_N || m.kind > .PONG || (m.slot >= c.cd.slots && m.slot != CD_NONE) { return false } }
	for i in 0..<CD_N {
		n := &s.cd.node[i]
		if n.state > .ACTIVE { return false }
		if n.state == .OFF { continue }
		if n.beat_in == 0 || n.slew_in == 0 || n.widen_in == 0 || (n.nbrs >> uint(i)) & 1 != 0 { return false }
		if n.state >= .PROPOSING && n.slot >= c.cd.slots { return false }
		for v in n.nbr_slot { if v != CD_NONE && v >= c.cd.slots { return false } }
	}
	return true
}
