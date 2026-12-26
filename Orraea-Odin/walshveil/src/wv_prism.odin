package walshveil

// ---- only the channels that are asked for ----

// Adds one sign-corrected response to each requested channel: out[c] += sign(delta[c], z) * row.
select_add :: proc "contextless" (deltas: []u16, z: u32, row, out: []i64) {
	d := len(row)
	for delta, c in deltas {
		s := -i64(parity(u32(delta) & z))
		for &o, j in out[c * d:][:d] { o += (row[j] ~ s) - s }
	}
}

// Channels 0 ..< 2^p need only 2^p running rows: probes that agree in their low p bits are added together.
fold_add :: proc "contextless" (p: uint, z: u32, row, out: []i64) {
	d := len(row)
	for &o, j in out[int(z & (1 << p - 1)) * d:][:d] { o += row[j] }
}

fold_finish :: proc "contextless" (out: []i64, dim: int, p, m: uint) -> Wv_Spectral_View {
	fwht_rows4(out, dim, p, FWHT_TILE)
	return {numerators = out, channels = 1 << p, dim = dim, shift = m, first_log = p}
}

// Runs a whole schedule keeping only the requested channels. Memory is len(deltas) rows; calls are not reduced.
prism_select :: proc "contextless" (st: ^Wv_Stream, deltas: []u16, row, out: []i64) -> Wv_Status {
	d := len(st.x)
	if len(row) != d || len(out) != d * len(deltas) { return .REFUSED_CAPACITY }
	for delta in deltas { if delta >> st.sched.m != 0 { return .REFUSED_CAPACITY } }
	for &o in out { o = 0 }
	return prism_loop(st, row, out, deltas, 0)
}

prism_fold :: proc "contextless" (st: ^Wv_Stream, p: uint, row, out: []i64) -> (view: Wv_Spectral_View, status: Wv_Status) {
	d := len(st.x)
	if p > st.sched.m || len(row) != d || len(out) != d << p { return {}, .REFUSED_CAPACITY }
	for &o in out { o = 0 }
	status = prism_loop(st, row, out, nil, p)
	if status == .UNSET { view = fold_finish(out, d, p, st.sched.m) }
	return
}

@(private)
prism_loop :: proc "contextless" (st: ^Wv_Stream, row, out: []i64, deltas: []u16, p: uint) -> Wv_Status {
	for st.next < st.stop {
		z := st.next
		if s := stream_step(st); s != .UNSET { return s }
		modulate(st.part, st.neg, st.y, row)
		if deltas != nil { select_add(deltas, z, row, out) } else { fold_add(p, z, row, out) }
	}
	return .UNSET
}

// The channels a declared interference graph can fill: every label difference along an edge, and zero.
support_channels :: proc "contextless" (g: ^Wv_Graph, s: ^Wv_Label_Schedule, out: []u16) -> (n: int, ok: bool) {
	seen: [128]u64
	seen[0] = 1
	for i in 0 ..< g.n {
		for j in 0 ..< i {
			if set_has(g.adj[i], j) { d := s.label[i] ~ s.label[j]; seen[d >> 6] |= 1 << (d & 63) }
		}
	}
	for delta in 0 ..< 1 << s.m {
		if seen[delta >> 6] >> uint(delta & 63) & 1 == 0 { continue }
		if n == len(out) { return n, false }
		out[n] = u16(delta)
		n += 1
	}
	return n, true
}
