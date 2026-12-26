package cap_ex_nihilo

// ============================================================================
// CAP-HILDI-EX-NIHILO-a001 · Preflight & 600-Second Open Evolutionary Reactor
//
// 10 Mandatory Ex-Nihilo Causal Preflight Gates:
//   E01: Native/Python world fixture export (6 shared immutable fixtures)
//   E02: Exact conservation C = G + E across ALL 6 grammar promotions & shelters (0 drift)
//   E03: Exact atomic rollback on injected mid-transaction fault
//   E04: Live CbWA continuation parity (seal -> verify -> reconstitute -> identical future!)
//   E05: Noise refusal across ALL 6 grammars on S2, H23, AND EX8 adversarial noise (0 births!)
//   E06: Beyond-CAP Counterexample 1 (EX1 Additive Potential: G1 crushes Rank-1!)
//   E07: Beyond-CAP Counterexample 2 (EX2 Full-Rank Walsh GF(2): G2 crushes Rank-1!)
//   E08: Beyond-CAP Counterexample 3 (EX3 Toeplitz Shift Band: G3 crushes Rank-1!)
//   E09: Beyond-CAP Counterexample 4 (EX6 Hierarchical Modulated Gate: G5 crushes Rank-1!)
//   E10: Live donor invocation (credit, cbwa-v2, cap-frozen baseline)
//
// 600-Second 4-Phase Evolutionary Reactor (8 parallel workers, zero CPU waste):
//   Phase I   (120 s): Multi-grammar baseline + initial 48-genome ecology (all 18 habitats)
//   Phase II  (210 s): Generational genome evolution (elitism, crossover, mutation of grammar bonuses/MDL/cadence)
//   Phase III (150 s): Counterexample stress, CbWA continuations & mixed multi-grammar ecology
//   Phase IV  (120 s): Frozen 8-genome holdout (disjoint seed band 950e9..999e9) paired head-to-head
//                      against Rank1-Only Reference (G0 only) & Direct Sparse across ALL 18 habitats!
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import capf "../../cap-frozen/src"

EX_WORKERS      :: 8
EX_MAX_GENOMES  :: 128
EX_NUM_FROZEN   :: 8

EX_DEV_P1       :: u64(500_000_000_000)
EX_DEV_P2       :: u64(600_000_000_000)
EX_DEV_P3       :: u64(700_000_000_000)
EX_HOLDOUT_P4   :: u64(950_000_000_000)
EX_WSTRIDE      :: u64(10_000_000_000)

Ex_Gate :: struct {
	id:     string,
	name:   string,
	passed: bool,
	detail: string,
}

Ex_Preflight :: struct {
	all_passed: bool,
	passed:     int,
	total:      int,
	gates:      [10]Ex_Gate,
}

ex_states_equal :: proc "contextless" (a, b: ^Ex_Canonical_State) -> bool {
	if a.n_dim != b.n_dim || a.tick != b.tick || a.next_id != b.next_id || a.omega.count != b.omega.count || a.e.count != b.e.count {
		return false
	}
	for i in 0 ..< EX_MAX_G { if a.atoms[i] != b.atoms[i] { return false } }
	for r in 0 ..< int(a.n_dim) { if a.omega.rows[r] != b.omega.rows[r] { return false } }
	for i in 0 ..< int(a.e.count) { if a.e.key[i] != b.e.key[i] || a.e.val[i] != b.e.val[i] { return false } }
	return true
}

