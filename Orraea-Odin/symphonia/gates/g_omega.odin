package symphonia_gates

import "core:fmt"
import sy "../src"

g14 :: proc() -> ^Gate {
	g := gate_make("G14", "PHASEBUS symbol and channel integrity")
	Case :: struct { name: string, z: Bus_Noise, jump: bool }
	for c in ([?]Case{{"clean", {}, false}, {"missing_3pct", {8, 0, 0, 0}, false}, {"spurious", {0, 8, 0, 0}, false}, {"jitter_10pct", {0, 0, 26, 0}, false}, {"clock_drift_1_in_500", {0, 0, 0, 500}, false}, {"all_together", {8, 8, 13, 900}, false}, {"abrupt_jump", {2, 2, 0, 0}, true}, {"saturated_line", {0, 1024, 0, 0}, false}}) {
		for r, which in ([2]sy.Bus_Rule{BUS, BUS_ECHO}) {
			sum: Bus_Run
			unlocked := 0
			for k in 0..<16 {
				x := bus_run(r, c.z, E + u64(k), 128, c.jump)
				sum.sent += x.sent; sum.right += x.right; sum.wrong += x.wrong; sum.refused += x.refused; sum.ticks += x.ticks; sum.slips += x.slips
				if x.lock_at < 0 { unlocked += 1 } else { sum.lock_at = max(sum.lock_at, x.lock_at) }
			}
			row(g, fmt.tprintf("%s_%s_sent_right_wrong_refused_slips_slowest_lock_never_locked", c.name, "single" if which == 0 else "echo"), {sum.sent, sum.right, sum.wrong, sum.refused, sum.slips, sum.lock_at, unlocked})
			if c.name == "clean" { must(g, sum.wrong == 0 && sum.right * 100 >= sum.sent * 95, "a clean line loses or corrupts symbols") }
			if which == 1 && c.name != "saturated_line" { must(g, sum.wrong * 1000 <= sum.right, "echo mode accepts more than 1 wrong symbol in 1000") }
			if c.name == "abrupt_jump" { must(g, sum.right * 100 >= sum.sent * 60, "no recovery after an abrupt jump") }
		}
	}
	// whole orders under noise: the check byte decides
	sent, got, forged := 0, 0, 0
	r := sy.rng_make(E)
	for k in 0..<4000 {
		o := sy.Bus_Order{period = u16(sy.rng_below(&r, 4096)), due = u16(sy.rng_below(&r, 4096)), task = u8(k & 15), flags = 2, epoch = u8(k)}
		b, st := sy.order_pack(o)
		if st != .OK { continue }
		sent += 1
		for _ in 0..<sy.rng_below(&r, 4) { b[sy.rng_below(&r, 6)] ~= 1 << uint(sy.rng_below(&r, 8)) }
		p, ok := sy.order_unpack(b)
		if ok { got += 1; if p != o { forged += 1 } }
	}
	row(g, "orders_with_0_to_3_flipped_bits_sent_accepted_wrong", {sent, got, forged})
	must(g, forged == 0, "up to three flipped bits passed the check byte")
	_, st := sy.order_pack({period = 4096})
	must(g, st == .REFUSED_CAPACITY, "an oversized order was packed")
	// what the alternatives cost for the same nibbles: state bytes, ticks and line-ticks per delivered symbol
	F := sy.bus_frame_len(BUS)
	row(g, "phasebus_ticks_per_frame__data_symbols__receiver_bytes__line_reads_per_symbol", {F, 4, size_of(sy.Bus_Rx), F / 4})
	row(g, "by_design_explicit_u8_message_ticks_per_symbol__bytes__reads", {1, 1, 1})
	row(g, "by_design_bitmask_channel_4_lines_ticks_per_symbol__bytes__reads", {1, 1, 1})
	row(g, "by_design_bounded_queue_16_ticks_per_symbol__bytes__ops", {1, 24, 4})
	row(g, "by_design_timestamped_event_ticks_per_symbol__bytes__reads", {1, 9, 1})
	want(g, F / 4 <= 4, "phase coding needs far more work per symbol than an explicit message; it only fits pulse-only links")
	return g
}

