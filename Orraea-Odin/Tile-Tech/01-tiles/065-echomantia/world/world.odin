// The hidden side of the tests. Owns the true graph and answers probes; src never sees any of this.
package echomantia_world

import echo "../src"
import "core:math/bits"

World :: struct {
	adj:    [64]u64,
	n:      int,
	probes: u32, // counted here independently of what the library bills
}

world_port :: proc(w: ^World) -> echo.Probe_Port {
	return {ctx = w, n_ports = u16(w.n), emit_linear_mod = linear_mod, emit_wave = wave, emit_1hop_flash = flash, emit_clamped_shell = clamped_shell, emit_coincidence = coincidence}
}

@(private)
linear_mod :: proc(ctx: rawptr, source, receiver: u16, law: echo.Drive_Law, out257, out263: []u16) -> bool {
	w := cast(^World)ctx
	w.probes += 1
	if int(source) >= w.n || int(receiver) >= w.n || len(out257) != len(out263) {
		return false
	}
	a, b, na, nb: [64]u16
	a[source], b[source] = 1, 1
	for t in 0 ..< len(out257) {
		out257[t], out263[t] = a[receiver], b[receiver]
		for u in 0 ..< w.n {
			sa, sb: u32
			for rest := w.adj[u]; rest != 0; rest &= rest - 1 {
				v := bits.count_trailing_zeros(rest)
				sa += u32(a[v])
				sb += u32(b[v])
			}
			sa, sb = echo.mod257(sa), echo.mod263(sb)
			if law == .SQUARED {
				sa, sb = echo.mod257(sa * sa), echo.mod263(sb * sb)
			}
			na[u], nb[u] = u16(sa), u16(sb)
		}
		a, b = na, nb
	}
	return true
}

@(private)
wave :: proc(ctx: rawptr, spec: echo.Wave_Spec, out: []i32) -> (sat_hits: u32, ok: bool) {
	w := cast(^World)ctx
	w.probes += 1
	if int(spec.source) >= w.n || int(spec.receiver) >= w.n || spec.deg_shift > 6 {
		return 0, false
	}
	prev, cur, next: [64]i32
	prev[spec.source] = spec.amplitude
	for t in 0 ..< len(out) {
		if t == 0 {
			out[0] = prev[spec.receiver]
			if spec.law == .LEAPFROG {
				cur = prev
			} else {
				for u in 0 ..< w.n {
					cur[u] = echo.wave_split_step(neighbour_sum(w, u, &prev))
				}
			}
			continue
		}
		out[t] = cur[spec.receiver]
		for u in 0 ..< w.n {
			sum := neighbour_sum(w, u, &cur)
			if spec.law == .EXACT_SPLIT {
				next[u] = echo.wave_exact_step(sum, prev[u])
			} else {
				pad := i32(1) << spec.deg_shift - i32(bits.count_ones(w.adj[u]))
				sat: bool
				next[u], sat = echo.wave_leapfrog_step(sum, cur[u], prev[u], pad, spec)
				sat_hits += u32(sat)
			}
		}
		prev, cur = cur, next
	}
	return sat_hits, true
}

@(private)
neighbour_sum :: #force_inline proc(w: ^World, u: int, x: ^[64]i32) -> (sum: i32) {
	for rest := w.adj[u]; rest != 0; rest &= rest - 1 {
		sum += x[bits.count_trailing_zeros(rest)]
	}
	return
}

@(private)
flash :: proc(ctx: rawptr, port: u16) -> (lit: u64, ok: bool) {
	w := cast(^World)ctx
	w.probes += 1
	if int(port) >= w.n {
		return 0, false
	}
	return w.adj[port], true
}

