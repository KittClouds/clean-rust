package main

import al "../src"
import "../cold"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"

// Seed blocks. Thresholds and benchmark settings were chosen on other seeds (trials/).
SEED_WORLD :: u64(100)
SEED_NOISY :: u64(500)
SEED_NOISE :: u64(900)
SEED_REGIME :: u64(300)
SEED_BOUNDARY :: u64(41)
SEED_PROP :: u64(12)
SEED_SCREEN :: u64(2000)
SEED_PAIRS :: u64(4001)
SEED_KINDS :: u64(7001)

Run :: struct {
	eco:     al.Ecology,
	obs:     [al.CAP]al.Obs,
	bench:   al.Bench,
	ledger:  al.Ledger,
	records: [dynamic]al.Act_Law_Receipt_64,
	raw:     strings.Builder,
	gate:    string,
	checks:  int,
	failed:  int,
	total:   int,
	bad:     int, // gates failed
}

check :: proc(r: ^Run, ok: bool, what: string, args: ..any) {
	r.checks += 1
	if ok {return}
	r.failed += 1
	if r.failed <= 5 {
		fmt.printf("  FAIL %s: ", r.gate)
		fmt.printfln(what, ..args)
	}
}

end_gate :: proc(r: ^Run, name: string) {
	fmt.printfln("%s %s checks=%d failures=%d", "PASS" if r.failed == 0 else "FAIL", name, r.checks, r.failed)
	r.total += r.checks
	r.bad += int(r.failed > 0)
	r.checks, r.failed = 0, 0
}

keep :: proc(r: ^Run, rec: al.Act_Law_Receipt_64) {
	append(&r.records, rec)
}

// ---- raw JSON, the input of the independent checker ----

emit :: proc(r: ^Run, format: string, args: ..any) {fmt.sbprintf(&r.raw, format, ..args)}

emit_atoms :: proc(r: ^Run, atoms: []al.Law_Atom) {
	emit(r, "[")
	for a, i in atoms {
		emit(r, "%s[%d,%d,%d,%d,", "," if i > 0 else "", int(a.grammar), al.law_var(a), al.law_flag(a), a.mask)
		emit(r, "%d,%d,%d,%d]", a.lo, a.hi, a.m, a.b)
	}
	emit(r, "]")
}

emit_ints :: proc(r: ^Run, v: []i64) {
	emit(r, "[")
	for x, i in v {emit(r, "%s%d", "," if i > 0 else "", x)}
	emit(r, "]")
}

emit_state :: proc(r: ^Run, name: string) {
	c := &r.eco
	emit(r, "{{\"name\":\"%s\",\"atoms\":", name)
	emit_atoms(r, c.active[:c.n_active])
	emit(r, ",\"obs\":[")
	for i in 0 ..< c.n {
		o := c.obs[i]
		emit(r, "%s[%d,%d,%d,%d,%d]", "," if i > 0 else "", o.x[0], o.x[1], o.ctx, o.y, c.e[i])
	}
	emit(r, "]}}")
}

reset :: proc(r: ^Run, obs: []al.Obs) {
	r.eco = {}
	al.observe(&r.eco, obs)
}

// ---- gates ----

