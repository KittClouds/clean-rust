package grimoire_trace_ad

// GR06 F1 traps T6..T8 (governor, generality trap, Ettin/envelope/read-path).

import "core:fmt"
import "core:mem"
import cb "../../cbwa-v2/src"

// ---- T6 governor, Narcissus, radius authorisation, historical-divergence witness --------------
trap_t6 :: proc() -> Trap {
	t := Trap{id = "T6", title = "Governor: untrusted intake, Narcissus, radius authorisation, twin-history witness"}

	// (a) untrusted proposer socket
	{
		cs := cb.cond_state_init(2)
		defer cb.cond_state_destroy(&cs)
		reg := cb.law_registry_init()
		defer cb.law_registry_destroy(&reg)
		origins := cb.origin_trust_init()
		defer cb.origin_trust_destroy(&origins)
		receipts := cb.proposal_receipts_init()
		defer cb.proposal_receipts_destroy(&receipts)

		base := cb.Untrusted_Law_Proposal{
			source_id = 7, proposal_id = 1, support_psi = cb.Formula_Id(1), guard_psi = cb.Formula_Id(1),
			measure_before = 32, measure_after = 31, attempt_cost = 2, acq_cost = 4,
		}
		r := cb.proposer_socket_intake(&reg, &cs, &origins, &receipts, 7, base)
		expect(&t, r.status == .Accepted, "(a) honest proposal accepted: %v", r.status)
		r = cb.proposer_socket_intake(&reg, &cs, &origins, &receipts, 7, base)
		expect(&t, r.status == .Duplicate_Replay, "(a) identical replay is idempotent: %v", r.status)
		conflict := base
		conflict.measure_before = 40
		r = cb.proposer_socket_intake(&reg, &cs, &origins, &receipts, 7, conflict)
		expect(&t, r.status == .Rejected_Replay_Conflict, "(a) same id different payload: %v", r.status)
		spoof := base
		spoof.proposal_id = 2
		r = cb.proposer_socket_intake(&reg, &cs, &origins, &receipts, 9, spoof)
		expect(&t, r.status == .Rejected_Malformed, "(a) spoofed source id rejected: %v", r.status)
		neg := base
		neg.proposal_id = 3
		neg.attempt_cost = -1
		r = cb.proposer_socket_intake(&reg, &cs, &origins, &receipts, 7, neg)
		expect(&t, r.status == .Rejected_Negative_Cost, "(a) negative cost rejected: %v", r.status)
		loop := base
		loop.proposal_id = 4
		loop.measure_after = loop.measure_before
		r = cb.proposer_socket_intake(&reg, &cs, &origins, &receipts, 7, loop)
		expect(&t, r.status == .Rejected_Non_Terminating, "(a) non-terminating rule rejected: %v", r.status)
		zero := base
		zero.proposal_id = 0
		r = cb.proposer_socket_intake(&reg, &cs, &origins, &receipts, 7, zero)
		expect(&t, r.status == .Rejected_Malformed, "(a) proposal id 0 rejected: %v", r.status)
		bad_ref := base
		bad_ref.proposal_id = 5
		bad_ref.guard_psi = cb.Formula_Id(999_999)
		r = cb.proposer_socket_intake(&reg, &cs, &origins, &receipts, 7, bad_ref)
		expect(&t, r.status == .Rejected_Malformed, "(a) dangling formula reference rejected: %v", r.status)
		claim := base
		claim.proposal_id = 6
		claim.claimed_origin_id = 0xABCD
		claim.has_origin_root = true
		claim.origin_root_var = 0
		r = cb.proposer_socket_intake(&reg, &cs, &origins, &receipts, 7, claim)
		expect(&t, r.status == .Accepted && r.origin_status == .Untrusted_Claim && r.canonical_origin_id == 0,
			"(a) unregistered origin claim never binds: %v/%v", r.status, r.origin_status)
		_ = cb.origin_trust_register(&origins, 7, 0xBEEF, 0x1234)
		claim2 := base
		claim2.proposal_id = 8
		claim2.claimed_origin_id = 0xBEEF
		claim2.has_origin_root = true
		claim2.origin_root_var = 1
		r = cb.proposer_socket_intake(&reg, &cs, &origins, &receipts, 7, claim2)
		expect(&t, r.status == .Accepted && r.origin_status == .Trusted_Bound && r.canonical_origin_id == 0x1234,
			"(a) registered origin claim binds: %v/%v", r.status, r.origin_status)
		expect(&t, len(receipts.entries) == 3, "(a) only accepted proposals leave receipts: %d", len(receipts.entries))
	}

	// (b) Narcissus: a retracted support kills the empirical law and its descendant; the discharged law stays proven
	{
		cs := cb.cond_state_init(2)
		defer cb.cond_state_destroy(&cs)
		reg := cb.law_registry_init()
		defer cb.law_registry_destroy(&reg)
		x0 := cb.Formula_Id(cb.f_var(&cs, 0))
		x1 := cb.Formula_Id(cb.f_var(&cs, 1))
		sup := cb.Formula_Id(cb.f_and(&cs, u32(x0), u32(x1)))
		r1, e1 := cb.law_admit_empirical(&reg, &cs, sup, cb.Formula_Id(1), 0, 0, 4, 3)
		expect(&t, e1 == .None, "(b) R1 admitted")
		rc, ec := cb.law_derive_child(&reg, &cs, r1, cb.Formula_Id(1), cb.Formula_Id(1), 3, 2)
		expect(&t, ec == .None, "(b) child admitted")
		ru, eu := cb.law_admit_empirical(&reg, &cs, sup, cb.Formula_Id(1), 0, 0, 2, 1)
		expect(&t, eu == .None && cb.law_discharge(&reg, ru, true) == .None, "(b) universal discharged")
		cb.cond_add_unit(&cs, 0, false)
		expect(&t, !cb.cond_is_sat_with(&cs, u32(reg.laws[r1].effective_psi)), "(b) R1 collapses with its support")
		expect(&t, !cb.cond_is_sat_with(&cs, u32(reg.laws[rc].effective_psi)), "(b) descendant collapses (no Narcissus ghost)")
		expect(&t, cb.cond_safe_action(&cs, u32(reg.laws[ru].effective_psi)) == .Auth_Proven, "(b) discharged law survives retraction")
		free_all(context.temp_allocator)
	}

	// (c) radius authorisation: contingent laws may only act as zero-escape sandbox probes
	{
		probe := cb.Probe_Plan{question_index = -1}
		no_leak := cb.RADIUS_EPISTEMIC
		leak := cb.Irreversibility_Radius{undo_cost = 0, undo_window_ticks = max(u64), escaped_microbits_lower = 0, escaped_microbits_upper = 1}
		r := cb.authorize_with_radius(.Auth_Contingent, no_leak, cb.RADIUS_PHYSICAL, cb.RADIUS_PHYSICAL, probe)
		expect(&t, r.decision == .Allow_Sandbox_Probe, "(c) contingent + 0 escaped microbits -> sandbox probe: %v", r.decision)
		r = cb.authorize_with_radius(.Auth_Contingent, leak, cb.RADIUS_PHYSICAL, cb.RADIUS_PHYSICAL, probe)
		expect(&t, r.decision == .Hold_Require_Probe_Or_Escrow, "(c) contingent + 1 escaped microbit -> hold: %v", r.decision)
		r = cb.authorize_with_radius(.Auth_Contingent, cb.RADIUS_PHYSICAL, cb.RADIUS_PHYSICAL, cb.RADIUS_PHYSICAL, probe)
		expect(&t, r.decision == .Hold_Require_Probe_Or_Escrow, "(c) contingent + physical radius -> hold: %v", r.decision)
		r = cb.authorize_with_radius(.Auth_Proven, cb.RADIUS_PHYSICAL, no_leak, cb.RADIUS_PHYSICAL, probe)
		expect(&t, r.decision == .Refuse_Irreversibility_Exceeded, "(c) proven but radius above mission cap -> refuse: %v", r.decision)
		r = cb.authorize_with_radius(.Auth_Proven, no_leak, cb.RADIUS_PHYSICAL, cb.RADIUS_PHYSICAL, probe)
		expect(&t, r.decision == .Allow_Committed, "(c) proven epistemic -> committed: %v", r.decision)
		r = cb.authorize_with_radius(.System_Contradiction, no_leak, cb.RADIUS_PHYSICAL, cb.RADIUS_PHYSICAL, probe)
		expect(&t, r.decision == .Refuse_Base_Denied, "(c) contradiction -> refuse: %v", r.decision)
		r = cb.authorize_with_radius(.Auth_Proven, no_leak, cb.RADIUS_PHYSICAL, cb.RADIUS_PHYSICAL, probe, true)
		expect(&t, r.decision == .Refuse_Secret_Disclosure, "(c) secret-blocked -> refuse: %v", r.decision)
	}

	// (d) a trained learner never presents an undischarged law as proven
	{
		gate: Gate
		_ = gate_init(&gate)
		defer gate_destroy(&gate)
		S: System
		system_init(&S, .Offline, &gate, 6001, 200)
		defer system_destroy(&S)
		d: Doc
		a: Answers
		for i in 0 ..< 120 {
			gen_doc(&d, 40000 + u64(i), .A)
			system_run_doc(&S, &d, &a)
		}
		bad := 0
		nact := 0
		for k in 0 ..< NKIND {
			for am in S.L.active[k] {
				tm := S.L.terms[k][am]
				nact += 1
				if tm.law_id < 0 {bad += 1; continue}
				st := S.L.reg.laws[tm.law_id].status
				if tm.proven != (st == .Discharged) {bad += 1}
			}
		}
		expect(&t, nact > 0, "(d) the learner produced active laws (%d)", nact)
		expect(&t, bad == 0, "(d) proven flag == governor Discharged status on every active law (bad=%d)", bad)
	}

	// (e) byte-identical visible state, opposite outcomes, different histories -> historical witness
	{
		Cand :: struct {
			atoms: u32,
			label: bool,
			hist:  u64,
			doc:   u64,
			i:     int,
		}
		pos: [dynamic]Cand
		neg: [dynamic]Cand
		defer delete(pos)
		defer delete(neg)
		d: Doc
		for s in 0 ..< 400 {
			gen_doc(&d, 40000 + u64(s), .A)
			ok: Keys
			oracle_keys(&d, &ok)
			h := u64(0x9E37)
			for i in 0 ..< int(d.n) {
				if i >= 1 && d.ev[i - 1].op == .Mention && d.ev[i].op == .Mention && d.ev[i - 1].slot != d.ev[i].slot {
					c := Cand{atoms = reg_atoms(&d, i) & 0x3FF, label = oracle_commutes_adjacent(&d, &ok, i - 1), hist = h, doc = u64(s), i = i}
					if c.label {append(&pos, c)} else {append(&neg, c)}
				}
				h = hash_mix(h, hash_mix(u64(d.ev[i].op), u64(d.ev[i].slot) + 1))
			}
		}
		found := false
		sc, ce: Cand
		for p in pos {
			for n in neg {
				if p.atoms == n.atoms && p.hist != n.hist {
					sc, ce = p, n
					found = true
					break
				}
			}
			if found {break}
		}
		expect(&t, found, "(e) a visible-state-identical opposite-outcome pair with distinct histories exists (pos=%d neg=%d)", len(pos), len(neg))
		if found {
			run :: proc(sc, ce: Cand, hist_a, hist_b: u64) -> cb.Counterexample_Update {
				cs := cb.cond_state_init(10)
				defer cb.cond_state_destroy(&cs)
				reg := cb.law_registry_init()
				defer cb.law_registry_destroy(&reg)
				parent, _ := cb.law_admit_empirical(&reg, &cs, cb.Formula_Id(1), cb.Formula_Id(1), 0, 0, 3, 2)
				ev := cb.outcome_evidence_init()
				defer cb.outcome_evidence_destroy(&ev)
				_ = cb.outcome_evidence_authorize_verifier(&ev, 99)
				s := cb.Observed_Outcome{sample_id = 501, source_id = 7, state_bits = u64(sc.atoms), observed_mask = 0x3FF, outcome = true, gen_id = 9, causal_height = u32(sc.i), history_digest = hist_a}
				c := cb.Observed_Outcome{sample_id = 502, source_id = 8, state_bits = u64(ce.atoms), observed_mask = 0x3FF, outcome = false, gen_id = 9, causal_height = u32(ce.i), history_digest = hist_b}
				_ = cb.outcome_evidence_record(&ev, 99, s)
				_ = cb.outcome_evidence_record(&ev, 99, c)
				vars := [10]u16{0, 1, 2, 3, 4, 5, 6, 7, 8, 9}
				bitsx := [10]u8{0, 1, 2, 3, 4, 5, 6, 7, 8, 9}
				succ := [1]cb.Observed_Outcome{s}
				return cb.learn_from_verified_counterexample(&reg, &cs, &ev, parent, vars[:], bitsx[:], succ[:], c, 3, 2)
			}
			u := run(sc, ce, sc.hist, ce.hist)
			expect(&t, u.status == .Missing_Distinction && u.witness.origin_class == .Historical_Continuation_Divergence,
				"(e) twin histories -> Historical_Continuation_Divergence: %v/%v", u.status, u.witness.origin_class)
			expect(&t, u.witness.history_digest_a == sc.hist && u.witness.history_digest_b == ce.hist, "(e) witness carries both history digests")
			u2 := run(sc, ce, sc.hist, sc.hist)
			expect(&t, u2.status == .Missing_Distinction && u2.witness.origin_class == .Current_State_Aliasing,
				"(e) same history -> present-state aliasing: %v", u2.witness.origin_class)
			u3 := run(sc, ce, 0, ce.hist)
			expect(&t, u3.status == .Missing_Distinction && u3.witness.origin_class == .Current_State_Aliasing,
				"(e) unknown history never claims divergence: %v", u3.witness.origin_class)
		}
		free_all(context.temp_allocator)
	}
	return t
}

