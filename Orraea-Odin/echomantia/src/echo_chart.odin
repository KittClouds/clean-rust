package echomantia

import "core:math/bits"

UNREACHED :: u8(255)
FIEDLER_ROUNDS :: 128

@(private)
chart_finish :: proc "contextless" (chart: ^Echo_Chart_1216, r: ^Echo_Receipt_64, thread: ^Echo_Thread) {
	r.aux_digest = chart_digest(chart)
	receipt_seal(thread, r)
	chart.last = r^
}

// ---- self-acquired chart ----

// One flash per port, then one origin launch. The chart must explain the origin launch, or it is refused.
chart_acquire :: proc(port: Probe_Port, origin: u16, chart: ^Echo_Chart_1216, thread: ^Echo_Thread) -> (r: Echo_Receipt_64) {
	chart^ = {}
	r.stage_op = .CARTOGRAPHIA
	r.aperture_kind = .FLASH_1HOP
	r.status = chart_acquire_inner(port, origin, chart, &r.probes_billed)
	if r.status == .OK_EXACT {
		r.flags |= ECHO_FLAG_DUAL_PRIME_OK
		r.echo_digest = digest_u16(digest_u16(0, chart.base_m257[:]), chart.base_m263[:])
	} else {
		chart^ = {}
	}
	chart_finish(chart, &r, thread)
	return
}

@(private)
chart_acquire_inner :: proc(port: Probe_Port, origin: u16, chart: ^Echo_Chart_1216, billed: ^u32) -> Echo_Status {
	if port.n_ports > MAX_PORTS {
		return .REFUSED_DIM_OVERFLOW
	}
	if port.n_ports == 0 || origin >= port.n_ports {
		return .REFUSED_INVALID_PORT
	}
	chart.n_ports = port.n_ports
	chart.origin_port = u8(origin)
	for u in 0 ..< port.n_ports {
		lit, ok := flash(port, u, billed)
		if !ok {
			return .REFUSED_INVALID_PORT
		}
		chart.adj[u] = lit
	}
	for u in 0 ..< int(port.n_ports) {
		for rest := chart.adj[u]; rest != 0; rest &= rest - 1 {
			if chart.adj[lowest_port(rest)] & (u64(1) << uint(u)) == 0 {
				return .REFUSED_INVALID_PORT // seen from one side only
			}
		}
	}
	billed^ += 1
	if !port.emit_linear_mod(port.ctx, origin, origin, .LINEAR, chart.base_m257[:], chart.base_m263[:]) {
		return .REFUSED_INVALID_PORT
	}
	p257, p263: [MOMENTS]u16
	chart_predict_moments(chart, &p257, &p263)
	if p257 != chart.base_m257 || p263 != chart.base_m263 {
		return .REFUSED_NON_LINEAR_DRIFT
	}
	return .OK_EXACT
}

// What the origin should hear if the chart is right.
chart_predict_moments :: proc "contextless" (chart: ^Echo_Chart_1216, m257, m263: ^[MOMENTS]u16) {
	a, b, na, nb: [64]u16
	n := int(chart.n_ports)
	origin := int(chart.origin_port)
	a[origin], b[origin] = 1, 1
	for t in 0 ..< MOMENTS {
		m257[t], m263[t] = a[origin], b[origin]
		for u in 0 ..< n {
			sa, sb: u32
			for rest := chart.adj[u]; rest != 0; rest &= rest - 1 {
				w := lowest_port(rest)
				sa += u32(a[w])
				sb += u32(b[w])
			}
			na[u] = u16(mod257(sa))
			nb[u] = u16(mod263(sb))
		}
		a, b = na, nb
	}
}

chart_bfs :: proc "contextless" (chart: ^Echo_Chart_1216, from: int, dist: ^[64]u8) {
	for &d in dist {
		d = UNREACHED
	}
	seen := u64(1) << uint(from)
	front := seen
	for depth := u8(0); front != 0; depth += 1 {
		next := u64(0)
		for rest := front; rest != 0; rest &= rest - 1 {
			u := lowest_port(rest)
			dist[u] = depth
			next |= chart.adj[u]
		}
		front = next & ~seen
		seen |= next
	}
}

// ---- partial-cube coordinates ----

// Gives every port a 64-bit label whose Hamming distances are the graph distances, or says why none exists.
chart_embed_partial_cube :: proc(chart: ^Echo_Chart_1216, thread: ^Echo_Thread) -> (r: Echo_Receipt_64) {
	r.stage_op = .CARTOGRAPHIA
	r.aperture_kind = .FLASH_1HOP
	chart.coords = {}
	chart.chart_dim = 0
	chart.is_partial_cube = 0
	dim := 0
	dim, r.status = embed_inner(chart)
	if r.status == .OK_EXACT {
		chart.chart_dim = u16(dim)
		chart.is_partial_cube = 1
	} else {
		chart.coords = {}
	}
	r.chart_dim = chart.chart_dim
	r.echo_digest = digest_u64(0, chart.coords[:])
	chart_finish(chart, &r, thread)
	return
}

