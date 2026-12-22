package gr06_harness

// GR06 Wave 1 (exposed only, seeds 40000..40999): F2 atlas, F3-A..F3-D.
// usage: gr06_harness <f2|f3a|f3b|f3c|f3d|all> <out_dir>

import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"
import "core:time"
import cb "../../cbwa-v2/src"
import ad "../src"

J: strings.Builder

// Odin's fmt reads `{` as the start of a format directive, so literal JSON braces are passed through
// as bytes 0x02/0x03 and restored in emit (receipts written before this fix did not parse).
jraw :: proc(format: string, args: ..any) {
	f, _ := strings.replace_all(format, "{", "\x02", context.temp_allocator)
	f, _ = strings.replace_all(f, "}", "\x03", context.temp_allocator)
	fmt.sbprintf(&J, f, ..args)
}

emit :: proc(dir, name: string) {
	for &c in J.buf {
		if c == 0x02 {c = '{'} else if c == 0x03 {c = '}'}
	}
	path := fmt.tprintf("%s/%s", dir, name)
	_ = os.write_entire_file(path, J.buf[:])
	fmt.printfln("wrote %s (%d bytes)", path, len(J.buf))
	strings.builder_reset(&J)
}

main :: proc() {
	ad.lex_init()
	strings.builder_init(&J)
	if len(os.args) < 3 {
		fmt.println("usage: gr06_harness <f2|f3a|f3b|f3c|f3d|all> <out_dir>")
		return
	}
	which, dir := os.args[1], os.args[2]
	all := which == "all"
	if all || which == "f2" {run_f2(dir)}
	if all || which == "f3a" {run_f3a(dir)}
	if all || which == "f3b" {run_f3b(dir)}
	if all || which == "f3c" {run_f3c(dir)}
	if all || which == "f3d" {run_f3d(dir)}
}

// ---------------------------------------------------------------------------------------------
// statistics
// ---------------------------------------------------------------------------------------------
paired :: proc(a, b: []i64) -> (mean, lo, hi: f64) {
	n := min(len(a), len(b))
	if n < 2 {return 0, 0, 0}
	s, s2 := 0.0, 0.0
	for i in 0 ..< n {
		x := f64(a[i] - b[i])
		s += x
		s2 += x * x
	}
	m := s / f64(n)
	v := (s2 - f64(n) * m * m) / f64(n - 1)
	se := math.sqrt(max(v, 0) / f64(n))
	return m, m - 1.96 * se, m + 1.96 * se
}

seg_mean :: proc(a: []i64, from, to: int) -> f64 {
	t := min(to, len(a))
	if from >= t {return 0}
	s := i64(0)
	for i in from ..< t {s += a[i]}
	return f64(s) / f64(t - from)
}

// last doc index at which cumulative(a) - cumulative(b) is negative, + 1; 0 if never negative; -1 if still negative at the end
settle :: proc(a, b: []i64) -> int {
	n := min(len(a), len(b))
	cum := i64(0)
	last := -1
	for i in 0 ..< n {
		cum += a[i] - b[i]
		if cum < 0 {last = i}
	}
	if last == n - 1 {return -1}
	return last + 1
}

// ---------------------------------------------------------------------------------------------
// streams
// ---------------------------------------------------------------------------------------------
STREAMS :: [4]string{"stationary", "shift_t250", "A_B_A", "short_40"}
stream_len :: proc(s: int) -> int {
	return 40 if s == 3 else 600
}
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
doc_seed :: proc(stream, i: int) -> u64 {
	return 40000 + u64((i + 137 * stream) % 1000)
}

Opts :: struct {
	bar_reg:      bool,
	sham_pct:     int,
	noise_pct:    int,
	no_children:  bool,
	retract_at:   int, // 0 = never
	seed:         u64,
	seed_shift:   int, // offsets doc seeds inside the ledger
}

Run :: struct {
	kind:        ad.System_Kind,
	up, uc:      [dynamic]i64,
	acc:         [dynamic][2]i32, // correct, wrong per doc
	c, w, a:     int,
	units, cone: u64,
	fires:       u64,
	active:      int,
	probes:      u32,
	par_comm, par_uns, eq_fired, eq_wrong, eq_pf, eq_pw: int,
	admitted, refuted, discharged, evicted, rewrites: u32,
	relax:       u64,
	proven_active, refuted_active: int,
	retracted:   int,
	reg_active_after: int,
	other_proven_before, other_proven_after: int,
}

count_proven_other :: proc(L: ^ad.Learner) -> int {
	n := 0
	for k in 1 ..< ad.NKIND {
		for am in L.active[k] {
			if L.terms[k][am].proven {n += 1}
		}
	}
	return n
}

step_doc :: proc(S: ^ad.System, d: ^ad.Doc, a: ^ad.Answers, r: ^Run) {
	before := S.meter
	ad.system_run_doc(S, d, a)
	sc: ad.Score
	ad.score_doc(&sc, d, a)
	du := ad.meter_units(S.meter) - ad.meter_units(before)
	dc := S.meter.n[.Cone_Read] - before.n[.Cone_Read]
	up := ad.V_CORRECT * i64(sc.all.correct) - ad.P_WRONG * i64(sc.all.wrong) - i64(du)
	append(&r.up, up)
	append(&r.uc, up - i64(dc))
	append(&r.acc, [2]i32{i32(sc.all.correct), i32(sc.all.wrong)})
	r.c += sc.all.correct
	r.w += sc.all.wrong
	r.a += sc.all.abstain
}

finish_run :: proc(S: ^ad.System, r: ^Run) {
	r.units = ad.meter_units(S.meter)
	r.cone = S.meter.n[.Cone_Read]
	r.fires = S.L.fires
	r.active = ad.learner_active_count(&S.L)
	r.probes = S.L.probes
	r.par_comm, r.par_uns = S.par_committed, S.par_unsound
	r.eq_fired, r.eq_wrong, r.eq_pf, r.eq_pw = S.eq_fired, S.eq_wrong, S.eq_proven_fired, S.eq_proven_wrong
	r.admitted, r.refuted, r.discharged, r.evicted = S.L.admitted, S.L.refuted, S.L.discharged, S.L.evicted
	r.rewrites = S.L.rewrites
	r.relax = S.meter.n[.Relax]
	for k in 0 ..< ad.NKIND {
		for am in S.L.active[k] {
			t := S.L.terms[k][am]
			if t.proven {r.proven_active += 1}
			if t.law_id >= 0 && S.L.reg.laws[t.law_id].status == .Refuted {r.refuted_active += 1}
		}
	}
}

run_stream :: proc(kind: ad.System_Kind, stream: int, budget: u32, gate: ^ad.Gate, o: Opts) -> Run {
	r := Run{kind = kind}
	S := new(ad.System)
	d := new(ad.Doc)
	a := new(ad.Answers)
	defer {free(S); free(d); free(a)}
	ad.system_init(S, kind, gate, 9000 + o.seed, budget)
	S.bar_reg = o.bar_reg
	S.sham_reg_pct = o.sham_pct
	S.noise_pct = o.noise_pct
	S.L.no_children = o.no_children
	n := stream_len(stream)
	for i in 0 ..< n {
		if o.retract_at > 0 && i == o.retract_at {
			r.other_proven_before = count_proven_other(&S.L)
			r.retracted = ad.learner_retract_kind(&S.L, .Reg)
			S.bar_reg = true
			r.reg_active_after = len(S.L.active[0])
			r.other_proven_after = count_proven_other(&S.L)
		}
		ad.gen_doc(d, doc_seed(stream, i + o.seed_shift), regime_at(stream, i))
		step_doc(S, d, a, &r)
	}
	finish_run(S, &r)
	ad.system_destroy(S)
	return r
}

