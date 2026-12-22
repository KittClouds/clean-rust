package cost_audit

// Read-only audit of the F3-C economics (same streams, seeds and budgets as gr06_harness run_stream):
// cost per kind per doc, the doc at which each system's probe budget runs out, and correct/wrong/abstain
// before and after the first regime change. Answers three review questions; changes no result.
// usage: cost_audit

import "core:fmt"
import ad "../src"

stream_len :: proc(s: int) -> int {return 40 if s == 3 else 600}
regime_at :: proc(stream, i: int) -> ad.Regime {
	switch stream {
	case 1:
		return .A if i < 250 else .B
	case 2:
		if i < 200 {return .A}
		if i < 400 {return .B}
		return .A
	}
	return .A
}
doc_seed :: proc(stream, i: int) -> u64 {return 40000 + u64((i + 137 * stream) % 1000)}
first_change :: proc(stream: int) -> int {
	switch stream {
	case 1: return 250
	case 2: return 200
	}
	return -1
}

main :: proc() {
	ad.lex_init()
	gate: ad.Gate
	_ = ad.gate_init(&gate)
	defer ad.gate_destroy(&gate)
	names := ad.SYSTEM_NAMES
	snames := [4]string{"stationary", "shift_t250", "A_B_A", "short_40"}
	w := ad.COST_WEIGHT
	d := new(ad.Doc)
	a := new(ad.Answers)
	defer {free(d); free(a)}
	for st in 0 ..< 4 {
		n := stream_len(st)
		fc := first_change(st)
		fmt.printfln("== %s (%d docs)%s", snames[st], n, fmt.tprintf(", first regime change at doc %d", fc) if fc >= 0 else "")
		for kind in ad.System_Kind {
			S := new(ad.System)
			ad.system_init(S, kind, &gate, 9000, u32(n))
			dry := -1
			pre, post: [3]int // correct, wrong, abstain
			qs := 0
			for i in 0 ..< n {
				ad.gen_doc(d, doc_seed(st, i), regime_at(st, i))
				ad.system_run_doc(S, d, a)
				if dry < 0 && S.budget == 0 && kind != .DR0 {dry = i}
				sc: ad.Score
				ad.score_doc(&sc, d, a)
				qs += sc.all.nq
				seg := &pre if fc < 0 || i < fc else &post
				seg[0] += sc.all.correct
				seg[1] += sc.all.wrong
				seg[2] += sc.all.abstain
			}
			fmt.printf("  %-11s queries/doc=%.1f budget_dry_at_doc=%d", names[kind], f64(qs) / f64(n), dry)
			if fc >= 0 {
				fmt.printf(" | before c/w/a=%d/%d/%d after c/w/a=%d/%d/%d", pre[0], pre[1], pre[2], post[0], post[1], post[2])
			} else {
				fmt.printf(" | c/w/a=%d/%d/%d", pre[0], pre[1], pre[2])
			}
			fmt.printf("\n      units/doc by kind:")
			for k in ad.Cost_Kind {
				if S.meter.n[k] > 0 && w[k] > 0 {fmt.printf(" %v=%.1f", k, f64(S.meter.n[k] * w[k]) / f64(n))}
			}
			fmt.printfln("  | eq_fired=%d eq_wrong=%d eq_proven_fired=%d eq_proven_wrong=%d discharged=%d refuted=%d",
				S.eq_fired, S.eq_wrong, S.eq_proven_fired, S.eq_proven_wrong, S.L.discharged, S.L.refuted)
			ad.system_destroy(S)
			free(S)
		}
	}
}