g15 :: proc() -> ^Gate {
	g := gate_make("G15", "COUNTERPOINT overlapping relationships")
	names := [3]string{"coprime", "shared_factors_6_12_9_18", "shared_factors_8_12_20_30"}
	for set, i in CP_SETS {
		a, b: Cp_Run
		full, blind: Tally
		for k in 0..<16 {
			w := cp_world(E + u64(k), set, 16)
			x := cp_run(CP, w, E + u64(k), 1024)
			merge(&a.member, x.member); merge(&a.event, x.event)
			y := cp_run(CP_OLD, w, E + u64(k), 1024)
			merge(&b.member, y.member); merge(&b.event, y.event)
			f, bl := cp_full_run(w, E + u64(k), 1024)
			merge(&full, f); merge(&blind, bl)
			free_all(context.temp_allocator)
		}
		row(g, fmt.tprintf("%s_f1_permille_compact_members_events__inherited_weights_members_events__full_members__phase_blind_events", names[i]), {f1(a.member), f1(a.event), f1(b.member), f1(b.event), f1(full), f1(blind)})
		row(g, fmt.tprintf("%s_member_right_false_missed", names[i]), {a.member.tp, a.member.fp, a.member.fn})
		must(g, f1(a.member) >= (950 if i == 0 else 850), fmt.aprintf("%s: membership F1 below its bar", names[i]))
	}
	row(g, "bytes_per_context_compact__full", {size_of(sy.Cp_Table), size_of(sy.Cp_Full)})
	// recall with learning off
	right, wrong, unsure, changed, slow := 0, 0, 0, 0, 0
	for k in 0..<24 {
		c := new(sy.Counterpoint, context.temp_allocator)
		ws: [2]Cp_World
		r := sy.rng_make(E + u64(k))
		for ctx in 0..<2 {
			ws[ctx] = cp_world(E + u64(500 + k * 2 + ctx), {7, 11, 13, 17}, 16)
			c.live = u8(ctx)
			for p, ch in ws[ctx].period { _ = sy.cp_set_channel(c, ch, p, 0) }
			for t in 0..<512 { sy.cp_observe(c, CP, flip_bits(&r, cp_truth(&ws[ctx], t), 8)) }
		}
		before := c.table
		pick := k % 2
		for ch in 0..<4 { c.phase[ch] = 0 }
		sy.cp_recall_reset(c)
		st := sy.Status.UNRESOLVED
		t := 0
		for ; t < 256 && st != .OK; t += 1 { st = sy.cp_recall_observe(c, CP, flip_bits(&r, cp_truth(&ws[pick], t), 8), 24) }
		if st != .OK { unsure += 1 } else if int(c.live) == pick { right += 1; slow = max(slow, t) } else { wrong += 1 }
		if c.table != before { changed += 1 }
	}
	row(g, "recall_learning_off_right_wrong_unsure_slowest_ticks", {right, wrong, unsure, slow}); num(g, "recall_changed_tables", changed)
	must(g, right >= 22 && wrong == 0 && changed == 0, "recall with learning off is unreliable or not read-only")
	// removal: a member that stops following is dropped; coincidence only: two channels that share every tick
	c := new(sy.Counterpoint)
	_ = sy.cp_set_channel(c, 0, 10, 0)
	for t in 0..<200 { sy.cp_observe(c, CP, 3 if t % 10 == 4 else 0) }
	had := sy.cp_member(c, CP, 0, 0) && sy.cp_member(c, CP, 1, 0)
	gone := -1
	for t in 0..<200 { sy.cp_observe(c, CP, 1 if t % 10 == 4 else 0); if gone < 0 && !sy.cp_member(c, CP, 1, 0) { gone = t } }
	row(g, "removed_member_forgotten_after_ticks", {gone})
	must(g, had && gone > 0 && sy.cp_member(c, CP, 0, 0), "membership removal failed")
	d := new(sy.Counterpoint)
	_ = sy.cp_set_channel(d, 0, 10, 0)
	_ = sy.cp_set_channel(d, 1, 10, 0)
	for t in 0..<400 { sy.cp_observe(d, CP, 1 if t % 10 == 4 else 0) }
	num(g, "indistinguishable_channels_reported", int(sy.cp_member(d, CP, 0, 0)) + int(sy.cp_member(d, CP, 0, 1)))
	must(g, sy.cp_member(d, CP, 0, 0) == sy.cp_member(d, CP, 0, 1), "one of two identical channels was singled out")
	must(g, sy.cp_set_channel(c, 0, 65, 0) == .REFUSED_CAPACITY, "a period beyond the table was accepted")
	return g
}

cp_full_run :: proc(w0: Cp_World, seed: u64, ticks: int) -> (member, blind: Tally) {
	w := w0
	h := new(sy.Cp_Full, context.temp_allocator)
	phase: [4]u8
	rng := sy.rng_make(seed ~ 0x77)
	rate: [32]int
	for t in 0..<ticks {
		if t == ticks / 2 { for p, i in w.period { w.off[i] = (w.off[i] + 3) % int(p) } }
		if t >= ticks / 4 && t % 32 == 0 {
			for i in 0..<32 { for ch in 0..<4 {
				top: i8 = 0
				for v in h.score[i][ch][:w.period[ch]] { top = max(top, v) }
				tally(&member, top >= CP.bar, (w.member[i] >> uint(ch)) & 1 != 0)
			}}
		}
		truth := cp_truth(&w, t)
		seen := flip_bits(&rng, truth, w.noise)
		for i in 0..<32 {
			// a counter without phase can only forecast "usually on" or "usually off"
			if t >= ticks / 4 { tally(&blind, 2 * rate[i] > t, (truth >> uint(i)) & 1 != 0) }
			rate[i] += int((seen >> uint(i)) & 1)
		}
		sy.cp_full_observe(h, CP, phase, w.period, seen)
		sy.cp_tick_channels(w.period, &phase)
	}
	return
}

// --- rhythm controls: last interval, 64-bit-word autocorrelation, interval counts ---

Rhythm_Control :: enum { LAST_INTERVAL, AUTOCORRELATION, INTERVAL_COUNTS }