free_run :: proc(r: ^Run) {
	delete(r.up)
	delete(r.uc)
	delete(r.acc)
}

// ---------------------------------------------------------------------------------------------
// F2 atlas
// ---------------------------------------------------------------------------------------------
run_f2 :: proc(dir: string) {
	d := new(ad.Doc)
	defer free(d)
	lanes := new(ad.Lanes)
	defer free(lanes)
	ndocs := 0
	// candidates
	reg_cand, reg_pos, reg_local2_stuck, reg_chasm, reg_blocked_ok, reg_pos_unstuck := 0, 0, 0, 0, 0, 0
	eq_cand, eq_pos, role_cand, role_pass := 0, 0, 0, 0
	// (a) order/role-reversal
	role_total, passive_total := 0, 0
	// (b) twin delayed resolution
	tw_m, tw_delayed, tw_para_gap, tw_unresolved := 0, 0, 0, 0
	mentions := 0
	// (c) super-entity / polysemy conflict
	trail_m, poly_m, conflict_m, trail_conf, poly_conf := 0, 0, 0, 0, 0
	// (d) contradictory witnesses
	cue_m, cue_wrong := 0, 0
	lanes_multi, lanes_contra := 0, 0
	for s in 0 ..< 1000 {
		for rep in 0 ..< 5 {
			seed := ad.hash_mix(u64(40000 + s), u64(rep) + 1)
			ad.gen_doc(d, seed, .A)
			ndocs += 1
			okeys: ad.Keys
			ad.oracle_keys(d, &okeys)
			n := int(d.n)
			// REG barriers
			for i in 1 ..< n {
				if d.ev[i - 1].op == .Mention && d.ev[i].op == .Mention && d.ev[i - 1].slot != d.ev[i].slot {
					reg_cand += 1
					commute := ad.oracle_commutes_adjacent(d, &okeys, i - 1)
					stuck := (i >= 2 && d.ev[i - 2].op == .Pron) || (i + 1 < n && d.ev[i + 1].op == .Pron)
					if commute {reg_pos += 1}
					if stuck {reg_local2_stuck += 1}
					if commute && stuck {reg_chasm += 1}
					if commute && !stuck {reg_pos_unstuck += 1}
					if !commute && stuck {reg_blocked_ok += 1}
				}
			}
			// EQ candidates
			ad.build_lanes(d, lanes)
			for sl in 0 ..< int(d.n_slot) {
				for ka in 0 ..< int(lanes.mc[sl]) {
					m := int(lanes.mi[sl][ka])
					for kb in ka + 1 ..< int(lanes.mc[sl]) {
						x := int(lanes.mi[sl][kb])
						eq_cand += 1
						if d.tr[m].ent == d.tr[x].ent {eq_pos += 1}
					}
					for kc in 0 ..< int(lanes.cc[sl]) {
						x := int(lanes.ci[sl][kc])
						eq_cand += 1
						if d.tr[m].ent == d.tr[x].ent {eq_pos += 1}
					}
				}
			}
			// roles
			for i in 0 ..< n {
				if d.ev[i].op == .Role {
					role_cand += 1
					role_total += 1
					if d.tr[i].agent_pos == 1 {passive_total += 1; role_pass += 1}
				}
			}
			// (b) twin delayed resolution
			for i in 0 ..< n {
				if d.ev[i].op != .Mention {continue}
				mentions += 1
				e := int(d.tr[i].ent)
				if e < 0 {continue}
				if d.ent_twin[e] {
					tw_m += 1
					found := false
					for j in i + 1 ..< n {
						if d.ev[j].op == .Clarify && int(d.tr[j].ent) == e {
							found = true
							if d.ev[j].para > d.ev[i].para {tw_para_gap += 1}
							break
						}
					}
					if found {tw_delayed += 1} else {tw_unresolved += 1}
				}
			}
			// (c) conflict lanes: lane holding >= 2 distinct true entities
			lane_conf: [ad.MAX_SLOT]bool
			for sl in 0 ..< int(d.n_slot) {
				first := i8(-2)
				for i in 0 ..< n {
					if (d.ev[i].op == .Mention || d.ev[i].op == .Clarify) && int(d.ev[i].slot) == sl {
						e := d.tr[i].ent
						if first == -2 {first = e} else if e != first {lane_conf[sl] = true}
					}
				}
			}
			for i in 0 ..< n {
				if d.ev[i].op != .Mention {continue}
				isconf := lane_conf[d.ev[i].slot]
				if isconf {conflict_m += 1}
				if d.ev[i].trail != 0 {
					trail_m += 1
					if isconf {trail_conf += 1}
				}
				if ad.LEX.alt_t[d.ev[i].surf] != ad.T_NONE {
					poly_m += 1
					if isconf {poly_conf += 1}
				}
			}
			// (d) contradictory witnesses (cue decoded under the true regime vs the true type)
			for i in 0 ..< n {
				if d.ev[i].op == .Mention && d.ev[i].cue != 0 {
					cue_m += 1
					if ad.cue_token_type(.A, u32(d.ev[i].cue)) != d.tr[i].qtype {cue_wrong += 1}
				}
			}
			for e in 0 ..< int(d.n_ent) {
				ncue := 0
				t0 := ad.T_NONE
				contra := false
				for i in 0 ..< n {
					if (d.ev[i].op == .Mention || d.ev[i].op == .Clarify) && int(d.tr[i].ent) == e && d.ev[i].cue != 0 {
						ncue += 1
						ty := ad.cue_token_type(.A, u32(d.ev[i].cue))
						if t0 == ad.T_NONE {t0 = ty} else if ty != t0 {contra = true}
					}
				}
				if ncue >= 2 {
					lanes_multi += 1
					if contra {lanes_contra += 1}
				}
			}
		}
	}
	pct :: proc(a, b: int) -> f64 {return 100.0 * f64(a) / f64(max(b, 1))}
	fmt.printfln("F2 atlas over %d traces (1000 ledger seeds x 5 replicates, regime A)", ndocs)
	fmt.printfln("  candidates: REG barriers=%d (oracle-commuting %d = %.1f%%), EQ pairs=%d (positive %.1f%%), ROLE=%d (passive %.1f%%)", reg_cand, reg_pos, pct(reg_pos, reg_cand), eq_cand, pct(eq_pos, eq_cand), role_cand, pct(role_pass, role_cand))
	fmt.printfln("  (a) order/role-reversal: passive clauses %d / %d roles = %.1f%% (a static first=agent rule is stuck on all of them)", passive_total, role_total, pct(passive_total, role_total))
	fmt.printfln("  (b) twin delayed resolution: twin mentions %d (%.1f%% of mentions); resolved by a later clarify %d (%.1f%%), of which across a paragraph boundary %d; never resolved %d", tw_m, pct(tw_m, mentions), tw_delayed, pct(tw_delayed, tw_m), tw_para_gap, tw_unresolved)
	fmt.printfln("  (c) conflict lanes: %d mentions (%.1f%%) sit in a lane with >=2 true entities; trail mentions %d (conflict %.1f%%); polysemous mentions %d (conflict %.1f%%)", conflict_m, pct(conflict_m, mentions), trail_m, pct(trail_conf, trail_m), poly_m, pct(poly_conf, poly_m))
	fmt.printfln("  (d) contradictory witnesses: wrong mention cues %d / %d = %.1f%%; entities with >=2 cues %d, of which self-contradicting %d (%.1f%%)", cue_wrong, cue_m, pct(cue_wrong, cue_m), lanes_multi, lanes_contra, pct(lanes_contra, lanes_multi))
	fmt.printfln("  (e) multi-hop chasm: barriers %d; oracle-relaxable %d; Local2-stuck %d; CHASM (relaxable but Local2-stuck) %d = %.2f%% of barriers (%.2f%% of relaxable); correctly blocked %d", reg_cand, reg_pos, reg_local2_stuck, reg_chasm, pct(reg_chasm, reg_cand), pct(reg_chasm, reg_pos), reg_blocked_ok)
	gate := "PASS(>=5%)" if pct(reg_chasm, reg_cand) >= 5 else ("DIAGNOSE(<1%: stop)" if pct(reg_chasm, reg_cand) < 1 else "BELOW_TARGET(1-5%)")
	fmt.printfln("  chasm prevalence gate: %s", gate)
	jraw("{\n  \"track\": \"F2\", \"traces\": %d, \"seed_ledger\": \"40000..40999 x 5 replicates (doc seed = hash_mix(ledger, rep+1))\", \"regime\": \"A\",\n", ndocs)
	jraw("  \"candidates\": {\"reg_barriers\": %d, \"reg_oracle_commuting\": %d, \"eq_pairs\": %d, \"eq_positive\": %d, \"role\": %d, \"role_passive\": %d},\n", reg_cand, reg_pos, eq_cand, eq_pos, role_cand, role_pass)
	jraw("  \"a_order_role_reversal\": {\"passive\": %d, \"roles\": %d, \"share_pct\": %.3f},\n", passive_total, role_total, pct(passive_total, role_total))
	jraw("  \"b_twin_delayed\": {\"twin_mentions\": %d, \"mentions\": %d, \"twin_share_pct\": %.3f, \"resolved_later\": %d, \"resolved_across_paragraph\": %d, \"never_resolved\": %d},\n", tw_m, mentions, pct(tw_m, mentions), tw_delayed, tw_para_gap, tw_unresolved)
	jraw("  \"c_conflict\": {\"conflict_mentions\": %d, \"mentions\": %d, \"conflict_pct\": %.3f, \"trail_mentions\": %d, \"trail_conflict_pct\": %.3f, \"poly_mentions\": %d, \"poly_conflict_pct\": %.3f},\n", conflict_m, mentions, pct(conflict_m, mentions), trail_m, pct(trail_conf, trail_m), poly_m, pct(poly_conf, poly_m))
	jraw("  \"d_contradiction\": {\"mention_cues\": %d, \"wrong\": %d, \"wrong_pct\": %.3f, \"entities_multi_cue\": %d, \"self_contradicting\": %d, \"contradiction_pct\": %.3f},\n", cue_m, cue_wrong, pct(cue_wrong, cue_m), lanes_multi, lanes_contra, pct(lanes_contra, lanes_multi))
	jraw("  \"e_chasm\": {\"definition\": \"barrier = adjacent Mention pair in different lanes (REG conflict); relaxable = exact-oracle swap commutes; Local2-stuck = a REG-observing Pron sits at i-2 or i+1; chasm = relaxable AND Local2-stuck (needs guarded relax + discharge, i.e. >=2 hops)\", \"barriers\": %d, \"relaxable\": %d, \"local2_stuck\": %d, \"chasm\": %d, \"chasm_pct_of_barriers\": %.4f, \"chasm_pct_of_relaxable\": %.4f, \"correctly_blocked\": %d, \"gate\": \"%s\"}\n}\n", reg_cand, reg_pos, reg_local2_stuck, reg_chasm, pct(reg_chasm, reg_cand), pct(reg_chasm, reg_pos), reg_blocked_ok, gate)
	emit(dir, "f2-atlas.json")
}