gate0 :: proc(r: ^Run, track, temp: ^mem.Tracking_Allocator) {
	r.gate = "G0"
	check(r, size_of(al.Act_Law_Receipt_64) == 64 && align_of(al.Act_Law_Receipt_64) == 64 && size_of(al.Law_Atom) == 8, "layout")
	w := al.world(4)
	al.fill_world(&w, SEED_WORLD, &r.obs)
	reset(r, r.obs[:])
	al.learn(&r.eco)
	al.make_bench(1, &r.bench)
	// 10,000 hot calls, warm.
	allocs := track.total_allocation_count + temp.total_allocation_count
	g: [al.HEADS][al.DIM]i64
	bin: [16]i64
	x, y, xc, rr: [64]i32
	for i in 0 ..< 64 {x[i], y[i] = i32(i) - 32, 3 * i32(i) - 90}
	seen := u64(0)
	calls := 0
	for i in 0 ..< 1500 {
		o := r.eco.obs[i & (al.CAP - 1)]
		v, _ := al.eval_law(r.eco.active[0], o)
		m, b := al.fit_l1_affine_zero_div(x[:], y[:], xc[:], rr[:])
		bin[i & 15] = i64(i)
		top := al.wht16_int(bin)
		fold, _ := al.fold_query_checked(&r.bench.heads[i & 3], r.bench.keys[:al.SEEDS])
		s := al.exact_multihead_gated_score(&r.bench.heads[i & 3], r.bench.keys[i & 511])
		j := al.judge(&r.eco, r.eco.active[0], true)
		lhs, _ := al.verify_prop1_integer(&g, {})
		seen += u64(v) + u64(m + b) + u64(top[0]) + u64(fold[0] + s + j.delta + lhs)
		calls += 8
	}
	for _ in 0 ..< 50 {
		best := al.propose_analytic(&r.eco)
		seen += u64(best.score)
		calls += 1
	}
	// The search for two laws, from no laws at all: thousands of the calls above, and none may allocate either.
	r.eco.active, r.eco.n_active = {}, 0
	al.rebuild(&r.eco)
	found := al.refit_pairs(&r.eco)
	calls += 1
	check(r, found && al.resid_l1(&r.eco) == 0, "the pair search left %d", al.resid_l1(&r.eco))
	warm := track.total_allocation_count + temp.total_allocation_count - allocs
	check(r, calls >= 10_000 && warm == 0, "warm allocations %d over %d calls", warm, calls)
	emit(r, "\"warm\":{{\"calls\":%d,\"allocations\":%d,\"sink\":%d}},\n", calls, warm, seen & 1)
	// Conservation is checked by every receipt: a residual that was touched is refused.
	r.eco.e[7] += 1
	l: al.Ledger
	check(r, al.discover(&r.eco, &l).status == .REFUSED_CONSERVATION, "touched residual not refused")
	r.eco.e[7] -= 1
	end_gate(r, "AL-G0 layout, warm allocations, conservation refusal")
}

gate1 :: proc(r: ^Run) {
	r.gate = "G1"
	emit(r, "\"worlds\":[")
	for i in 0 ..< al.WORLDS {
		w := al.world(i)
		al.fill_world(&w, SEED_WORLD + u64(i), &r.obs)
		reset(r, r.obs[:])
		keep(r, al.discover(&r.eco, &r.ledger))
		keep(r, al.refine(&r.eco, &r.ledger))
		check(r, al.resid_l1(&r.eco) == 0, "%s residual %d", w.name, al.resid_l1(&r.eco))
		check(r, al.verify_conservation(&r.eco) == 0, "%s drift", w.name)
		check(r, r.eco.n_active == w.n_law, "%s has %d laws, wants %d", w.name, r.eco.n_active, w.n_law)
		// The laws found against the hidden function on every input there is.
		wrong, _ := al.distance(&r.eco, &w)
		check(r, wrong == 0, "%s differs on %d of 16384 inputs", w.name, wrong)
		if i > 0 {emit(r, ",\n")}
		emit_state(r, w.name)
	}
	emit(r, "],\n")
	end_gate(r, "AL-G1 nine hidden laws found and conserved")
}

gate2 :: proc(r: ^Run) {
	r.gate = "G2"
	emit(r, "\"noisy\":[")
	w := al.world(4)
	for s in 0 ..< 5 {
		floor := al.fill_noisy(&w, SEED_NOISY + u64(s), &r.obs)
		reset(r, r.obs[:])
		keep(r, al.discover(&r.eco, &r.ledger))
		before := al.resid_l1(&r.eco)
		keep(r, al.refine(&r.eco, &r.ledger))
		after := al.resid_l1(&r.eco)
		check(r, r.eco.n_active == 2, "seed %d: %d laws", s, r.eco.n_active)
		check(r, after <= floor + 64, "seed %d: residual %d, noise floor %d", s, after, floor)
		check(r, after <= before && al.verify_conservation(&r.eco) == 0, "seed %d: refinement or drift", s)
		if s > 0 {emit(r, ",\n")}
		emit(r, "{{\"floor\":%d,\"before\":%d,\"after\":%d,\"state\":", floor, before, after)
		emit_state(r, "noisy")
		emit(r, "}}")
	}
	emit(r, "],\n")
	births := 0
	for s in 0 ..< 20 {
		al.fill_pure_noise(SEED_NOISE + u64(s), s >= 10, &r.obs)
		reset(r, r.obs[:])
		keep(r, al.boundary_audit(&r.eco, &r.ledger))
		check(r, r.eco.n_active == 0, "noise seed %d gave %d laws", s, r.eco.n_active)
		births += r.eco.n_active
	}
	emit(r, "\"noise_births\":%d,\n", births)
	end_gate(r, "AL-G2 noisy composite refined to the floor, no law from noise")
}