ent_control :: proc(k: Rhythm_Control, w0: World, seed: u64, ticks, tail: int) -> (out: Ent_Run) {
	w := w0
	rng := sy.rng_make(seed ~ 0xABCD)
	at, acc: [3]int
	quiet, last, period := 0, -1000, 0
	hist := make([]bool, ticks, context.temp_allocator)
	counts: [64]int
	best_p := 0
	for t in 0..<ticks {
		truth := world_truth(&w, &at, &acc, t)
		x := truth
		if w.burst { if quiet > 0 { quiet -= 1; x = false } else if sy.rng_below(&rng, 256) == 0 { quiet = 60 } }
		if x && sy.rng_below(&rng, 256) < w.miss { x = false }
		if !x && !truth && sy.rng_below(&rng, 256) < w.spur { x = true }
		if w.random_rate > 0 { truth = false; x = sy.rng_below(&rng, 256) < w.random_rate }
		g := false
		switch k {
		case .LAST_INTERVAL: g = period > 0 && t == last + period; out.work += 1
		case .INTERVAL_COUNTS: g = best_p > 0 && t == last + best_p; out.work += 1
		case .AUTOCORRELATION:
			// every 16 ticks pick the lag with the most agreement over the last 256 ticks, forecast by majority of 3
			if t % 16 == 0 && t >= 64 {
				top := 0
				best_p = 0
				for p in int(ENT.lo)..=int(ENT.hi) { c := 0; for u in max(p, t - 256)..<t { if hist[u] && hist[u - p] { c += 1 } }; out.work += 8; if c > top + top / 8 { top = c; best_p = p } }
				if top < 4 { best_p = 0 }
			}
			if best_p > 0 && t >= 3 * best_p { g = int(hist[t - best_p]) + int(hist[t - 2 * best_p]) + int(hist[t - 3 * best_p]) >= 2 }
			out.work += 1
		}
		if t >= tail { tally(&out.tail, g, truth); if g { out.tail_guesses += 1 } }
		hist[t] = x
		if x {
			d := t - last
			if d >= int(ENT.lo) && d <= int(ENT.hi) { period = d; counts[d] += 1; if counts[d] > counts[best_p] || best_p == 0 { best_p = d if k == .INTERVAL_COUNTS else best_p } }
			last = t
		}
	}
	return out
}

ent_table :: proc(g: ^Gate, kinds: []World_Kind, tag: string) -> (score: [World_Kind]int) {
	for kind in kinds {
		mine, old: Tally
		ctl: [Rhythm_Control]Tally
		work, firsts, declined := u64(0), 0, 0
		cw: [Rhythm_Control]u64
		for k in 0..<32 {
			s := E + u64(k)
			w := world_make(kind, s, 1024)
			x := ent_run(ENT, w, s, 1024, 512)
			merge(&mine, x.tail); work += x.work
			if x.first >= 0 { firsts += 1 }
			if x.declined { declined += 1 }
			merge(&old, ent_run(ENT_OLD, w, s, 1024, 512).tail)
			for c in Rhythm_Control { y := ent_control(c, w, s, 1024, 512); merge(&ctl[c], y.tail); cw[c] += y.work }
			free_all(context.temp_allocator)
		}
		score[kind] = f1(mine)
		if kind == .RANDOM {
			row(g, "RANDOM_false_alarms_of_16384_ticks_mine_inherited_last_autocorr_counts", {mine.fp, old.fp, ctl[.LAST_INTERVAL].fp, ctl[.AUTOCORRELATION].fp, ctl[.INTERVAL_COUNTS].fp})
			row(g, "RANDOM_streams_that_ever_forecast__streams_ending_unresolved_of_32", {firsts, declined})
			score[kind] = mine.fp
		} else {
			row(g, fmt.tprintf("%v_%s_f1_permille_mine_inherited_last_autocorr_counts", kind, tag), {f1(mine), f1(old), f1(ctl[.LAST_INTERVAL]), f1(ctl[.AUTOCORRELATION]), f1(ctl[.INTERVAL_COUNTS])})
			row(g, fmt.tprintf("%v_right_false_missed__work_per_tick_x100_mine_autocorr", kind), {mine.tp, mine.fp, mine.fn, int(work * 100 / (32 * 1024)), int(cw[.AUTOCORRELATION] * 100 / (32 * 1024))})
		}
	}
	return score
}

