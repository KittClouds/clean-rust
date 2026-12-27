package anyonica_a001

// ANYONICA-A001 Module 4: 2D Spacetime Worldline Braid Extractor & Topological Shake Immunity!
// Tracks n physical anyons (n <= 6) moving on a 2D integer chip (x_i(t), y_i(t)) over T ticks:
//   - `build_2d_braid_schedule`: turns any Artin braid word w into an explicit smooth 2D integer trajectory
//     with configurable strand separation `spacing` (e.g., 16 cells).
//   - `extract_braid_from_worldlines`: inspects raw 2D coordinates step-by-step, detects every x-crossing,
//     orders simultaneous crossings in a tick by exact rational intersection time (i64 cross-multiplication,
//     ZERO FLOATS!), determines over/under orientation from y_i(tau) vs y_j(tau), emits exact Artin
//     generators sigma_k^{+-1}, and applies Reidemeister-II free cancellation (sigma_k sigma_k^-1 -> eps).
//   - `eval_nontopological_phase_control`: non-topological geometric path-length / position-phase accumulator
//     run on the EXACT SAME shaken 2D coordinates to prove topological protection is real, not trivial!
// Zero floats, zero heap, zero division, zero `do`.

MAX_STRANDS :: 6
MAX_TICKS   :: 256
MAX_WORD    :: 512

Worldline_2D :: struct {
	n_strands: int,
	n_ticks:   int, // positions stored for t = 0 .. n_ticks (inclusive, <= MAX_TICKS)
	x:         [MAX_TICKS + 1][MAX_STRANDS]i32,
	y:         [MAX_TICKS + 1][MAX_STRANDS]i32,
}

Braid_Word :: struct {
	gens: [MAX_WORD]i8,
	len:  int,
}

// Build a clean 2D integer worldline executing `word` on `n_strands` anyons spaced by `spacing` cells.
// Each braid generator takes 4 ticks (a clean semicircular exchange of adjacent strands k and k+1 in x-y):
//   +k (over):  left strand passes at y = +y_amp, right strand passes at y = -y_amp
//   -k (under): left strand passes at y = -y_amp, right strand passes at y = +y_amp
build_2d_braid_schedule :: proc "contextless" (
	n_strands: int,
	word:      []i8,
	spacing:   i32 = 16,
	y_amp:     i32 = 16,
) -> (wl: Worldline_2D, ok: bool) {
	if n_strands < 2 || n_strands > MAX_STRANDS { return {}, false }
	total_ticks := len(word) * 4
	if total_ticks > MAX_TICKS { return {}, false }

	wl.n_strands = n_strands
	wl.n_ticks = total_ticks
	// Track which physical strand ID currently occupies sorted x-slot `slot` in 0..<n_strands
	slot_to_id: [MAX_STRANDS]int
	for s in 0 ..< n_strands {
		slot_to_id[s] = s
		wl.x[0][s] = i32(s + 1) * spacing
		wl.y[0][s] = 0
	}

	half_dx := spacing >> 1
	qtr_dx := spacing >> 2

	for wi in 0 ..< len(word) {
		g := word[wi]
		t0 := wi * 4
		inv := g < 0
		k := int(-g if inv else g) // 1-indexed adjacent slot pair (k-1, k)
		if k < 1 || k >= n_strands { return {}, false }

		id_L := slot_to_id[k - 1]
		id_R := slot_to_id[k]
		xL := i32(k) * spacing
		xR := i32(k + 1) * spacing
		y_sgn := i32(-1) if inv else i32(1)

		// Copy stationary positions for all non-braiding strands across the 4 sub-ticks
		for dt in 1 ..= 4 {
			for s in 0 ..< n_strands {
				sid := slot_to_id[s]
				wl.x[t0 + dt][sid] = i32(s + 1) * spacing
				wl.y[t0 + dt][sid] = 0
			}
		}

		// Sub-tick 1: approach & separate vertically
		wl.x[t0 + 1][id_L] = xL + qtr_dx;  wl.y[t0 + 1][id_L] = y_sgn * y_amp
		wl.x[t0 + 1][id_R] = xR - qtr_dx;  wl.y[t0 + 1][id_R] = -y_sgn * y_amp
		// Sub-tick 2: mid-crossing (strictly past midpoint so crossing happens cleanly in [t0+1, t0+2]!)
		wl.x[t0 + 2][id_L] = xL + half_dx + 1; wl.y[t0 + 2][id_L] = y_sgn * y_amp
		wl.x[t0 + 2][id_R] = xR - half_dx - 1; wl.y[t0 + 2][id_R] = -y_sgn * y_amp
		// Sub-tick 3: complete horizontal exchange while vertically separated
		wl.x[t0 + 3][id_L] = xR - qtr_dx;  wl.y[t0 + 3][id_L] = y_sgn * y_amp
		wl.x[t0 + 3][id_R] = xL + qtr_dx;  wl.y[t0 + 3][id_R] = -y_sgn * y_amp
		// Sub-tick 4: return to y = 0 at swapped x-slots
		wl.x[t0 + 4][id_L] = xR;           wl.y[t0 + 4][id_L] = 0
		wl.x[t0 + 4][id_R] = xL;           wl.y[t0 + 4][id_R] = 0

		// Swap logical slot occupancy
		slot_to_id[k - 1] = id_R
		slot_to_id[k] = id_L
	}
	return wl, true
}