// ---------------------------------------------------------------------------------------------
// F3-A effect-barred fork + contradiction stress
// ---------------------------------------------------------------------------------------------
run_f3a :: proc(dir: string) {
	gate: ad.Gate
	_ = ad.gate_init(&gate)
	defer ad.gate_destroy(&gate)
	// stationary 600-doc stream, budget 600; arm D retracts the parent (REG) laws at doc 300.
	// Every arm is run over 5 replicates (probe-draw seed and ledger offset); comparisons are paired by replicate.
	NREP :: 5
	names := [5]string{"A_full", "B_parent_barred", "C_no_descendants", "D_parent_retracted_t300", "E_sham_parent_60pct"}
	opts := [5]Opts{{}, {bar_reg = true}, {no_children = true}, {retract_at = 300}, {sham_pct = 60}}
	runs: [5][NREP]Run
	for i in 0 ..< 5 {
		for k in 0 ..< NREP {
			o := opts[i]
			o.seed = u64(k)
			o.seed_shift = 53 * k
			runs[i][k] = run_stream(.DV, 0, 600, &gate, o)
		}
	}
	fmt.println("F3-A effect-barred fork (DV-Trace-AD, stationary 600 docs, budget 600, 5 replicates per arm)")
	jraw("{\n  \"track\": \"F3-A\", \"stream\": \"stationary 600 docs regime A, 5 replicates (probe seed k, ledger offset 53k) inside seeds 40000..40999, budget 600\",\n  \"arms\": [\n")
	for i in 0 ..< 5 {
		tp, tc, th, hc := f64(0), f64(0), f64(0), f64(0)
		sp2 := f64(0)
		par_unsound, eq_wrong, rew, relax, discharged := 0, 0, u32(0), u64(0), u32(0)
		for k in 0 ..< NREP {
			r := &runs[i][k]
			up := f64(sum(r.up[:]))
			tp += up
			sp2 += up * up
			tc += f64(sum(r.uc[:]))
			th += seg_mean(r.up[:], 300, 600)
			hc += seg_mean(r.uc[:], 300, 600)
			par_unsound += r.par_uns
			eq_wrong += r.eq_wrong
			rew += r.rewrites
			relax += r.relax
			discharged += r.discharged
		}
		nn := f64(NREP)
		sd := math.sqrt(max((sp2 - tp * tp / nn) / (nn - 1), 0))
		fmt.printfln("  %-26s util_primary mean=%.0f sd=%.0f | util_cone mean=%.0f | second-half primary %.1f/doc cone %.1f/doc | relax=%d par_unsound=%d eq_wrong=%d rewrite_children=%d discharged=%d", names[i], tp / nn, sd, tc / nn, th / nn, hc / nn, relax, par_unsound, eq_wrong, rew, discharged)
		jraw("    {\"arm\": \"%s\", \"util_primary_mean\": %.1f, \"util_primary_sd_across_replicates\": %.1f, \"util_cone_mean\": %.1f, \"second_half_primary_per_doc\": %.2f, \"second_half_cone_per_doc\": %.2f, \"relax_total\": %d, \"par_unsound_total\": %d, \"eq_wrong_total\": %d, \"rewrite_children_total\": %d, \"discharged_total\": %d, \"per_replicate_util_primary\": [", names[i], tp / nn, sd, tc / nn, th / nn, hc / nn, relax, par_unsound, eq_wrong, rew, discharged)
		for k in 0 ..< NREP {jraw("%d%s", sum(runs[i][k].up[:]), "," if k < NREP - 1 else "")}
		jraw("]}%s\n", "," if i < 4 else "")
	}
	jraw("  ],\n  \"paired_by_replicate_A_minus_arm\": [\n")
	for i in 1 ..< 5 {
		dp, dc, wins := f64(0), f64(0), 0
		dps: [NREP]f64
		for k in 0 ..< NREP {
			x := f64(sum(runs[0][k].up[:]) - sum(runs[i][k].up[:]))
			dps[k] = x
			dp += x
			dc += f64(sum(runs[0][k].uc[:]) - sum(runs[i][k].uc[:]))
			if x > 0 {wins += 1}
		}
		m := dp / f64(NREP)
		v := f64(0)
		for k in 0 ..< NREP {v += (dps[k] - m) * (dps[k] - m)}
		se := math.sqrt(v / f64(NREP - 1) / f64(NREP))
		fmt.printfln("  A - %-26s mean %+.0f  (se %.0f, t=%.2f)  A better in %d/%d replicates; cone-billed mean %+.0f", names[i], m, se, m / max(se, 1e-9), wins, NREP, dc / f64(NREP))
		jraw("    {\"A_minus\": \"%s\", \"mean_util_primary\": %.1f, \"se\": %.1f, \"t\": %.2f, \"A_better_in_replicates\": %d, \"of\": %d, \"mean_util_cone\": %.1f}%s\n", names[i], m, se, m / max(se, 1e-9), wins, NREP, dc / f64(NREP), "," if i < 4 else "")
	}
	jraw("  ],\n")
	d := &runs[3][0]
	fmt.printfln("  arm D retraction (rep0): %d REG laws retracted at doc 300; REG active after=%d; non-REG proven laws before=%d after=%d; refuted-but-active=%d", d.retracted, d.reg_active_after, d.other_proven_before, d.other_proven_after, d.refuted_active)
	jraw("  \"arm_D_retraction_rep0\": {\"reg_laws_retracted\": %d, \"reg_active_after\": %d, \"non_reg_proven_before\": %d, \"non_reg_proven_after\": %d, \"refuted_but_active\": %d, \"note\": \"REG, EQ and ROLE laws share no lineage in this domain, so retracting the REG parent cannot exercise parent->descendant inheritance; this arm only shows isolation\"},\n", d.retracted, d.reg_active_after, d.other_proven_before, d.other_proven_after, d.refuted_active)
	// contradiction stress: 30% injected wrong-type witnesses, five ledger offsets
	jraw("  \"contradiction_stress\": [\n")
	fmt.println("  contradiction stress (30% wrong-type witnesses on type/lexicon probes), 5 ledger offsets:")
	for noise in ([2]int{0, 30}) {
		for k in 0 ..< 5 {
			o := Opts{noise_pct = noise, seed = u64(k), seed_shift = 53 * k}
			r := run_stream(.DV, 0, 600, &gate, o)
			fmt.printfln("    noise=%2d%% rep%d util_primary=%d c/w/a=%d/%d/%d discharged=%d proven_active=%d eq_proven_fired=%d eq_proven_wrong=%d par_unsound=%d refuted=%d", noise, k, sum(r.up[:]), r.c, r.w, r.a, r.discharged, r.proven_active, r.eq_pf, r.eq_pw, r.par_uns, r.refuted)
			jraw("    {\"noise_pct\": %d, \"rep\": %d, \"util_primary\": %d, \"correct\": %d, \"wrong\": %d, \"abstain\": %d, \"discharged\": %d, \"proven_active\": %d, \"eq_proven_fired\": %d, \"eq_proven_wrong\": %d, \"par_unsound\": %d, \"refuted\": %d}%s\n", noise, k, sum(r.up[:]), r.c, r.w, r.a, r.discharged, r.proven_active, r.eq_pf, r.eq_pw, r.par_uns, r.refuted, "," if !(noise == 30 && k == 4) else "")
			free_run(&r)
		}
	}
	jraw("  ]\n}\n")
	emit(dir, "f3a-effect-barred-fork.json")
	for i in 0 ..< 5 {for k in 0 ..< NREP {free_run(&runs[i][k])}}
}