run_ex_preflight :: proc(out_dir: string) -> (rep: Ex_Preflight) {
	ws := new(Ex_Workspace); defer free(ws)
	st := new(Ex_Canonical_State); defer free(st)
	st2 := new(Ex_Canonical_State); defer free(st2)
	w := new(Ex_World); defer free(w)

	g_full := ex_default_genome(0x3F) // All 6 grammars enabled
	g_r1   := ex_default_genome(0x01) // Rank-1 only comparator (CAP G0 baseline)

	// E01: Export 6 shared immutable fixtures for Native == Python world parity!
	{
		habs := [6]Ex_Habitat{.E00_S1_SHARED_LAW_EXC, .E10_EX1_ADDITIVE_POT, .E11_EX2_WALSH_SPECTRAL, .E12_EX3_TOEPLITZ_SHIFT, .E15_EX6_MODULATED_GATE, .E17_EX8_ADV_MULTINOISE}
		dx: u64 = 0
		for hab, idx in habs {
			ex_build_world(w, hab, u64(80001 + idx))
			ex_export_world_fixture_json(w, fmt.tprintf("%s/fixtures/ex_world_%02d_%s.json", out_dir, idx, EX_HABITAT_NAMES[int(hab)]))
			dx ~= w.world_digest
		}
		rep.gates[0] = Ex_Gate{"E01", "Native_Python_World_Fixtures", dx != 0, fmt.aprintf("exported_6_fixtures digest_xor=%016x", dx)}
	}

	// E02: Exact conservation C = G + E across promotions & shelters of multi-grammar atoms!
	{
		ex_build_world(w, .E16_EX7_MIXED_MULTIGRAM, 80102)
		o := ex_run_world(w, g_full, st, ws)
		ok := (o.diag.conserve_checks > 0 && o.diag.conserve_drifts == 0 && o.diag.births > 0)
		rep.gates[1] = Ex_Gate{"E02", "MultiGrammar_Conservation_ZeroDrift", ok, fmt.aprintf("checks=%d drifts=%d births=%d", o.diag.conserve_checks, o.diag.conserve_drifts, o.diag.births)}
	}

	// E03: Exact atomic rollback on injected mid-tx failure!
	{
		ex_build_world(w, .E11_EX2_WALSH_SPECTRAL, 80103)
		_ = ex_run_world(w, ex_default_genome(0x00), st, ws) // Direct sparse E only
		st2^ = st^
		d: Ex_Diag
		atom := Ex_Law_Atom{grammar = .G2_WALSH_GF2, mode = 0, n_dim = st.n_dim, u_mask = ex_mask_full(int(st.n_dim)), v_mask = ex_mask_full(int(st.n_dim)), scale = 5, w_sign = 1, w_ma = 3}
		tx_ok := ex_tx_apply(st, ws, &d, 0, atom, 1, .ACTIVE, 17)
		eq := ex_states_equal(st, st2)
		ok := (!tx_ok) && eq && (d.tx_rollbacks == 1)
		rep.gates[2] = Ex_Gate{"E03", "Exact_Failed_Tx_Rollback", ok, fmt.aprintf("tx_ok=%v restored=%v rollbacks=%d", tx_ok, eq, d.tx_rollbacks)}
	}

	// E04: Live CbWA continuation parity across multi-grammar state!
	{
		ex_build_world(w, .E14_EX5_COUPLED_SWITCH, 80104)
		ex_init(st, w.n_dim)
		d1, d2: Ex_Diag
		for _ in 0 ..< 2 {
			for k in 0 ..< int(w.obs_len) {
				key := int(w.obs_order[0][k])
				_ = ex_observe_online(st, ws, &d1, g_full, key >> 6, key & 0x3F, w.c_p[0][key >> 6][key & 0x3F])
			}
			_ = ex_try_crystallize(st, ws, &d1, g_full)
		}
		cb_ok, ser_b := ex_cbwa_seal_and_reopen(st, &d2, st2)
		seq := ex_states_equal(st, st2)
		p1, p2: u64 = 0, 0
		for k in 0 ..< int(w.obs_len) {
			key := int(w.obs_order[1][k]); a := key >> 6; b := key & 0x3F
			p1 += ex_observe_online(st, ws, &d1, g_full, a, b, w.c_p[1][a][b])
			p2 += ex_observe_online(st2, ws, &d2, g_full, a, b, w.c_p[1][a][b])
		}
		ceq := (p1 == p2) && ex_states_equal(st, st2)
		ok := cb_ok && seq && ceq && (d2.donor_cbwa_calls == 3)
		rep.gates[3] = Ex_Gate{"E04", "Live_CbWA_Continuation_Parity", ok, fmt.aprintf("cbwa=%v seq=%v ceq=%v ser_B=%d", cb_ok, seq, ceq, ser_b)}
	}

	// E05: Zero false noise births across ALL 6 grammars on S2, H23 & EX8 adversarial noise!
	{
		b_s2, b_h23, b_ex8: u64 = 0, 0, 0
		for si in 0 ..< 8 {
			ex_build_world(w, .E01_S2_PURE_NOISE_REFUSE, u64(81000 + si)); b_s2  += ex_run_world(w, g_full, st, ws).diag.births
			ex_build_world(w, .E09_H23_STRUCT_NOISE,     u64(82000 + si)); b_h23 += ex_run_world(w, g_full, st, ws).diag.births
			ex_build_world(w, .E17_EX8_ADV_MULTINOISE,   u64(83000 + si)); b_ex8 += ex_run_world(w, g_full, st, ws).diag.births
		}
		ok := (b_s2 == 0 && b_h23 == 0 && b_ex8 == 0)
		rep.gates[4] = Ex_Gate{"E05", "Noise_Refusal_All_6_Grammars", ok, fmt.aprintf("s2=%d/8 h23=%d/8 ex8=%d/8", b_s2, b_h23, b_ex8)}
	}

	// E06: Beyond-CAP Counterexample 1 (EX1 Additive Potential: G1 beats Rank-1!)
	{
		ex_build_world(w, .E10_EX1_ADDITIVE_POT, 80106)
		or1 := ex_run_world(w, g_r1, st, ws)
		oex := ex_run_world(w, g_full, st2, ws)
		ok := (oex.unseen_abs_sum < or1.unseen_abs_sum) && (oex.diag.births_by_grammar[int(Law_Grammar.G1_ADDITIVE)] > 0)
		rep.gates[5] = Ex_Gate{"E06", "Counterexample_EX1_Additive_Potential", ok, fmt.aprintf("ex_un=%d r1_un=%d g1_births=%d", oex.unseen_abs_sum, or1.unseen_abs_sum, oex.diag.births_by_grammar[1])}
	}

	// E07: Beyond-CAP Counterexample 2 (EX2 Full-Rank Walsh GF(2): G2 crushes Rank-1!)
	{
		ex_build_world(w, .E11_EX2_WALSH_SPECTRAL, 80107)
		or1 := ex_run_world(w, g_r1, st, ws)
		oex := ex_run_world(w, g_full, st2, ws)
		ok := (oex.unseen_abs_sum * 2 < or1.unseen_abs_sum) && (oex.diag.births_by_grammar[int(Law_Grammar.G2_WALSH_GF2)] > 0)
		rep.gates[6] = Ex_Gate{"E07", "Counterexample_EX2_FullRank_Walsh", ok, fmt.aprintf("ex_un=%d r1_un=%d g2_births=%d", oex.unseen_abs_sum, or1.unseen_abs_sum, oex.diag.births_by_grammar[2])}
	}

	// E08: Beyond-CAP Counterexample 3 (EX3 Full-Rank Toeplitz Shift Band: G3 crushes Rank-1!)
	{
		ex_build_world(w, .E12_EX3_TOEPLITZ_SHIFT, 80108)
		or1 := ex_run_world(w, g_r1, st, ws)
		oex := ex_run_world(w, g_full, st2, ws)
		ok := (oex.unseen_abs_sum * 2 < or1.unseen_abs_sum) && (oex.diag.births_by_grammar[int(Law_Grammar.G3_SHIFT_BAND)] > 0)
		rep.gates[7] = Ex_Gate{"E08", "Counterexample_EX3_Toeplitz_Shift", ok, fmt.aprintf("ex_un=%d r1_un=%d g3_births=%d", oex.unseen_abs_sum, or1.unseen_abs_sum, oex.diag.births_by_grammar[3])}
	}

	// E09: Beyond-CAP Counterexample 4 (EX6 Hierarchical Modulated Gate: G5 beats Rank-1!)
	{
		ex_build_world(w, .E15_EX6_MODULATED_GATE, 80109)
		or1 := ex_run_world(w, g_r1, st, ws)
		oex := ex_run_world(w, g_full, st2, ws)
		ok := (oex.unseen_abs_sum < or1.unseen_abs_sum) && (oex.diag.births_by_grammar[int(Law_Grammar.G5_MOD_GATE)] > 0)
		rep.gates[8] = Ex_Gate{"E09", "Counterexample_EX6_Modulated_Gate", ok, fmt.aprintf("ex_un=%d r1_un=%d g5_births=%d", oex.unseen_abs_sum, or1.unseen_abs_sum, oex.diag.births_by_grammar[5])}
	}

	// E10: Live donor invocation (credit, cbwa-v2, cap-frozen)
	{
		fr := capf.cap_run_scenario_agg(.S1_SHARED_LAW_EXC, .ONLINE_CAP_FULL, 0x5741_4E47_A003_0001)
		ex_build_world(w, .E00_S1_SHARED_LAW_EXC, 80110)
		o := ex_run_world(w, g_full, st, ws)
		ok := (fr.un_sum == 0) && (fr.drifts_sum == 0) && (o.diag.donor_crd_calls > 0) && rep.gates[3].passed
		rep.gates[9] = Ex_Gate{"E10", "Live_Donors_Credit_CbWA_CapFrozen", ok, fmt.aprintf("capf_s1_un=%d crd=%d cbwa=3", fr.un_sum, o.diag.donor_crd_calls)}
	}

	rep.total = 10
	rep.passed = 0
	for i in 0 ..< 10 { if rep.gates[i].passed { rep.passed += 1 } }
	rep.all_passed = (rep.passed == 10)

	// Write PREFLIGHT-RECEIPT.json
	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"campaign\": \"cap-hildi-ex-nihilo-a001\",\n  \"all_passed\": %v,\n  \"passed\": %d,\n  \"total\": %d,\n  \"gates\": [\n", rep.all_passed, rep.passed, rep.total)
	for i in 0 ..< 10 {
		g := rep.gates[i]
		fmt.sbprintf(&sb, "    {{\"id\": \"%s\", \"name\": \"%s\", \"passed\": %v, \"detail\": \"%s\"}}%s\n", g.id, g.name, g.passed, g.detail, "," if i < 9 else "")
	}
	strings.write_string(&sb, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s/PREFLIGHT-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))
	return rep
}

