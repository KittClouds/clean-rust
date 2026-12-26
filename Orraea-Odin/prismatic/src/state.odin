package prismatic

import "core:mem"

// Saved image: a 40-byte header and the native bytes of the state. Decoding checks everything first and writes the
// destination only when every check passed. The hashes find damage; they do not stop a forger.

STATE_MAGIC   :: u64(0x3130_4D53_4952_505F) // "_PRISM01"
STATE_VERSION :: u32(1)

State_Header :: struct { magic: u64, version, size: u32, config, body: u64, check: u64 }
#assert(size_of(State_Header) == 40)
STATE_BYTES :: size_of(State_Header) + size_of(Prismatic)

State_Error :: enum u8 { NONE, LENGTH, HEADER, MAGIC, VERSION, CAPACITY, CONFIG, BODY, MEANING }

config_digest :: proc "contextless" (c: ^Pr_Config) -> (h: u64) {
	h = 0xCBF2_9CE4_8422_2325
	put :: #force_inline proc "contextless" (h: ^u64, v: u64) { h^ = (h^ ~ v) * 0x0000_0100_0000_01B3; h^ ~= h^ >> 29 }
	for &m in c.model[:min(c.models, MODELS)] {
		put(&h, u64(m.states) | u64(m.inputs) << 8)
		for u in 0..<int(min(m.inputs, M_INPUTS)) { for s in 0..<int(min(m.states, M_STATES)) { put(&h, u64(m.next[u][s]) | u64(m.out[u][s]) << 8 | u64(m.toll[u][s]) << 16) } }
	}
	for w in ([2]Weather{c.weather, c.regime}) {
		put(&h, u64(w.faults) | u64(w.shifts) << 8 | u64(w.anywhere) << 16 | u64(w.breakable) << 24 | u64(w.patterns) << 32)
		for v in w.pattern { put(&h, u64(v)) }
		for v in w.switches { put(&h, u64(v)) }
	}
	for d in c.deed { put(&h, u64(d.steps) | u64(d.authorized) << 8); for v in d.act { put(&h, u64(v)) } }
	for u in 0..<M_INPUTS { put(&h, u64(c.act_cost[u]) | u64(c.act_flags[u]) << 16) }
	for v in ([?]u64{u64(c.models) | u64(c.bits) << 8 | u64(c.deeds) << 16 | u64(c.cal_faults) << 24 | u64(c.horizon) << 32 | u64(c.extra) << 40 | u64(c.explore_max) << 48 | u64(c.allow_irreversible) << 56, c.start, u64(c.prove), c.contract.forbidden, c.contract.goal, u64(c.contract.limit), c.rig.reach, c.rig.granted, u64(c.rig.base) | u64(c.rig.per) << 16 | u64(c.rig.weight) << 32 | u64(c.own_cost) << 40, u64(c.purse) | u64(c.plan_work) << 32, u64(c.synth_work) | u64(c.fault_work) << 32}) { put(&h, v) }
	return h
}

state_encode :: proc "contextless" (p: ^Prismatic, c: ^Pr_Config, out: []u8) -> bool {
	if len(out) != STATE_BYTES { return false }
	body := out[size_of(State_Header):]
	mem.copy_non_overlapping(raw_data(body), p, size_of(Prismatic))
	h := State_Header{STATE_MAGIC, STATE_VERSION, u32(size_of(Prismatic)), config_digest(c), fnv64(body), 0}
	raw := transmute([40]u8)h
	h.check = fnv64(raw[:32])
	raw = transmute([40]u8)h
	copy(out, raw[:])
	return true
}