// Push generator onto braid word with exact Reidemeister-II free-group cancellation (g followed by -g cancels!).
braid_word_push_reduced :: proc "contextless" (bw: ^Braid_Word, g: i8) -> bool {
	if g == 0 { return true }
	if bw.len > 0 && bw.gens[bw.len - 1] == -g {
		bw.len -= 1
		return true
	}
	if bw.len >= MAX_WORD { return false }
	bw.gens[bw.len] = g
	bw.len += 1
	return true
}

@(private)
Crossing_Event :: struct {
	id_a:    int, // strand initially to the LEFT (smaller x at t)
	id_b:    int, // strand initially to the RIGHT (larger x at t)
	tau_num: i64, // exact crossing time tau = tau_num / tau_den in [0, 1], tau_den > 0
	tau_den: i64,
	over_a:  bool, // true if strand_a passes OVER strand_b (y_a(tau) > y_b(tau)) -> +sigma_k
	collide: bool, // true if exact 2D collision (y_a(tau) == y_b(tau))!
}

// Extract the exact reduced Artin braid word from raw 2D integer worldlines (ZERO FLOATS!).
// Reports `had_collision = true` if two strands ever coincide simultaneously in BOTH x and y.
extract_braid_from_worldlines :: proc "contextless" (wl: ^Worldline_2D) -> (bw: Braid_Word, raw_crossings: int, had_collision: bool) {
	n := wl.n_strands
	if n < 2 || n > MAX_STRANDS { return {}, 0, false }

	// Maintain exact strand x-order (slot -> strand id) initialized by sorting x[0]
	order: [MAX_STRANDS]int
	for i in 0 ..< n { order[i] = i }
	for i in 0 ..< n {
		for j := i + 1; j < n; j += 1 {
			if wl.x[0][order[j]] < wl.x[0][order[i]] {
				order[i], order[j] = order[j], order[i]
			}
		}
	}

	for t in 0 ..< wl.n_ticks {
		// Find every pair (id_a, id_b) whose x-order reverses between t and t+1
		events: [MAX_STRANDS * MAX_STRANDS]Crossing_Event
		ev_cnt := 0
		for i in 0 ..< n {
			for j := i + 1; j < n; j += 1 {
				a := order[i]
				b := order[j]
				xa0, xa1 := i64(wl.x[t][a]), i64(wl.x[t + 1][a])
				xb0, xb1 := i64(wl.x[t][b]), i64(wl.x[t + 1][b])
				// a was left of b at t; crossing occurs iff a is strictly right of b at t+1 (or tie broken by id)
				crossed := (xa1 > xb1) || (xa1 == xb1 && a > b)
				if crossed {
					// x_a(tau) = x_b(tau) => tau = (xb0 - xa0) / ((xa1 - xa0) - (xb1 - xb0))
					num := xb0 - xa0
					den := (xa1 - xa0) - (xb1 - xb0)
					if den <= 0 {
						den = 1
						num = 0
					}
					if num < 0 { num = 0 }
					if num > den { num = den }
					// Exact y difference at tau, multiplied by den > 0:
					// den * (y_a(tau) - y_b(tau)) = den*(ya0 - yb0) + num*((ya1 - ya0) - (yb1 - yb0))
					ya0, ya1 := i64(wl.y[t][a]), i64(wl.y[t + 1][a])
					yb0, yb1 := i64(wl.y[t][b]), i64(wl.y[t + 1][b])
					dy_scaled := den * (ya0 - yb0) + num * ((ya1 - ya0) - (yb1 - yb0))
					events[ev_cnt] = Crossing_Event{
						id_a    = a,
						id_b    = b,
						tau_num = num,
						tau_den = den,
						over_a  = dy_scaled > 0,
						collide = (dy_scaled == 0),
					}
					ev_cnt += 1
				}
			}
		}

		// Sort crossing events chronologically by exact rational cross-multiplication:
		// ev[i].tau < ev[j].tau <=> ev[i].tau_num * ev[j].tau_den < ev[j].tau_num * ev[i].tau_den
		for i in 0 ..< ev_cnt {
			for j := i + 1; j < ev_cnt; j += 1 {
				if events[j].tau_num * events[i].tau_den < events[i].tau_num * events[j].tau_den {
					events[i], events[j] = events[j], events[i]
				}
			}
		}

		// Replay crossings in chronological order, updating the strand slot permutation!
		for e_idx in 0 ..< ev_cnt {
			ev := events[e_idx]
			if ev.collide { had_collision = true }
			pos_a, pos_b := -1, -1
			for p in 0 ..< n {
				if order[p] == ev.id_a { pos_a = p }
				if order[p] == ev.id_b { pos_b = p }
			}
			// Adjacent swap at slot k = min(pos_a, pos_b) + 1
			if pos_a >= 0 && pos_b >= 0 && pos_a < pos_b {
				// If a non-adjacent inversion occurs due to identical timestamps, bubble adjacently
				for p := pos_a; p < pos_b; p += 1 {
					slot_k := i8(p + 1)
					gen := slot_k if ev.over_a else -slot_k
					braid_word_push_reduced(&bw, gen)
					raw_crossings += 1
					order[p], order[p + 1] = order[p + 1], order[p]
				}
			}
		}
	}
	return bw, raw_crossings, had_collision
}

