package symphonia_gates

// Tournaments. Only tuning seeds are drawn here. The winners are copied by hand into frozen.odin.

import "core:fmt"
import "core:strings"
import sy "../src"

T_TICKS :: 1024

ent_score :: proc(r: sy.Ent_Rule, seed0: u64, seeds: int) -> (score: int, by: [World_Kind]int) {
	for k in World_Kind {
		sum: Tally
		for s in 0..<seeds {
			seed := seed0 + u64(s)
			x := ent_run(r, world_make(k, seed, T_TICKS), seed, T_TICKS, T_TICKS / 2)
			merge(&sum, x.tail)
		}
		// for random streams: thousandths of ticks with no false alarm
		by[k] = f1(sum) if k != .RANDOM else 1000 - 1000 * sum.fp / max(1, sum.fp + sum.tn)
		score += by[k]
	}
	free_all(context.temp_allocator)
	return score, by
}

tune_ent :: proc(b: ^strings.Builder) {
	best: sy.Ent_Rule
	top, tried := -1, 0
	fmt.sbprint(b, "\"entrainment\": {\"rows\": [")
	first := true
	for hi in ([?]u8{48}) { for ud in ([?][2]u8{{5, 1}, {1, 1}, {2, 3}, {3, 5}, {3, 4}, {2, 5}}) {
		for hits in ([?]u8{4, 5, 6, 7}) { for dense in ([?]u8{0, 1, 2}) { for loss in ([?]u8{4, 6, 8}) { for drift in ([?]u8{0, 1, 2}) { for cap in ([?]u8{16, 28, 63}) {
			r := sy.Ent_Rule{lo = 5, hi = hi, up = ud[0], down = ud[1], bar = hits * ud[0], bar_dense = dense * ud[0], keep = 12, gain = 3, loss = loss, drift = drift, cap = cap, prior = true, grid = true}
			score, by := ent_score(r, TUNE_SEED, 12)
			tried += 1
			if score > top {
				top, best = score, r
				fmt.sbprintf(b, "%s\n  {{\"up\": %d, \"down\": %d, \"bar\": %d, \"dense\": %d, \"loss\": %d, \"drift\": %d, \"cap\": %d, \"score\": %d, \"by\": [", "" if first else ",", r.up, r.down, r.bar, r.bar_dense, r.loss, r.drift, r.cap, score)
				for v, i in by { fmt.sbprintf(b, "%s%d", "" if i == min(World_Kind) else ", ", v) }
				fmt.sbprint(b, "]}")
				first = false
			}
		}}}}}
	}}
	base := sy.Ent_Rule{lo = 5, hi = 48, up = 5, down = 1, bar = 20, keep = 12, gain = 3, loss = 4, cap = 63}
	score, _ := ent_score(base, TUNE_SEED, 12)
	fmt.sbprintf(b, "],\n \"tried\": %d, \"inherited_weights_score\": %d, \"best\": %d}},\n", tried, score, top)
	fmt.eprintln("ENT", best, top, "inherited", score)
}

CP_SETS := [3][4]u8{{7, 11, 13, 17}, {6, 12, 9, 18}, {8, 12, 20, 30}}

tune_cp :: proc(b: ^strings.Builder) {
	best: sy.Cp_Rule
	top, tried := -1, 0
	fmt.sbprint(b, "\"counterpoint\": {\"rows\": [")
	first := true
	for up in ([?]i8{2, 3, 4, 5, 6}) { for down in ([?]i8{1, 2, 3, 4}) { for bar in ([?]i8{5, 6, 8, 12, 16, 20}) { for cap in ([?]i8{12, 16, 24, 32, 48}) { for ex in ([?]bool{false, true}) {
		if bar >= cap { continue }
		r := sy.Cp_Rule{up, down, cap, bar, ex}
		score := 0
		for set in CP_SETS {
			m, e: Tally
			for s in 0..<4 { x := cp_run(r, cp_world(TUNE_SEED + u64(s), set, 16), TUNE_SEED + u64(s), T_TICKS); merge(&m, x.member); merge(&e, x.event) }
			score += f1(m) + f1(e)
		}
		free_all(context.temp_allocator)
		tried += 1
		if score > top {
			top, best = score, r
			fmt.sbprintf(b, "%s\n  {{\"up\": %d, \"down\": %d, \"cap\": %d, \"bar\": %d, \"explain\": %v, \"score\": %d}}", "" if first else ",", up, down, cap, bar, ex, score)
			first = false
		}
	}}}}}
	fmt.sbprintf(b, "],\n \"tried\": %d, \"best\": %d}},\n", tried, top)
	fmt.eprintln("CP", best, top)
}

