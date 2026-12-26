package yggdrasil_cli

import "core:fmt"
import "core:math/bits"
import "core:slice"
import "core:strings"
import "core:time"
import gates "../gates"
import ygg "../src"

// The operations of the hot path. Each works on prepared memory; none may allocate.
Op :: enum {
	SEEK, HENSEL_SQRT, HENSEL_INV, ZOOM, CHORUS, AEGIS,
	RADICLE, RHIZOME, MORPH, ERGOD, WITNESS, SPECTRAL, GRAFT_EDIT, GRAFT_READ, FLAT_FALLBACK,
}

// Plain ways to get the same answers. TMR_DECODE answers a different question: it is the weaker 48-bit code.
Baseline :: enum { SEEK_SCAN, SQRT_BIT_BY_BIT, INV_BIT_BY_BIT, ZOOM_FLAT, CHORUS_DENSE, AEGIS_NEAREST_WORD, TMR_DECODE }

KEYS  :: 4096
CONV  :: 1024
CONVM :: 10

Bench :: struct {
	c:                 ygg.Ygg_Chain,
	keys:              [KEYS]u64,
	index:             ygg.Seek_Index,
	scene, same:       gates.Scene,
	forest, given_up:  ygg.Forest,
	front:             []ygg.Front,
	out:               [gates.TOP]ygg.Hit,
	f, g:              [CONV]i64,
	kappa:             [CONVM + 1]i64,
	space:             [2 * CONV]i64,
	tables:            ygg.Aegis_Tables,
	words:             [32]u32,
	mids:              [128]u32,
	branching:         ygg.Branching,
	grove:             ygg.Grove,
	path:              [32]i32,
	summary:           ygg.Summary_Tree,
	whole:             ygg.Handle,
}

bench_init :: proc(b: ^Bench) {
	b.c = ygg.chain_begin()
	r := gates.Rng{77}
	for &x in b.keys { x = gates.next(&r) }
	b.index, _ = ygg.seek_build(b.keys[:], 64)
	b.scene = gates.scene_make(.Clustered, 64, gates.SEED)
	t, _ := ygg.genesis_build(&b.c, b.scene.points)
	b.forest = ygg.forest_make(t)
	b.front = make([]ygg.Front, len(t.nodes))
	b.same = gates.scene_make(.All_Identical, 8, gates.SEED)
	t, _ = ygg.genesis_build(&b.c, b.same.points)
	b.given_up = ygg.forest_make(t)
	for _ in 0..<ygg.RENT_WARMUP { _, _ = ygg.forest_query(&b.c, &b.given_up, b.same.queries[:8], gates.TOP, b.front, b.out[:]) }
	for &v in b.f { v = i64(gates.between(&r, -50, 50)) }
	for &v in b.kappa { v = i64(gates.between(&r, -10, 20)) }
	ygg.aegis_tables(&b.tables)
	for &w, m in b.words { w = ygg.rm_encode(u32(m)) }
	for &w, m in b.mids { w = ygg.bch_encode(u32(m)) }
	widths := [4]int{2, 3, 1, 3}
	b.branching, _ = ygg.branching_make(widths[:])
	chain: [31]ygg.Edge
	for &e, i in chain { e = {i32(i), i32(i + 1), 8} }
	b.grove, _ = ygg.grove_build(chain[:], 32, 16)
	values: [256]i32
	for &v in values { v = i32(gates.between(&r, -50, 50)) }
	_ = ygg.summary_init(&b.summary, values[:])
	b.whole, _ = ygg.summary_handle(&b.summary, 0, 0)
}

bench_destroy :: proc(b: ^Bench) {
	ygg.seek_destroy(&b.index)
	ygg.forest_destroy(&b.forest)
	ygg.forest_destroy(&b.given_up)
	gates.scene_destroy(&b.scene)
	gates.scene_destroy(&b.same)
	ygg.grove_destroy(&b.grove)
	delete(b.front)
}

query :: #force_inline proc(b: ^Bench, i: int) -> []i32 { return b.scene.queries[(i & 63) * 64:][:64] }

// Up to two flips in each block, so most calls have something to repair.
damaged :: #force_inline proc(x: u64) -> u64 {
	return ygg.aegis_encode(u16(x)) ~ (u64(1) << ((x >> 16) & 15)) ~ (u64(1) << ((x >> 20) & 15)) ~ (u64(1) << (16 + (x >> 24) & 7))
}