gate3 :: proc(r: ^Run) {
	r.gate = "G3"
	w1, w3 := al.world(0), al.world(2)
	r.eco = {}
	emit(r, "\"regimes\":[")
	for wi, n in ([3]al.World{w1, w3, w1}) {
		w := wi
		al.fill_world(&w, SEED_REGIME + u64(n), &r.obs)
		rec, sheltered, born, woken := al.step_regime(&r.eco, &r.ledger, r.obs[:])
		keep(r, rec)
		check(r, al.resid_l1(&r.eco) == 0 && al.verify_conservation(&r.eco) == 0, "step %d residual", n)
		switch n {
		case 0: check(r, born == 1 && sheltered == 0 && woken == 0, "step 0: %d %d %d", sheltered, born, woken)
		case 1: check(r, born == 1 && sheltered == 1 && woken == 0, "step 1: %d %d %d", sheltered, born, woken)
		case 2: check(r, born == 0 && sheltered == 1 && woken == 1 && rec.status == .OK_WOKEN, "step 2: %d %d %d", sheltered, born, woken)
		}
		if n > 0 {emit(r, ",\n")}
		emit(r, "{{\"sheltered\":%d,\"born\":%d,\"woken\":%d,\"state\":", sheltered, born, woken)
		emit_state(r, w.name)
		emit(r, "}}")
	}
	emit(r, "],\n\"tables\":[")
	for t in 0 ..< 2 {
		table := al.table_two_laws() if t == 0 else al.table_trap()
		r.eco = {}
		rec, ok, tried := al.transmute_table(&r.eco, &r.ledger, &table)
		keep(r, rec)
		if t == 0 {
			check(r, ok && r.eco.n_active == 2 && al.resid_l1(&r.eco) == 0, "table: ok=%v laws=%d", ok, r.eco.n_active)
			check(r, r.eco.n_active * size_of(al.Law_Atom) == 16 && size_of(table) == 128, "sizes")
		} else {
			same := true
			for v, i in table {same &= r.eco.e[i] == i32(v)}
			check(r, !ok && tried > 0 && r.eco.n_active == 0 && same, "trap: ok=%v tried=%d unchanged=%v", ok, tried, same)
		}
		if t > 0 {emit(r, ",\n")}
		emit(r, "{{\"ok\":%v,\"tried\":%d,\"state\":", ok, tried)
		emit_state(r, "table" if t == 0 else "trap")
		emit(r, "}}")
	}
	emit(r, "],\n")
	end_gate(r, "AL-G3 shelter and wake, table into two laws, rollback")
}

