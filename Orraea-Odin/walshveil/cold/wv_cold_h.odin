package walshveil_cold

import wv "../src"

// Everything a half-finished schedule needs to go on in another process. The operator itself is not stored; its
// contract and epoch are, and the resumed run refuses any other.
Custody :: struct {
	part:     wv.Wv_Partition,
	sched:    wv.Wv_Label_Schedule,
	contract: wv.Wv_Operator_Contract,
	slot:     wv.Wv_Epoch_Slot,
	next:     u32, // probes next ..< 2^m are still owed
	calls:    u32,
	budget:   u32,
	energy:   u128,
	first:    u64,
	work:     u64,
	status:   wv.Wv_Status,
	flags:    u16, // how acc is represented
	shift:    u8,
	acc:      [wv.MAX_DIM]i64,
	cached_digest: u64, // digest of responses kept elsewhere, 0 when none
	audit:    wv.Wv_Audit_State,
	rent:     wv.Wv_Rent_State,
	thread:   wv.Wv_Thread,
}

MAGIC :: u64(0x4c49_4556_4853_4c57) // "WLSHVEIL" read as bytes
ABI :: u32(0x0002_0500)
VERSION :: u32(1)
CAPACITY :: u32(wv.MAX_BLOCKS) | u32(wv.MAX_DIM) << 16
HEAD :: 64 // magic, abi, version, capacity, body bytes, zero, SHA-256 of the body
CORRUPT_EXIT :: 4

Cold_Error :: enum {
	NONE,
	LENGTH,
	MAGIC,
	ABI,
	CAPACITY,
	DIGEST,
	MEANING,
}

@(private)
Cursor :: struct {
	data:  []u8,
	at:    int,
	write: bool,
	bad:   bool,
}

// Moves one field in either direction, so writing and reading cannot disagree about the layout.
@(private)
field :: proc(c: ^Cursor, x: ^$T) {
	n := size_of(T)
	if c.at + n > len(c.data) {
		c.bad = true
		return
	}
	bytes := (cast([^]u8)x)[:n]
	if c.write { copy(c.data[c.at:], bytes) } else { copy(bytes, c.data[c.at:][:n]) }
	c.at += n
}

@(private)
walk :: proc(c: ^Cursor, s: ^Custody) {
	k, m, dim := u32(s.part.k), u32(s.sched.m), s.contract.dim
	field(c, &k)
	field(c, &m)
	field(c, &dim)
	if c.bad || k < 1 || k > wv.MAX_BLOCKS || m > wv.MAX_LOG || dim < 1 || dim > wv.MAX_DIM {
		c.bad = true
		return
	}
	s.part.k, s.sched.k, s.sched.m, s.contract.dim = int(k), int(k), uint(m), dim
	for &v in s.part.start[:k + 1] { field(c, &v) }
	family := u8(s.sched.family)
	field(c, &family)
	if family > u8(max(wv.Wv_Label_Family)) { c.bad = true; return }
	s.sched.family = wv.Wv_Label_Family(family)
	for &v in s.sched.label[:k] { field(c, &v) }
	field(c, &s.contract.revision)
	field(c, &s.contract.call_cost_ps)
	caps, domain := transmute(u8)s.contract.caps, u8(s.contract.domain)
	field(c, &caps)
	field(c, &domain)
	if caps >> 7 != 0 || domain > u8(max(wv.Wv_Domain)) { c.bad = true; return }
	s.contract.caps, s.contract.domain = transmute(wv.Wv_Caps)caps, wv.Wv_Domain(domain)
	field(c, &s.contract.in_bits)
	field(c, &s.contract.out_bits)
	field(c, &s.slot.op_epoch)
	field(c, &s.slot.input_digest)
	field(c, &s.slot.sched_digest)
	field(c, &s.slot.contract_digest)
	field(c, &s.slot.arithmetic)
	field(c, &s.next)
	field(c, &s.calls)
	field(c, &s.budget)
	field(c, &s.energy)
	field(c, &s.first)
	field(c, &s.work)
	status := u8(s.status)
	field(c, &status)
	if status > u8(max(wv.Wv_Status)) { c.bad = true; return }
	s.status = wv.Wv_Status(status)
	field(c, &s.flags)
	field(c, &s.shift)
	for &v in s.acc[:dim] { field(c, &v) }
	field(c, &s.cached_digest)
	field(c, &s.audit.pairs)
	field(c, &s.audit.excited)
	field(c, &s.audit.edges)
	field(c, &s.audit.ambiguous_rows)
	field(c, &s.audit.calls)
	field(c, &s.audit.noted)
	if int(s.audit.noted) > len(s.audit.edge) { c.bad = true; return }
	for &e in s.audit.edge { field(c, &e[0]); field(c, &e[1]) }
	field(c, &s.rent.accumulate_ps)
	field(c, &s.rent.butterfly_ps)
	field(c, &s.rent.select_ps)
	field(c, &s.rent.mask_ps)
	field(c, &s.rent.mask_row_ps)
	field(c, &s.rent.decisions)
	field(c, &s.rent.fallbacks)
	field(c, &s.rent.calls_spent)
	field(c, &s.thread.root)
	field(c, &s.thread.tick)
}