// Sum of final spreads over the graph families; lower is better.
sync_cost :: proc($P: typeid, mode: sy.Gain_Mode, base: u32, seed0: u64, seeds, ticks: int, sweep := false) -> (cost, solved, runs: int) {
	for s in ([?]Shape{.STAR, .COMPLETE, .SPARSE, .DENSE, .WEIGHTED, .HUBS}) { for k in 0..<seeds {
		x := net_shape(s, 48, seed0 + u64(k))
		o := osc_make(P, 48, seed0 + u64(k))
		if sy.cadence_set(&o, &x.g, mode, base) != .OK { cost += 256; runs += 1; continue }
		for _ in 0..<ticks { if sweep { sy.osc_sweep(&o, &x.g, 1) } else { sy.osc_step(&o, &x.g, 1) } }
		a := sy.arc_spread(o.phase)
		cost += a
		runs += 1
		if a <= 2 { solved += 1 }
	}}
	return
}

tune_gain :: proc(b: ^strings.Builder) {
	fmt.sbprint(b, "\"cadence\": [")
	first := true
	for mode in sy.Gain_Mode { for base in 0..<u32(7) { for wide in 0..<2 {
		c, s, r: int
		if wide == 0 { c, s, r = sync_cost(u8, mode, base, TUNE_SEED, 8, 512) } else { c, s, r = sync_cost(u16, mode, base, TUNE_SEED, 8, 512) }
		if mode != .FIXED && base > 3 { continue }
		fmt.sbprintf(b, "%s\n  {{\"mode\": \"%v\", \"base\": %d, \"bits\": %d, \"spread_sum\": %d, \"synced\": %d, \"runs\": %d}}", "" if first else ",", mode, base, 8 if wide == 0 else 16, c, s, r)
		fmt.eprintln("GAIN", mode, base, wide, c, s, r)
		first = false
	}}}
	fmt.sbprint(b, "],\n")
}

tune_discord :: proc(b: ^strings.Builder) {
	fmt.sbprint(b, "\"discord\": [")
	s := new(sy.Discord_Scratch)
	top := min(i64)
	first := true
	nets: [6]Net
	for &x, i in nets { x = net_random(96, 1, 4 if i < 3 else 12, TUNE_SEED + u64(i), i % 2 == 1) }
	for ticks in ([?]int{0, 4, 8, 16, 32}) { for base in ([?]u32{0, 1, 2}) { for pin in ([?]i32{0, 8, 32}) {
		if ticks == 0 && (base > 0 || pin > 0) { continue }
		sum: i64 = 0
		for &x, i in nets { sum += sy.discord_solve(&x.g, {ticks, base, pin, true}, 400_000, TUNE_SEED + u64(i), s).cut }
		fmt.sbprintf(b, "%s\n  {{\"ticks\": %d, \"base\": %d, \"pin\": %d, \"cut_sum\": %d}}", "" if first else ",", ticks, base, pin, sum)
		first = false
		if sum > top { top = sum; fmt.eprintln("DISCORD", ticks, base, pin, sum) }
	}}}
	fmt.sbprint(b, "],\n")
}

planted :: proc(n, k, num_, den: int, seed: u64) -> Net {
	r := sy.rng_make(seed * 3571 + 29)
	e := make([dynamic]sy.Edge)
	for i in 0..<n { for j in 0..<i { if i % k != j % k && sy.rng_below(&r, den) < num_ { append(&e, sy.Edge{u16(i), u16(j), 1}) } } }
	return net_make(n, e[:])
}

tune_chroma :: proc(b: ^strings.Builder) {
	fmt.sbprint(b, "\"chroma\": [")
	s := new(sy.Chroma_Scratch)
	col: [64]u8
	first := true
	for ticks in ([?]int{4, 16, 64}) { for pin in ([?]i32{0, 2, 8}) {
		pure, bad, hyb := 0, 0, 0
		work: i64 = 0
		for k in ([?]int{3, 4, 5}) { for i in 0..<8 {
			x := planted(64, k, 1, 6 if k == 3 else 4, TUNE_SEED + u64(i))
			_, v := sy.chroma_phase(&x.g, k, ticks, pin, u64(i), col[:], s)
			if v == .COLOURED { pure += 1 }
			bad += sy.colour_conflicts(&x.g, col[:])
			w, v2 := sy.chroma_repair(&x.g, k, 2_000_000, u64(i), col[:], s)
			work += w
			if v2 == .COLOURED { hyb += 1 }
		}}
		fmt.sbprintf(b, "%s\n  {{\"ticks\": %d, \"pin\": %d, \"pure\": %d, \"conflicts\": %d, \"hybrid\": %d, \"repair_work\": %d}}", "" if first else ",", ticks, pin, pure, bad, hyb, work)
		fmt.eprintln("CHROMA", ticks, pin, pure, bad, hyb, work)
		first = false
	}}
	fmt.sbprint(b, "],\n")
}

Bus_Noise :: struct { miss, spur, jitter, drift: int } // miss, jitter out of 256 per pulse; spur out of 4096 per tick; drift: one tick every N

Bus_Run :: struct { sent, right, wrong, refused, ticks, lock_at, slips: int }