g16 :: proc() -> ^Gate {
	g := gate_make("G16", "Causal ENTRAINMENT prediction")
	s := ent_table(g, {.ONE, .TWO_COPRIME, .TWO_SHARED, .TWO_LOCKED, .HARMONIC, .RANDOM}, "forecast_before_event")
	must(g, s[.ONE] >= 950 && s[.TWO_COPRIME] >= 950 && s[.HARMONIC] >= 950, "forecast F1 below 0.95 on steady rhythms")
	want(g, s[.TWO_SHARED] >= 900, "rhythms that share a factor stay below F1 0.90")
	// two locked rhythms whose first beats also carry stray pulses on the missing points of their common grid
	trap := 0
	for pair in ([6][2]int{{12, 18}, {20, 30}, {30, 45}, {32, 48}, {28, 42}, {30, 40}}) {
		e := new(sy.Entrainment, context.temp_allocator)
		grid := pair[1] - pair[0]
		for t in 0..<4000 {
			_ = sy.entrain_predict(e)
			sy.entrain_observe(e, ENT, t % pair[0] == 0 || t % pair[1] == 0 || (t < 6 * grid && t % grid == 0))
		}
		// judged by forecasts: 12 with 36 is the same stream as 12 with 18
		wrong := 0
		for t in 4000..<5000 {
			x := t % pair[0] == 0 || t % pair[1] == 0
			if (sy.entrain_predict(e) != 0) != x { wrong += 1 }
			sy.entrain_observe(e, ENT, x)
		}
		if wrong == 0 { trap += 1 }
	}
	num(g, "doctored_starts_that_end_in_1000_exact_forecasts_of_6", trap)
	must(g, trap == 6, "a false common grid was kept")
	must(g, s[.TWO_LOCKED] >= 900, "locked 2:3 and 3:4 pairs stay below F1 0.90")
	must(g, s[.RANDOM] * 100 <= 16384, "more than 1 percent false alarms on random streams")
	// causality: changing the future must not change the past forecasts
	bad := 0
	for k in 0..<8 {
		a, b := new(sy.Entrainment), new(sy.Entrainment)
		r := sy.rng_make(E + u64(k))
		for t in 0..<400 {
			if sy.entrain_predict(a) != sy.entrain_predict(b) { bad += 1; break }
			x := t % 13 == 5
			sy.entrain_observe(a, ENT, x)
			sy.entrain_observe(b, ENT, x if t < 399 else sy.rng_below(&r, 2) == 0)
		}
		if a.fired != b.fired { bad += 1 }
	}
	num(g, "forecasts_that_changed_with_the_future", bad)
	must(g, bad == 0, "a forecast depended on the event it forecasts")
	// two sources a full half-period apart are one rhythm of half the period: only the short one can be reported
	e := new(sy.Entrainment)
	for t in 0..<600 { _ = sy.entrain_predict(e); sy.entrain_observe(e, ENT, t % 24 == 3 || t % 24 == 15) }
	n, p0 := 0, 0
	for p in e.pred { if p.conf > 0 { n += 1; p0 = int(p.period) } }
	row(g, "two_24s_half_apart_reported_count_and_period", {n, p0})
	must(g, n == 1 && p0 == 12, "an indistinguishable pair was reported as two rhythms")
	// too long for the bank, and constantly on: both must be declined
	q := new(sy.Entrainment)
	for t in 0..<2000 { _ = sy.entrain_predict(q); sy.entrain_observe(q, ENT, t % 97 == 0) }
	d := new(sy.Entrainment)
	fires := 0
	for t in 0..<2000 { if sy.entrain_predict(d) != 0 { fires += 1 }; sy.entrain_observe(d, ENT, true); _ = t }
	num(g, "period_97_status", fmt.tprint(sy.entrain_status(q))); num(g, "always_on_status", fmt.tprint(sy.entrain_status(d)))
	must(g, sy.entrain_status(q) == .UNRESOLVED && sy.entrain_status(d) == .TOO_DENSE, "an unsupported stream was not declined")
	num(g, "always_on_forecasts", fires)
	return g
}

g17 :: proc() -> ^Gate {
	g := gate_make("G17", "Missing and spurious pulse recovery")
	s := ent_table(g, {.NOISY, .BURST}, "forecast_before_event")
	must(g, s[.NOISY] >= 900, "F1 below 0.90 at 25 percent missing pulses")
	want(g, s[.BURST] >= 900, "60-tick blackouts keep F1 below 0.90: the confidence ceiling that ends dead rhythms early also ends blacked-out ones")
	return g
}

g18 :: proc() -> ^Gate {
	g := gate_make("G18", "Drift and regime-change adaptation")
	s := ent_table(g, {.DRIFT, .SHIFTED, .SWAP}, "tail_includes_the_change")
	want(g, s[.DRIFT] >= 900, "a drift of one tick in 16 periods stays below F1 0.90")
	must(g, s[.SHIFTED] >= 700 && s[.SWAP] >= 700, "adaptation after a change is below F1 0.70")
	// ticks from the change until forecasts are right three times running
	for kind in ([2]World_Kind{.SHIFTED, .SWAP}) {
		slow := make([dynamic]int, context.temp_allocator)
		for k in 0..<32 {
			w := world_make(kind, E + u64(k), 1024)
			e := new(sy.Entrainment, context.temp_allocator)
			at, acc: [3]int
			good, when_ := 0, -1
			for t in 0..<1024 {
				x := world_truth(&w, &at, &acc, t)
				hit := sy.entrain_predict(e) != 0
				if t >= 512 && when_ < 0 { if x && hit { good += 1 } else if x != hit { good = 0 }; if good == 3 { when_ = t - 512 } }
				sy.entrain_observe(e, ENT, x)
			}
			append(&slow, when_)
		}
		num(g, fmt.tprintf("%v_median_ticks_to_three_right_forecasts", kind), median(slow[:]))
	}
	return g
}