gate4 :: proc(r: ^Run) {
	r.gate = "G4"
	rng := al.Rng{SEED_PROP}
	for t in 0 ..< 20 {
		g: [al.HEADS][al.DIM]i64
		v: [al.DIM]i64
		for &row in g {
			for &x in row {x = i64(al.between(&rng, -1000, 1000))}
		}
		for &x in v {x = i64(al.between(&rng, -1000, 1000))}
		lhs, rhs := al.verify_prop1_integer(&g, v)
		check(r, lhs == rhs && lhs > 0, "proposition 1 trial %d: %d %d", t, lhs, rhs)
		if t == 0 {
			emit(r, "\"prop1\":{{\"lhs\":%d,\"rhs\":%d,\"g\":[", lhs, rhs)
			for &row, j in g {
				emit(r, "%s", "," if j > 0 else "")
				emit_ints(r, row[:])
			}
			emit(r, "],\"v\":")
			emit_ints(r, v[:])
			emit(r, "}},\n")
		}
	}
	tot: al.Screen_Result
	emit(r, "\"screen\":[")
	for s in 0 ..< 10 {
		al.make_bench(SEED_SCREEN + u64(s), &r.bench)
		res := al.run_screen(&r.bench)
		for i in 0 ..< 4 {
			tot.causal[i] += res.causal[i]
			tot.bidir[i] += res.bidir[i]
		}
		tot.alt_ggll += res.alt_ggll
		tot.alt_lglg += res.alt_lglg
		tot.mismatch += res.mismatch
		tot.dropped += res.dropped
		tot.written += res.written
		tot.writer_bad += res.writer_bad
		tot.refused += res.refused
		for q in 0 ..< al.QUERIES {
			_, rec := al.fold_query_sealed(&r.bench.heads[q], r.bench.keys[:al.SEEDS], &r.ledger)
			keep(r, rec)
		}
		emit(r, "%s{{\"causal\":[%d,%d,%d,%d],\"bidir\":[%d,%d,%d,%d],\"keys\":[", ",\n" if s > 0 else "", res.causal[0], res.causal[1], res.causal[2], res.causal[3], res.bidir[0], res.bidir[1], res.bidir[2], res.bidir[3])
		for k, i in r.bench.keys {
			for v, d in k {emit(r, "%s%d", "," if i + d > 0 else "", v)}
		}
		emit(r, "],\"heads\":[")
		for h, q in r.bench.heads {
			emit(r, "%s[[", "," if q > 0 else "")
			for row, n in h.q {
				for v, d in row {emit(r, "%s%d", "," if n + d > 0 else "", v)}
			}
			emit(r, "],[")
			for v, n in h.w {emit(r, "%s%d", "," if n > 0 else "", v)}
			emit(r, "]]")
		}
		emit(r, "]}}")
	}
	emit(r, "],\n")
	ggll, lglg, ggll_bi := tot.causal[1], tot.causal[2], tot.bidir[1]
	check(r, tot.mismatch == 0 && tot.refused == 0, "pruned pools differ: %d, refused %d", tot.mismatch, tot.refused)
	check(r, lglg - ggll >= 64, "interleaved %d, late %d of 640", lglg, ggll)
	check(r, lglg > tot.causal[0], "interleaved %d, global only %d of 640", lglg, tot.causal[0])
	check(r, ggll_bi >= 608, "bidirectional %d of 640, wants 608", ggll_bi)
	// Not gates: how often ten seeds meet both thresholds, and what pruning by the writer's tau would lose.
	met, writer, written, dropped := 0, 0, 0, 0
	for group in 0 ..< 100 {
		gap, bi := 0, 0
		for s in 0 ..< 10 {
			al.make_bench(10_000 + u64(group * 10 + s), &r.bench)
			res := al.run_screen(&r.bench)
			gap += res.causal[2] - res.causal[1]
			bi += res.bidir[1]
			writer += res.writer_bad
			dropped += res.dropped
			written += res.written
			check(r, res.mismatch == 0, "pruned pool differs at seed %d", 10_000 + group * 10 + s)
		}
		met += int(gap >= 64 && bi >= 608)
	}
	emit(r, "\"screen_total\":{{\"of\":640,\"causal\":[%d,%d,%d,%d],", tot.causal[0], ggll, lglg, tot.causal[3])
	emit(r, "\"bidir\":[%d,%d,%d,%d],", tot.bidir[0], ggll_bi, tot.bidir[2], tot.bidir[3])
	emit(r, "\"other_reading_ggll\":%d,\"other_reading_lglg\":%d,\"pruned_written\":%d,\"pruned_dropped\":%d,", tot.alt_ggll, tot.alt_lglg, tot.written, tot.dropped)
	emit(r, "\"groups_of_100_meeting_both\":%d,\"writer_pruning_changes_in_4000\":%d,\"written_in_1000_seeds\":%d,\"dropped_in_1000_seeds\":%d}},\n", met, writer, written, dropped)
	fmt.printfln("  of 640: causal GGGG=%d GGLL=%d LGLG=%d LLLL=%d; bidirectional GGLL=%d; other reading GGLL=%d LGLG=%d; ten-seed groups meeting both %d/100; writer pruning changes %d", tot.causal[0], ggll, lglg, tot.causal[3], ggll_bi, tot.alt_ggll, tot.alt_lglg, met, writer)
	end_gate(r, "AL-G4 proposition 1, pruning, interleaved screening")
}