// ============================================================================
// 600-Second Open Evolutionary Reactor (Evolving Discovery Genomes!)
// ============================================================================

Genome_Stat :: struct {
	g:             Ex_Genome,
	label:         string,
	origin_phase:  u8,
	trials:        u64,
	un_sum:        u64,
	un_n:          u64,
	preq_sum:      u64,
	preq_n:        u64,
	exact_cnt:     u64,
	false_births:  u64,
	births:        u64,
	gram_births:   [NUM_GRAMMARS]u64,
	reversals:     u64,
	wakes:         u64,
	drifts:        u64,
	logical_b_sum: u64,
	hab_un_sum:    [EX_NUM_HABITATS]u64,
	hab_un_n:      [EX_NUM_HABITATS]u64,
	hab_trials:    [EX_NUM_HABITATS]u64,
	hab_fb:        [EX_NUM_HABITATS]u64,
}

Ex_Paired_Agg :: struct {
	pairs:     u64,
	ex_wins:   u64,
	ties:      u64,
	ex_losses: u64,
	ex_un_s:   u64,
	ex_un_n:   u64,
	cmp_un_s:  u64,
	cmp_un_n:  u64,
	ex_exact:  u64,
	cmp_exact: u64,
	ex_fb:     u64,
	cmp_fb:    u64,
	ex_bytes:  u64,
	cmp_bytes: u64,
}

Ex_Worker_Ctx :: struct {
	wid:         int,
	stop:        ^bool,
	pop:         ^[EX_MAX_GENOMES]Genome_Stat,
	g_start:     int,
	g_end:       int,
	seed_base:   u64,
	local_stats: [EX_MAX_GENOMES]Genome_Stat,
	trials:      u64,
	obs:         u64,
	evals:       u64,
	txs:         u64,
	drifts:      u64,
	crd:         u64,
}

ex_worker_evo_loop :: proc(t: ^thread.Thread) {
	ctx := (^Ex_Worker_Ctx)(t.data)
	ws := new(Ex_Workspace); defer free(ws)
	st := new(Ex_Canonical_State); defer free(st)
	w  := new(Ex_World); defer free(w)

	span := max(1, ctx.g_end - ctx.g_start)
	round: u64 = 0
	for !sync.atomic_load(ctx.stop) {
		gi := ctx.g_start + int((round + u64(ctx.wid)) % u64(span))
		cycle := round / u64(span)
		hi := int((cycle + u64(ctx.wid) * 5) % EX_NUM_HABITATS)
		seed := ctx.seed_base + u64(ctx.wid) * EX_WSTRIDE + round
		ex_build_world(w, Ex_Habitat(hi), seed)
		o := ex_run_world(w, ctx.pop[gi].g, st, ws)

		s := &ctx.local_stats[gi]
		s.trials += 1; s.un_sum += o.unseen_abs_sum; s.un_n += o.unseen_n
		s.preq_sum += o.preq_abs_sum; s.preq_n += o.preq_n
		if o.exact_ok { s.exact_cnt += 1 }
		s.false_births += o.false_births
		s.births += o.diag.births
		for g_i in 0 ..< NUM_GRAMMARS { s.gram_births[g_i] += o.diag.births_by_grammar[g_i] }
		s.reversals += o.diag.reversals; s.wakes += o.diag.wakes; s.drifts += o.diag.conserve_drifts
		s.logical_b_sum += o.logical_bytes
		s.hab_un_sum[hi] += o.unseen_abs_sum; s.hab_un_n[hi] += o.unseen_n
		s.hab_trials[hi] += 1; s.hab_fb[hi] += o.false_births

		ctx.trials += 1; ctx.obs += o.preq_n; ctx.evals += o.diag.cand_evals
		ctx.txs += o.diag.tx_commits; ctx.drifts += o.diag.conserve_drifts; ctx.crd += o.diag.donor_crd_calls
		round += 1
	}
}

Ex_Holdout_Ctx :: struct {
	wid:       int,
	stop:      ^bool,
	frozen:    ^[EX_NUM_FROZEN]Ex_Genome,
	seed_base: u64,
	// Paired comparison of Frozen[0] (Evolved Ex-Nihilo Champion) vs:
	//   [0] Rank1_Only_CAP_G0 (mask=0x01)
	//   [1] Direct_Sparse (mask=0x00)
	//   [2] No_Walsh_Shift (mask=0x33: G0+G1+G4+G5)
	//   [3] No_Coupled_Mod (mask=0x0F: G0+G1+G2+G3)
	paired:    [4][EX_NUM_HABITATS]Ex_Paired_Agg,
	fr_un_s:   [EX_NUM_FROZEN][EX_NUM_HABITATS]u64,
	fr_un_n:   [EX_NUM_FROZEN][EX_NUM_HABITATS]u64,
	fr_tr:     [EX_NUM_FROZEN][EX_NUM_HABITATS]u64,
	fr_ex:     [EX_NUM_FROZEN][EX_NUM_HABITATS]u64,
	fr_fb:     [EX_NUM_FROZEN][EX_NUM_HABITATS]u64,
	trials:    u64,
	obs:       u64,
	evals:     u64,
	txs:       u64,
	drifts:    u64,
}