sum :: proc(a: []i64) -> i64 {
	t := i64(0)
	for x in a {t += x}
	return t
}

// ---------------------------------------------------------------------------------------------
// F3-B ANAMNESIS: R0 forward-only / R1 exhaustive / R2_FNF structural key
// ---------------------------------------------------------------------------------------------
Witness :: struct {
	surf:  u8,
	sp:    ad.Spine, // stored window (events 0..k-1)
	key:   ad.R2_Key,
}

window_spine :: proc(src: ^ad.Spine, idxs: []int, dst: ^ad.Spine) {
	dst.n = len(idxs)
	for j in 0 ..< len(idxs) {
		dst.R[j] = src.R[idxs[j]]
		dst.W[j] = src.W[idxs[j]]
		dst.tag[j] = src.tag[idxs[j]]
	}
}

KO: ad.Overlay
KO_ready: bool

key_of :: proc(sp: ^ad.Spine, shape: ad.Shape, seed: u64) -> (ad.R2_Key, u64) {
	if !KO_ready {
		ad.ov_init(&KO, sp)
		KO_ready = true
	}
	ad.ov_reset(&KO, sp)
	rng := ad.rng_make(seed, 0xA11)
	root := ad.ov_build(&KO, 0, sp.n, shape, &rng)
	k := ad.ov_r2_key(&KO, root)
	sib := KO.sibling_recomputed
	KO.sp = nil // the scratch overlay never keeps the caller's spine past this call
	return k, sib
}