gate5 :: proc(r: ^Run) {
	r.gate = "G5"
	emit(r, "\"boundaries\":[")
	for kind, n in al.Boundary {
		al.fill_boundary(kind, SEED_BOUNDARY, &r.obs)
		reset(r, r.obs[:])
		y := al.resid_l1(&r.eco)
		keep(r, al.boundary_audit(&r.eco, &r.ledger))
		left := al.resid_l1(&r.eco)
		check(r, al.verify_conservation(&r.eco) == 0, "%v drift", kind)
		check(r, left > 0, "%v: nothing left over", kind)
		switch kind {
		case .SILU: check(r, left << 1 < y, "SiLU explains too little: %d of %d left", left, y)
		case .HASH: check(r, r.eco.n_active == 0 && left == y, "%v gave %d laws", kind, r.eco.n_active)
		case .OBLIQUE_RAMP, .OBLIQUE_STRIPES: // a law along one axis may rightly take part of these; counted below
		}
		if n > 0 {emit(r, ",\n")}
		emit(r, "{{\"total_l1\":%d,\"left_l1\":%d,\"state\":", y, left)
		emit_state(r, fmt.tprintf("%v", kind))
		emit(r, "}}")
		fmt.printfln("  %v: %d laws, %d of %d left in the residual", kind, r.eco.n_active, left, y)
	}
	emit(r, "],\n")
	// One seed says little about a slanted pattern: 200 of each, all conserved with a rest, and the count with a law.
	kept: [2]int
	for kind, n in ([2]al.Boundary{.OBLIQUE_RAMP, .OBLIQUE_STRIPES}) {
		for s in 0 ..< 200 {
			al.fill_boundary(kind, 3000 + u64(s), &r.obs)
			reset(r, r.obs[:])
			al.learn(&r.eco)
			check(r, al.verify_conservation(&r.eco) == 0 && al.resid_l1(&r.eco) > 0, "%v seed %d", kind, s)
			kept[n] += int(r.eco.n_active > 0)
		}
	}
	emit(r, "\"oblique_seeds_with_a_law\":{{\"of\":200,\"ramp\":%d,\"stripes\":%d}},\n", kept[0], kept[1])
	fmt.printfln("  oblique over 200 seeds: an axis law kept for the ramp in %d, for the stripes in %d", kept[0], kept[1])
	for s in 0 ..< 20 {
		al.fill_boundary(.HASH, 1000 + u64(s), &r.obs)
		reset(r, r.obs[:])
		al.learn(&r.eco)
		check(r, r.eco.n_active == 0, "hash seed %d gave a law", s)
	}
	big: al.Heads
	for &row in big.q {
		for &v in row {v = 1 << 20}
	}
	for &v in big.w {v = 1 << 20}
	seed: [al.SEEDS]al.Key
	for &k in seed {
		for &v in k {v = 1}
	}
	fold, rec := al.fold_query_sealed(&big, seed[:], &r.ledger)
	keep(r, rec)
	check(r, rec.status == .REFUSED_OVERFLOW && fold == ([al.DIM]i64{}), "large fold not refused: %v", rec.status)
	big.q[0][0] = max(i32)
	_, status := al.fold_query_checked(&big, seed[:])
	check(r, status == .REFUSED_OVERFLOW, "out-of-range head not refused")
	emit(r, "\"overflow_status\":%d,\n", int(rec.status))
	end_gate(r, "AL-G5 honest boundaries")
}

