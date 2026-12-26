package symphonia_gates

import "core:fmt"
import "core:strings"
import sy "../src"

// Inputs and native outputs for python/oracle.py, which works them out again from the written rules.

list :: proc(b: ^strings.Builder, key: string, v: []$T, last := false) {
	fmt.sbprintf(b, "%q: [", key)
	for x, i in v { fmt.sbprintf(b, "%s%v", "," if i > 0 else "", int(x)) }
	fmt.sbprint(b, "]" if last else "], ")
}

fixtures :: proc() -> string {
	b := strings.builder_make()
	FS :: u64(50_001)
	fmt.sbprint(&b, "{")
	tr, pt: [256]int
	for i in 0..<256 { tr[i] = int(sy.tri8(u8(i))); pt[i] = int(sy.potential8(u8(i))) }
	list(&b, "triangle", tr[:]); list(&b, "potential", pt[:])
	fmt.sbprint(&b, "\n\"network\": [")
	for k in 0..<6 {
		x := net_shape(Shape(3 + k % 6) if k % 6 + 3 < 9 else .WEIGHTED, 24, FS + u64(k))
		o := osc_make(u8, 24, FS + u64(k))
		_ = sy.cadence_set(&o, &x.g, GAIN_MODE, GAIN_BASE)
		o.pin_k, o.pin_m = i32(k & 3), 2
		for &f, i in o.freq { f = i32(i & 1) }
		fmt.sbprintf(&b, "%s{{\"edges\": [", ",\n " if k > 0 else "\n ")
		for e, i in x.edges { fmt.sbprintf(&b, "%s[%d,%d,%d]", "," if i > 0 else "", e.u, e.v, e.w) }
		fmt.sbprint(&b, "], ")
		list(&b, "start", o.phase); list(&b, "shift", o.shift); list(&b, "freq", o.freq)
		s := sy.Symmetria{res = make([]i32, x.g.m), shift = make([]u8, x.g.m), delta = make([]i32, 24)}
		_ = sy.symmetria_gains(&s, &x.g, EDGE_BASE)
		tot := make([]i64, 24)
		for p, i in o.phase { tot[i] = i64(p) }
		fmt.sbprintf(&b, "\"energy\": %d, ", sy.energy_total(&x.g, o.phase))
		for _ in 0..<100 { sy.osc_step(&o, &x.g, 1); sy.symmetria_step(&s, &x.g, tot) }
		list(&b, "end", o.phase); list(&b, "res", o.res)
		list(&b, "edge_shift", s.shift); list(&b, "total", tot); list(&b, "edge_res", s.res)
		fmt.sbprintf(&b, "\"pin_k\": %d}}", o.pin_k)
	}
	fmt.sbprint(&b, "],\n\"algebra\": [")
	r := sy.rng_make(FS)
	made := 0
	for made < 300 {
		e: sy.Tl_Expr
		root := random_expr(&r, &e, made % 2 == 0)
		p: sy.Tl_Prog
		if _, st := sy.tl_compile(&e, root, &p); st != .OK { continue }
		fmt.sbprintf(&b, "%s{{\"root\": %d, \"nodes\": [", ",\n " if made > 0 else "\n ", root)
		for n, i in e.node[:e.count] { fmt.sbprintf(&b, "%s[\"%v\",%d,%d,%d,%d,%d]", "," if i > 0 else "", n.op, n.a, n.b, n.x, n.y, n.z) }
		fmt.sbprint(&b, "], \"fires\": [")
		first := true
		for t in 0..<700 { if sy.tl_tick(&p) { fmt.sbprintf(&b, "%s%d", "" if first else ",", t); first = false } }
		fmt.sbprint(&b, "]}")
		made += 1
	}
	fmt.sbprint(&b, "],\n\"entrainment\": [")
	for kind in World_Kind {
		for k in 0..<3 {
			w := world_make(kind, FS + u64(k), 1500)
			e := new(sy.Entrainment)
			at, acc: [3]int
			rng := sy.rng_make(FS + u64(k) * 7)
			fmt.sbprintf(&b, "%s{{\"kind\": \"%v\", \"pulses\": \"", "" if kind == min(World_Kind) && k == 0 else ",\n ", kind)
			forecast := make([]u8, 1500)
			for t in 0..<1500 {
				x := world_truth(&w, &at, &acc, t)
				if x && sy.rng_below(&rng, 256) < w.miss { x = false }
				if !x && sy.rng_below(&rng, 256) < w.spur + w.random_rate { x = true }
				forecast[t] = '0' + sy.entrain_predict(e)
				sy.entrain_observe(e, ENT, x)
				strings.write_byte(&b, '1' if x else '0')
			}
			fmt.sbprint(&b, "\", \"forecast\": [")
			for v, i in forecast { fmt.sbprintf(&b, "%s%d", "," if i > 0 else "", v - '0') }
			fmt.sbprintf(&b, "], \"work\": %d}}", e.work)
		}
	}
	fmt.sbprint(&b, "],\n\"orders\": [")
	for k in 0..<100 {
		o := sy.Bus_Order{period = u16(sy.rng_below(&r, 4096)), due = u16(sy.rng_below(&r, 4096)), task = u8(k & 15), flags = u8(k & 3), epoch = u8(k * 7)}
		y, _ := sy.order_pack(o)
		fmt.sbprintf(&b, "%s[%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d]", "," if k > 0 else "", o.period, o.due, o.task, o.flags, o.epoch, y[0], y[1], y[2], y[3], y[4], y[5])
	}
	fmt.sbprint(&b, "]}\n")
	return strings.to_string(b)
}