run_f3b :: proc(dir: string) {
	d := new(ad.Doc)
	defer free(d)
	sp := new(ad.Spine)
	defer free(sp)
	// witness generation: byte-identical twin pairs (same surface = same lane, different true entities) with their local window
	gen_witnesses :: proc(d: ^ad.Doc, sp: ^ad.Spine, from_seed: int, want: int, out: ^[dynamic]Witness) {
		seed := from_seed
		for len(out) < want {
			ad.gen_doc(d, ad.hash_mix(u64(40000 + seed % 1000), u64(seed / 1000) + 11), .A)
			seed += 1
			ad.spine_from_doc(sp, d)
			n := int(d.n)
			for i in 0 ..< n {
				if d.ev[i].op != .Mention {continue}
				for j in i + 1 ..< n {
					if d.ev[j].op == .Mention && d.ev[j].slot == d.ev[i].slot && d.tr[j].ent != d.tr[i].ent {
						// window: first lane mention .. j (last 15 events), then a synthesized pending clarification
						f := i
						for x in 0 ..< i {
							if d.ev[x].op == .Mention && d.ev[x].slot == d.ev[i].slot {f = x; break}
						}
						lo := max(f, j - 14)
						idxs: [16]int
						k := 0
						for x in lo ..= j {
							idxs[k] = x
							k += 1
						}
						w: Witness
						w.surf = d.ev[i].surf
						window_spine(sp, idxs[:k], &w.sp)
						w.sp.R[k] = 0
						w.sp.W[k] = sp.R[j]
						w.sp.tag[k] = u16(ad.Op.Clarify)
						w.sp.n = k + 1
						w.key, _ = key_of(&w.sp, .Balanced, 1)
						append(out, w)
						break
					}
				}
				if len(out) >= want {break}
			}
		}
	}
	// probes: clarify events with their lane window in fresh documents
	Probe :: struct {
		surf: u8,
		sp:   ad.Spine,
	}
	probes: [dynamic]Probe
	defer delete(probes)
	{
		seed := 7000
		for len(probes) < 300 {
			ad.gen_doc(d, ad.hash_mix(u64(40000 + seed % 1000), u64(seed / 1000) + 97), .A)
			seed += 1
			ad.spine_from_doc(sp, d)
			n := int(d.n)
			for c in 0 ..< n {
				if d.ev[c].op != .Clarify {continue}
				// lane window: first lane mention .. last lane mention before c (last 15 events), then c
				f, lastm := -1, -1
				for x in 0 ..< c {
					if d.ev[x].op == .Mention && d.ev[x].slot == d.ev[c].slot {
						if f < 0 {f = x}
						lastm = x
					}
				}
				if f < 0 {continue}
				lo := max(f, lastm - 14)
				idxs: [16]int
				k := 0
				for x in lo ..= lastm {
					idxs[k] = x
					k += 1
				}
				idxs[k] = c
				k += 1
				p: Probe
				p.surf = d.ev[c].surf
				window_spine(sp, idxs[:k], &p.sp)
				append(&probes, p)
				if len(probes) >= 300 {break}
			}
		}
	}
	fmt.println("F3-B ANAMNESIS delayed-resolution bank (R0 forward-only / R1 exhaustive recompute / R2_FNF keyed)")
	jraw("{\n  \"track\": \"F3-B\", \"probes\": %d, \"rows\": [\n", len(probes))
	sizes := [4]int{10, 100, 1000, 10000}
	for N, si in sizes {
		fmt.printfln("  ... building N_bank=%d", N)
		bank: [dynamic]Witness
		defer delete(bank)
		gen_witnesses(d, sp, 1 + si * 20000, N, &bank)
		// R2 index: (surface, key.hash, key.presence) -> witness ids
		Idx :: struct {
			s: u8,
			h: u64,
			p: u64,
		}
		index := make(map[Idx][dynamic]int)
		defer {
			for _, v in index {delete(v)}
			delete(index)
		}
		t_ins0 := time.tick_now()
		for w, wi in bank {
			k := Idx{w.surf, w.key.hash, w.key.presence}
			l := index[k]
			append(&l, wi)
			index[k] = l
		}
		ins_ns := time.duration_nanoseconds(time.tick_since(t_ins0))
		missed_r2, missed_r0, wakes_r1, wakes_r2, checks_r1, checks_r2, sib := 0, 0, 0, 0, 0, 0, u64(0)
		t_r1, t_r2, t_r1s: i64
		wakes_r1s := 0
		for &p, pi in probes {
			pk, s0 := key_of(&p.sp, .Left_Deep, u64(pi))
			sib += s0
			// R1: exhaustive; recompute each witness key under a randomly shaped rope
			t0 := time.tick_now()
			wake1: [dynamic]int
			for w, wi in bank {
				checks_r1 += 1
				if w.surf != p.surf {continue}
				kk, s1 := key_of(&bank[wi].sp, .Random, u64(wi) * 7 + u64(pi))
				sib += s1
				if kk.hash == pk.hash && kk.presence == pk.presence {append(&wake1, wi)}
			}
			t_r1 += time.duration_nanoseconds(time.tick_since(t0))
			// R1s: exhaustive scan comparing STORED keys (cheapest possible exhaustive baseline)
			ts := time.tick_now()
			for &w in bank {
				if w.surf == p.surf && w.key.hash == pk.hash && w.key.presence == pk.presence {wakes_r1s += 1}
			}
			t_r1s += time.duration_nanoseconds(time.tick_since(ts))
			// R2_FNF: structural-key lookup, verified by the stored key only
			t1 := time.tick_now()
			wake2: [dynamic]int
			if l, ok := index[Idx{p.surf, pk.hash, pk.presence}]; ok {
				for wi in l {append(&wake2, wi)}
				checks_r2 += len(l)
			}
			checks_r2 += 1
			t_r2 += time.duration_nanoseconds(time.tick_since(t1))
			wakes_r1 += len(wake1)
			wakes_r2 += len(wake2)
			// missed wakes of R2 versus R1
			for a in wake1 {
				found := false
				for b in wake2 {if a == b {found = true; break}}
				if !found {missed_r2 += 1}
			}
			// R0 forward-only wakes only witnesses created in the same document: none are in this bank
			missed_r0 += len(wake1)
			delete(wake1)
			delete(wake2)
		}
		np := len(probes)
		fmt.printfln("  N_bank=%-5d wakes R1=%d R2=%d  missed R2=%d (R0 misses %d) sibling_recomputed=%d | checks/probe R1=%.1f R2=%.2f | ns/probe R1(recompute)=%.0f R1s(stored-key scan)=%.0f (wakes %d) R2=%.0f | R2 build=%.0f ns/witness", N, wakes_r1, wakes_r2, missed_r2, missed_r0, sib, f64(checks_r1) / f64(np), f64(checks_r2) / f64(np), f64(t_r1) / f64(np), f64(t_r1s) / f64(np), wakes_r1s, f64(t_r2) / f64(np), f64(ins_ns) / f64(N))
		jraw("    {\"n_bank\": %d, \"wakes_r1\": %d, \"wakes_r2\": %d, \"missed_wakes_r2_vs_r1\": %d, \"missed_wakes_r0_vs_r1\": %d, \"sibling_recomputed\": %d, \"checks_per_probe_r1\": %.2f, \"checks_per_probe_r2\": %.3f, \"ns_per_probe_r1_recompute\": %.1f, \"ns_per_probe_r1s_stored_key_scan\": %.1f, \"wakes_r1s\": %d, \"ns_per_probe_r2\": %.1f, \"r2_index_build_ns_per_witness\": %.1f, \"r2_faster\": %v}%s\n",
			N, wakes_r1, wakes_r2, missed_r2, missed_r0, sib, f64(checks_r1) / f64(np), f64(checks_r2) / f64(np), f64(t_r1) / f64(np), f64(t_r1s) / f64(np), wakes_r1s, f64(t_r2) / f64(np), f64(ins_ns) / f64(N), t_r2 < t_r1, "," if si < 3 else "")
	}
	jraw("  ],\n  \"note\": \"R1 recomputes every witness key under a random rope shape per probe; R2 looks up the key stored under a balanced rope. The probe window is the lane mentions before the clarification plus the clarification. A wake = same surface and equal R2 key (layer-adjacent conflict-edge multiset hash + presence mask). Wake predicate is structural, not an exact entity-resolution oracle.\"\n}\n")
	emit(dir, "f3b-anamnesis.json")
}