// `room` is a second state owned by the caller; the image is unpacked and checked there.
state_decode :: proc "contextless" (image: []u8, c: ^Pr_Config, room, p: ^Prismatic) -> State_Error {
	if len(image) < size_of(State_Header) { return .LENGTH }
	raw: [40]u8
	copy(raw[:], image)
	h := transmute(State_Header)raw
	if h.magic != STATE_MAGIC { return .MAGIC }
	if h.check != fnv64(raw[:32]) { return .HEADER }
	if h.version != STATE_VERSION { return .VERSION }
	if h.size != u32(size_of(Prismatic)) { return .CAPACITY }
	if len(image) != STATE_BYTES { return .LENGTH }
	if h.config != config_digest(c) { return .CONFIG }
	body := image[size_of(State_Header):]
	if h.body != fnv64(body) { return .BODY }
	mem.copy_non_overlapping(room, raw_data(body), size_of(Prismatic))
	if !state_valid(room, c) { return .MEANING }
	mem.copy_non_overlapping(p, room, size_of(Prismatic))
	return .NONE
}

// Every index the engine trusts, and the elimination basis against the observations it claims to summarize.
state_valid :: proc "contextless" (p: ^Prismatic, c: ^Pr_Config) -> bool {
	if !config_valid(c) { return false }
	if p.models == 0 || p.models > MODELS || p.anchors > len(p.anchor) || p.anchored > p.anchors { return false }
	flags := transmute([5]u8)[5]b8{p.ready, p.own_ok, p.lost, p.novel, false}
	for v in flags { if v > 1 { return false } }
	for &m in p.model[:p.models] { if !machine_valid(&m) || int(m.states) != 1 << c.bits || m.inputs != c.model[0].inputs { return false } }
	valid := ones(1 << c.bits)
	for &m, i in p.belief.cell { for &f in m { for &s in f { for v in s { if v & ~valid != 0 || (v != 0 && i >= int(p.models)) { return false } } } } }
	for a in p.anchor[:p.anchors] { if int(a) >= 1 << c.bits { return false } }
	h := &p.history
	if h.count > EVENTS { return false }
	for e in h.event[:h.count] {
		if e.act != NO_READING && e.act >= p.model[0].inputs { return false }
		if e.instrument >= BROKEN || (e.act == NO_READING && (e.value > 1 || e.mask & ~ones(int(c.bits)) != 0)) { return false }
	}
	o := p.order
	if o.kind > .REFUSE || o.why > .UNSUPPORTED || o.instrument >= BROKEN || o.mask & ~ones(int(c.bits)) != 0 { return false }
	if (o.kind == .ACT && o.act >= p.model[0].inputs) || (o.kind == .COMMIT && o.act >= c.deeds) { return false }
	if o.kind == .CALIBRATE && (p.ready || p.anchored >= p.anchors) { return false }
	if u64(p.mask) & ~ones(int(c.bits)) != 0 || p.offset > 1 { return false }
	return observer_valid(&p.cal) && p.cal.n == u32(c.bits) + 1 && p.cal.count == u32(p.anchored)
}

observer_valid :: proc "contextless" (o: ^Observer) -> bool {
	if o.n < 1 || o.n > 64 || o.count > OBS_MAX || o.checks > OBS_MAX || o.pivots & ~ones(int(o.n)) != 0 || o.value & ~o.pivots != 0 { return false }
	live: u64
	for x, i in o.obs {
		if x.state > .QUARANTINED || x.parity > 1 || x.domain > 63 || x.mask & ~ones(int(o.n)) != 0 || (x.state == .FREE) != (i >= int(o.count)) { return false }
		if x.state == .LIVE { live |= bit(i) }
	}
	sum :: proc "contextless" (o: ^Observer, from: u64) -> (m, v: u64) { for s := from; s != 0; s &= s - 1 { x := o.obs[low(s)]; m ~= x.mask; v ~= u64(x.parity) }; return }
	for i in 0..<64 {
		if (o.pivots >> uint(i)) & 1 == 0 { if o.row[i] != 0 || o.from[i] != 0 { return false }; continue }
		m, v := sum(o, o.from[i])
		if o.from[i] & ~live != 0 || m != o.row[i] || v != (o.value >> uint(i)) & 1 || o.row[i] & o.pivots != bit(i) { return false }
	}
	for c in o.check[:o.checks] { m, v := sum(o, c.from); if c.from == 0 || c.from & ~live != 0 || m != 0 || v != c.odd { return false } }
	return pop(o.pivots) + int(o.checks) == pop(live)
}