// Drawn laws added together. The counts asked for were set before this seed block was run.
gate7 :: proc(r: ^Run) {
	r.gate = "G7"
	rng := al.Rng{SEED_PAIRS}
	emit(r, "\"pairs\":[")
	solved: [3][2]int // two laws, three laws, two laws under noise; one at a time and in pairs
	cases := [3]int{12, 8, 12}
	for add in 0 ..< 3 {
		noisy := add == 2
		for s in 0 ..< cases[add] {
			w := al.World{n_law = 2 if noisy else add + 2}
			for k in 0 ..< w.n_law {w.laws[k] = al.drawn_law(&rng, al.below(&rng, 4))}
			if noisy {al.fill_noisy(&w, SEED_PAIRS + u64(100 * add + s), &r.obs)} else {al.fill_world(&w, SEED_PAIRS + u64(100 * add + s), &r.obs)}
			reset(r, r.obs[:])
			keep(r, al.discover(&r.eco, &r.ledger))
			al.re_equilibrate_laws(&r.eco)
			al.shelter_failed(&r.eco)
			before := al.price(al.resid_l1(&r.eco), r.eco.n_active)
			was := r.eco.active
			single, _ := al.distance(&r.eco, &w)
			rec := al.refine_pairs(&r.eco, &r.ledger)
			keep(r, rec)
			after := al.price(al.resid_l1(&r.eco), r.eco.n_active)
			wrong, _ := al.distance(&r.eco, &w)
			solved[add][0] += int(single == 0)
			solved[add][1] += int(wrong == 0)
			check(r, al.verify_conservation(&r.eco) == 0 && rec.status != .REFUSED_CONSERVATION, "case %d drift", s)
			check(r, after <= before && (single != 0 || wrong == 0), "case %d of set %d made worse: %d to %d", s, add, before, after)
			check(r, (rec.flags_u16 == al.FLAG_PAIRS) == (after < before) && (after < before || was == r.eco.active), "case %d flag", s)
			if add + s > 0 {emit(r, ",\n")}
			emit(r, "{{\"truth\":")
			emit_atoms(r, w.laws[:w.n_law])
			emit(r, ",\"noisy\":%v,\"solved\":%v,\"state\":", noisy, wrong == 0)
			emit_state(r, "drawn")
			emit(r, "}}")
		}
	}
	check(r, solved[0][1] >= 11, "pairs solved: %d of 12", solved[0][1])
	check(r, solved[1][1] >= 6, "triples solved: %d of 8", solved[1][1])
	check(r, solved[2][1] >= 8, "noisy pairs solved: %d of 12", solved[2][1])
	// Noise must not buy laws.
	w := al.world(4)
	for s in 0 ..< 3 {
		floor := al.fill_noisy(&w, SEED_NOISY + u64(s), &r.obs)
		reset(r, r.obs[:])
		al.learn(&r.eco)
		keep(r, al.refine_pairs(&r.eco, &r.ledger))
		check(r, r.eco.n_active == 2 && al.resid_l1(&r.eco) <= floor + 64 && al.verify_conservation(&r.eco) == 0, "noisy %d: %d laws, %d over %d", s, r.eco.n_active, al.resid_l1(&r.eco), floor)
	}
	for s in 0 ..< 10 {
		al.fill_pure_noise(SEED_PAIRS + u64(s), s & 1 == 1, &r.obs)
		reset(r, r.obs[:])
		keep(r, al.refine_pairs(&r.eco, &r.ledger))
		check(r, r.eco.n_active == 0, "noise %d gave %d laws", s, r.eco.n_active)
	}
	emit(r, "],\n\"pairs_solved\":{{\"two\":[%d,%d,12],\"three\":[%d,%d,8],\"two_noisy\":[%d,%d,12]}},\n", solved[0][0], solved[0][1], solved[1][0], solved[1][1], solved[2][0], solved[2][1])
	fmt.printfln("  two drawn laws exact %d, with pairs %d of 12; three %d, with pairs %d of 8; two under noise %d, with pairs %d of 12", solved[0][0], solved[0][1], solved[1][0], solved[1][1], solved[2][0], solved[2][1])
	end_gate(r, "AL-G7 two laws at once")
}