// ---------------------------------------------------------------------------------------------
// F3-C economics + dispatch crossover
// ---------------------------------------------------------------------------------------------
run_f3c :: proc(dir: string) {
	gate: ad.Gate
	_ = ad.gate_init(&gate)
	defer ad.gate_destroy(&gate)
	names := ad.SYSTEM_NAMES
	snames := STREAMS
	kinds := [6]ad.System_Kind{.DR0, .DR1, .DR3, .Eager, .Offline, .DV}
	fmt.println("F3-C strong-rival economics (equal probe budget = 1 per stream doc; primary billing = summary descent, sensitivity = full cone)")
	jraw("{\n  \"track\": \"F3-C\", \"budget_rule\": \"probe budget = stream length (1 probe/doc average) for every system that probes\",\n  \"streams\": [\n")
	for st in 0 ..< 4 {
		n := stream_len(st)
		runs: [6]Run
		for k in 0 ..< 6 {runs[k] = run_stream(kinds[k], st, u32(n), &gate, {})}
		fmt.printfln("  stream %-11s (%d docs)", snames[st], n)
		jraw("    {\"stream\": \"%s\", \"docs\": %d, \"systems\": [\n", snames[st], n)
		for k in 0 ..< 6 {
			r := &runs[k]
			fmt.printfln("    %-12s util_primary/doc=%8.1f util_cone/doc=%8.1f c/w/a=%d/%d/%d cost/doc=%.0f probes=%d eq_wrong=%d par_unsound=%d active=%d",
				names[kinds[k]], f64(sum(r.up[:])) / f64(n), f64(sum(r.uc[:])) / f64(n), r.c, r.w, r.a, f64(r.units) / f64(n), r.probes, r.eq_wrong, r.par_uns, r.active)
			jraw("      {\"system\": \"%s\", \"util_primary\": %d, \"util_cone\": %d, \"util_primary_per_doc\": %.2f, \"util_cone_per_doc\": %.2f, \"correct\": %d, \"wrong\": %d, \"abstain\": %d, \"cost_units\": %d, \"cone_reads\": %d, \"probes\": %d, \"learner_fires\": %d, \"active_laws\": %d, \"par_unsound\": %d, \"eq_wrong\": %d}%s\n",
				names[kinds[k]], sum(r.up[:]), sum(r.uc[:]), f64(sum(r.up[:])) / f64(n), f64(sum(r.uc[:])) / f64(n), r.c, r.w, r.a, r.units, r.cone, r.probes, r.fires, r.active, r.par_uns, r.eq_wrong, "," if k < 5 else "")
		}
		jraw("    ],\n     \"paired_dv_vs\": [\n")
		refs := [4]int{2, 4, 0, 3} // DR3, Offline, DR0, Eager
		for ri in 0 ..< 4 {
			m, lo, hi := paired(runs[5].up[:], runs[refs[ri]].up[:])
			mc, lc, hc := paired(runs[5].uc[:], runs[refs[ri]].uc[:])
			se := settle(runs[5].up[:], runs[refs[ri]].up[:])
			fmt.printfln("      DV - %-8s primary %+8.1f [%+.1f,%+.1f]/doc  cone %+8.1f [%+.1f,%+.1f]/doc  cumulative-settle doc=%d", names[kinds[refs[ri]]], m, lo, hi, mc, lc, hc, se)
			jraw("      {\"vs\": \"%s\", \"primary_mean\": %.3f, \"primary_ci\": [%.3f, %.3f], \"cone_mean\": %.3f, \"cone_ci\": [%.3f, %.3f], \"cumulative_settle_doc\": %d}%s\n", names[kinds[refs[ri]]], m, lo, hi, mc, lc, hc, se, "," if ri < 3 else "")
		}
		jraw("    ],\n")
		// segment utility per doc
		if st == 1 || st == 2 {
			jraw("     \"segments\": [\n")
			cuts: []int = {0, 250, 600} if st == 1 else {0, 200, 400, 600}
			for k in 0 ..< 6 {
				fmt.printf("      seg %-12s", names[kinds[k]])
				jraw("      {\"system\": \"%s\", \"util_primary_per_doc\": [", names[kinds[k]])
				for c in 0 ..< len(cuts) - 1 {
					v := seg_mean(runs[k].up[:], cuts[c], cuts[c + 1])
					fmt.printf(" %8.1f", v)
					jraw("%.2f%s", v, "," if c < len(cuts) - 2 else "")
				}
				fmt.println()
				jraw("]}%s\n", "," if k < 5 else "")
			}
			jraw("    ],\n")
		}
		// |L| sensitivity for learned systems: linear dispatch bills every absent law per evaluation
		jraw("     \"library_size_sensitivity\": [\n")
		Ls := [4]int{16, 48, 128, 512}
		for li in 0 ..< 4 {
			for pass, pk in ([2]int{4, 5}) {
				r := &runs[pass]
				extra_lin := i64(0)
				if Ls[li] > r.active {extra_lin = i64(r.fires) * i64(Ls[li] - r.active)}
				extra_idx := i64(r.fires) // one trigger-index lookup per evaluation
				fmt.printfln("      |L|=%-3d %-8s primary util: linear dispatch %d, indexed dispatch %d", Ls[li], names[kinds[pass]], sum(r.up[:]) - extra_lin, sum(r.up[:]) - extra_idx)
				jraw("      {\"L\": %d, \"system\": \"%s\", \"util_primary_linear_dispatch\": %d, \"util_primary_indexed_dispatch\": %d}%s\n", Ls[li], names[kinds[pass]], sum(r.up[:]) - extra_lin, sum(r.up[:]) - extra_idx, "," if !(li == 3 && pk == 1) else "")
			}
		}
		jraw("    ]\n    }%s\n", "," if st < 3 else "")
		for k in 0 ..< 6 {free_run(&runs[k])}
	}
	jraw("  ],\n")
	dispatch_crossover(0)
	jraw(",\n")
	dispatch_crossover(1)
	jraw("}\n")
	emit(dir, "f3c-economics-and-dispatch.json")
}

// wall-clock dispatch: linear scan vs trigger index vs bit-plane gating, all with exact parity
dispatch_crossover :: proc(libkind: int) {
	d := new(ad.Doc)
	defer free(d)
	lanes := new(ad.Lanes)
	defer free(lanes)
	atoms: [dynamic]u32
	defer delete(atoms)
	for s in 0 ..< 400 {
		ad.gen_doc(d, 40000 + u64(s), .A)
		ad.build_lanes(d, lanes)
		for sl in 0 ..< int(d.n_slot) {
			for ka in 0 ..< int(lanes.mc[sl]) {
				m := int(lanes.mi[sl][ka])
				for kc in 0 ..< int(lanes.cc[sl]) {append(&atoms, ad.eq_atoms(d, lanes, m, int(lanes.ci[sl][kc])))}
				for kb in ka + 1 ..< int(lanes.mc[sl]) {append(&atoms, ad.eq_atoms(d, lanes, m, int(lanes.mi[sl][kb])))}
			}
		}
	}
	fmt.printfln("  dispatch microbench: %d real candidate atom sets", len(atoms))
	jraw("  \"dispatch_crossover_%s\": {\"candidates\": %d, \"rows\": [\n", "conj3" if libkind == 0 else "mixed", len(atoms))
	Ls := [10]int{16, 32, 48, 64, 96, 128, 192, 256, 384, 512}
	best_prev := ""
	for L, li in Ls {
		r := ad.rng_make(0xD15, u64(L))
		masks := make([]u32, L)
		defer delete(masks)
		// library of 3-atom conjunction triggers over the 16 EQ atoms (mix of 1..3 atoms)
		for i in 0 ..< L {
			m := u32(0)
			k := 3 if libkind == 0 else 1 + ad.rng_below(&r, 3)
			for _ in 0 ..< k {m |= u32(1) << u32(ad.rng_below(&r, 16))}
			masks[i] = m
		}
		// trigger index: bucket by lowest set atom
		bucket: [16][dynamic]u32
		defer for b in 0 ..< 16 {delete(bucket[b])}
		for m in masks {
			low := u32(0)
			for b in u32(0) ..< 16 {if (m & (u32(1) << b)) != 0 {low = b; break}}
			append(&bucket[low], m)
		}
		// bit-planes: plane[a] has bit i set when term i requires atom a
		words := (L + 63) / 64
		planes := make([]u64, 16 * words)
		defer delete(planes)
		valid := make([]u64, words)
		defer delete(valid)
		for i in 0 ..< L {
			valid[i / 64] |= u64(1) << u64(i % 64)
			for a in u32(0) ..< 16 {
				if (masks[i] & (u32(1) << a)) != 0 {planes[int(a) * words + i / 64] |= u64(1) << u64(i % 64)}
			}
		}
		parity := 0
		reps := 30
		t0 := time.tick_now()
		lin_fires := 0
		for _ in 0 ..< reps {
			for at in atoms {
				hit := false
				for m in masks {
					if (at & m) == m {hit = true; break}
				}
				if hit {lin_fires += 1}
			}
		}
		t_lin := time.duration_nanoseconds(time.tick_since(t0))
		t1 := time.tick_now()
		idx_fires := 0
		for _ in 0 ..< reps {
			for at in atoms {
				hit := false
				for a in u32(0) ..< 16 {
					if (at & (u32(1) << a)) == 0 {continue}
					for m in bucket[a] {
						if (at & m) == m {hit = true; break}
					}
					if hit {break}
				}
				if hit {idx_fires += 1}
			}
		}
		t_idx := time.duration_nanoseconds(time.tick_since(t1))
		t2 := time.tick_now()
		bp_fires := 0
		for _ in 0 ..< reps {
			for at in atoms {
				hit := false
				for w in 0 ..< words {
					missing := u64(0)
					for a in u32(0) ..< 16 {
						if (at & (u32(1) << a)) == 0 {missing |= planes[int(a) * words + w]}
					}
					if (valid[w] & ~missing) != 0 {hit = true; break}
				}
				if hit {bp_fires += 1}
			}
		}
		t_bp := time.duration_nanoseconds(time.tick_since(t2))
		if lin_fires != idx_fires || lin_fires != bp_fires {parity += 1}
		nc := f64(len(atoms) * reps)
		best := "linear"
		bt := t_lin
		if t_idx < bt {best = "indexed"; bt = t_idx}
		if t_bp < bt {best = "bitplane"; bt = t_bp}
		fmt.printfln("    [%s] |L|=%-4d ns/candidate linear=%6.1f indexed=%6.1f bitplane=%6.1f  fastest=%s  parity_violations=%d  hit_rate=%.3f", "conj3" if libkind == 0 else "mixed", L, f64(t_lin) / nc, f64(t_idx) / nc, f64(t_bp) / nc, best, parity, f64(lin_fires) / nc)
		jraw("    {\"L\": %d, \"ns_per_candidate_linear\": %.2f, \"ns_per_candidate_indexed\": %.2f, \"ns_per_candidate_bitplane\": %.2f, \"fastest\": \"%s\", \"parity_violations\": %d, \"hit_rate\": %.4f}%s\n", L, f64(t_lin) / nc, f64(t_idx) / nc, f64(t_bp) / nc, best, parity, f64(lin_fires) / nc, "," if li < 9 else "")
		_ = best_prev
	}
	jraw("  ], \"note\": \"synthetic random 1-3 atom triggers over 16 atoms; first-match early exit for linear and indexed, word-parallel for bitplane; wall-clock on this machine, single thread\"}\n")
}

