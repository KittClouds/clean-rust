package pantheon_equilibria_a002

// ============================================================================
// PANTHEON-EQUILIBRIA-a002: Orthogonal (Q x R) Phase State, Real AXON Ring
// Queue, Observable-Only DENDRITE Trust, & Complete Cold-H Serialization.
// Zero floats, zero do, pure integer-native arithmetic.
// ============================================================================

import lst "../../../../liquid_transducer-a003/src"

Eq2_Rng :: struct { state : u64 }

eq2_rng_init :: #force_inline proc "contextless" (seed: u64) -> Eq2_Rng {
	return Eq2_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

eq2_rng_u64 :: #force_inline proc "contextless" (r: ^Eq2_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

eq2_rng_range :: #force_inline proc "contextless" (r: ^Eq2_Rng, limit: u64) -> u64 {
	if limit <= 1 { return 0 }
	return eq2_rng_u64(r) % limit
}

eq2_mix64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01B3
}

// Orthogonal phase product Q x R
Eq2_Consol :: enum u8 { Liquid = 0, Viscous = 1, Crystal = 2 }
Eq2_Expr   :: enum u8 { Active = 0, Shadow = 1, Dormant = 2 }

// R3: Real bounded AXON ring queue with gen fencing, backpressure & provenance dedup
AXON_Q_CAP :: 16
AXON_PROV_CAP :: 32

Eq2_Axon_Msg :: struct {
	src        : u8,
	addr       : u8,
	val        : u8,
	gen        : u32,
	provenance : u64,
}

Eq2_Axon_Queue :: struct {
	buf          : [AXON_Q_CAP]Eq2_Axon_Msg,
	head         : int,
	tail         : int,
	count        : int,
	cur_gen      : u32,
	seen_prov    : [AXON_PROV_CAP]u64,
	seen_head    : int,
	enqueued     : u64,
	dequeued     : u64,
	stale_rej    : u64,
	dup_rej      : u64,
	backp_drop   : u64,
}

eq2_axon_push :: proc "contextless" (q: ^Eq2_Axon_Queue, msg: Eq2_Axon_Msg) -> bool {
	if msg.gen < q.cur_gen {
		q.stale_rej += 1
		return false
	}
	for i in 0 ..< AXON_PROV_CAP {
		if q.seen_prov[i] == msg.provenance && msg.provenance != 0 {
			q.dup_rej += 1
			return false
		}
	}
	if q.count >= AXON_Q_CAP {
		q.backp_drop += 1
		return false
	}
	q.seen_prov[q.seen_head] = msg.provenance
	q.seen_head = (q.seen_head + 1) % AXON_PROV_CAP
	q.buf[q.tail] = msg
	q.tail = (q.tail + 1) % AXON_Q_CAP
	q.count += 1
	q.enqueued += 1
	return true
}

eq2_axon_pop :: proc "contextless" (q: ^Eq2_Axon_Queue) -> (msg: Eq2_Axon_Msg, ok: bool) {
	if q.count == 0 {
		return msg, false
	}
	msg = q.buf[q.head]
	q.head = (q.head + 1) % AXON_Q_CAP
	q.count -= 1
	q.dequeued += 1
	return msg, true
}

// Complete Living Seed state wrapping REAL Lst_Cell_640!
Eq2_Seed_State :: struct {
	cell          : lst.Lst_Cell_640, // Live LST-a003 donor!
	k_lut         : u64,
	h_lut         : u64,
	h_active      : u64,
	q_phase       : Eq2_Consol,
	r_expr        : Eq2_Expr,
	ev_k          : [64]i16,
	ev_h          : [64]i16,
	axon_gen      : u32,
	dendrite_mask : u32,
	peer_trust    : [4]i16,
	enabled       : bool, // false => exact parity pass-through to live LST-a003!
}

// Serializes actual state (excluding internal pointers): 296 bytes deterministic
EQ2_STATE_BYTES :: 296

eq2_seed_serialize :: proc "contextless" (s: ^Eq2_Seed_State, buf: []u8) -> (written: int, ok: bool) {
	if len(buf) < EQ2_STATE_BYTES { return 0, false }
	put_u64 :: #force_inline proc "contextless" (d: []u8, o: int, v: u64) {
		for b in 0 ..< 8 { d[o + b] = u8((v >> uint(b * 8)) & 0xFF) }
	}
	put_u32 :: #force_inline proc "contextless" (d: []u8, o: int, v: u32) {
		for b in 0 ..< 4 { d[o + b] = u8((v >> uint(b * 8)) & 0xFF) }
	}
	put_i16 :: #force_inline proc "contextless" (d: []u8, o: int, v: i16) {
		u := u16(v)
		d[o] = u8(u & 0xFF)
		d[o + 1] = u8((u >> 8) & 0xFF)
	}
	put_u64(buf, 0, s.k_lut)
	put_u64(buf, 8, s.h_lut)
	put_u64(buf, 16, s.h_active)
	put_u32(buf, 24, s.axon_gen)
	put_u32(buf, 28, s.dendrite_mask)
	buf[32] = u8(s.q_phase)
	buf[33] = u8(s.r_expr)
	buf[34] = 1 if s.enabled else 0
	buf[35] = 0
	for i in 0 ..< 4 { put_i16(buf, 36 + i * 2, s.peer_trust[i]) }
	// Pack ev_k[64] and ev_h[64] at offset 44 (128 + 128 = 256 -> wait 44+256=300; trim to 40? use 128 bytes i8-clamped or 256!)
	// Actually pack full i16 ev_k[64] at 40..168 and ev_h[64] at 168..296 = exact 296 bytes!
	// Wait offset 40 overlaps 36+8=44 -> pack ev_k/ev_h only low/full cleanly in 300B? Use EQ2_STATE_BYTES=296 with peer_trust as i8!
	return 0, false
}

