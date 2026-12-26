package ferryman_cli

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:time"
import gates "../gates"
import fm "../src"

// The operations of the hot path. Each works on prepared memory; none may allocate.
Op :: enum {
	LAPJV, CURRENT_JV, AUCTION, ESTUARY, TREE_TIDE,
	LAPJV_64, LAPJV_64_SPARSE, AUCTION_JACOBI, RENT_REPAIR, PARTNER, PARTIAL, TREE_PLAN, HALL_REFUSAL, BUDGET_REFUSAL,
}

// Other ways to the same answers.
Baseline :: enum { HUNGARIAN_32, HUNGARIAN_64, TIDE_REBUILD }

FRAMES :: 32

Bench :: struct {
	c:                                 fm.Chain,
	moving:                            [FRAMES]gates.Instance, // one world before its shock, played forwards and backwards
	random, sparse:                    [8]gates.Instance,
	blocked:                           gates.Instance,
	cold, warm, rent, large, thin, no: fm.State,
	supply, demand:                    [16]i64,
	flow_cost:                         [256]i32,
	flow:                              fm.Flow,
	tide, rebuilt:                     fm.Tide,
	moves:                             [2 * fm.MAX_LEAVES]fm.Move,
	out:                               fm.Partial,
}

bench_init :: proc(b: ^Bench) {
	b.c = fm.chain_begin()
	w := gates.moving_begin(77)
	for &q in b.moving { gates.moving_tick(&w, &q) }
	for i in 0..<8 {
		gates.instance(&b.random[i], .Random, fm.MAX_N, 700 + i)
		gates.instance(&b.sparse[i], .Sparse, fm.MAX_N, 700 + i)
		b.sparse[i].forbidden = b.sparse[0].forbidden
	}
	gates.instance(&b.blocked, .Random, fm.MAX_N, 777)
	for i in 0..<9 { b.blocked.forbidden[7 * i] = fm.low_mask(56) }
	for s in ([3]^fm.State{&b.cold, &b.warm, &b.rent}) { _ = fm.state_init(s, gates.MOVING_N) }
	_ = fm.state_init(&b.large, fm.MAX_N)
	_ = fm.state_init(&b.thin, fm.MAX_N, b.sparse[0].forbidden[:])
	_ = fm.state_init(&b.no, fm.MAX_N, b.blocked.forbidden[:])
	r := gates.seed(78)
	gates.split(&r, 6_000_000, b.supply[:])
	gates.split(&r, 6_000_000, b.demand[:])
	for &x in b.flow_cost { x = i32(gates.between(&r, -1000, 1000)) }
	_ = gates.tide_random(&b.c, &b.tide, &r, fm.MAX_W, 4096, 1000)
}

frame :: #force_inline proc(b: ^Bench, i: int) -> []i32 {
	at := i & (2 * FRAMES - 1)
	return gates.costs(&b.moving[at if at < FRAMES else 2 * FRAMES - 1 - at])
}

// One call on an input that changes with i. Returns something that depends on the answer.
operate :: #force_inline proc(b: ^Bench, op: Op, i: int) -> u64 {
	switch op {
	case .LAPJV:           return fm.op_lapjv(&b.c, &b.cold, frame(b, i)).origin_root
	case .CURRENT_JV:      return fm.op_current_jv(&b.c, &b.warm, frame(b, i)).origin_root
	case .AUCTION:         return fm.op_auction(&b.c, &b.cold, frame(b, i)).origin_root
	case .AUCTION_JACOBI:  return fm.op_auction(&b.c, &b.cold, frame(b, i), .JACOBI).origin_root
	case .RENT_REPAIR:     return fm.op_rent_auction_repair(&b.c, &b.rent, frame(b, i)).origin_root
	case .LAPJV_64:        return fm.op_lapjv(&b.c, &b.large, gates.costs(&b.random[i & 7])).origin_root
	case .LAPJV_64_SPARSE: return fm.op_lapjv(&b.c, &b.thin, gates.costs(&b.sparse[i & 7])).origin_root
	case .HALL_REFUSAL:    return fm.op_lapjv(&b.c, &b.no, gates.costs(&b.blocked)).origin_root
	case .BUDGET_REFUSAL:  return fm.op_auction(&b.c, &b.cold, frame(b, i), budget = 20).origin_root
	case .ESTUARY:
		b.flow_cost[i & 255] ~= 1
		return fm.op_estuary(&b.c, b.supply[:], b.demand[:], b.flow_cost[:], &b.flow).origin_root
	case .PARTNER:
		_, r := fm.op_partner(&b.c, &b.warm, i & (gates.MOVING_N - 1))
		return r.origin_root
	case .PARTIAL:
		q := &b.random[i & 7]
		return fm.op_partial(&b.c, q.cost[:16 * 16], q.cost[1000:][:16], q.cost[2000:][:16], &b.out).origin_root
	case .TREE_TIDE:
		x, y := i * 389 & (fm.MAX_LEAVES - 1), i * 701 >> 3 & (fm.MAX_LEAVES - 1)
		side := fm.Side.SUPPLY if i & 1 == 0 else fm.Side.DEMAND
		held := b.tide.supply[x] if side == .SUPPLY else b.tide.demand[x]
		return fm.op_relocate(&b.c, &b.tide, side, x, y, min(held, 1)).origin_root
	case .TREE_PLAN:
		_, r := fm.op_plan(&b.c, &b.tide, b.moves[:])
		return r.origin_root
	}
	return 0
}

plain :: #force_inline proc(b: ^Bench, base: Baseline, i: int) -> u64 {
	a: [fm.MAX_N]u8
	objective: i64
	switch base {
	case .HUNGARIAN_32: objective, _, _ = fm.hungarian_dense(frame(b, i), gates.MOVING_N, b.moving[0].forbidden[:], a[:])
	case .HUNGARIAN_64: objective, _, _ = fm.hungarian_dense(gates.costs(&b.random[i & 7]), fm.MAX_N, b.random[0].forbidden[:], a[:])
	case .TIDE_REBUILD:
		N :: fm.MAX_LEAVES
		return fm.op_tide_init(&b.c, &b.rebuilt, fm.MAX_W, b.tide.weight[:], b.tide.supply[:N], b.tide.demand[:N]).origin_root
	}
	return u64(objective)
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
		fmt.printf("%-16v p50 %10d ps  p95 %10d ps\n", name, p50, p95)
	}
	for op in Op {
		batch := 1024 if op == .TREE_TIDE || op == .PARTNER else 8
		for &sample, s in times {
			start := time.tick_now()
			for i in 0..<batch { sink = sink * 31 + operate(bench, op, s * batch + i) }
			sample = time.duration_nanoseconds(time.tick_since(start)) * 1000 / i64(batch)
		}
		report(&b, op, times[:], batch)
	}
	for base in Baseline {
		for &sample, s in times {
			start := time.tick_now()
			for i in 0..<8 { sink = sink * 31 + plain(bench, base, s * 8 + i) }
			sample = time.duration_nanoseconds(time.tick_since(start)) * 1000 / 8
		}
		report(&b, base, times[:], 8)
	}
	fmt.sbprintf(&b, ",\n  \"sink\": %d\n}}\n", sink)
	write(out_dir, "ferryman_timing.json", strings.to_string(b))
}