// ---------------------------------------------------------------------------------------------
// F3-D plasticity fork
// ---------------------------------------------------------------------------------------------
learner_digest :: proc(L: ^ad.Learner) -> u64 {
	h := u64(0xD16E57)
	for k in 0 ..< ad.NKIND {
		for am in L.active[k] {
			t := L.terms[k][am]
			h = ad.hash_mix(h, u64(am) | u64(k) << 40)
			h = ad.hash_mix(h, u64(transmute(u32)t.pos) | u64(transmute(u32)t.neg) << 32)
			h = ad.hash_mix(h, u64(i64(t.law_id) + 1) | (1 << 48 if t.proven else 0))
		}
	}
	for i in 0 ..< L.lex.n {
		for a in 0 ..< ad.LEX_TOK {
			for b in 0 ..< ad.NTYPE {h = ad.hash_mix(h, u64(L.lex.maps[i].votes[a][b]) + 1)}
		}
	}
	h = ad.hash_mix(h, u64(L.lex.active) + 1000)
	for c in 0 ..< ad.NCLASS {
		h = ad.hash_mix(h, u64(transmute(u32)L.calib.ok[c]) | u64(transmute(u32)L.calib.n[c]) << 32)
	}
	return h
}

seal_digest :: proc(dig: u64, gen: u64, parent_gen: u64, parent_dig: [32]u8, active: u32) -> (cb.Sealed_Gen_Envelope, cb.Handoff_Verdict) {
	c := cb.Continuation_Contract{gen_id = gen, contract_tier = .Revision_Capable_Crystal, active_law_count = active, event_count = dig & 0xFFFF}
	for i in 0 ..< 32 {
		c.model_summary_digest[i] = u8(dig >> u64((i % 8) * 8)) ~ u8(i)
		c.proof_frontier_digest[i] = u8(i * 3 + 1)
		c.generation_state_digest[i] = u8(dig >> u64(((i + 3) % 8) * 8))
		c.declared_menu_digest[i] = u8(i * 7 + 3)
		c.cold_history_digest[i] = u8(dig >> u64(((i + 5) % 8) * 8)) | 1
	}
	return cb.seal_generation_envelope(c, parent_gen, parent_dig)
}

Plast :: struct {
	h1, h32, ceil: f64, // util per doc: first 3 docs, first 32 docs, last 100 docs of the segment
	acc32, accceil: f64,
	up: [dynamic]i64,
}

seg_plast :: proc(r: ^Run, from, to: int) -> Plast {
	p: Plast
	p.h1 = seg_mean(r.up[:], from, from + 3)
	p.h32 = seg_mean(r.up[:], from, from + 32)
	p.ceil = seg_mean(r.up[:], max(from, to - 100), to)
	acc :: proc(r: ^Run, a, b: int) -> f64 {
		c, w := 0, 0
		for i in a ..< min(b, len(r.acc)) {c += int(r.acc[i][0]); w += int(r.acc[i][1])}
		return f64(c) / f64(max(c + w, 1))
	}
	p.acc32 = acc(r, from, from + 32)
	p.accceil = acc(r, max(from, to - 100), to)
	return p
}