g19_21 :: proc() -> (a, b, c: ^Gate) {
	a = gate_make("G19", "CONDUCTORLESS convergence")
	b = gate_make("G20", "Collision safety")
	c = gate_make("G21", "Liveness and fairness")
	T :: 24000
	Case :: struct { name: string, loss, dup, lo, hi: u8, offset: int, drift, churn: bool, from, to, num_, den: int }
	total_coll, total_run, total_blind := 0, 0, 0
	for k in ([?]Case{
		{"perfect_links", 0, 0, 1, 1, 0, false, false, 0, 0, 1, 8},
		{"offset_16_drift", 0, 0, 1, 3, 16, true, false, 0, 0, 1, 8},
		{"loss_10pct_dup_10pct_delay_1_to_9", 26, 26, 1, 9, 16, true, false, 0, 0, 1, 8},
		{"loss_30pct", 77, 0, 1, 4, 16, true, false, 0, 0, 1, 8},
		{"offset_100000", 0, 0, 1, 3, 100_000, true, false, 0, 0, 1, 8},
		{"churn", 13, 13, 1, 4, 16, true, true, 0, 0, 1, 8},
		{"partition_8000_to_16000", 13, 13, 1, 4, 16, true, false, 8000, 16000, 1, 8},
		{"crowded_more_neighbours_than_slots", 13, 0, 1, 3, 16, true, false, 0, 0, 1, 2},
	}) {
		conv := make([dynamic]int)
		coll, run, fair_min, starved, wait, msgs, never, rec, cut_run := 0, 0, 1000, 0, 0, 0, 0, 0, 0
		RUNS :: 12
		for s in 0..<RUNS {
			w := cd_world(24, k.num_, k.den, E + u64(s))
			w.loss, w.dup, w.delay_lo, w.delay_hi, w.offset, w.drift, w.churn, w.cut_from, w.cut_to = k.loss, k.dup, k.lo, k.hi, k.offset, k.drift, k.churn, k.from, k.to
			x := cd_run(CD, w, E + u64(s), T)
			append(&conv, x.converged)
			if x.converged < 0 { never += 1 }
			coll += x.collisions
			total_blind += x.blind
			msgs += x.msgs
			fair_min = min(fair_min, fairness(x.ran[:24]))
			wait = max(wait, x.waits)
			for v in x.ran[:24] { run += v; if v == 0 { starved += 1 } }
			if k.to > 0 { cut_run += x.cut_runs; rec = max(rec, x.recovered if x.recovered >= 0 else T) }
		}
		total_coll += coll
		total_run += run
		row(a, fmt.tprintf("%s_median_tick_settled__never_of_12", k.name), {median(conv[:]), never})
		row(b, fmt.tprintf("%s_run_ticks__collisions", k.name), {run, coll})
		row(c, fmt.tprintf("%s_worst_fairness_permille__nodes_that_never_ran_of_288__longest_wait__messages", k.name), {fair_min, starved, wait, msgs})
		if k.to > 0 { row(c, "partition_run_ticks_during_cut__slowest_full_recovery_ticks", {cut_run, rec}); must(c, rec < T, "a node never ran again after reconnection") }
		if !k.churn && k.den == 8 { must(a, never == 0, fmt.aprintf("%s: some run never settled", k.name)); must(c, starved == 0, fmt.aprintf("%s: a node starved", k.name)) }
		if k.den == 2 { want(c, starved == 0, "with more neighbours than slots some nodes starve") }
	}
	must(b, total_coll == 0 && total_run > 100_000, "two conflicting nodes ran together, or nothing ran")
	num(b, "collisions_if_the_clock_check_is_left_out", total_blind)
	must(b, total_blind > 0, "the clock check was never needed, so this gate proves little")
	for k in Control {
		sum: Control_Run
		sum.fair = 1000
		for s in 0..<12 { w := cd_world(24, 1, 8, E + u64(s)); x := control_run(k, CD, w, E + u64(s), T); sum.run_ticks += x.run_ticks; sum.msgs += x.msgs; sum.collisions += x.collisions; sum.fair = min(sum.fair, x.fair) }
		row(c, fmt.tprintf("control_%v_run_ticks__messages__collisions__worst_fairness", k), {sum.run_ticks, sum.msgs, sum.collisions, sum.fair})
		if k == .UNCHECKED_COLOURING { must(b, sum.collisions > 0, "the unchecked control should collide"); num(b, "unchecked_colouring_control_collisions", sum.collisions) }
	}
	return
}

g22 :: proc() -> ^Gate {
	g := gate_make("G22", "SYMMETRIA conservation")
	bad_sum, bad_edge, bad_mod, dropped := 0, 0, 0, 0
	wins := [2]int{}
	for s in ([?]Shape{.STAR, .COMPLETE, .DENSE, .SPARSE, .WEIGHTED, .TWO_PARTS}) {
		spreads: [3]int
		for k in 0..<12 {
			x := net_shape(s, 48, E + u64(k))
			o := osc_make(u8, 48, E + u64(k))
			for mode in 0..<2 {
				t := sy.Symmetria{store = .EDGE if mode == 0 else .SPARSE, res = make([]i32, x.g.m), shift = make([]u8, x.g.m), delta = make([]i32, 48), table = make([]sy.Residual_Slot, 256)}
				_ = sy.symmetria_gains(&t, &x.g, EDGE_BASE)
				tot := make([]i64, 48)
				start, mod0: i64
				for p, i in o.phase { tot[i] = i64(p); start += i64(p) }
				mod0 = start & 255
				for step in 0..<1024 {
					if mode == 0 && step < 64 {
						// each edge: force + old residual == moved * 2^shift + new residual
						old := make([]i32, x.g.m, context.temp_allocator)
						copy(old, t.res)
						f := make([]i32, x.g.m, context.temp_allocator)
						for e, j in x.edges { f[j] = i32(e.w) * sy.tri8(u8(tot[e.v]) - u8(tot[e.u])) }
						sy.symmetria_step(&t, &x.g, tot)
						for j in 0..<x.g.m { q := sy.round_shift(old[j] + f[j], u32(t.shift[j])); if t.res[j] + q << t.shift[j] != old[j] + f[j] { bad_edge += 1 } }
					} else { sy.symmetria_step(&t, &x.g, tot) }
					sum, wrap: i64
					for v in tot { sum += v; wrap += i64(u8(v)) }
					d: i64
					for v in t.delta { d += i64(v) }
					if sum != start || d != 0 { bad_sum += 1 }
					if wrap & 255 != mod0 { bad_mod += 1 }
				}
				q := osc_make(u8, 48, 1)
				for v, i in tot { q.phase[i] = u8(v) }
				spreads[mode] += sy.arc_spread(q.phase)
				dropped += int(t.dropped)
				free_all(context.temp_allocator)
			}
			sp, _, _ := settle(u8, &x, .LOCAL_DEGREE, GAIN_BASE, E + u64(k), 1024)
			spreads[2] += sp
		}
		row(g, fmt.tprintf("%v_spread_sums_edge_store__sparse_store__local_node_gain", s), spreads[:])
		if spreads[0] < spreads[2] { wins[0] += 1 } else if spreads[0] > spreads[2] { wins[1] += 1 }
	}
	row(g, "families_where_conservative_or_node_gain_syncs_tighter", wins[:])
	num(g, "sum_violations", bad_sum); num(g, "edge_identity_violations", bad_edge); num(g, "wrapped_sum_violations", bad_mod); num(g, "sparse_store_remainders_dropped", dropped)
	must(g, bad_sum + bad_edge + bad_mod == 0, "a conservation law failed")
	want(g, wins[0] > wins[1], "conservative exchange keeps exact custody but does not sync tighter than local node gain")
	return g
}

