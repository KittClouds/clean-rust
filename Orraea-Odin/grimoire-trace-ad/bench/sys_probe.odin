package sys_probe

import "core:fmt"
import ad "../src"

main :: proc() {
	ad.lex_init()
	gate: ad.Gate
	cerr := ad.gate_init(&gate)
	defer ad.gate_destroy(&gate)
	fmt.printfln("gate compiled ok=%v status=%v", gate.ok, cerr.status)
	d := new(ad.Doc)
	defer free(d)
	a := new(ad.Answers)
	defer free(a)
	// gate sanity: matches vs structure
	{
		bad := 0
		for s in 0 ..< 200 {
			ad.gen_doc(d, u64(40000 + s), .A)
			m: ad.Meter
			ad.gate_scan(&gate, d, &m)
			nc, nr, np, nt := 0, 0, 0, 0
			for i in 0 ..< int(d.n) {
				switch d.ev[i].op {
				case .Clarify: nc += 1
				case .Role:
					if d.ev[i].by {np += 1} else {nr += 1}
				case .Mention:
					if d.ev[i].trail != 0 {nt += 1}
				case .Pron, .Noise:
				}
			}
			if gate.n[ad.RULE_CLAR] != nc || gate.n[ad.RULE_ROLE_A] != nr || gate.n[ad.RULE_ROLE_P] != np || gate.n[ad.RULE_TRAIL] != nt {
				bad += 1
				if bad <= 3 {fmt.printfln("  gate mismatch doc %d: clar %d/%d roleA %d/%d roleP %d/%d trail %d/%d rep=%d", s, gate.n[ad.RULE_CLAR], nc, gate.n[ad.RULE_ROLE_A], nr, gate.n[ad.RULE_ROLE_P], np, gate.n[ad.RULE_TRAIL], nt, gate.n[ad.RULE_REP])}
			}
		}
		fmt.printfln("gate structure mismatches: %d / 200", bad)
	}
	names := ad.SYSTEM_NAMES
	nd := 600
	for kind in ad.System_Kind {
		S := new(ad.System)
		ad.system_init(S, kind, &gate, 12345, 200)
		sc: ad.Score
		for s in 0 ..< nd {
			ad.gen_doc(d, u64(40000 + s), .A)
			before := S.meter
			ad.system_run_doc(S, d, a)
			ad.score_doc(&sc, d, a)
			_ = before
		}
		sc.meter = S.meter
		u := ad.utility(&sc)
		fmt.printfln("%-12s q=%d correct=%d wrong=%d abst=%d | twin c/w/a=%d/%d/%d trail c/w/a=%d/%d/%d role c/w=%d/%d | cost/doc=%.1f probes=%d util/doc=%.1f active_laws=%d",
			names[kind], sc.all.nq, sc.all.correct, sc.all.wrong, sc.all.abstain,
			sc.twin_m.correct, sc.twin_m.wrong, sc.twin_m.abstain,
			sc.trail_m.correct, sc.trail_m.wrong, sc.trail_m.abstain,
			sc.role.correct, sc.role.wrong,
			f64(ad.meter_units(sc.meter)) / f64(nd), S.spent, f64(u) / f64(nd), ad.learner_active_count(&S.L))
		fmt.printf("      cost/doc:")
		for k in ad.Cost_Kind {
			if sc.meter.n[k] > 0 {fmt.printf(" %v=%.1f", k, f64(sc.meter.n[k]) / f64(nd))}
		}
		fmt.println()
		if kind == .DV || kind == .Offline {
			kn := [3]string{"Reg", "Eq", "Role"}
			for k in 0 ..< ad.NKIND {
				fmt.printf("      %s laws:", kn[k])
				for am in S.L.active[k] {
					t := S.L.terms[k][am]
					fmt.printf(" [%x pos=%.1f neg=%.1f proven=%v]", am, t.pos, t.neg, t.proven)
				}
				fmt.println()
			}
			fmt.printfln("      calib: %v", S.L.calib)
			fmt.printfln("      lexbank n=%d active=%d", S.L.lex.n, S.L.lex.active)
			for i in 0 ..< S.L.lex.n {fmt.printfln("        map%d ema=%.2f votes=%v", i, S.L.lex.maps[i].ema, S.L.lex.maps[i].votes)}
			fmt.printfln("      admitted=%d evicted=%d refuted=%d discharged=%d rejected=%d subsumed=%d", S.L.admitted, S.L.evicted, S.L.refuted, S.L.discharged, S.L.rejected, S.L.subsumed)
		}
		ad.system_destroy(S)
		free(S)
	}
}