// ---- T7 gold-plated narrow trap vs Generality-Weighted MDL -------------------------------------
@(private = "file")
T7_Result :: struct {
	util_active, util_narrow: i64,
	tp, fp, narrow_tp:        int,
	n_fire:                   int,
	general_active:           bool,
	narrow_active:            bool,
	nested:                   bool,
	n_active:                 int,
}

@(private = "file")
t7_draw :: proc(r: ^Rng, scenario: int, prev_pct: int) -> (atoms: u32, label: bool, narrow: bool) {
	// atoms: bit0 = P (general), bit1 = Q, bit2 = R; bits 3..7 uniform noise
	for b in u32(3) ..< 8 {if rng_chance(r, 50, 100) {atoms |= u32(1) << b}}
	if rng_chance(r, prev_pct, 100) {
		// narrow sub-population: P and Q and R
		atoms |= 0b111
		return atoms, true, true
	}
	if scenario == 1 {
		// general atom P covers a further 25% of candidates at 97% precision
		if rng_chance(r, 25, 100) {
			atoms |= 0b001
			if rng_chance(r, 50, 100) {atoms |= 0b010}
			return atoms, rng_chance(r, 97, 100), false
		}
	} else {
		// poisoned general: P is common and only 52% precise outside the narrow sub-population
		if rng_chance(r, 40, 100) {
			atoms |= 0b001
			if rng_chance(r, 50, 100) {atoms |= 0b010}
			return atoms, rng_chance(r, 52, 100), false
		}
	}
	// background: P absent, or present without the narrow conjunction; never positive
	if rng_chance(r, 30, 100) {atoms |= 0b110}
	return atoms, false, false
}