g23 :: proc() -> ^Gate {
	g := gate_make("G23", "TEMPOLOGOS congruence compatibility")
	bad, met, never := 0, 0, 0
	for p in 1..=24 { for q in 1..=24 { for a in 0..<p { for b in 0..<q {
		r, st := sy.atom_and({u64(p), u64(a)}, {u64(q), u64(b)})
		first := -1
		for t in 0..<p * q { if t % p == a && t % q == b { first = t; break } }
		if first < 0 { never += 1; if st != .REFUSED_INCOMPATIBLE { bad += 1 } } else {
			met += 1
			l := p * q / int(sy.gcd(u64(p), u64(q)))
			if st != .OK || int(r.offset) != first || int(r.period) != l { bad += 1 }
		}
	}}}}
	// large periods, checked by substitution
	r := sy.rng_make(E)
	big, big_bad, over := 0, 0, 0
	for _ in 0..<20000 {
		p, q := 1 + sy.rng_u64(&r) % (1 << 22), 1 + sy.rng_u64(&r) % (1 << 22)
		x, st := sy.atom_and({p, sy.rng_u64(&r) % p}, {q, 0})
		_ = x
		a, b := sy.rng_u64(&r) % p, u64(0)
		t := sy.rng_u64(&r) % (1 << 40)
		a, b = t % p, t % q // guaranteed to meet at t
		y, st2 := sy.atom_and({p, a}, {q, b})
		if st == .REFUSED_CAPACITY || st2 == .REFUSED_CAPACITY { over += 1; continue }
		big += 1
		if st2 != .OK || y.offset % p != a || y.offset % q != b || y.offset >= y.period || t % y.period != y.offset { big_bad += 1 }
	}
	row(g, "exhaustive_pairs_meeting__never_meeting__mismatches", {met, never, bad})
	row(g, "large_pairs_checked__mismatches__refused_over_capacity", {big, big_bad, over})
	must(g, bad + big_bad == 0, "a congruence was solved wrongly")
	return g
}

// Independent reference: evaluates the expression from its definition at every tick, with remainders.
tl_reference :: proc(e: ^sy.Tl_Expr, root, ticks: int) -> []bool {
	val := make([][]bool, e.count, context.temp_allocator)
	for i in 0..=root {
		n := e.node[i]
		v := make([]bool, ticks, context.temp_allocator)
		armed := false
		for t in 0..<ticks {
			switch n.op {
			case .ATOM: v[t] = u64(t) % n.x == n.y
			case .WINDOW: v[t] = (u64(t) + n.x - n.y) % n.x < n.z
			case .NEVER:
			case .AND, .GATE, .LOCK: v[t] = val[n.a][t] && val[n.b][t]
			case .OR: v[t] = val[n.a][t] || val[n.b][t]
			case .NOT: v[t] = !val[n.a][t]
			case .SEQUENCE:
				v[t] = armed && val[n.b][t]
				if v[t] { armed = false }
				if val[n.a][t] { armed = true }
			}
		}
		val[i] = v
	}
	return val[root]
}

random_expr :: proc(r: ^sy.Rng, e: ^sy.Tl_Expr, only_atoms: bool) -> int {
	e^ = {}
	leaves := 2 + sy.rng_below(r, 4)
	for _ in 0..<leaves {
		p := 2 + sy.rng_below(r, 23)
		if !only_atoms && sy.rng_below(r, 4) == 0 { _, _ = sy.tl_add(e, .WINDOW, x = u64(p), y = u64(sy.rng_below(r, p)), z = u64(1 + sy.rng_below(r, p))) } else { _, _ = sy.tl_add(e, .ATOM, x = u64(p), y = u64(sy.rng_below(r, p))) }
	}
	id := leaves - 1
	extra := 1 + sy.rng_below(r, 5)
	for _ in 0..<extra {
		ops := [?]sy.Op{.AND, .OR, .OR, .GATE, .NOT, .SEQUENCE}
		op := ops[sy.rng_below(r, 4 if only_atoms else 6)]
		a, b := sy.rng_below(r, int(e.count)), sy.rng_below(r, int(e.count))
		id, _ = sy.tl_add(e, op, a, b if op != .NOT else 0)
	}
	return id
}