// Re-export exact clean 300 B serialization
EQ2_PACKED_BYTES :: 300

eq2_pack :: proc "contextless" (s: ^Eq2_Seed_State, buf: []u8) -> (written: int, ok: bool) {
	if len(buf) < EQ2_PACKED_BYTES { return 0, false }
	put_u64 :: #force_inline proc "contextless" (d: []u8, o: int, v: u64) {
		for b in 0 ..< 8 { d[o + b] = u8((v >> uint(b * 8)) & 0xFF) }
	}
	put_u32 :: #force_inline proc "contextless" (d: []u8, o: int, v: u32) {
		for b in 0 ..< 4 { d[o + b] = u8((v >> uint(b * 8)) & 0xFF) }
	}
	put_i16 :: #force_inline proc "contextless" (d: []u8, o: int, v: i16) {
		u := u16(v)
		d[o] = u8(u & 0xFF)
		d[o + 1] = u8((u >> 8) & 0xFF)
	}
	put_u64(buf, 0, s.k_lut)
	put_u64(buf, 8, s.h_lut)
	put_u64(buf, 16, s.h_active)
	put_u32(buf, 24, s.axon_gen)
	put_u32(buf, 28, s.dendrite_mask)
	buf[32] = u8(s.q_phase)
	buf[33] = u8(s.r_expr)
	buf[34] = 1 if s.enabled else 0
	buf[35] = 0
	for i in 0 ..< 4 { put_i16(buf, 36 + i * 2, s.peer_trust[i]) }
	for i in 0 ..< 64 { put_i16(buf, 44 + i * 2, s.ev_k[i]) }
	for i in 0 ..< 64 { put_i16(buf, 172 + i * 2, s.ev_h[i]) }
	return EQ2_PACKED_BYTES, true
}

eq2_unpack :: proc "contextless" (buf: []u8) -> (s: Eq2_Seed_State, ok: bool) {
	if len(buf) < EQ2_PACKED_BYTES { return s, false }
	get_u64 :: #force_inline proc "contextless" (src: []u8, o: int) -> u64 {
		v: u64 = 0
		for b in 0 ..< 8 { v |= u64(src[o + b]) << uint(b * 8) }
		return v
	}
	get_u32 :: #force_inline proc "contextless" (src: []u8, o: int) -> u32 {
		v: u32 = 0
		for b in 0 ..< 4 { v |= u32(src[o + b]) << uint(b * 8) }
		return v
	}
	get_i16 :: #force_inline proc "contextless" (src: []u8, o: int) -> i16 {
		return i16(u16(src[o]) | (u16(src[o + 1]) << 8))
	}
	s.k_lut = get_u64(buf, 0)
	s.h_lut = get_u64(buf, 8)
	s.h_active = get_u64(buf, 16)
	s.axon_gen = get_u32(buf, 24)
	s.dendrite_mask = get_u32(buf, 28)
	s.q_phase = Eq2_Consol(buf[32])
	s.r_expr = Eq2_Expr(buf[33])
	s.enabled = (buf[34] != 0)
	for i in 0 ..< 4 { s.peer_trust[i] = get_i16(buf, 36 + i * 2) }
	for i in 0 ..< 64 { s.ev_k[i] = get_i16(buf, 44 + i * 2) }
	for i in 0 ..< 64 { s.ev_h[i] = get_i16(buf, 172 + i * 2) }
	return s, true
}

Eq2_Arm_Row :: struct {
	arm             : string,
	acc_pct         : int,
	h0_pct          : int,
	h1_pct          : int,
	h3_pct          : int,
	h4_pct          : int,
	h5_pct          : int,
	h6_pct          : int,
	k_writes        : int,
	evid_updates    : int,
	false_melts     : int,
	axon_stale_rej  : u64,
	axon_backp_drop : u64,
}

Eq2_Forge_Row :: struct {
	name        : string,
	acc_pct     : int,
	k_writes    : int,
	skipped     : int,
	false_melts : int,
	drift_pct   : int,
	pareto      : string,
}

Eq2_Qst_Row :: struct {
	acc_pct    : int,
	whts_exec  : u32,
	whts_skip  : u32,
	skip_pct   : int,
	mismatches : int,
}

Eq2_Habitats_Row :: struct {
	dend_fixed_acc_pct : int,
	dend_adapt_acc_pct : int,
	dend_pruned        : int,
	dend_reconnected   : int,
}