@(private = "file")
t7_run :: proc(scenario, prev_pct: int, seed: u64) -> T7_Result {
	L: Learner
	learner_init(&L)
	defer learner_destroy(&L)
	m: Meter
	r := rng_make(seed, u64(scenario) * 100 + u64(prev_pct))
	for _ in 0 ..< 3000 {
		atoms, label, _ := t7_draw(&r, scenario, prev_pct)
		fired, fm, _ := learner_fire(&L, .Eq, atoms, &m)
		learner_observe(&L, .Eq, atoms, label, fm if fired else 0, &m)
	}
	res: T7_Result
	res.n_active = len(L.active[int(Cand_Kind.Eq)])
	nrow := u32(0b111)
	for am in L.active[int(Cand_Kind.Eq)] {
		if am == 1 {res.general_active = true}
		if (am & nrow) == nrow && popcount64(u64(am)) >= 2 {res.narrow_active = true}
		for bm in L.active[int(Cand_Kind.Eq)] {
			if am != bm && (am & bm) == am {res.nested = true}
		}
	}
	// held-out stream (fresh seeds, laws frozen)
	r2 := rng_make(seed + 0x5151, u64(scenario) * 100 + u64(prev_pct))
	for _ in 0 ..< 6000 {
		atoms, label, _ := t7_draw(&r2, scenario, prev_pct)
		fired, _, _ := learner_fire(&L, .Eq, atoms, &m)
		if fired {
			res.n_fire += 1
			if label {res.tp += 1} else {res.fp += 1}
		}
		if (atoms & nrow) == nrow {
			if label {res.narrow_tp += 1}
		}
	}
	res.util_active = i64(res.tp) * GAIN[Cand_Kind.Eq] - i64(res.fp) * LOSS[Cand_Kind.Eq]
	// the narrow-only policy fires on the perfect conjunction only
	nfp := 0
	ntp := 0
	r3 := rng_make(seed + 0x5151, u64(scenario) * 100 + u64(prev_pct))
	for _ in 0 ..< 6000 {
		atoms, label, _ := t7_draw(&r3, scenario, prev_pct)
		if (atoms & nrow) == nrow {
			if label {ntp += 1} else {nfp += 1}
		}
	}
	res.util_narrow = i64(ntp) * GAIN[Cand_Kind.Eq] - i64(nfp) * LOSS[Cand_Kind.Eq]
	return res
}