// The first tick lights the neighbours of the centre; everything else is then frozen at zero and the wave runs on
// among the lit ports only.
@(private)
clamped_shell :: proc(ctx: rawptr, center: u16, start: echo.Shell_Start, pulse: u16, out: []u64) -> bool {
	w := cast(^World)ctx
	w.probes += 1
	if int(center) >= w.n || len(out) > echo.SHELL_TICKS {
		return false
	}
	lit := w.adj[center]
	read := lit
	if start == .LOCALIZED {
		if int(pulse) >= w.n || lit >> pulse & 1 == 0 {
			return false
		}
		read = u64(1) << pulse
	}
	x, next: [64]u64
	for rest := read; rest != 0; rest &= rest - 1 {
		x[bits.count_trailing_zeros(rest)] = 1
	}
	for t in 0 ..< len(out) {
		total := u64(0)
		for rest := read; rest != 0; rest &= rest - 1 {
			total += x[bits.count_trailing_zeros(rest)]
		}
		out[t] = total
		next = {}
		for active := lit; active != 0; active &= active - 1 {
			u := bits.count_trailing_zeros(active)
			for rest := w.adj[u] & lit; rest != 0; rest &= rest - 1 {
				next[u] += x[bits.count_trailing_zeros(rest)]
			}
		}
		x = next
	}
	return true
}

// Two one-step pulses meet; only ports lit by both stay lit. Replies with how many, and twice the edges among them.
@(private)
coincidence :: proc(ctx: rawptr, u, v: u16) -> (mass, interaction: u32, ok: bool) {
	w := cast(^World)ctx
	w.probes += 1
	if int(u) >= w.n || int(v) >= w.n {
		return 0, 0, false
	}
	both := w.adj[u] & w.adj[v]
	for rest := both; rest != 0; rest &= rest - 1 {
		interaction += u32(bits.count_ones(w.adj[bits.count_trailing_zeros(rest)] & both))
	}
	return u32(bits.count_ones(both)), interaction, true
}

// ---- building worlds ----

link :: proc(w: ^World, u, v: int) {
	if u != v {
		w.adj[u] |= u64(1) << uint(v)
		w.adj[v] |= u64(1) << uint(u)
	}
}

toggle :: proc(w: ^World, u, v: int) {
	w.adj[u] ~= u64(1) << uint(v)
	w.adj[v] ~= u64(1) << uint(u)
}

linked :: proc(w: ^World, u, v: int) -> bool {
	return w.adj[u] >> uint(v) & 1 == 1
}

// A box of a x b x c ports; wrap joins each axis into a ring.
box :: proc(a, b, c: int, wrap: bool) -> (w: World) {
	size := [3]int{a, b, c}
	w.n = a * b * c
	for u in 0 ..< w.n {
		at := [3]int{u % a, (u / a) % b, u / (a * b)}
		step := 1
		for axis in 0 ..< 3 {
			if at[axis] + 1 < size[axis] {
				link(&w, u, u + step)
			} else if wrap {
				link(&w, u, u - at[axis] * step)
			}
			step *= size[axis]
		}
	}
	return
}

cube :: proc(dim: int) -> (w: World) {
	w.n = 1 << uint(dim)
	for u in 0 ..< w.n {
		for k in 0 ..< dim {
			link(&w, u, u ~ (1 << uint(k)))
		}
	}
	return
}

binary_tree :: proc(n: int) -> (w: World) {
	w.n = n
	for u in 1 ..< n {
		link(&w, u, (u - 1) / 2)
	}
	return
}

complete_bipartite :: proc(a, b: int) -> (w: World) {
	w.n = a + b
	for u in 0 ..< a {
		for v in 0 ..< b {
			link(&w, u, a + v)
		}
	}
	return
}

rook :: proc() -> (w: World) {
	w.n = 16
	for u in 0 ..< 16 {
		for v in 0 ..< u {
			if u / 4 == v / 4 || u % 4 == v % 4 {
				link(&w, u, v)
			}
		}
	}
	return
}

shrikhande :: proc() -> (w: World) {
	w.n = 16
	steps := [3][2]int{{0, 1}, {1, 0}, {1, 1}}
	for u in 0 ..< 16 {
		for s in steps {
			link(&w, u, (u / 4 + s[0]) % 4 * 4 + (u % 4 + s[1]) % 4)
		}
	}
	return
}

// Two worlds side by side with one edge between them.
join_rooms :: proc(a, b: World, u, v: int) -> (w: World) {
	w = a
	w.n = a.n + b.n
	for x in 0 ..< b.n {
		w.adj[a.n + x] = b.adj[x] << uint(a.n)
	}
	link(&w, u, a.n + v)
	return
}

Rng :: struct {
	state: u64,
}

rng_next :: proc(r: ^Rng) -> u64 {
	r.state += 0x9e3779b97f4a7c15
	return echo.mix64(r.state)
}

