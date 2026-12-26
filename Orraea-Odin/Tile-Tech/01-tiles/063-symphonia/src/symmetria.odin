package symphonia

// Ω05 SYMMETRIA: each edge moves the same amount out of one end and into the other, so the unwrapped phase sum
// never changes, whatever the gains are.

Residual_Slot :: struct { edge: u32, res: i32 }

Residual_Store :: enum u8 {
	EDGE,   // one residual per edge
	SPARSE, // open-addressed table of the non-zero ones; when full, the remainder is dropped and counted
}

Symmetria :: struct {
	store:   Residual_Store,
	res:     []i32,           // EDGE: one per edge
	table:   []Residual_Slot, // SPARSE: power-of-two length, edge = id + 1, 0 = free
	shift:   []u8,            // per edge
	delta:   []i32,           // per node, scratch
	dropped: u64,
}

symmetria_gains :: proc "contextless" (s: ^Symmetria, g: ^Graph, base: u32) -> Status {
	for e, k in g.edges {
		du := g.start[int(e.u) + 1] - g.start[e.u]
		dv := g.start[int(e.v) + 1] - g.start[e.v]
		v := max(base, bit_len(max(du, dv)) + bit_len(u32(abs(i32(e.w)))))
		if v > 24 || e.w == 0 { return .REFUSED_INPUT }
		s.shift[k] = u8(v)
	}
	return .OK
}

@(private)
sparse_find :: proc "contextless" (t: []Residual_Slot, edge: u32) -> int {
	mask := len(t) - 1
	at := int(edge * 0x9E37_79B1 >> 7) & mask
	for _ in 0..<min(len(t), 16) {
		if t[at].edge == edge + 1 || t[at].edge == 0 { return at }
		at = (at + 1) & mask
	}
	return -1
}

// One simultaneous exchange over every edge. total[] is the unwrapped phase, exact in i64.
symmetria_step :: proc "contextless" (s: ^Symmetria, g: ^Graph, total: []i64) -> (moved: int) {
	for i in 0..<g.n { s.delta[i] = 0 }
	for e, k in g.edges {
		f := i32(e.w) * tri8(u8(total[e.v]) - u8(total[e.u]))
		sh, r, at := u32(s.shift[k]), i32(0), -1
		if s.store == .EDGE { r = s.res[k] } else {
			at = sparse_find(s.table, u32(k))
			if at >= 0 { r = s.table[at].res }
		}
		z := r + f
		q := round_shift(z, sh)
		z -= q << sh
		if s.store == .EDGE { s.res[k] = z } else if at >= 0 {
			s.table[at] = Residual_Slot{u32(k) + 1, z}
		} else if z != 0 { s.dropped += 1 }
		s.delta[e.u] += q
		s.delta[e.v] -= q
		if q != 0 { moved += 1 }
	}
	for i in 0..<g.n { total[i] += i64(s.delta[i]) }
	return moved
}