// Two drawn laws under eight other kinds of noise. The count asked for was set before this seed block was run.
gate8 :: proc(r: ^Run) {
	r.gate = "G8"
	rng := al.Rng{SEED_KINDS}
	l: al.Ledger // its own: the snapshot holds a003's records, and damage to it is tried byte by byte
	emit(r, "\"kinds\":[")
	alone, all, spoiled := 0, 0, 0
	for kind, n in al.Noise {
		solved := 0
		for s in 0 ..< 4 {
			w := al.World{n_law = 2}
			for k in 0 ..< 2 {w.laws[k] = al.drawn_law(&rng, al.below(&rng, 4))}
			al.fill_with(kind, &w, SEED_KINDS + u64(100 * n + s), &r.obs)
			reset(r, r.obs[:])
			al.learn(&r.eco)
			al.re_equilibrate_laws(&r.eco)
			al.shelter_failed(&r.eco)
			single, _ := al.distance(&r.eco, &w)
			al.refine_pairs(&r.eco, &l)
			wrong, _ := al.distance(&r.eco, &w)
			alone += int(single == 0)
			solved += int(wrong == 0)
			spoiled += int(single == 0 && wrong != 0)
			check(r, al.verify_conservation(&r.eco) == 0, "%v %d drift", kind, s)
			if n + s > 0 {emit(r, ",\n")}
			emit(r, "{{\"kind\":\"%v\",\"truth\":", kind)
			emit_atoms(r, w.laws[:w.n_law])
			emit(r, ",\"solved\":%v,\"state\":", wrong == 0)
			emit_state(r, "drawn")
			emit(r, "}}")
		}
		all += solved
		fmt.printf("  %v %d", kind, solved)
	}
	check(r, all >= 18, "solved under other noise: %d of 32", all)
	emit(r, "],\n\"kinds_solved\":[%d,%d,32],\"kinds_spoiled\":%d,\n", alone, all, spoiled)
	fmt.printfln(" of 4 each: %d of 32, one at a time %d; right answers made wrong %d", all, alone, spoiled)
	end_gate(r, "AL-G8 two laws under eight other kinds of noise")
}

run_gates :: proc(dir: string, track, temp: ^mem.Tracking_Allocator) -> int {
	r := new(Run)
	defer free(r)
	r.raw = strings.builder_make()
	defer strings.builder_destroy(&r.raw)
	defer delete(r.records)
	r.ledger.root = al.CHAIN_SEED
	emit(r, "{{\"package\":\"act-law-a004\",\n")
	gate0(r, track, temp)
	gate1(r)
	gate2(r)
	gate3(r)
	gate4(r)
	gate5(r)
	gate7(r)
	gate8(r)

	// The snapshot: written, read back, compared.
	r.gate = "G6"
	out := make([]u8, cold.MAX_BYTES)
	defer delete(out)
	n := cold.encode(r.records[:], out)
	check(r, n == cold.size_for(len(r.records)), "snapshot of %d records not written", len(r.records))
	check(r, os.write_entire_file(fmt.tprintf("%s/%s", dir, SNAPSHOT), out[:n]) == nil, "write")
	back, ok := read_snapshot(dir)
	defer delete(back)
	got := make([]al.Act_Law_Receipt_64, cold.MAX_RECORDS)
	defer delete(got)
	count, fault := cold.decode(back, got)
	check(r, ok && fault == .NONE && count == len(r.records), "reload: %v %d", fault, count)
	for rec, i in r.records {check(r, transmute([64]u8)rec == transmute([64]u8)got[i], "record %d changed", i)}
	end_gate(r, "AL-G6 snapshot reload")

	emit(r, "\"records\":%d,\"chain_head\":\"%x\",\"gates_failed\":%d,\"checks\":%d}}\n", len(r.records), r.ledger.root, r.bad, r.total)
	if os.write_entire_file(fmt.tprintf("%s/act_law_run_raw.json", dir), transmute([]u8)strings.to_string(r.raw)) != nil {return 2}
	fmt.printfln("GATES=8 FAILED=%d CHECKS=%d RECORDS=%d", r.bad, r.total, len(r.records))
	return 0 if r.bad == 0 else 1
}