rng_below :: proc(r: ^Rng, n: int) -> int {
	return int((rng_next(r) >> 32) * u64(n) >> 32)
}

// Renames every port at random. place[old] is the new name.
scramble :: proc(w: World, r: ^Rng) -> (s: World, place: [64]int) {
	s.n = w.n
	for i in 0 ..< w.n {
		place[i] = i
	}
	for i := w.n - 1; i > 0; i -= 1 {
		j := rng_below(r, i + 1)
		place[i], place[j] = place[j], place[i]
	}
	for u in 0 ..< w.n {
		for v in 0 ..< u {
			if w.adj[u] >> uint(v) & 1 == 1 {
				link(&s, place[u], place[v])
			}
		}
	}
	return
}

// ---- open lattices too large for a chart, used only to watch waves spread ----

Lattice :: struct {
	side, dims, n: int,
	probes:        u32,
	prev, cur, next: [729]i32,
}

lattice_port :: proc(l: ^Lattice, side, dims: int) -> echo.Probe_Port {
	l^ = {side = side, dims = dims, n = side * side if dims == 2 else side * side * side}
	refuse_linear :: proc(ctx: rawptr, source, receiver: u16, law: echo.Drive_Law, out257, out263: []u16) -> bool {
		return false
	}
	refuse_flash :: proc(ctx: rawptr, port: u16) -> (lit: u64, ok: bool) {
		return 0, false
	}
	refuse_shell :: proc(ctx: rawptr, center: u16, start: echo.Shell_Start, pulse: u16, out: []u64) -> bool {
		return false
	}
	refuse_pair :: proc(ctx: rawptr, u, v: u16) -> (mass, interaction: u32, ok: bool) {
		return 0, 0, false
	}
	return {ctx = l, n_ports = u16(l.n), emit_linear_mod = refuse_linear, emit_wave = lattice_wave, emit_1hop_flash = refuse_flash, emit_clamped_shell = refuse_shell, emit_coincidence = refuse_pair}
}

@(private)
lattice_wave :: proc(ctx: rawptr, spec: echo.Wave_Spec, out: []i32) -> (sat_hits: u32, ok: bool) {
	l := cast(^Lattice)ctx
	l.probes += 1
	if spec.law != .LEAPFROG || int(spec.source) >= l.n || int(spec.receiver) >= l.n {
		return 0, false
	}
	l.prev = {}
	l.prev[spec.source] = spec.amplitude
	l.cur = l.prev
	pad := i32(1) << spec.deg_shift - i32(2 * l.dims) // the wall is a silent neighbour, not a missing one
	for t in 0 ..< len(out) {
		out[t] = l.cur[spec.receiver]
		if t == 0 {
			continue
		}
		for u in 0 ..< l.n {
			sum := i32(0)
			step := 1
			for _ in 0 ..< l.dims {
				at := u / step % l.side
				if at > 0 {
					sum += l.cur[u - step]
				}
				if at + 1 < l.side {
					sum += l.cur[u + step]
				}
				step *= l.side
			}
			sat: bool
			l.next[u], sat = echo.wave_leapfrog_step(sum, l.cur[u], l.prev[u], pad, spec)
			sat_hits += u32(sat)
		}
		l.prev, l.cur = l.cur, l.next
	}
	return sat_hits, true
}

// The same lattice wave with no rounding at all: every value is multiplied by 2^(deg_shift * tick) instead of shifted.
lattice_wave_unrounded :: proc(l: ^Lattice, spec: echo.Wave_Spec, out: []i64) {
	prev, cur, next: [729]i64
	prev[spec.source] = 1
	scale := i64(1) << spec.deg_shift
	cur[spec.source] = scale
	for t in 0 ..< len(out) {
		out[t] = prev[spec.receiver] if t == 0 else cur[spec.receiver]
		if t == 0 {
			continue
		}
		for u in 0 ..< l.n {
			sum := i64(0)
			step := 1
			for _ in 0 ..< l.dims {
				at := u / step % l.side
				if at > 0 {
					sum += cur[u - step]
				}
				if at + 1 < l.side {
					sum += cur[u + step]
				}
				step *= l.side
			}
			next[u] = 2 * scale * cur[u] - scale * scale * prev[u] + sum - i64(2 * l.dims) * cur[u]
		}
		prev, cur = cur, next
	}
}