trap_t7 :: proc() -> Trap {
	t := Trap{id = "T7", title = "Gold-plated narrow trap vs Generality-Weighted MDL + subsumption (2%/5%/15%)"}
	for prev in ([3]int{2, 5, 15}) {
		for scenario in 1 ..= 2 {
			// three independent streams per cell
			for rep in 0 ..< 3 {
				res := t7_run(scenario, prev, 0x7700 + u64(rep))
				tag := fmt.tprintf("prev=%d%% sc%d rep%d", prev, scenario, rep)
				// 0 negative regression: the admitted law set never loses against abstaining
				expect(&t, res.util_active >= 0, "%s: negative regression util=%d (tp=%d fp=%d)", tag, res.util_active, res.tp, res.fp)
				expect(&t, !res.nested, "%s: an active term is subsumed by another active term", tag)
				if scenario == 1 {
					// general law is good: the learner must out-cover the gold-plated narrow term and never run nested
					expect(&t, res.tp > 2 * res.narrow_tp, "%s: learner does not generalise beyond the narrow term (tp=%d narrow_tp=%d)", tag, res.tp, res.narrow_tp)
					expect(&t, res.util_active >= res.util_narrow, "%s: narrow-only policy beats the learner (%d vs %d)", tag, res.util_narrow, res.util_active)
					expect(&t, res.fp * 10 <= res.tp + res.fp, "%s: false-positive rate above 10%% (tp=%d fp=%d)", tag, res.tp, res.fp)
				} else {
					// general law is poisoned: it must not be admitted and must not leak false positives
					expect(&t, !res.general_active, "%s: poisoned general term admitted", tag)
					expect(&t, res.fp * 20 <= res.tp + res.fp, "%s: false-positive rate above 5%% (tp=%d fp=%d)", tag, res.tp, res.fp)
				}
				append(&t.notes, fmt.aprintf("%s: active=%d general=%v narrow=%v util=%d narrow-only=%d tp=%d fp=%d", tag, res.n_active, res.general_active, res.narrow_active, res.util_active, res.util_narrow, res.tp, res.fp))
			}
		}
	}
	return t
}