// One call on an input that changes with i. Returns something that depends on the answer.
operate :: #force_inline proc(b: ^Bench, op: Op, i: int) -> u64 {
	x := u64(i) * 0x9E37_79B9_7F4A_7C15 ~ u64(i) << 40
	switch op {
	case .SEEK:
		depth, lo, hi, _ := ygg.nearest(b.index.rev, x, 64)
		return u64(depth + lo + hi)
	case .HENSEL_SQRT:
		y, _ := ygg.sqrt64(x << 3 | 1)
		return y
	case .HENSEL_INV:
		y, _ := ygg.inv64(x | 1)
		return y
	case .ZOOM:
		_, r := ygg.forest_query(&b.c, &b.forest, query(b, i), gates.TOP, b.front, b.out[:])
		return r.result_u64
	case .CHORUS:
		b.f[i & (CONV - 1)] += 1
		g, _, _ := ygg.chorus(b.f[:], b.kappa[:], b.space[:])
		return u64(g[i & (CONV - 1)])
	case .AEGIS:
		y, _ := ygg.aegis_decode(&b.tables, damaged(x))
		return u64(y)
	case .RADICLE:       return ygg.op_depth(&b.c, x, x ~ x << 7, 64).result_u64
	case .RHIZOME:       return ygg.op_depth_var(&b.c, b.branching, x & 511, (x >> 9) & 511).result_u64
	case .MORPH:         return ygg.tri_inverse(ygg.tri_forward(x, 64), 64)
	case .ERGOD:         return ygg.op_ergod(&b.c, x & 0xFFFF, 16).result_u64
	case .WITNESS:
		_, r := ygg.op_witness(&b.c, &b.grove, i & 31, int(x >> 59), b.path[:])
		return r.result_u64
	case .SPECTRAL:
		copy(b.g[:], b.f[:])
		_ = ygg.haar_forward(b.g[:])
		_ = ygg.haar_inverse(b.g[:])
		return u64(b.g[i & (CONV - 1)])
	case .GRAFT_EDIT:    return ygg.op_edit(&b.c, &b.summary, u8(x >> 56), i32(i & 127)).origin_root
	case .GRAFT_READ:    return ygg.op_summary(&b.c, &b.summary, b.whole, .SUM).result_u64
	case .FLAT_FALLBACK:
		_, r := ygg.forest_query(&b.c, &b.given_up, b.same.queries[(i & 15) * 8:][:8], gates.TOP, b.front, b.out[:])
		return r.result_u64
	}
	return 0
}

plain :: #force_inline proc(b: ^Bench, base: Baseline, i: int) -> u64 {
	x := u64(i) * 0x9E37_79B9_7F4A_7C15 ~ u64(i) << 40
	switch base {
	case .SEEK_SCAN:
		best, ties := -1, 0
		for k in b.keys {
			d := ygg.depth_bin(k, x, 64)
			if d > best { best, ties = d, 0 }
			if d == best { ties += 1 }
		}
		return u64(best + ties)
	case .SQRT_BIT_BY_BIT: // fixes one more bit of the root per round
		a, y := x << 3 | 1, u64(1)
		for k in uint(3)..<64 { y |= ((y * y ~ a) >> k & 1) << (k - 1) }
		return y
	case .INV_BIT_BY_BIT:
		m, y := x | 1, u64(1)
		for k in uint(1)..<64 { y |= ((m * y) >> k & 1) << k }
		return y
	case .ZOOM_FLAT:
		z, _ := ygg.flat_topk(b.scene.points, query(b, i), gates.TOP, b.out[:])
		return u64(b.out[0].dist_sq + b.out[z.count - 1].dist_sq)
	case .CHORUS_DENSE:
		b.f[i & (CONV - 1)] += 1
		gates.dense_radial(b.f[:], b.kappa[:], b.g[:], CONVM)
		return u64(b.g[i & (CONV - 1)])
	case .AEGIS_NEAREST_WORD:
		code := damaged(x)
		r, m := u32(code & 0xFFFF), u32(code >> 16) & 0x7FFF
		at_r, at_m, best_r, best_m := 0, 0, u32(99), u32(99)
		for w, k in b.words { if d := bits.count_ones(w ~ r); d < best_r { best_r, at_r = d, k } }
		for w, k in b.mids { if d := bits.count_ones(w ~ m); d < best_m { best_m, at_m = d, k } }
		return u64(at_r | at_m << 5)
	case .TMR_DECODE:
		return u64(ygg.tmr_decode(ygg.tmr_encode(u16(x)) ~ u64(1) << ((x >> 16) & 31)))
	}
	return 0
}


timing :: proc(out_dir: string) {
	SAMPLES :: 501
	bench := new(Bench)
	bench_init(bench)
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "{\n  \"unit\": \"picoseconds per operation\"")
	sink := u64(0)
	times: [SAMPLES]i64
	report :: proc(b: ^strings.Builder, name: any, times: []i64, batch: int) {
		slice.sort(times)
		p50, p95 := times[len(times) >> 1], times[len(times) * 95 / 100]
		fmt.sbprintf(b, ",\n  \"%v\": {{\"p50_ps\": %d, \"p95_ps\": %d, \"batch\": %d}}", name, p50, p95, batch)
		fmt.printf("%-19v p50 %11d ps  p95 %11d ps\n", name, p50, p95)
	}
	for op in Op {
		batch := 16 if op == .ZOOM || op == .CHORUS || op == .SPECTRAL || op == .FLAT_FALLBACK else 1024
		for &sample, s in times {
			start := time.tick_now()
			for i in 0..<batch { sink = sink * 31 + operate(bench, op, s * batch + i) }
			sample = time.duration_nanoseconds(time.tick_since(start)) * 1000 / i64(batch)
		}
		report(&b, op, times[:], batch)
	}
	for base in Baseline {
		slow := base == .CHORUS_DENSE
		batch := 1 if slow else 16 if base == .ZOOM_FLAT || base == .SEEK_SCAN else 1024
		used := times[:101 if slow else SAMPLES]
		for &sample, s in used {
			start := time.tick_now()
			for i in 0..<batch { sink = sink * 31 + plain(bench, base, s * batch + i) }
			sample = time.duration_nanoseconds(time.tick_since(start)) * 1000 / i64(batch)
		}
		report(&b, base, used, batch)
	}
	fmt.sbprintf(&b, ",\n  \"hierarchy_stood\": %v,\n  \"sink\": %d\n}}\n", bench.forest.materialized, sink)
	write(out_dir, "yggdrasil_timing.json", strings.to_string(b))
}