// A sender and a receiver with unrelated clocks. Jitter moves a pulse one tick either way.
bus_run :: proc(r: sy.Bus_Rule, z: Bus_Noise, seed: u64, frames: int, jump := false) -> (o: Bus_Run) {
	rng := sy.rng_make(seed * 61 + 9)
	tx: sy.Bus_Tx
	rx: sy.Bus_Rx
	F := sy.bus_frame_len(r)
	ticks := frames * F
	raw := make([]u8, ticks + 4)
	defer delete(raw)
	truth := make([][sy.BUS_CH]u8, frames)
	defer delete(truth)
	for f in 0..<frames {
		for ch in 0..<sy.BUS_CH { truth[f][ch] = u8(sy.rng_below(&rng, 16)) }
		tx.sym = truth[f]
		for k in 0..<F {
			line := sy.bus_send(&tx, r)
			for ch in 0..<sy.BUS_CH {
				if sy.rng_below(&rng, 4096) < z.spur { raw[f * F + k] |= 1 << uint(ch) }
				if (line >> uint(ch)) & 1 == 0 || sy.rng_below(&rng, 256) < z.miss { continue }
				at := f * F + k
				if sy.rng_below(&rng, 256) < z.jitter { at = clamp(at + (1 if sy.rng_below(&rng, 2) == 0 else -1), 0, ticks - 1) }
				raw[at] |= 1 << uint(ch)
			}
		}
	}
	start := sy.rng_below(&rng, F) // the receiver wakes up mid-frame
	o.lock_at = -1
	skew := 0
	for t := start; t < ticks; t += 1 {
		if z.drift > 0 && t % z.drift == 0 { t += 1; skew += 1; if t >= ticks { break } } // receiver clock slow: it misses a tick
		if jump && t == ticks / 2 { t += F / 3 }
		done, f := sy.bus_receive(&rx, r, raw[t])
		if rx.locked != 0 && o.lock_at < 0 { o.lock_at = t - start }
		if !done { continue }
		// the frame just finished began about F ticks ago
		idx := (t + F / 2) / F - 1
		if idx < 0 || idx >= frames { continue }
		for ch in 0..<sy.BUS_CH {
			if f.verdict[ch] != .OK { o.refused += 1 } else if f.sym[ch] == truth[idx][ch] { o.right += 1 } else { o.wrong += 1 }
		}
	}
	o.sent, o.ticks, o.slips = frames * sy.BUS_CH, ticks, int(rx.slips)
	return o
}

tune_bus :: proc(b: ^strings.Builder) {
	fmt.sbprint(b, "\"phasebus\": [")
	first := true
	for gap in 1..=u8(4) { for echo in ([?]bool{false, true}) { for lock in ([?]u8{6, 9, 12}) {
		r := sy.Bus_Rule{gap, echo, lock, 5}
		sum: Bus_Run
		for z in ([?]Bus_Noise{{}, {8, 4, 0, 0}, {4, 2, 26, 0}, {4, 2, 0, 500}, {16, 16, 13, 900}}) { for s in 0..<4 {
			x := bus_run(r, z, TUNE_SEED + u64(s), 128)
			sum.sent += x.sent; sum.right += x.right; sum.wrong += x.wrong; sum.refused += x.refused; sum.ticks += x.ticks
		}}
		fmt.sbprintf(b, "%s\n  {{\"gap\": %d, \"echo\": %v, \"lock\": %d, \"sent\": %d, \"right\": %d, \"wrong\": %d, \"refused\": %d, \"right_per_1000_ticks\": %d}}", "" if first else ",", gap, echo, lock, sum.sent, sum.right, sum.wrong, sum.refused, 1000 * sum.right / sum.ticks)
		fmt.eprintln("BUS", gap, echo, lock, sum, 1000 * sum.right / sum.ticks)
		first = false
	}}}
	fmt.sbprint(b, "]\n")
}

tune_all :: proc() -> string {
	b := strings.builder_make()
	fmt.sbprint(&b, "{\"seeds\": \"1..12, tuning only\",\n")
	tune_ent(&b)
	tune_cp(&b)
	tune_gain(&b)
	tune_discord(&b)
	tune_chroma(&b)
	tune_bus(&b)
	fmt.sbprint(&b, ",\"symmetria_extra_shift_spread_sums\": [")
	for extra in 0..<u32(5) {
		sum := 0
		for shape in ([?]Shape{.STAR, .COMPLETE, .SPARSE, .DENSE, .WEIGHTED, .HUBS}) { for k in 0..<8 { x := net_shape(shape, 48, TUNE_SEED + u64(k)); sum += symmetria_spread(&x, EDGE_BASE, TUNE_SEED + u64(k), 1024, extra) } }
		fmt.sbprintf(&b, "%s%d", "" if extra == 0 else ", ", sum)
		fmt.eprintln("SYM", extra, sum)
	}
	fmt.sbprint(&b, "]")
	best, rows := tune_coord()
	fmt.sbprint(&b, ",\"conductorless\": {\"columns\": \"guard resend beat run_ticks collisions messages score\", \"rows\": [")
	for x, i in rows { fmt.sbprintf(&b, "%s%v", ", " if i > 0 else "", x); fmt.eprintln("CD", x) }
	fmt.sbprint(&b, "]}\n}\n")
	fmt.eprintln("CD best", best)
	return strings.to_string(b)
}