@(private)
embed_inner :: proc(chart: ^Echo_Chart_1216) -> (dim: int, status: Echo_Status) {
	dist: [64][64]u8
	n := int(chart.n_ports)
	if n == 0 {
		return 0, .REFUSED_INVALID_PORT
	}
	for u in 0 ..< n {
		chart_bfs(chart, u, &dist[u])
	}
	for u in 0 ..< n {
		if dist[0][u] == UNREACHED {
			return 0, .REFUSED_NON_PARTIAL_CUBE
		}
	}
	for u in 0 ..< n {
		for rest := chart.adj[u]; rest != 0; rest &= rest - 1 {
			if dist[0][u] == dist[0][lowest_port(rest)] {
				return 0, .REFUSED_ODD_CYCLE
			}
		}
	}
	// Each edge splits the ports by which end is nearer. Edges with the same split share one coordinate bit.
	cuts: [64]u64
	for u in 0 ..< n {
		for rest := chart.adj[u]; rest != 0; rest &= rest - 1 {
			v := lowest_port(rest)
			if dist[0][u] >= dist[0][v] {
				continue
			}
			far := u64(0)
			for w in 0 ..< n {
				if dist[v][w] < dist[u][w] {
					far |= u64(1) << uint(w)
				}
			}
			known := false
			for c in cuts[:dim] {
				if c == far {
					known = true
					break
				}
			}
			if known {
				continue
			}
			if dim == 64 {
				return 0, .REFUSED_DIM_OVERFLOW
			}
			cuts[dim] = far
			dim += 1
		}
	}
	for w in 0 ..< n {
		for c, k in cuts[:dim] {
			chart.coords[w] |= ((c >> uint(w)) & 1) << uint(k)
		}
	}
	for u in 0 ..< n {
		for v in 0 ..< n {
			if u8(bits.count_ones(chart.coords[u] ~ chart.coords[v])) != dist[u][v] {
				return 0, .REFUSED_NON_PARTIAL_CUBE
			}
		}
	}
	return dim, .OK_EXACT
}

// A partial cube with 2^dim ports is the whole cube.
is_complete_cube :: proc "contextless" (chart: ^Echo_Chart_1216) -> bool {
	return chart.is_partial_cube == 1 && chart.chart_dim < 7 && int(chart.n_ports) == 1 << uint(chart.chart_dim)
}

// Walks to the target using only the labels of the next ports. path receives the ports after the start.
chart_greedy_route :: proc "contextless" (chart: ^Echo_Chart_1216, from, to: int, path: ^[64]u8) -> (hops: int, ok: bool) {
	n := int(chart.n_ports)
	if chart.is_partial_cube != 1 || from < 0 || to < 0 || from >= n || to >= n {
		return 0, false
	}
	goal := chart.coords[to]
	at := from
	left := bits.count_ones(chart.coords[at] ~ goal)
	for left != 0 {
		moved := false
		for rest := chart.adj[at]; rest != 0; rest &= rest - 1 {
			v := int(lowest_port(rest))
			d := bits.count_ones(chart.coords[v] ~ goal)
			if d < left {
				at, left, moved = v, d, true
				break
			}
		}
		if !moved {
			return hops, false
		}
		path[hops] = u8(at)
		hops += 1
	}
	return hops, at == to
}

// ---- bottleneck ----

Bottleneck :: struct {
	side:  u64, // the ports on one side
	cut:   u32, // edges crossing
	bal:   u32, // edge ends on the lighter side
	u, v:  u16, // the crossing edge, when there is exactly one
}

// Follows the slowest-mixing direction of the graph, orders the ports along it and takes the best prefix.
// Two fixed starts, integers only. A good cut, not a proven best one, so the status is OK_ESTIMATED.
chart_find_bottleneck :: proc(chart: ^Echo_Chart_1216, thread: ^Echo_Thread) -> (best: Bottleneck, r: Echo_Receipt_64) {
	r.stage_op = .CARTOGRAPHIA
	r.aperture_kind = .FLASH_1HOP
	n := int(chart.n_ports)
	degree_max, volume: u32
	for u in 0 ..< n {
		d := u32(bits.count_ones(chart.adj[u]))
		degree_max = max(degree_max, d)
		volume += d
	}
	found := false
	for start in u64(1) ..= 2 {
		if n < 2 || volume == 0 {
			break
		}
		v: [64]i64
		for u in 0 ..< n {
			v[u] = i64(mix64(u64(u) ~ start << 32) & 0xffff) - 32768
		}
		fiedler_iterate(chart, i64(degree_max), &v)

		order: [64]u8
		for u in 0 ..< n {
			at := u
			for at > 0 && v[order[at - 1]] > v[u] {
				order[at] = order[at - 1]
				at -= 1
			}
			order[at] = u8(u)
		}
		side := u64(0)
		cut, vol := u32(0), u32(0)
		for k in 0 ..< n - 1 {
			u := order[k]
			d := u32(bits.count_ones(chart.adj[u]))
			cut = cut + d - u32(bits.count_ones(chart.adj[u] & side)) << 1
			vol += d
			side |= u64(1) << u
			bal := min(vol, volume - vol)
			if bal > 0 && (!found || cut * best.bal < best.cut * bal) {
				found = true
				best = {side = side, cut = cut, bal = bal}
			}
		}
	}
	if !found {
		r.status = .REFUSED_INVALID_PORT
		receipt_seal(thread, &r)
		return
	}
	if best.cut == 1 {
		for u in 0 ..< n {
			across := chart.adj[u] & ~best.side
			if best.side >> uint(u) & 1 == 1 && across != 0 {
				best.u, best.v = u16(u), lowest_port(across)
			}
		}
	}
	r.status = .OK_ESTIMATED
	r.witness_a = u32(best.u)
	r.witness_b = u32(best.v)
	r.est_lag_or_rad = u16(best.cut)
	r.aux_digest = best.side
	receipt_seal(thread, &r)
	return
}