run_f3d :: proc(dir: string) {
	gate: ad.Gate
	_ = ad.gate_init(&gate)
	defer ad.gate_destroy(&gate)
	REG :: [4]ad.Regime{.A, .B, .C, .A}
	SEG :: 200
	segs := REG
	Mk :: struct {
		S:    ^ad.System,
		run:  Run,
	}
	// consolidated: one learner through A, B, C, A' with +SEG budget at every regime boundary
	cons := Mk{S = new(ad.System)}
	ad.system_init(cons.S, .DV, &gate, 31000, SEG)
	cons.run.kind = .DV
	d := new(ad.Doc)
	a := new(ad.Answers)
	defer {free(d); free(a)}
	fresh: [4]Mk // fresh learner for each regime (fresh[0] = A baseline, fresh[3] = fresh on returning A)
	for i in 0 ..< 4 {
		fresh[i].S = new(ad.System)
		ad.system_init(fresh[i].S, .DV, &gate, 32000 + u64(i), SEG)
		fresh[i].run.kind = .DV
	}
	reload := Mk{S = new(ad.System)} // replays A only, then the returning A (never saw B or C)
	ad.system_init(reload.S, .DV, &gate, 31000, SEG)
	reload.run.kind = .DV
	var_seal: cb.Sealed_Gen_Envelope
	seal_dig := u64(0)
	parent_dig: [32]u8
	reload_verdict := cb.Handoff_Verdict.Ok
	drift := 0
	h0_par_unsound, h0_par_comm, h0_eq_pw, h0_eq_wrong := 0, 0, 0, 0
	h0_state_active := 0
	for si in 0 ..< 4 {
		if si > 0 {cons.S.budget += SEG}
		for i in 0 ..< SEG {
			seed := 40000 + u64((si * SEG + i + 211) % 1000)
			ad.gen_doc(d, seed, segs[si])
			step_doc(cons.S, d, a, &cons.run)
			if si == 0 || si == 3 {
				// reload twin: A then A' only
				ad.gen_doc(d, seed, segs[si])
				step_doc(reload.S, d, a, &reload.run)
			}
			ad.gen_doc(d, seed, segs[si])
			// fresh learner for this regime
			step_doc(fresh[si].S, d, a, &fresh[si].run)
		}
		if si == 0 {
			// H0 audit on A and seal the learner state
			h0_par_unsound, h0_par_comm = cons.S.par_unsound, cons.S.par_committed
			h0_eq_pw, h0_eq_wrong = cons.S.eq_proven_wrong, cons.S.eq_wrong
			h0_state_active = ad.learner_active_count(&cons.S.L)
			seal_dig = learner_digest(&cons.S.L)
			var_seal, reload_verdict = seal_digest(seal_dig, 1, 0, parent_dig, u32(h0_state_active))
			// determinism / reload check: the replayed learner must hash to the sealed digest
			if learner_digest(&reload.S.L) != seal_dig {drift += 1}
			re := var_seal
			if cb.verify_gen_chain_handoff(&re, .Revision_Capable_Crystal, 0, parent_dig) != .Ok {reload_verdict = .Digest_Mismatch}
			reload.S.budget += 0
		}
		if si == 3 {reload.S.budget += 0}
		if si == 0 {
			// the reload twin sits idle during B and C; give it the returning-A budget at si==3
		}
		if si == 2 {reload.S.budget += SEG}
	}
	finish_run(cons.S, &cons.run)
	finish_run(reload.S, &reload.run)
	for i in 0 ..< 4 {finish_run(fresh[i].S, &fresh[i].run)}
	fmt.println("F3-D Lacey plasticity fork (DV consolidated vs fresh-start; regimes A -> B -> C -> A', 200 docs each, +200 probes per regime)")
	jraw("{\n  \"track\": \"F3-D\", \"regimes\": [\"A\", \"B\", \"C\", \"A_return\"], \"docs_per_regime\": %d, \"budget_per_regime\": %d,\n", SEG, SEG)
	fmt.printfln("  H0 on A: par_committed=%d par_unsound=%d eq_wrong=%d eq_proven_wrong=%d active_laws=%d; envelope seal verdict=%v; sealed learner digest %016x; replay-reload drift=%d", h0_par_comm, h0_par_unsound, h0_eq_wrong, h0_eq_pw, h0_state_active, reload_verdict, seal_dig, drift)
	jraw("  \"H0\": {\"par_committed\": %d, \"par_unsound\": %d, \"eq_wrong\": %d, \"eq_proven_wrong\": %d, \"active_laws\": %d, \"envelope_seal_verdict\": \"%v\", \"sealed_digest\": \"%016x\", \"replay_reload_digest_drift\": %d, \"envelope_digest_prefix\": \"%02x%02x%02x%02x\"},\n",
		h0_par_comm, h0_par_unsound, h0_eq_wrong, h0_eq_pw, h0_state_active, reload_verdict, seal_dig, drift, var_seal.envelope_digest[0], var_seal.envelope_digest[1], var_seal.envelope_digest[2], var_seal.envelope_digest[3])
	rn := [4]string{"A", "B", "C", "A_return"}
	jraw("  \"segments\": [\n")
	for si in 1 ..< 4 {
		c := seg_plast(&cons.run, si * SEG, (si + 1) * SEG)
		// fresh run only covers its own regime: its docs are indexed from 0
		f := seg_plast(&fresh[si].run, 0, SEG)
		cs := cons.run.up[si * SEG:(si + 1) * SEG]
		fs := fresh[si].run.up[:]
		m32, lo32, hi32 := paired(cs[:32], fs[:32])
		mall, loall, hiall := paired(cs, fs)
		mc100, lc100, hc100 := paired(cs[SEG - 100:], fs[SEG - 100:])
		oss := hi32 < 0 || hc100 < 0
		fmt.printfln("  %-8s consolidated vs fresh | H1(first 3 docs) %.1f vs %.1f | H32(first 32 docs) %.1f vs %.1f diff %+.1f [%+.1f,%+.1f] acc %.3f vs %.3f | ceiling(last 100) %.1f vs %.1f diff %+.1f [%+.1f,%+.1f] | all-200 diff %+.1f [%+.1f,%+.1f] | CI-excludes-zero-negative(ossification signal)=%v",
			rn[si], c.h1, f.h1, c.h32, f.h32, m32, lo32, hi32, c.acc32, f.acc32, c.ceil, f.ceil, mc100, lc100, hc100, mall, loall, hiall, oss)
		jraw("    {\"regime\": \"%s\", \"H1_first3_util\": [%.2f, %.2f], \"H32_first32_util\": [%.2f, %.2f], \"H32_diff\": [%.3f, %.3f, %.3f], \"H32_acc\": [%.4f, %.4f], \"ceiling_last100_util\": [%.2f, %.2f], \"ceiling_diff\": [%.3f, %.3f, %.3f], \"ceiling_acc\": [%.4f, %.4f], \"all_diff\": [%.3f, %.3f, %.3f], \"ossification_signal\": %v}%s\n",
			rn[si], c.h1, f.h1, c.h32, f.h32, m32, lo32, hi32, c.acc32, f.acc32, c.ceil, f.ceil, mc100, lc100, hc100, c.accceil, f.accceil, mall, loall, hiall, oss, "," if si < 3 else "")
	}
	jraw("  ],\n")
	// restoration on returning A
	ret_c := cons.run.up[3 * SEG:4 * SEG]
	ret_r := reload.run.up[SEG:2 * SEG]
	ret_f := fresh[3].run.up[:]
	endA_c := seg_mean(cons.run.up[:], SEG - 100, SEG)
	m1, l1, h1 := paired(ret_c, ret_f)
	m2, l2, h2 := paired(ret_r, ret_f)
	m3, l3, h3 := paired(ret_c, ret_r)
	fmt.printfln("  Restoration on returning A: continuing-consolidated last100=%.1f first32=%.1f | reload(A only) last100=%.1f first32=%.1f | fresh last100=%.1f first32=%.1f | end-of-first-A ceiling=%.1f", seg_mean(ret_c, 100, SEG), seg_mean(ret_c, 0, 32), seg_mean(ret_r, 100, SEG), seg_mean(ret_r, 0, 32), seg_mean(ret_f, 100, SEG), seg_mean(ret_f, 0, 32), endA_c)
	fmt.printfln("    paired all-200: continuing-fresh %+.1f [%+.1f,%+.1f]; reload-fresh %+.1f [%+.1f,%+.1f]; continuing-reload %+.1f [%+.1f,%+.1f]", m1, l1, h1, m2, l2, h2, m3, l3, h3)
	jraw("  \"restoration\": {\"continuing_first32\": %.2f, \"continuing_last100\": %.2f, \"reload_first32\": %.2f, \"reload_last100\": %.2f, \"fresh_first32\": %.2f, \"fresh_last100\": %.2f, \"end_of_first_A_ceiling\": %.2f, \"continuing_minus_fresh\": [%.3f, %.3f, %.3f], \"reload_minus_fresh\": [%.3f, %.3f, %.3f], \"continuing_minus_reload\": [%.3f, %.3f, %.3f]},\n",
		seg_mean(ret_c, 0, 32), seg_mean(ret_c, 100, SEG), seg_mean(ret_r, 0, 32), seg_mean(ret_r, 100, SEG), seg_mean(ret_f, 0, 32), seg_mean(ret_f, 100, SEG), endA_c, m1, l1, h1, m2, l2, h2, m3, l3, h3)
	jraw("  \"final_counters\": {\"consolidated_par_unsound\": %d, \"consolidated_eq_proven_wrong\": %d, \"consolidated_lex_snapshots\": %d, \"consolidated_probes\": %d},\n", cons.run.par_uns, cons.run.eq_pw, cons.S.L.lex.n, cons.run.probes)
	jraw("  \"note\": \"ossification tolerance is NOT frozen; ossification_signal is raised only when the upper 95%% CI of consolidated-minus-fresh is below zero on the first-32-doc or last-100-doc window. Reload is a deterministic replay of the A stream verified against the sealed digest, not a byte serialisation of the learner.\"\n}\n")
	emit(dir, "f3d-plasticity-fork.json")
	ad.system_destroy(cons.S)
	ad.system_destroy(reload.S)
	free(cons.S)
	free(reload.S)
	for i in 0 ..< 4 {ad.system_destroy(fresh[i].S); free(fresh[i].S)}
}