g24 :: proc() -> ^Gate {
	g := gate_make("G24", "Temporal algebra reference parity")
	r := sy.rng_make(E)
	T :: 4096
	same, bad, refused, folded, jumps, jump_bad, shifts, shift_bad := 0, 0, 0, 0, 0, 0, 0, 0
	poll, comp := 0, 0
	for k in 0..<3000 {
		e: sy.Tl_Expr
		root := random_expr(&r, &e, k % 2 == 0)
		p: sy.Tl_Prog
		_, st := sy.tl_compile(&e, root, &p)
		if st != .OK { refused += 1; continue }
		want_v := tl_reference(&e, root, T)
		ok := true
		q := p
		for t in 0..<T { if sy.tl_tick(&p) != want_v[t] { ok = false; break } }
		if ok { same += 1 } else { bad += 1 }
		poll += int(e.count); comp += int(p.codes)
		if q.union_only {
			folded += 1
			t := 0
			for t < T {
				skip, s2 := sy.tl_next(&q, T)
				next := t
				for next < T && !want_v[next] { next += 1 }
				if s2 != .OK { if next < T { jump_bad += 1 }; break }
				if t + int(skip) != next && t + int(skip) < T { jump_bad += 1; break }
				t += int(skip) + 1
				jumps += 1
			}
		}
		by := u64(sy.rng_below(&r, 60))
		if id, s3 := sy.tl_shift(&e, root, by); s3 == .OK {
			ref := tl_reference(&e, id, 2048)
			sp: sy.Tl_Prog
			if _, s4 := sy.tl_compile(&e, id, &sp); s4 == .OK {
				shifts += 1
				for t in 0..<2048 { v := sy.tl_tick(&sp); if v != ref[t] || (t >= int(by) && v != want_v[t - int(by)]) { shift_bad += 1; break } }
			}
		}
		if k % 64 == 0 { free_all(context.temp_allocator) }
	}
	comp_bad := 0
	for p in 1..=12 { for a in 0..<p { for q in 1..=12 { for b in 0..<q {
		c, st := sy.atom_compose({u64(p), u64(a)}, {u64(q), u64(b)})
		n := 0
		for t in 0..<p * q * 2 { if t % q == b { if (n % p == a) != (u64(t) % c.period == c.offset) || st != .OK { comp_bad += 1 }; n += 1 } else if u64(t) % c.period == c.offset { comp_bad += 1 } }
	}}}}
	row(g, "expressions_equal_to_reference_over_4096_ticks__different__refused", {same, bad, refused})
	row(g, "folded_to_countdowns__event_jumps__jump_mismatches", {folded, jumps, jump_bad})
	row(g, "shifted_expressions__mismatches", {shifts, shift_bad}); num(g, "compose_mismatches", comp_bad)
	row(g, "average_nodes_x100_source__compiled", {100 * poll / 3000, 100 * comp / 3000})
	must(g, bad + jump_bad + shift_bad + comp_bad == 0 && same > 2000, "a compiled schedule differs from the reference")
	// lock refuses what can never meet; and says why
	e: sy.Tl_Expr
	a, _ := sy.tl_add(&e, .ATOM, x = 12, y = 1)
	b, _ := sy.tl_add(&e, .ATOM, x = 18, y = 2)
	c, _ := sy.tl_add(&e, .LOCK, a, b)
	p: sy.Tl_Prog
	rec, st := sy.tl_compile(&e, c, &p)
	num(g, "lock_of_12_1_and_18_2", fmt.tprintf("%v, incompatible pairs %d", st, rec.incompatible))
	must(g, st == .REFUSED_INCOMPATIBLE && rec.incompatible == 1, "an impossible lock was accepted")
	return g
}