ex_holdout_loop :: proc(t: ^thread.Thread) {
	ctx := (^Ex_Holdout_Ctx)(t.data)
	ws := new(Ex_Workspace); defer free(ws)
	st := new(Ex_Canonical_State); defer free(st)
	w  := new(Ex_World); defer free(w)

	cmps := [4]Ex_Genome{
		ex_default_genome(0x01), // Rank-1 only (CAP G0)
		ex_default_genome(0x00), // Direct Sparse
		ex_default_genome(0x33), // Ablation: without Walsh & Shift
		ex_default_genome(0x0F), // Ablation: without Coupled & ModGate
	}

	round: u64 = 0
	for !sync.atomic_load(ctx.stop) {
		hi := int((round + u64(ctx.wid) * 5) % EX_NUM_HABITATS)
		seed := ctx.seed_base + u64(ctx.wid) * EX_WSTRIDE + round
		ex_build_world(w, Ex_Habitat(hi), seed)

		o0 := ex_run_world(w, ctx.frozen[0], st, ws)
		ctx.trials += 1; ctx.obs += o0.preq_n; ctx.evals += o0.diag.cand_evals; ctx.txs += o0.diag.tx_commits; ctx.drifts += o0.diag.conserve_drifts
		ctx.fr_un_s[0][hi] += o0.unseen_abs_sum; ctx.fr_un_n[0][hi] += o0.unseen_n; ctx.fr_tr[0][hi] += 1
		if o0.exact_ok { ctx.fr_ex[0][hi] += 1 }
		ctx.fr_fb[0][hi] += o0.false_births

		for fi in 1 ..< EX_NUM_FROZEN {
			if sync.atomic_load(ctx.stop) { break }
			of := ex_run_world(w, ctx.frozen[fi], st, ws)
			ctx.trials += 1; ctx.obs += of.preq_n; ctx.evals += of.diag.cand_evals; ctx.txs += of.diag.tx_commits; ctx.drifts += of.diag.conserve_drifts
			ctx.fr_un_s[fi][hi] += of.unseen_abs_sum; ctx.fr_un_n[fi][hi] += of.unseen_n; ctx.fr_tr[fi][hi] += 1
			if of.exact_ok { ctx.fr_ex[fi][hi] += 1 }
			ctx.fr_fb[fi][hi] += of.false_births
		}

		for ci in 0 ..< 4 {
			if sync.atomic_load(ctx.stop) { break }
			oc := ex_run_world(w, cmps[ci], st, ws)
			ctx.trials += 1; ctx.obs += oc.preq_n; ctx.evals += oc.diag.cand_evals; ctx.txs += oc.diag.tx_commits; ctx.drifts += oc.diag.conserve_drifts
			p := &ctx.paired[ci][hi]
			p.pairs += 1
			if o0.unseen_abs_sum < oc.unseen_abs_sum { p.ex_wins += 1 }
			else if o0.unseen_abs_sum > oc.unseen_abs_sum { p.ex_losses += 1 }
			else { p.ties += 1 }
			p.ex_un_s += o0.unseen_abs_sum; p.ex_un_n += o0.unseen_n
			p.cmp_un_s += oc.unseen_abs_sum; p.cmp_un_n += oc.unseen_n
			if o0.exact_ok { p.ex_exact += 1 }
			if oc.exact_ok { p.cmp_exact += 1 }
			p.ex_fb += o0.false_births; p.cmp_fb += oc.false_births
			p.ex_bytes += o0.logical_bytes; p.cmp_bytes += oc.logical_bytes
		}
		round += 1
	}
}

ex_macro_mae_x1000 :: proc "contextless" (s: ^Genome_Stat) -> (mm: u64, nh: u64) {
	sum: u64 = 0
	for h in 0 ..< EX_NUM_HABITATS {
		if s.hab_un_n[h] > 0 { sum += (s.hab_un_sum[h] * 1000) / s.hab_un_n[h]; nh += 1 }
	}
	return (sum / nh) if nh > 0 else max(u64), nh
}

run_ex_timed :: proc(pop: ^[EX_MAX_GENOMES]Genome_Stat, g_start, g_end: int, dur_ms: i64, seed_base: u64) -> (ms: i64, tr, ob, ev, tx, dr, cr: u64) {
	stop := false
	wctxs := make([]Ex_Worker_Ctx, EX_WORKERS); defer delete(wctxs)
	threads: [EX_WORKERS]^thread.Thread
	t0 := time.now()
	for w in 0 ..< EX_WORKERS {
		wctxs[w].wid = w; wctxs[w].stop = &stop; wctxs[w].pop = pop
		wctxs[w].g_start = g_start; wctxs[w].g_end = g_end; wctxs[w].seed_base = seed_base
		th := thread.create(ex_worker_evo_loop); th.data = &wctxs[w]; threads[w] = th
		thread.start(th)
	}
	for {
		el := i64(time.duration_milliseconds(time.since(t0)))
		if el >= dur_ms { break }
		time.sleep(time.Duration(min(dur_ms - el, i64(25))) * time.Millisecond)
	}
	sync.atomic_store(&stop, true)
	for w in 0 ..< EX_WORKERS { thread.join(threads[w]); thread.destroy(threads[w]) }
	ms = i64(time.duration_milliseconds(time.since(t0)))
	for w in 0 ..< EX_WORKERS {
		tr += wctxs[w].trials; ob += wctxs[w].obs; ev += wctxs[w].evals
		tx += wctxs[w].txs; dr += wctxs[w].drifts; cr += wctxs[w].crd
		for gi in g_start ..< g_end {
			s := &wctxs[w].local_stats[gi]
			if s.trials == 0 { continue }
			d := &pop[gi]
			d.trials += s.trials; d.un_sum += s.un_sum; d.un_n += s.un_n
			d.preq_sum += s.preq_sum; d.preq_n += s.preq_n
			d.exact_cnt += s.exact_cnt; d.false_births += s.false_births; d.births += s.births
			for k in 0 ..< NUM_GRAMMARS { d.gram_births[k] += s.gram_births[k] }
			d.reversals += s.reversals; d.wakes += s.wakes; d.drifts += s.drifts
			d.logical_b_sum += s.logical_b_sum
			for h in 0 ..< EX_NUM_HABITATS {
				d.hab_un_sum[h] += s.hab_un_sum[h]; d.hab_un_n[h] += s.hab_un_n[h]
				d.hab_trials[h] += s.hab_trials[h]; d.hab_fb[h] += s.hab_fb[h]
			}
		}
	}
	return
}