// Apply deterministic integer coordinate jitter in [-amp, +amp] to every interior tick (t = 1 .. n_ticks-1).
// Endpoints t = 0 and t = n_ticks stay pinned to the chip's input/output read ports.
shake_worldlines :: proc "contextless" (base: ^Worldline_2D, amp: i32, seed: u64) -> (out: Worldline_2D, l1_displacement: u64) {
	out = base^
	if amp <= 0 { return out, 0 }
	rng := seed
	span := u64(2 * amp + 1)
	for t in 1 ..< base.n_ticks {
		for s in 0 ..< base.n_strands {
			rng = rng * 6364136223846793005 + 1442695040888963407
			dx := i32((rng >> 32) % span) - amp
			rng = rng * 6364136223846793005 + 1442695040888963407
			dy := i32((rng >> 32) % span) - amp
			out.x[t][s] += dx
			out.y[t][s] += dy
			adx := u64(dx if dx >= 0 else -dx)
			ady := u64(dy if dy >= 0 else -dy)
			l1_displacement += adx + ady
		}
	}
	return out, l1_displacement
}

// Non-topological geometric phase control: accumulates discrete Manhattan action (|dx| + |dy|) & signed area
// directly from local coordinates (mod 256). Sensitive to ANY local path wiggle!
nontopological_geometric_phase :: proc "contextless" (wl: ^Worldline_2D) -> u32 {
	acc: i64 = 0
	for t in 0 ..< wl.n_ticks {
		for s in 0 ..< wl.n_strands {
			dx := i64(wl.x[t + 1][s] - wl.x[t][s])
			dy := i64(wl.y[t + 1][s] - wl.y[t][s])
			adx := dx if dx >= 0 else -dx
			ady := dy if dy >= 0 else -dy
			acc += adx + ady + (i64(s + 1) * (dx - dy))
		}
	}
	return u32(acc & 0xFF)
}