@(private)
fiedler_iterate :: proc "contextless" (chart: ^Echo_Chart_1216, degree_max: i64, v: ^[64]i64) {
	n := int(chart.n_ports)
	next: [64]i64
	for _ in 0 ..< FIEDLER_ROUNDS {
		total := i64(0)
		for u in 0 ..< n {
			sum := ((degree_max << 1) + 2 - i64(bits.count_ones(chart.adj[u]))) * v[u]
			for rest := chart.adj[u]; rest != 0; rest &= rest - 1 {
				sum += v[lowest_port(rest)]
			}
			next[u] = sum
			total += sum
		}
		peak := i64(0)
		for u in 0 ..< n {
			next[u] = i64(n) * next[u] - total // removes the mean without dividing by n
			peak = max(peak, abs(next[u]))
		}
		shift := uint(0)
		for peak >> shift >= 1 << 40 {
			shift += 1
		}
		for u in 0 ..< n {
			v[u] = next[u] >> shift
		}
	}
}

// ---- local revision ----

// Listens once at the origin. While the chart fails to explain what was heard, the first wrong tick bounds how far
// away the change can be; ports are flashed from that shell inward until one disagrees with the chart, and its edges
// are corrected. The world must hold still during the call. Coordinates are dropped when an edge changes.
chart_revise_local :: proc(port: Probe_Port, chart: ^Echo_Chart_1216, thread: ^Echo_Thread) -> (r: Echo_Receipt_64) {
	r.stage_op = .MORPHOGEOMETRIA
	r.aperture_kind = .FLASH_1HOP
	work := chart^
	r.status = revise_inner(port, &work, &r)
	if r.status == .OK_REVISED {
		work.coords = {}
		work.chart_dim = 0
		work.is_partial_cube = 0
	}
	if r.status == .OK_REVISED || r.status == .OK_EXACT {
		r.flags |= ECHO_FLAG_DUAL_PRIME_OK
		chart^ = work
	}
	r.chart_dim = chart.chart_dim
	chart_finish(chart, &r, thread)
	return
}

@(private)
revise_inner :: proc(port: Probe_Port, work: ^Echo_Chart_1216, r: ^Echo_Receipt_64) -> Echo_Status {
	n := work.n_ports
	if n == 0 || port.n_ports != n {
		return .REFUSED_INVALID_PORT
	}
	live257, live263, said257, said263: [MOMENTS]u16
	origin := u16(work.origin_port)
	r.probes_billed = 1
	if !port.emit_linear_mod(port.ctx, origin, origin, .LINEAR, live257[:], live263[:]) {
		return .REFUSED_INVALID_PORT
	}
	r.echo_digest = digest_u16(digest_u16(0, live257[:]), live263[:])
	flashed := u64(0)
	status := Echo_Status.OK_EXACT
	for {
		chart_predict_moments(work, &said257, &said263)
		t_diff := 0
		for t_diff < MOMENTS && live257[t_diff] == said257[t_diff] && live263[t_diff] == said263[t_diff] {
			t_diff += 1
		}
		if t_diff == MOMENTS {
			work.base_m257, work.base_m263 = live257, live263
			return status
		}
		if t_diff == 0 {
			return .REFUSED_NON_LINEAR_DRIFT
		}
		shell := (t_diff - 1) >> 1
		if status == .OK_EXACT {
			r.est_lag_or_rad = u16(shell)
		}
		status = .OK_REVISED
		dist: [64]u8
		chart_bfs(work, int(origin), &dist)
		found := false
		search: for ; shell >= 0; shell -= 1 {
			for u in 0 ..< n {
				if int(dist[u]) != shell || flashed >> u & 1 == 1 {
					continue
				}
				flashed |= u64(1) << u
				lit, ok := flash(port, u, &r.probes_billed)
				if !ok {
					return .REFUSED_INVALID_PORT
				}
				change := lit ~ work.adj[u]
				if change == 0 {
					continue
				}
				work.adj[u] = lit
				for rest := change; rest != 0; rest &= rest - 1 {
					work.adj[lowest_port(rest)] ~= u64(1) << u
				}
				r.witness_a, r.witness_b = u32(u), u32(lowest_port(change))
				found = true
				break search
			}
		}
		if !found {
			return .REFUSED_NON_LINEAR_DRIFT // no still world can reply like this
		}
	}
}