state_bytes :: proc(s: ^Custody) -> int {
	return HEAD + 12 + (s.part.k + 1) * 4 + 1 + s.part.k * 2 + 20 + 36 + 12 + 32 + 4 + int(s.contract.dim) * 8 + 8 + 24 + 64 + 64 + 16
}

encode :: proc(s: ^Custody, out: []u8) -> bool {
	if len(out) != state_bytes(s) { return false }
	body := Cursor{data = out[HEAD:], write = true}
	walk(&body, s)
	if body.bad || body.at != len(body.data) { return false }
	head := Cursor{data = out[:HEAD], write = true}
	header(&head, u32(len(body.data)))
	digest := sha256(out[HEAD:])
	copy(out[HEAD - 32:HEAD], digest[:])
	return true
}

@(private)
header :: proc(c: ^Cursor, body_bytes: u32) {
	magic, abi, version, capacity, size, zero := MAGIC, ABI, VERSION, CAPACITY, body_bytes, u64(0)
	field(c, &magic)
	field(c, &abi)
	field(c, &version)
	field(c, &capacity)
	field(c, &size)
	field(c, &zero)
}

// Reads and checks a state image. target is written only when everything holds, so a refusal leaves it as it was.
restore :: proc(image: []u8, target: ^Custody) -> Cold_Error {
	if len(image) < HEAD { return .LENGTH }
	c := Cursor{data = image[:HEAD]}
	magic, zero: u64
	abi, version, capacity, size: u32
	field(&c, &magic)
	field(&c, &abi)
	field(&c, &version)
	field(&c, &capacity)
	field(&c, &size)
	field(&c, &zero)
	switch {
	case magic != MAGIC || zero != 0:
		return .MAGIC
	case abi != ABI || version != VERSION:
		return .ABI
	case capacity != CAPACITY:
		return .CAPACITY
	case int(size) != len(image) - HEAD:
		return .LENGTH
	}
	digest := sha256(image[HEAD:])
	if string(digest[:]) != string(image[HEAD - 32:HEAD]) { return .DIGEST }

	draft := new(Custody)
	defer free(draft)
	body := Cursor{data = image[HEAD:]}
	walk(&body, draft)
	if body.bad || body.at != len(body.data) { return .MEANING }
	// The digest vouches for the bytes; these vouch for what they say.
	if wv.partition_check(&draft.part, int(draft.contract.dim)) != .CERTIFIED_EXACT { return .MEANING }
	if wv.labels_finish(&draft.sched) != .CERTIFIED_EXACT || draft.sched.digest != draft.slot.sched_digest { return .MEANING }
	if wv.contract_digest(draft.contract) != draft.slot.contract_digest || draft.slot.arithmetic != wv.ARITH_I64 { return .MEANING }
	if draft.next > 1 << draft.sched.m || draft.calls < draft.next { return .MEANING }
	target^ = draft^
	return .NONE
}

// Copies a running stream into custody.
hold :: proc(s: ^Custody, st: ^wv.Wv_Stream, rent: ^wv.Wv_Rent_State, thread: ^wv.Wv_Thread) {
	s.part, s.sched, s.contract, s.slot = st.part^, st.sched^, st.op.contract, st.slot
	s.next, s.calls, s.budget, s.energy, s.first, s.work, s.status = st.next, st.calls, st.budget, st.energy, st.first, st.work, st.status
	copy(s.acc[:], st.acc)
	s.rent, s.thread = rent^, thread^
}

// Sets a stream going again. The operator and the input must be the ones custody was taken with.
resume :: proc(s: ^Custody, st: ^wv.Wv_Stream, op: ^wv.Wv_Operator, x, acc, sx, y: []i64) -> wv.Wv_Status {
	if status := wv.stream_begin(st, op, &s.part, &s.sched, x, acc, sx, y, nil, s.budget); status != .UNSET { return status }
	now := st.slot
	if now.op_epoch != s.slot.op_epoch || now.input_digest != s.slot.input_digest || now.contract_digest != s.slot.contract_digest { return .REFUSED_EPOCH_MISMATCH }
	copy(acc, s.acc[:len(acc)])
	st.next, st.calls, st.energy, st.first, st.work, st.status = s.next, s.calls, s.energy, s.first, s.work, s.status
	wv.stream_rejoin(st)
	return st.status
}