g25 :: proc() -> ^Gate {
	g := gate_make("G25", "Overflow, capacity and budget refusal")
	n := 0
	ck :: proc(g: ^Gate, n: ^int, ok: bool, what: string) { n^ += 1; must(g, ok, what) }
	_, s1 := sy.atom_and({1 << 39, 0}, {(1 << 39) - 1, 0})
	ck(g, &n, s1 == .REFUSED_CAPACITY, "joint period above 2^40 accepted")
	_, s2 := sy.atom_make(0, 0)
	_, s3 := sy.atom_make(1 << 41, 0)
	ck(g, &n, s2 == .REFUSED_CAPACITY && s3 == .REFUSED_CAPACITY, "bad atom period accepted")
	_, s4 := sy.atom_compose({1 << 30, 0}, {1 << 30, 0})
	ck(g, &n, s4 == .REFUSED_CAPACITY, "composition above capacity accepted")
	// union beyond the fold limit falls back to a program, a too-large program is refused
	e: sy.Tl_Expr
	id := 0
	for i in 0..<15 { x, _ := sy.tl_add(&e, .ATOM, x = 40 + u64(i), y = 1); if i > 0 { id, _ = sy.tl_add(&e, .OR, id, x) } else { id = x } }
	p: sy.Tl_Prog
	_, s5 := sy.tl_compile(&e, id, &p)
	ref := tl_reference(&e, id, 3000)
	same := true
	for t in 0..<3000 { if sy.tl_tick(&p) != ref[t] { same = false } }
	ck(g, &n, s5 == .OK && same && !p.union_only, "a wide union did not fall back to lazy evaluation")
	for { _, st := sy.tl_add(&e, .NOT, 0); if st != .OK { ck(g, &n, st == .REFUSED_CAPACITY, "expression overflow accepted"); break } }
	q: sy.Tl_Prog
	_ = compile_atom(&q, 1000, 999)
	_, s6 := sy.tl_next(&q, 10)
	ck(g, &n, s6 == .REFUSED_BUDGET, "a jump beyond the budget was made")
	heavy := net_make(4, []sy.Edge{{0, 1, 32767}, {0, 2, 32767}, {0, 3, 32767}})
	o := osc_make(u16, 4, 1)
	ck(g, &n, sy.cadence_set(&o, &heavy.g, .LOCAL_DEGREE, 0) == .REFUSED_OVERFLOW, "forces beyond 30 bits accepted")
	bufs := net_make(2, []sy.Edge{{0, 1, 1}})
	ck(g, &n, sy.graph_build(&bufs.g, 2, []sy.Edge{{0, 0, 1}}, make([]u32, 3), make([]u16, 2), make([]i16, 2), make([]u32, 2)) == .REFUSED_INPUT, "self loop accepted")
	ck(g, &n, sy.graph_build(&bufs.g, 2, []sy.Edge{{0, 1, 1}, {1, 0, 1}}, make([]u32, 3), make([]u16, 4), make([]i16, 4), make([]u32, 4)) == .REFUSED_INPUT, "repeated edge accepted")
	ck(g, &n, sy.graph_build(&bufs.g, 2, []sy.Edge{{0, 1, 1}}, make([]u32, 3), make([]u16, 1), make([]i16, 2), make([]u32, 2)) == .REFUSED_CAPACITY, "short buffer accepted")
	en: sy.Entrainment
	r := ENT; r.hi = 65
	ck(g, &n, sy.entrain_init(&en, r) == .REFUSED_INPUT, "period range beyond the bank accepted")
	c := new(sy.Conductor)
	cr := CD; cr.guard = 16
	ck(g, &n, sy.cd_init(c, cr, 1) == .REFUSED_INPUT, "guard that fills the slot accepted")
	_ = sy.cd_init(c, CD, 1)
	ck(g, &n, sy.cd_add(c, CD, 32, 0) == .REFUSED_CAPACITY && sy.cd_connect(c, 0, 1) == .REFUSED_INPUT, "unknown node accepted")
	m := new(sy.Metamorph)
	ck(g, &n, sy.meta_init(m, META, 33) == .REFUSED_CAPACITY, "too many features accepted")
	// a full message queue drops messages and counts them, and safety holds
	w := cd_world(32, 1, 2, E)
	w.delay_lo, w.delay_hi, w.offset, w.drift = 100, 200, 16, true
	x := cd_run(CD, w, E, 12000)
	row(g, "flooded_queue_dropped__collisions", {x.overflow, x.collisions})
	ck(g, &n, x.overflow > 0 && x.collisions == 0, "a flooded queue was not counted or broke safety")
	// phase and message numbering across the 32-bit clock wrap
	z := new(sy.Conductor)
	_ = sy.cd_init(z, CD, E)
	_ = sy.cd_add(z, CD, 0, max(u32) - 3000)
	_ = sy.cd_add(z, CD, 1, max(u32) - 2995)
	_ = sy.cd_connect(z, 0, 1)
	one: [32]u8
	for &v in one { v = 1 }
	both, after := 0, 0
	for t in 0..<9000 { sy.cd_tick(z, CD, one[:]); a, b := sy.cd_may_run(z, CD, 0), sy.cd_may_run(z, CD, 1); if a && b { both += 1 }; if t > 4000 && (a || b) { after += 1 } }
	row(g, "clock_wrap_joint_runs__run_ticks_after_wrap", {both, after})
	ck(g, &n, both == 0 && after > 100, "the 32-bit clock wrap broke coordination")
	// a node whose clock is set back must restart; it stops at once, never overlaps and runs again
	back_both, back_runs, at_once := 0, 0, true
	for _ in 0..<20 {
		old := z.node[1].clock
		sy.cd_remove(z, 1)
		_ = sy.cd_add(z, CD, 1, old - 5000)
		_ = sy.cd_connect(z, 0, 1)
		if sy.cd_may_run(z, CD, 1) { at_once = false }
		for t in 0..<4000 { sy.cd_tick(z, CD, one[:]); a, b := sy.cd_may_run(z, CD, 0), sy.cd_may_run(z, CD, 1); if a && b { back_both += 1 }; if b && t > 2000 { back_runs += 1 } }
	}
	row(g, "clock_set_back_20_times_joint_runs__later_run_ticks", {back_both, back_runs})
	ck(g, &n, at_once && back_both == 0 && back_runs > 1000, "a clock set back broke coordination")
	num(g, "refusals_checked", n)
	return g
}

compile_atom :: proc(p: ^sy.Tl_Prog, period, offset: u64) -> sy.Status {
	e: sy.Tl_Expr
	id, _ := sy.tl_add(&e, .ATOM, x = period, y = offset)
	_, st := sy.tl_compile(&e, id, p)
	return st
}