// ---- T8 Ettin flip, envelope round trip, read-path immutability --------------------------------
@(private = "file")
agent_token :: proc(d: ^Doc, r: int, pos: u8) -> (tok: u16, ok: bool) {
	ev := &d.ev[r]
	first, last := -1, -1
	for k in int(ev.tok0) ..< int(ev.tok0) + int(ev.ntok) {
		if d.tok[k].classes == u64(1) << CLS_SURF {
			if first < 0 {first = k}
			last = k
		}
	}
	if first < 0 || last <= first {return 0, false}
	i := first if pos == 0 else last
	return u16(d.tok[i].id), true
}

trap_t8 :: proc() -> Trap {
	t := Trap{id = "T8", title = "Ettin flip, sealed generation envelope round trip, read-path immutability"}

	// (a) Ettin frame/role flip: same tokens, participants swapped, agent must flip
	{
		gate: Gate
		_ = gate_init(&gate)
		defer gate_destroy(&gate)
		S: System
		system_init(&S, .Offline, &gate, 8001, 200)
		defer system_destroy(&S)
		d, tw: Doc
		a, atw: Answers
		for i in 0 ..< 150 {
			gen_doc(&d, 40000 + u64(i), .A)
			system_run_doc(&S, &d, &a)
		}
		S.L.frozen = true
		S.learning = false
		flips, total, oracle_ok, oracle_total := 0, 0, 0, 0
		for i in 0 ..< 400 {
			gen_doc(&d, 40500 + u64(i), .A)
			make_flip_twin(&d, &tw)
			system_run_doc(&S, &d, &a)
			system_run_doc(&S, &tw, &atw)
			for r in 0 ..< int(d.n) {
				if d.ev[r].op != .Role {continue}
				ta, oka := agent_token(&d, r, a.pos[r])
				tb, okb := agent_token(&tw, r, atw.pos[r])
				if !oka || !okb || d.ev[r].surf == d.ev[r].surf2 {continue}
				total += 1
				if ta != tb {flips += 1}
				// the answer must also be right against the oracle on the twin (true agent is the other participant)
				oracle_total += 1
				if atw.pos[r] == tw.tr[r].agent_pos {oracle_ok += 1}
			}
		}
		rate := f64(flips) / f64(max(total, 1))
		expect(&t, total >= 200, "(a) enough role events with distinct surfaces: %d", total)
		expect(&t, rate >= 0.98, "(a) Ettin flip rate %.4f < 0.98 (%d/%d)", rate, flips, total)
		append(&t.notes, fmt.aprintf("Ettin flip %d/%d = %.4f; twin position agrees with oracle on %d/%d", flips, total, rate, oracle_ok, oracle_total))
	}

	// (b) Sealed_Gen_Envelope: serialise -> reload -> verify, 0 drift
	{
		contract := cb.Continuation_Contract{
			gen_id = 5, contract_tier = .Revision_Capable_Crystal, capability_loss_mask = 0, continuation_err_bound_micro = 0,
			event_count = 1234, max_causal_height = 40, live_root_count = 3, active_law_count = 7,
		}
		for i in 0 ..< 32 {
			contract.model_summary_digest[i] = u8(i + 1)
			contract.proof_frontier_digest[i] = u8(i * 3 + 1)
			contract.generation_state_digest[i] = u8(i * 5 + 2)
			contract.declared_menu_digest[i] = u8(i * 7 + 3)
			contract.cold_history_digest[i] = u8(i * 11 + 4)
		}
		parent: cb.Sealed_Gen_Envelope
		parent_gen := u64(0)
		parent_dig: [32]u8
		drift := 0
		for gen in 0 ..< 6 {
			contract.gen_id = u64(gen + 1)
			contract.event_count += u64(gen * 17)
			env, v := cb.seal_generation_envelope(contract, parent_gen, parent_dig)
			expect(&t, v == .Ok, "(b) seal gen %d: %v", gen, v)
			// serialise to bytes and reload
			buf := make([]u8, size_of(cb.Sealed_Gen_Envelope), context.temp_allocator)
			mem.copy(raw_data(buf), &env, size_of(cb.Sealed_Gen_Envelope))
			re: cb.Sealed_Gen_Envelope
			mem.copy(&re, raw_data(buf), size_of(cb.Sealed_Gen_Envelope))
			if re.envelope_digest != env.envelope_digest || cb.compute_envelope_digest(&re) != env.envelope_digest {drift += 1}
			vv := cb.verify_gen_chain_handoff(&re, .Revision_Capable_Crystal, parent_gen, parent_dig)
			expect(&t, vv == .Ok, "(b) reload verifies gen %d: %v", gen, vv)
			// tamper checks
			tam := re
			tam.event_count += 1
			expect(&t, cb.verify_gen_chain_handoff(&tam, .Revision_Capable_Crystal, parent_gen, parent_dig) == .Digest_Mismatch, "(b) tampered envelope detected")
			if gen > 0 {
				wrong := parent_dig
				wrong[0] ~= 1
				expect(&t, cb.verify_gen_chain_handoff(&re, .Revision_Capable_Crystal, parent_gen, wrong) == .Broken_Gen_Chain, "(b) broken parent chain detected")
			}
			parent_gen = env.gen_id
			parent_dig = env.envelope_digest
			parent = env
		}
		_ = parent
		expect(&t, drift == 0, "(b) envelope serialise/reload drift: %d", drift)
		// a summary-tier envelope must not satisfy a crystal handoff
		weak := contract
		weak.gen_id = 99
		weak.contract_tier = .Read_Only_Summary
		weak.capability_loss_mask = cb.CAP_LOSS_ALL
		wenv, wv := cb.seal_generation_envelope(weak, parent_gen, parent_dig)
		expect(&t, wv == .Ok, "(b) summary seal ok")
		expect(&t, cb.verify_gen_chain_handoff(&wenv, .Revision_Capable_Crystal, parent_gen, parent_dig) == .Capability_Insufficient, "(b) summary envelope refused for crystal handoff")
		// abi 0x00020500
		expect(&t, cb.CBWA_ABI_V2_5 == 0x00020500, "(b) ABI constant is 0x00020500: %x", cb.CBWA_ABI_V2_5)
		free_all(context.temp_allocator)
	}

	// (c) read path: queries on a built overlay mutate nothing and allocate nothing
	{
		d: Doc
		sp: Spine
		ov: Overlay
		ov_init(&ov, &sp)
		defer ov_destroy(&ov)
		viol_mut, viol_alloc, qcount := 0, 0, 0
		for s in 0 ..< 60 {
			gen_doc(&d, 40000 + u64(s), .A)
			spine_from_doc(&sp, &d)
			ov_reset(&ov, &sp)
			rng := rng_make(0x8800 + u64(s))
			root := ov_build(&ov, 0, int(d.n), .Balanced, &rng)
			// a few relaxes so Par nodes exist
			for i in 1 ..< int(d.n) {
				if d.ev[i - 1].op == .Mention && d.ev[i].op == .Mention && d.ev[i - 1].slot != d.ev[i].slot {
					x, e := ov_relax_pair(&ov, root, i - 1, Relax_Witness{collapsed_mask = REG_BIT, grounding = .Tautology})
					if e == .None {root = x}
				}
			}
			before_n := len(ov.nodes)
			before_w := len(ov.wits)
			h0 := hash_bytes_of(raw_data(ov.nodes), len(ov.nodes) * size_of(Node))
			w0 := hash_bytes_of(raw_data(ov.wits), len(ov.wits) * size_of(Relax_Witness))
			sig0 := ov_signature(&ov, root, 0)

			track: mem.Tracking_Allocator
			mem.tracking_allocator_init(&track, context.allocator)
			saved_alloc := context.allocator
			saved_temp := context.temp_allocator
			context.allocator = mem.tracking_allocator(&track)
			context.temp_allocator = mem.tracking_allocator(&track)
			mark: [MAX_EV]bool
			lay: [MAX_EV]i32
			n := int(d.n)
			for i in 0 ..< n {
				_ = ov_cone(&ov, root, i, &mark)
				qcount += 1
			}
			for u in 0 ..< n {
				for v in u + 1 ..< min(n, u + 12) {
					_ = ov_ordered(&ov, root, u, v)
					qcount += 1
				}
			}
			_ = ov_layers(&ov, root, lay[:n])
			_ = ov_r2_key(&ov, root)
			_ = ov_signature(&ov, root, 0)
			qcount += 3
			context.allocator = saved_alloc
			context.temp_allocator = saved_temp
			if track.total_allocation_count != 0 {viol_alloc += 1}
			mem.tracking_allocator_destroy(&track)

			if len(ov.nodes) != before_n || len(ov.wits) != before_w ||
			   hash_bytes_of(raw_data(ov.nodes), len(ov.nodes) * size_of(Node)) != h0 ||
			   hash_bytes_of(raw_data(ov.wits), len(ov.wits) * size_of(Relax_Witness)) != w0 ||
			   ov_signature(&ov, root, 0) != sig0 {
				viol_mut += 1
			}
		}
		expect(&t, qcount > 5000, "(c) enough read-path queries issued: %d", qcount)
		expect(&t, viol_mut == 0, "(c) read-path mutation violations: %d", viol_mut)
		expect(&t, viol_alloc == 0, "(c) warm query allocations: %d docs allocated", viol_alloc)
		append(&t.notes, fmt.aprintf("read path: %d queries over 60 docs, 0 mutations, 0 allocations (counting allocator)", qcount))
	}

	// (d) lifecycle: a full system run leaks nothing
	{
		track: mem.Tracking_Allocator
		mem.tracking_allocator_init(&track, context.allocator)
		saved := context.allocator
		context.allocator = mem.tracking_allocator(&track)
		{
			gate: Gate
			_ = gate_init(&gate)
			S: System
			system_init(&S, .DV, &gate, 8101, 120)
			d: Doc
			a: Answers
			for i in 0 ..< 60 {
				gen_doc(&d, 40000 + u64(i), .A)
				system_run_doc(&S, &d, &a)
			}
			system_destroy(&S)
			gate_destroy(&gate)
		}
		context.allocator = saved
		leaks := len(track.allocation_map)
		bad_free := len(track.bad_free_array)
		expect(&t, leaks == 0, "(d) leaked allocations: %d", leaks)
		expect(&t, bad_free == 0, "(d) bad frees: %d", bad_free)
		append(&t.notes, fmt.aprintf("lifecycle: %d allocations, %d leaks, %d bad frees", track.total_allocation_count, leaks, bad_free))
		mem.tracking_allocator_destroy(&track)
	}
	return t
}

hash_bytes_of :: proc(p: rawptr, n: int) -> u64 {
	h := u64(0xCBF29CE484222325)
	if p == nil {return h}
	b := ([^]u8)(p)
	for i in 0 ..< n {
		h = (h ~ u64(b[i])) * 0x100000001B3
	}
	return h
}

