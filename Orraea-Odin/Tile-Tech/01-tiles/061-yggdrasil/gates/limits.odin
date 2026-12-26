package gates

import "core:slice"
import ygg "../src"

// Where things stop working. None of this decides a gate. All seeds here are fresh: the library was not tuned on them.

Range :: struct { low, mid, high: int }

@(private)
range_of :: proc(v: []int) -> Range {
	slice.sort(v)
	return {v[0], v[len(v) >> 1], v[len(v) - 1]}
}

LIMIT_SEEDS :: 20

Limit_Row :: struct {
	name:     string,
	dim:      int,
	errs:     int,
	kept:     int,   // hierarchies still standing after 64 queries, of LIMIT_SEEDS
	skipped:  Range, // points not evaluated, per mille
	cost:     Range, // spent against flat scans, per mille
	pure:     Range, // points in a depth-4 ball of their own cluster, per mille
	repaid:   Range, // queries until the savings cover the cost of building; -1 if never at this rate
}

limit_row :: proc(name: string, world: World, dim, spread: int, mixed: bool) -> (row: Limit_Row) {
	skipped, cost, pure, repaid: [LIMIT_SEEDS]int
	row.name, row.dim = name, dim
	rep: Report
	for i in 0..<LIMIT_SEEDS {
		s := scene_make(world, dim, u64(90_001 + i), spread, mixed)
		defer scene_destroy(&s)
		w := scene_run(&rep, &s, world)
		row.errs += w.errs
		row.kept += 1 if w.gave_up_at == 0 else 0
		skipped[i] = (w.queries * N - w.pt) * 1000 / (w.queries * N)
		cost[i] = int(w.spent * 1000 / w.flat)
		pure[i] = w.pure * 1000 / N
		saved := (w.flat - w.spent) / i64(w.queries)
		repaid[i] = int((w.build + saved - 1) / saved) if saved > 0 else -1
	}
	row.errs += rep.zoom_certificate_errs
	row.skipped, row.cost, row.pure, row.repaid = range_of(skipped[:]), range_of(cost[:]), range_of(pure[:]), range_of(repaid[:])
	return row
}

// 640 top-10 queries that prune well, then queries that want every point, where nothing can be skipped.
// Returns how many of those it took to give up.
drift :: proc(dim: int) -> int {
	s := scene_make(.Clustered, dim, 91_001)
	defer scene_destroy(&s)
	c := ygg.chain_begin()
	t, _ := ygg.genesis_build(&c, s.points)
	front := make([]ygg.Front, len(t.nodes))
	defer delete(front)
	f := ygg.forest_make(t)
	defer ygg.forest_destroy(&f)
	out := make([]ygg.Hit, N)
	defer delete(out)
	for i in 0..<640 + 5_000 {
		if !f.materialized { return i - 640 }
		_, _ = ygg.forest_query(&c, &f, s.queries[(i & 63) * dim:][:dim], TOP if i < 640 else N, front, out)
	}
	return -1
}

Noise_Row :: struct {
	percent, uep, tmr, uep_root, tmr_root: int,
}

noise_rows :: proc(rows: []Noise_Row, trials: int) {
	t: ygg.Aegis_Tables
	ygg.aegis_tables(&t)
	r := Rng{92_001}
	for &row in rows {
		chance := u64(row.percent) << 32 / 100
		for _ in 0..<trials {
			x := u16(next(&r))
			u, _ := ygg.aegis_decode(&t, ygg.aegis_encode(x) ~ noise(&r, 43, chance))
			v := ygg.tmr_decode(ygg.tmr_encode(x) ~ noise(&r, 48, chance))
			row.uep += distortion(x, u)
			row.tmr += distortion(x, v)
			row.uep_root += 1 if (x ~ u) & 31 != 0 else 0
			row.tmr_root += 1 if (x ~ v) & 31 != 0 else 0
		}
	}
}

Flips :: struct {
	flips, uep_patterns, uep_any, uep_root, uep_silent, tmr_patterns, tmr_any, tmr_root: int,
}

// Every way to flip `flips` code bits. Both codes are linear, so the zero address stands for all of them.
flip_patterns :: proc(flips: int) -> (f: Flips) {
	t: ygg.Aegis_Tables
	ygg.aegis_tables(&t)
	f.flips = flips
	for wide in ([2]uint{43, 48}) {
		e := u64(1) << uint(flips) - 1
		for e >> wide == 0 {
			if wide == 43 {
				x, certain := ygg.aegis_decode(&t, e)
				f.uep_patterns += 1
				f.uep_any += 1 if x != 0 else 0
				f.uep_root += 1 if x & 31 != 0 else 0
				f.uep_silent += 1 if x != 0 && certain else 0
			} else {
				x := ygg.tmr_decode(e)
				f.tmr_patterns += 1
				f.tmr_any += 1 if x != 0 else 0
				f.tmr_root += 1 if x & 31 != 0 else 0
			}
			low := e & -e // next larger number with as many bits set
			carry := e + low
			e = carry | ((e ~ carry) >> 2) / low
		}
	}
	return f
}