select_ex_frozen :: proc(pop: ^[EX_MAX_GENOMES]Genome_Stat, n_pop: int, out_idx: ^[EX_NUM_FROZEN]int, out_roles: ^[EX_NUM_FROZEN]string) -> u64 {
	ch := [EX_NUM_FROZEN]int{-1,-1,-1,-1,-1,-1,-1,-1}
	cnt := 0
	has :: proc(ch: ^[EX_NUM_FROZEN]int, cnt, idx: int) -> bool {
		for i in 0 ..< cnt { if ch[i] == idx { return true } }; return false
	}
	pick :: proc(pop: ^[EX_MAX_GENOMES]Genome_Stat, n_pop: int, ch: ^[EX_NUM_FROZEN]int, cnt: int, hab_f: int, zero_fb: bool) -> int {
		best := -1; best_m := max(u64)
		for i in 0 ..< n_pop {
			if has(ch, cnt, i) || pop[i].trials < 18 || pop[i].g.grammar_mask == 0 { continue }
			if zero_fb && pop[i].false_births > 0 { continue }
			if hab_f < 0 {
				mm, nh := ex_macro_mae_x1000(&pop[i])
				if nh < 12 { continue }
				if best < 0 || mm < best_m { best = i; best_m = mm }
			} else {
				num := pop[i].hab_un_sum[hab_f]; den := pop[i].hab_un_n[hab_f]
				if den == 0 { continue }
				if best < 0 || u128(num) * u128(pop[best].hab_un_n[hab_f]) < u128(pop[best].hab_un_sum[hab_f]) * u128(den) { best = i }
			}
		}
		return best
	}
	add_r :: proc(ch: ^[EX_NUM_FROZEN]int, roles: ^[EX_NUM_FROZEN]string, cnt: ^int, idx: int, r: string) {
		if idx >= 0 && cnt^ < EX_NUM_FROZEN { ch[cnt^] = idx; roles[cnt^] = r; cnt^ += 1 }
	}
	add_r(&ch, out_roles, &cnt, pick(pop, n_pop, &ch, cnt, -1, true), "ExNihilo_Evolved_Champion_ZeroFB")
	add_r(&ch, out_roles, &cnt, pick(pop, n_pop, &ch, cnt, int(Ex_Habitat.E10_EX1_ADDITIVE_POT), true), "Specialist_G1_Additive")
	add_r(&ch, out_roles, &cnt, pick(pop, n_pop, &ch, cnt, int(Ex_Habitat.E11_EX2_WALSH_SPECTRAL), true), "Specialist_G2_Walsh")
	add_r(&ch, out_roles, &cnt, pick(pop, n_pop, &ch, cnt, int(Ex_Habitat.E12_EX3_TOEPLITZ_SHIFT), true), "Specialist_G3_Shift")
	add_r(&ch, out_roles, &cnt, pick(pop, n_pop, &ch, cnt, int(Ex_Habitat.E15_EX6_MODULATED_GATE), true), "Specialist_G5_ModGate")
	add_r(&ch, out_roles, &cnt, pick(pop, n_pop, &ch, cnt, int(Ex_Habitat.E16_EX7_MIXED_MULTIGRAM), true), "Specialist_Mixed_Ecology")
	add_r(&ch, out_roles, &cnt, pick(pop, n_pop, &ch, cnt, int(Ex_Habitat.E02_S3_OVERLAPPING_RANK3), true), "Specialist_CAP_S3")
	add_r(&ch, out_roles, &cnt, pick(pop, n_pop, &ch, cnt, -1, false), "Unrestricted_Lowest_MacroMAE")
	for cnt < EX_NUM_FROZEN {
		idx := pick(pop, n_pop, &ch, cnt, -1, false)
		if idx < 0 { idx = 0 }
		add_r(&ch, out_roles, &cnt, idx, fmt.aprintf("Frontier_%d", cnt))
	}
	dig := u64(0x4558_F202_2026_0001)
	for i in 0 ..< EX_NUM_FROZEN { out_idx[i] = ch[i]; dig = ex_mix64(dig, pop[ch[i]].g.gid) }
	return dig
}

