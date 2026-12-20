package world_probe

import "core:fmt"
import ad "../src"

main :: proc() {
	ad.lex_init()
	d := new(ad.Doc)
	defer free(d)
	nd := 2000
	ops: [ad.OP_COUNT]int
	twin, poly, trail, passive := 0, 0, 0, 0
	bind_pos, bind_all := 0, 0
	evs := 0
	toks := 0
	for s in 0 ..< nd {
		ad.gen_doc(d, u64(40000 + s), .A)
		if d.has_twin {twin += 1}
		if d.has_poly {poly += 1}
		if d.has_trail {trail += 1}
		if d.has_passive {passive += 1}
		evs += int(d.n)
		toks += int(d.ntok)
		for i in 0 ..< int(d.n) {
			ops[int(d.ev[i].op)] += 1
			if d.ev[i].op == .Clarify {
				for m in 0 ..< i {
					if d.ev[m].op == .Mention && d.ev[m].surf == d.ev[i].surf {
						bind_all += 1
						if ad.oracle_binds(d, m, i) {bind_pos += 1}
					}
				}
			}
		}
	}
	fmt.printfln("docs=%d evs/doc=%.1f tok/doc=%.1f", nd, f64(evs) / f64(nd), f64(toks) / f64(nd))
	fmt.printfln("ops mention=%d pron=%d clarify=%d role=%d noise=%d", ops[0], ops[1], ops[2], ops[3], ops[4])
	fmt.printfln("docs twin=%d poly=%d trail=%d passive=%d", twin, poly, trail, passive)
	fmt.printfln("bind candidates=%d positive=%d", bind_all, bind_pos)
	ad.gen_doc(d, 40001, .A)
	for i in 0 ..< int(d.n) {
		fmt.printfln("  ev%d op=%v para=%d surf=%d slot=%d cue=%d trail=%d ord=%d by=%v ent=%d", i, d.ev[i].op, d.ev[i].para, d.ev[i].surf, d.ev[i].slot, d.ev[i].cue, d.ev[i].trail, d.ev[i].ord, d.ev[i].by, d.tr[i].ent)
	}
}