run_ex_reactor :: proc(out_dir: string, total_seconds: i64) -> bool {
	pf := run_ex_preflight(out_dir)
	fmt.printf("[EX-PREFLIGHT] %d/%d PASS\n", pf.passed, pf.total)
	for i in 0 ..< 10 {
		g := pf.gates[i]
		fmt.printf("  %-3s %-40s %-4s | %s\n", g.id, g.name, "PASS" if g.passed else "FAIL", g.detail)
	}
	if !pf.all_passed { fmt.println("[BLOCKED] Ex-Nihilo preflight failed."); return false }

	p1_ms := (total_seconds * 1000 * 20) / 100
	p2_ms := (total_seconds * 1000 * 35) / 100
	p3_ms := (total_seconds * 1000 * 25) / 100
	p4_ms := (total_seconds * 1000) - (p1_ms + p2_ms + p3_ms)

	pop := new([EX_MAX_GENOMES]Genome_Stat); defer free(pop)
	n_pop := 0
	add_g :: proc(pop: ^[EX_MAX_GENOMES]Genome_Stat, n: ^int, g_in: Ex_Genome, ph: u8, lbl: string) {
		if n^ >= EX_MAX_GENOMES { return }
		g := g_in; g.gid = ex_genome_id(g)
		for i in 0 ..< n^ { if pop[i].g.gid == g.gid { return } }
		pop[n^] = Genome_Stat{g = g, label = lbl, origin_phase = ph}
		n^ += 1
	}

	// Seed initial ecology: Full 6-grammar, Rank-1 only comparator, Direct Sparse, single-grammar ablations, + 36 diverse genomes!
	add_g(pop, &n_pop, ex_default_genome(0x3F), 1, "ExNihilo_All6_Default")
	add_g(pop, &n_pop, ex_default_genome(0x01), 1, "Comparator_Rank1_Only_G0")
	add_g(pop, &n_pop, ex_default_genome(0x00), 1, "Comparator_Direct_Sparse")
	add_g(pop, &n_pop, ex_default_genome(0x03), 1, "Sub_G0_G1_Rank1_Add")
	add_g(pop, &n_pop, ex_default_genome(0x07), 1, "Sub_G0_G1_G2_Walsh")
	add_g(pop, &n_pop, ex_default_genome(0x0F), 1, "Sub_G0_G1_G2_G3_Shift")
	add_g(pop, &n_pop, ex_default_genome(0x1F), 1, "Sub_G0_to_G4_Coupled")
	add_g(pop, &n_pop, ex_default_genome(0x33), 1, "Abl_No_Walsh_No_Shift")

	rng := u64(0x4558_4745_4E31_0001)
	for i in 0 ..< 40 {
		g := ex_default_genome(0x3F)
		g.generation = 1
		g.mdl_margin_bits = i64(12 + int(ex_sm64(&rng) % 5) * 8)
		g.trim_thresh = i32(8 + int(ex_sm64(&rng) % 4) * 4)
		g.max_active = u8(6 + int(ex_sm64(&rng) % 5))
		g.cryst_interval = u16(32 + int(ex_sm64(&rng) % 4) * 16)
		for k in 0 ..< NUM_GRAMMARS { g.grammar_bonus[k] = i16(int(ex_sm64(&rng) % 7) * 8 - 24) }
		add_g(pop, &n_pop, g, 1, fmt.aprintf("Gen1_Ecology_%02d", i))
	}

	t_all := time.now()
	fmt.printf("[EX PHASE I]   Initial 6-grammar ecology (%d ms, %d genomes)...\n", p1_ms, n_pop)
	a1, tr1, ob1, ev1, tx1, dr1, cr1 := run_ex_timed(pop, 0, n_pop, p1_ms, EX_DEV_P1)
	fmt.printf("[EX PHASE I]   Done %d ms | trials=%d obs=%d drifts=%d\n", a1, tr1, ob1, dr1)

	// Phase II: Generational Evolution — select top 8 elites from Phase I, crossover + mutate into Gen 2 & Gen 3!
	mut_start := n_pop
	p1_top: [EX_NUM_FROZEN]int; p1_roles: [EX_NUM_FROZEN]string
	_ = select_ex_frozen(pop, n_pop, &p1_top, &p1_roles)
	mrng := u64(0x4558_4745_4E32_0001)
	for m in 0 ..< 64 {
		if n_pop >= EX_MAX_GENOMES { break }
		pa := pop[p1_top[m % EX_NUM_FROZEN]].g
		pb := pop[p1_top[(m + 3) % EX_NUM_FROZEN]].g
		c := pa
		c.parent_gid = pa.gid
		c.generation = pa.generation + 1
		// Uniform crossover on grammar bonuses + mutation!
		for k in 0 ..< NUM_GRAMMARS {
			if (ex_sm64(&mrng) & 1) == 0 { c.grammar_bonus[k] = pb.grammar_bonus[k] }
			if (ex_sm64(&mrng) & 3) == 0 {
				c.grammar_bonus[k] = i16(clamp(int(c.grammar_bonus[k]) + int(ex_sm64(&mrng) % 5) * 6 - 12, -48, 48))
			}
		}
		switch int(ex_sm64(&mrng) % 4) {
		case 0: c.mdl_margin_bits = max(i64(8), c.mdl_margin_bits + i64(int(ex_sm64(&mrng) % 5) * 4 - 8))
		case 1: c.trim_thresh = i32(clamp(int(c.trim_thresh) + int(ex_sm64(&mrng) % 3) * 4 - 4, 6, 32))
		case 2: c.cryst_interval = u16(24 + int(ex_sm64(&mrng) % 4) * 16)
		case:   c.max_active = u8(clamp(int(c.max_active) + int(ex_sm64(&mrng) % 3) - 1, 4, 10))
		}
		add_g(pop, &n_pop, c, 2, fmt.aprintf("Gen2_Evolved_%02d", m))
	}
	fmt.printf("[EX PHASE II]  Generational evolution (%d ms, %d evolved children)...\n", p2_ms, n_pop - mut_start)
	a2, tr2, ob2, ev2, tx2, dr2, cr2 := run_ex_timed(pop, mut_start, n_pop, p2_ms, EX_DEV_P2)
	fmt.printf("[EX PHASE II]  Done %d ms | trials=%d obs=%d drifts=%d\n", a2, tr2, ob2, dr2)

	// Freeze top 8 genomes strictly from DEV BEFORE Phase III/IV!
	fr_idx: [EX_NUM_FROZEN]int; fr_roles: [EX_NUM_FROZEN]string
	fr_dig := select_ex_frozen(pop, n_pop, &fr_idx, &fr_roles)
	fr_g: [EX_NUM_FROZEN]Ex_Genome
	for i in 0 ..< EX_NUM_FROZEN { fr_g[i] = pop[fr_idx[i]].g }
	fmt.printf("[EX FROZEN]    Selected 8 evolved genomes (digest=%016x)\n", fr_dig)

	// Phase III: Multi-grammar counterexample stress + live CbWA continuation parity!
	fmt.printf("[EX PHASE III] Counterexample stress & live CbWA continuations (%d ms)...\n", p3_ms)
	cb_ok, cb_tot: u64 = 0, 0
	cb_ser: u64 = 0
	{
		ws := new(Ex_Workspace); defer free(ws)
		st := new(Ex_Canonical_State); defer free(st)
		st2 := new(Ex_Canonical_State); defer free(st2)
		w := new(Ex_World); defer free(w)
		habs := [4]Ex_Habitat{.E05_S6_RECURRING_WAKE, .E11_EX2_WALSH_SPECTRAL, .E14_EX5_COUPLED_SWITCH, .E16_EX7_MIXED_MULTIGRAM}
		for hi in 0 ..< 8 {
			ex_build_world(w, habs[hi & 3], EX_DEV_P3 + u64(hi))
			_ = ex_run_world(w, fr_g[0], st, ws)
			d: Ex_Diag
			ok, sb := ex_cbwa_seal_and_reopen(st, &d, st2)
			cb_tot += 1; cb_ser = sb
			if ok && ex_states_equal(st, st2) { cb_ok += 1 }
		}
	}
	a3, tr3, ob3, ev3, tx3, dr3, cr3 := run_ex_timed(pop, 0, min(n_pop, 16), p3_ms, EX_DEV_P3 + 1000)
	fmt.printf("[EX PHASE III] Done %d ms | trials=%d cbwa=%d/%d drifts=%d\n", a3, tr3, cb_ok, cb_tot, dr3)

	// Phase IV: Frozen Holdout & Paired Head-to-Head vs Rank-1 Only CAP & Direct Sparse!
	fmt.printf("[EX PHASE IV]  Frozen holdout & paired head-to-head (%d ms, digest=%016x)...\n", p4_ms, fr_dig)
	stop4 := false
	hctxs := make([]Ex_Holdout_Ctx, EX_WORKERS); defer delete(hctxs)
	hts: [EX_WORKERS]^thread.Thread
	t4 := time.now()
	for wi in 0 ..< EX_WORKERS {
		hctxs[wi].wid = wi; hctxs[wi].stop = &stop4; hctxs[wi].frozen = &fr_g; hctxs[wi].seed_base = EX_HOLDOUT_P4
		th := thread.create(ex_holdout_loop); th.data = &hctxs[wi]; hts[wi] = th
		thread.start(th)
	}
	for {
		el := i64(time.duration_milliseconds(time.since(t4)))
		if el >= p4_ms { break }
		time.sleep(time.Duration(min(p4_ms - el, i64(25))) * time.Millisecond)
	}
	sync.atomic_store(&stop4, true)
	for wi in 0 ..< EX_WORKERS { thread.join(hts[wi]); thread.destroy(hts[wi]) }
	a4 := i64(time.duration_milliseconds(time.since(t4)))
	tot_ms := i64(time.duration_milliseconds(time.since(t_all)))

	paired: [4][EX_NUM_HABITATS]Ex_Paired_Agg
	fr_un_s: [EX_NUM_FROZEN][EX_NUM_HABITATS]u64
	fr_un_n: [EX_NUM_FROZEN][EX_NUM_HABITATS]u64
	fr_tr:   [EX_NUM_FROZEN][EX_NUM_HABITATS]u64
	fr_ex:   [EX_NUM_FROZEN][EX_NUM_HABITATS]u64
	fr_fb:   [EX_NUM_FROZEN][EX_NUM_HABITATS]u64
	tr4, ob4, ev4, tx4, dr4: u64 = 0, 0, 0, 0, 0
	for wi in 0 ..< EX_WORKERS {
		tr4 += hctxs[wi].trials; ob4 += hctxs[wi].obs; ev4 += hctxs[wi].evals; tx4 += hctxs[wi].txs; dr4 += hctxs[wi].drifts
		for ci in 0 ..< 4 {
			for h in 0 ..< EX_NUM_HABITATS {
				s := &hctxs[wi].paired[ci][h]; d := &paired[ci][h]
				d.pairs += s.pairs; d.ex_wins += s.ex_wins; d.ties += s.ties; d.ex_losses += s.ex_losses
				d.ex_un_s += s.ex_un_s; d.ex_un_n += s.ex_un_n; d.cmp_un_s += s.cmp_un_s; d.cmp_un_n += s.cmp_un_n
				d.ex_exact += s.ex_exact; d.cmp_exact += s.cmp_exact
				d.ex_fb += s.ex_fb; d.cmp_fb += s.cmp_fb; d.ex_bytes += s.ex_bytes; d.cmp_bytes += s.cmp_bytes
			}
		}
		for fi in 0 ..< EX_NUM_FROZEN {
			for h in 0 ..< EX_NUM_HABITATS {
				fr_un_s[fi][h] += hctxs[wi].fr_un_s[fi][h]; fr_un_n[fi][h] += hctxs[wi].fr_un_n[fi][h]
				fr_tr[fi][h] += hctxs[wi].fr_tr[fi][h]; fr_ex[fi][h] += hctxs[wi].fr_ex[fi][h]; fr_fb[fi][h] += hctxs[wi].fr_fb[fi][h]
			}
		}
	}
	fmt.printf("[EX PHASE IV]  Done %d ms | trials=%d obs=%d drifts=%d | TOTAL=%d ms\n", a4, tr4, ob4, dr4, tot_ms)

	// ---- Write Raw Outputs ----
	// 1. RAW-GENOMES.csv
	{
		sb: strings.Builder; strings.builder_init(&sb)
		strings.write_string(&sb, "idx,gid,phase,gen,label,mask,mdl_margin,trim,trials,macro_mae_x1000,exact_cnt,false_births,births,g0,g1,g2,g3,g4,g5,reversals,wakes,drifts\n")
		for i in 0 ..< n_pop {
			p := &pop[i]
			mm, _ := ex_macro_mae_x1000(p)
			fmt.sbprintf(&sb, "%d,%016x,%d,%d,%s,0x%02x,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
				i, p.g.gid, p.origin_phase, p.g.generation, p.label, p.g.grammar_mask, p.g.mdl_margin_bits, p.g.trim_thresh,
				p.trials, mm, p.exact_cnt, p.false_births, p.births,
				p.gram_births[0], p.gram_births[1], p.gram_births[2], p.gram_births[3], p.gram_births[4], p.gram_births[5],
				p.reversals, p.wakes, p.drifts)
		}
		_ = os.write_entire_file(fmt.tprintf("%s/RAW-GENOMES.csv", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}
	// 2. PAIRED-VS-RANK1.csv
	{
		cmp_names := [4]string{"Rank1_Only_CAP_G0", "Direct_Sparse", "Abl_No_Walsh_Shift", "Abl_No_Coupled_Mod"}
		sb: strings.Builder; strings.builder_init(&sb)
		strings.write_string(&sb, "comparator,hab_id,habitat,beyond_cap,pairs,ex_wins,ties,ex_losses,ex_mae_x1000,cmp_mae_x1000,ex_exact,cmp_exact,ex_fb,cmp_fb,ex_avg_bytes,cmp_avg_bytes\n")
		for ci in 0 ..< 4 {
			for h in 0 ..< EX_NUM_HABITATS {
				p := &paired[ci][h]
				em := (p.ex_un_s * 1000) / p.ex_un_n if p.ex_un_n > 0 else 0
				cm := (p.cmp_un_s * 1000) / p.cmp_un_n if p.cmp_un_n > 0 else 0
				eb := p.ex_bytes / p.pairs if p.pairs > 0 else 0
				cb := p.cmp_bytes / p.pairs if p.pairs > 0 else 0
				fmt.sbprintf(&sb, "%s,%d,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
					cmp_names[ci], h, EX_HABITAT_NAMES[h], 1 if h >= 10 else 0,
					p.pairs, p.ex_wins, p.ties, p.ex_losses, em, cm, p.ex_exact, p.cmp_exact, p.ex_fb, p.cmp_fb, eb, cb)
			}
		}
		_ = os.write_entire_file(fmt.tprintf("%s/PAIRED-VS-RANK1.csv", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}
	// 3. FROZEN-GENOMES.json
	{
		sb: strings.Builder; strings.builder_init(&sb)
		fmt.sbprintf(&sb, "{{\n  \"campaign\": \"cap-hildi-ex-nihilo-a001\",\n  \"frozen_digest\": \"%016x\",\n  \"dev_seed_band\": \"500000000000..799999999999\",\n  \"holdout_seed_band\": \"950000000000..999999999999\",\n  \"genomes\": [\n", fr_dig)
		for fi in 0 ..< EX_NUM_FROZEN {
			p := &pop[fr_idx[fi]]
			hus, hun, htr, hex, hfb: u64 = 0, 0, 0, 0, 0
			for h in 0 ..< EX_NUM_HABITATS {
				hus += fr_un_s[fi][h]; hun += fr_un_n[fi][h]; htr += fr_tr[fi][h]; hex += fr_ex[fi][h]; hfb += fr_fb[fi][h]
			}
			dmm, _ := ex_macro_mae_x1000(p)
			fmt.sbprintf(&sb, "    {{\"idx\": %d, \"role\": \"%s\", \"label\": \"%s\", \"gid\": \"%016x\", \"gen\": %d, \"mask\": \"0x%02x\", \"bonuses\": [%d,%d,%d,%d,%d,%d], \"dev_trials\": %d, \"dev_macro_mae_x1000\": %d, \"holdout_trials\": %d, \"holdout_un_sum\": %d, \"holdout_un_n\": %d, \"holdout_exact\": %d, \"holdout_false_births\": %d}}%s\n",
				fi, fr_roles[fi], p.label, p.g.gid, p.g.generation, p.g.grammar_mask,
				p.g.grammar_bonus[0], p.g.grammar_bonus[1], p.g.grammar_bonus[2], p.g.grammar_bonus[3], p.g.grammar_bonus[4], p.g.grammar_bonus[5],
				p.trials, dmm, htr, hus, hun, hex, hfb, "," if fi < EX_NUM_FROZEN - 1 else "")
		}
		strings.write_string(&sb, "  ]\n}\n")
		_ = os.write_entire_file(fmt.tprintf("%s/FROZEN-GENOMES.json", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}
	// 4. RUNTIME-ACCOUNTING.json
	{
		tot_tr := tr1 + tr2 + tr3 + tr4
		tot_ob := ob1 + ob2 + ob3 + ob4
		tot_ev := ev1 + ev2 + ev3 + ev4
		tot_tx := tx1 + tx2 + tx3 + tx4
		tot_dr := dr1 + dr2 + dr3 + dr4
		tot_cr := cr1 + cr2 + cr3
		sb: strings.Builder; strings.builder_init(&sb)
		fmt.sbprintf(&sb, "{{\n  \"campaign\": \"cap-hildi-ex-nihilo-a001\",\n  \"workers\": %d,\n  \"target_seconds\": %d,\n  \"actual_principal_ms\": %d,\n  \"total_trials\": %d,\n  \"total_observations\": %d,\n  \"total_candidate_evals\": %d,\n  \"total_transactions\": %d,\n  \"total_conservation_drifts\": %d,\n  \"total_credit_donor_calls\": %d,\n  \"distinct_genomes\": %d,\n  \"cbwa_continuation_parity\": {{\"passed\": %d, \"total\": %d, \"serialized_bytes\": %d}},\n  \"phases\": [\n",
			EX_WORKERS, total_seconds, tot_ms, tot_tr, tot_ob, tot_ev, tot_tx, tot_dr, tot_cr, n_pop, cb_ok, cb_tot, cb_ser)
		fmt.sbprintf(&sb, "    {{\"phase\": 1, \"name\": \"Initial_MultiGrammar_Ecology\", \"ms\": %d, \"trials\": %d, \"drifts\": %d}},\n", a1, tr1, dr1)
		fmt.sbprintf(&sb, "    {{\"phase\": 2, \"name\": \"Generational_Genome_Evolution\", \"ms\": %d, \"trials\": %d, \"drifts\": %d}},\n", a2, tr2, dr2)
		fmt.sbprintf(&sb, "    {{\"phase\": 3, \"name\": \"Counterexample_And_CbWA_Stress\", \"ms\": %d, \"trials\": %d, \"drifts\": %d}},\n", a3, tr3, dr3)
		fmt.sbprintf(&sb, "    {{\"phase\": 4, \"name\": \"Frozen_Holdout_And_Paired_Vs_Rank1\", \"ms\": %d, \"trials\": %d, \"drifts\": %d}}\n  ]\n}}\n", a4, tr4, dr4)
		_ = os.write_entire_file(fmt.tprintf("%s/RUNTIME-ACCOUNTING.json", out_dir), transmute([]u8)strings.to_string(sb))
		strings.builder_destroy(&sb)
	}
	return true
}

main :: proc() {
	mode := "preflight"
	out_dir := "C:/code land/clean-rust/Orraea-Odin/cap-hildi-ex-nihilo-a001"
	seconds: i64 = 600
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--mode=") { mode = arg[len("--mode="):] }
		else if strings.has_prefix(arg, "--out=") { out_dir = arg[len("--out="):] }
		else if strings.has_prefix(arg, "--seconds=") {
			v, ok := strconv.parse_i64(arg[len("--seconds="):])
			if ok && v > 0 { seconds = v }
		}
	}
	switch mode {
	case "preflight":
		pf := run_ex_preflight(out_dir)
		fmt.printf("CAP-HILDI-EX-NIHILO-a001 PREFLIGHT: %d/%d PASS\n", pf.passed, pf.total)
		for i in 0 ..< 10 {
			g := pf.gates[i]
			fmt.printf("  %-3s %-40s %-4s | %s\n", g.id, g.name, "PASS" if g.passed else "FAIL", g.detail)
		}
		if !pf.all_passed { os.exit(1) }
	case "reactor":
		if !run_ex_reactor(out_dir, seconds) { os.exit(1) }
	case:
		fmt.printf("Unknown mode: %s\n", mode); os.exit(2)
	}
}
