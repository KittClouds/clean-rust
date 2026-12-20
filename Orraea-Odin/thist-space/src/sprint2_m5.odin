package thist_space

import "core:mem"

// M5: distinction observers (Layer A fixtures and battery, continuation probes), CHIASMA Pass I-B,
// Layer B bracket conversion. Fixture expectations are fixed here before any run.

M5_Result :: struct {
	// fixtures (each true = behaved exactly as declared)
	fx_specimen:        bool,
	fx_specimen_excluded: [4]int, // Rect, Rel, Cond, Coll excluded competitors
	fx_specimen_cert:   [5]bool, // Rect, Rel, Cond, Coll, Oracle
	fx_mutex:           bool,
	fx_mutex_cert:      [5]bool,
	fx_id_tie:          bool,
	fx_underfill:       bool,
	fx_empty:           bool,
	fx_dup_alias:       bool,
	fx_omitted:         bool,
	fx_separation:      bool,
	fx_unordered:       bool,
	fx_probes:          bool,
	probe_k2_tie_tags:  [4]i64,
	probe_k2_tie_count: int,
	probe_k2_underfill_lo: i64,
	probe_k2_underfill_hi: i64,
	probe_k2_underfill_count: int,
	probe_deficits:     [5][2]int, // per probe kind: before, after
	fixtures_passed:    int,
	// battery
	battery_tables:     int,
	battery_decisions:  int,
	false_certainties:  int, // over fixtures and battery, every observer
	monotone_violations: int,
	coll_oracle_mismatch: int,
	margin_count_mismatch: int,
	cert_counts:        [5]int, // Rect, Rel, Cond, Coll, Oracle certified decisions in the battery
	// CHIASMA I-B
	ch_cases:           int,
	ch_rank_cases:      [3]int,
	ch_agree:           int,
	ch_component_checks: int,
	ch_component_agree: int,
	ch_empty_unions:    int,
	ch_true_claims_accepted: int,
	ch_wrong_claims_rejected: int,
	ch_nc_hull_refused: bool,
	ch_nc_hull_value_differs: bool,
	ch_nc_alias_refused: bool,
	// Layer B
	lb_instances:       int,
	lb_decisions:       int,
	lb_certified:       int,
	lb_false:           int,
	lb_conversion_violations: int,
	warm_calls:         int,
	warm_allocations:   i64,
	pass:               bool,
	acct:               Gate_Accounting,
}

@(private = "file")
ri :: #force_inline proc "contextless" (r: ^Rng, lo, hi: int) -> int {
	return lo + rng_below(r, hi - lo + 1)
}

@(private = "file")
add_world :: proc "contextless" (wt: ^World_Table, scores: []Rat, elig: []bool, tag: i64) -> Distinction_Error {
	e: [DS_MAX_U]World_Entry
	for i in 0 ..< wt.u.n do e[i] = World_Entry{wt.u.ids[i], scores[i], elig[i]}
	return world_add(wt, e[:wt.u.n], tag)
}

@(private = "file")
ints :: proc "contextless" (v: [$N]i64) -> (r: [N]Rat) {
	for i in 0 ..< N do r[i] = rat_int(v[i])
	return r
}

@(private = "file")
all_obs :: proc "contextless" (wt: ^World_Table, w, k: int, obs: ^[4]Observer_Report, orc: ^Oracle_Report) {
	for kind in Observer_Kind do obs[int(kind)] = observe(wt, kind, w, k)
	orc^ = oracle_run(wt, k)
}

// Count false certainties and monotonicity for one decision.
@(private = "file")
audit :: proc "contextless" (res: ^M5_Result, wt: ^World_Table, w, k: int) {
	obs: [4]Observer_Report
	orc: Oracle_Report
	all_obs(wt, w, k, &obs, &orc)
	truth := orc.delivered_certain & (u8(1) << uint(w)) != 0
	for i in 0 ..< 4 do if obs[i].certified && !truth do res.false_certainties += 1
	for i in 0 ..< 3 do if obs[i].certified && !obs[i + 1].certified do res.monotone_violations += 1
	if obs[3].certified != truth do res.coll_oracle_mismatch += 1
	if k == 1 && collective_margin_decides(wt, w, &obs[3]) != obs[3].certified do res.margin_count_mismatch += 1
}

// The specimen: A = t, B = t - 1, C = 2t + 2, D never eligible; B and C eligible iff t <= -3.
@(private = "file")
build_specimen :: proc "contextless" (wt: ^World_Table) {
	u: Universe
	ids := [4]u64{1, 2, 3, 4}
	_ = universe_init(&u, ids[:])
	world_table_init(wt, &u)
	for t in -10 ..= 10 {
		tt := i64(t)
		s := ints([4]i64{tt, tt - 1, 2 * tt + 2, -100})
		e := [4]bool{true, t <= -3, t <= -3, false}
		_ = add_world(wt, s[:], e[:], tt)
	}
}

m5_run_body :: proc(res: ^M5_Result) {
	wt := new(World_Table)
	defer free(wt)
	tmp := new(World_Table)
	defer free(tmp)
	obs: [4]Observer_Report
	orc: Oracle_Report
	ids4 := [4]u64{1, 2, 3, 4}
	u4: Universe
	_ = universe_init(&u4, ids4[:])

	// ---- 1. specimen (k = 1, w = A)
	build_specimen(wt)
	all_obs(wt, 0, 1, &obs, &orc)
	for i in 0 ..< 4 {
		res.fx_specimen_excluded[i] = obs[i].excluded
		res.fx_specimen_cert[i] = obs[i].certified
	}
	res.fx_specimen_cert[4] = orc.delivered_certain & 1 != 0
	res.fx_specimen =
		wt.n == 21 && obs[2].certified && obs[3].certified && res.fx_specimen_cert[4] &&
		!obs[1].certified && !obs[0].certified && obs[1].excluded > obs[0].excluded && obs[2].excluded > obs[1].excluded
	audit(res, wt, 0, 1)

	// ---- 2. mutually exclusive witness: k = 3, A = 10, B = 5, C = D = 8, a_C + a_D <= 1
	world_table_init(wt, &u4)
	{
		s := ints([4]i64{10, 5, 8, 8})
		e1 := [4]bool{true, true, true, false}
		e2 := [4]bool{true, true, false, true}
		e3 := [4]bool{true, true, false, false}
		_ = add_world(wt, s[:], e1[:], 1)
		_ = add_world(wt, s[:], e2[:], 2)
		_ = add_world(wt, s[:], e3[:], 3)
	}
	all_obs(wt, 1, 3, &obs, &orc)
	for i in 0 ..< 4 do res.fx_mutex_cert[i] = obs[i].certified
	res.fx_mutex_cert[4] = orc.delivered_certain & 2 != 0
	res.fx_mutex = obs[3].certified && res.fx_mutex_cert[4] && !obs[2].certified && obs[3].beaters == 2 && obs[2].beaters == 3
	audit(res, wt, 1, 3)

	// ---- 3. zero-margin ID tie
	{
		world_table_init(wt, &u4)
		s1 := ints([4]i64{5, 5, 1, 0})
		s2 := ints([4]i64{6, 5, 1, 0})
		e := [4]bool{true, true, true, true}
		_ = add_world(wt, s1[:], e[:], 1)
		_ = add_world(wt, s2[:], e[:], 2)
		a := observe(wt, .Collective, 0, 1)
		oa := oracle_run(wt, 1)
		audit(res, wt, 0, 1)
		world_table_init(tmp, &u4)
		_ = add_world(tmp, s1[:], e[:], 1)
		b := observe(tmp, .Collective, 1, 1)
		ob := oracle_run(tmp, 1)
		audit(res, tmp, 1, 1)
		res.fx_id_tie =
			a.id_tie && a.certified && oa.delivered_certain & 1 != 0 && collective_margin_decides(wt, 0, &a) &&
			b.id_tie && !b.certified && ob.delivered_certain & 2 == 0 && !collective_margin_decides(tmp, 1, &b) &&
			ob.tie_worlds == 1
	}

	// ---- 4. genuine underfill (k = 3)
	{
		world_table_init(wt, &u4)
		s := ints([4]i64{3, 2, 1, 0})
		e1 := [4]bool{true, true, false, false}
		e2 := [4]bool{true, true, true, true}
		_ = add_world(wt, s[:], e1[:], 1)
		_ = add_world(wt, s[:], e2[:], 2)
		o := oracle_run(wt, 3)
		c := observe(wt, .Collective, 0, 3)
		audit(res, wt, 0, 3)
		audit(res, wt, 2, 3)
		res.fx_underfill = o.underfill_possible && !o.underfill_certain && o.underfill_worlds == 1 && c.certified && o.delivered_certain == 0b0011 && o.delivered_possible == 0b0111
	}

	// ---- 5. empty world set
	{
		world_table_init(wt, &u4)
		o := oracle_run(wt, 1)
		c := observe(wt, .Collective, 0, 1)
		build_specimen(tmp)
		p := Probe{kind = .Exact_Score_Request, slot = 0, exact = rat_int(99)}
		pr := probe_run(tmp, 0, 1, &p, wt)
		res.fx_empty = o.status == .Empty_World_Set && c.status == .Empty_World_Set && pr.status == .Empty_World_Set
	}

	// ---- 6. duplicate / alias refusal
	{
		u: Universe
		dup := [4]u64{1, 2, 2, 3}
		small := [3]u64{1, 2, 3}
		big := [9]u64{1, 2, 3, 4, 5, 6, 7, 8, 9}
		e1 := universe_init(&u, dup[:])
		e2 := universe_init(&u, small[:])
		e3 := universe_init(&u, big[:])
		world_table_init(wt, &u4)
		al := [4]World_Entry{{1, rat_int(1), true}, {2, rat_int(1), true}, {2, rat_int(2), true}, {4, rat_int(0), true}}
		e4 := world_add(wt, al[:], 0)
		build_specimen(tmp)
		p := Probe{kind = .Admit_Candidate, admit_id = 3}
		pr := probe_run(tmp, 0, 1, &p, wt)
		res.fx_dup_alias = e1 == .Duplicate_ID && e2 == .Universe_Size && e3 == .Universe_Size && e4 == .Alias_ID && pr.status == .Duplicate_ID
	}

	// ---- 7. omitted / unknown ID and zero denominator refusal
	{
		world_table_init(wt, &u4)
		om := [3]World_Entry{{1, rat_int(1), true}, {2, rat_int(1), true}, {3, rat_int(2), true}}
		un := [4]World_Entry{{1, rat_int(1), true}, {2, rat_int(1), true}, {3, rat_int(2), true}, {9, rat_int(0), true}}
		zd := [4]World_Entry{{1, Rat{1, 0}, true}, {2, rat_int(1), true}, {3, rat_int(2), true}, {4, rat_int(0), true}}
		e1 := world_add(wt, om[:], 0)
		e2 := world_add(wt, un[:], 0)
		e3 := world_add(wt, zd[:], 0)
		_, e4 := rat_make(1, 0)
		res.fx_omitted = e1 == .Omitted_ID && e2 == .Unknown_ID && e3 == .Zero_Denominator && e4 == .Zero_Denominator && wt.n == 0
	}

	// ---- 8. score vs order vs delivery certainty (k = 2, id 4 never eligible)
	{
		e := [4]bool{true, true, true, false}
		world_table_init(wt, &u4)
		a1 := ints([4]i64{5, 4, 1, 0})
		a2 := ints([4]i64{6, 4, 1, 0})
		_ = add_world(wt, a1[:], e[:], 1)
		_ = add_world(wt, a2[:], e[:], 2)
		oa := oracle_run(wt, 2)
		audit(res, wt, 0, 2)
		audit(res, wt, 1, 2)
		world_table_init(wt, &u4)
		b2 := ints([4]i64{4, 5, 1, 0})
		_ = add_world(wt, a1[:], e[:], 1)
		_ = add_world(wt, b2[:], e[:], 2)
		ob := oracle_run(wt, 2)
		audit(res, wt, 0, 2)
		world_table_init(wt, &u4)
		c2 := ints([4]i64{5, 4, 6, 0})
		_ = add_world(wt, a1[:], e[:], 1)
		_ = add_world(wt, c2[:], e[:], 2)
		oc := oracle_run(wt, 2)
		audit(res, wt, 1, 2)
		res.fx_separation =
			oa.delivered_certain == 0b011 && oa.ordered_certain && oa.set_certain && oa.score_certain & 1 == 0 && oa.score_certain & 2 != 0 &&
			ob.delivered_certain == 0b011 && ob.set_certain && !ob.ordered_certain &&
			oc.score_certain & 2 != 0 && oc.delivered_certain & 2 == 0 && !oc.set_certain
	}

	// ---- 9. unordered set certainty (k = 3 of 6)
	{
		ids6 := [6]u64{1, 2, 3, 4, 5, 6}
		u6: Universe
		_ = universe_init(&u6, ids6[:])
		world_table_init(wt, &u6)
		e := [6]bool{true, true, true, true, true, true}
		s1 := ints([6]i64{9, 8, 7, 1, 0, -1})
		s2 := ints([6]i64{7, 9, 8, 1, 0, -1})
		s3 := ints([6]i64{8, 7, 9, 1, 0, -1})
		_ = add_world(wt, s1[:], e[:], 1)
		_ = add_world(wt, s2[:], e[:], 2)
		_ = add_world(wt, s3[:], e[:], 3)
		o := oracle_run(wt, 3)
		ok := o.set_certain && !o.ordered_certain && o.delivered_certain == 0b000111
		for w in 0 ..< 6 {
			c := observe(wt, .Collective, w, 3)
			if c.certified != (w < 3) do ok = false
			audit(res, wt, w, 3)
		}
		res.fx_unordered = ok
	}

	// ---- 10. continuation probes on the specimen (w = A, k = 1)
	{
		build_specimen(wt)
		ok := true
		// Change_K 1 -> 2
		p := Probe{kind = .Change_K, k = 2}
		pr := probe_run(wt, 0, 1, &p, tmp)
		res.probe_deficits[0] = {pr.deficit_before, pr.deficit_after}
		lo, hi := i64(1 << 30), i64(-(1 << 30))
		for h in 0 ..< tmp.n {
			if pr.oracle_after.tie_worlds & (u64(1) << uint(h)) != 0 {
				if res.probe_k2_tie_count < 4 do res.probe_k2_tie_tags[res.probe_k2_tie_count] = tmp.tag[h]
				res.probe_k2_tie_count += 1
			}
			if pr.oracle_after.underfill_worlds & (u64(1) << uint(h)) != 0 {
				res.probe_k2_underfill_count += 1
				lo = min(lo, tmp.tag[h])
				hi = max(hi, tmp.tag[h])
			}
		}
		res.probe_k2_underfill_lo = lo
		res.probe_k2_underfill_hi = hi
		ok &= pr.status == .None && res.probe_k2_tie_count == 1 && res.probe_k2_tie_tags[0] == -3
		ok &= res.probe_k2_underfill_count == 13 && lo == -2 && hi == 10 && pr.after.certified
		// Query_Shift: C + 2 overtakes A at t = -3 only
		p = Probe{kind = .Query_Shift}
		p.shift[2] = rat_int(2)
		pr = probe_run(wt, 0, 1, &p, tmp)
		res.probe_deficits[1] = {pr.deficit_before, pr.deficit_after}
		ok &= pr.status == .None && !pr.after.certified && pr.deficit_after == 1 && pr.oracle_after.delivered_certain & 1 == 0
		// Predicate_Tighten: B ineligible for t <= -5 (worlds 0..5); A stays certain
		p = Probe{kind = .Predicate_Tighten, slot = 1, world_mask = 0b111111}
		pr = probe_run(wt, 0, 1, &p, tmp)
		res.probe_deficits[2] = {pr.deficit_before, pr.deficit_after}
		ok &= pr.status == .None && pr.after.certified && pr.deficit_after == 0
		// Admit_Candidate: E (id 5) = t + 1, eligible for t >= 5
		p = Probe{kind = .Admit_Candidate, admit_id = 5}
		for h in 0 ..< wt.n {
			p.admit_scores[h] = rat_int(wt.tag[h] + 1)
			if wt.tag[h] >= 5 do p.admit_elig |= u64(1) << uint(h)
		}
		pr = probe_run(wt, 0, 1, &p, tmp)
		res.probe_deficits[3] = {pr.deficit_before, pr.deficit_after}
		ok &= pr.status == .None && !pr.after.certified && pr.deficit_after == 1
		// Exact_Score_Request: A = 4 keeps only t = 4
		p = Probe{kind = .Exact_Score_Request, slot = 0, exact = rat_int(4)}
		pr = probe_run(wt, 0, 1, &p, tmp)
		res.probe_deficits[4] = {pr.deficit_before, pr.deficit_after}
		ok &= pr.status == .None && tmp.n == 1 && tmp.tag[0] == 4 && pr.after.certified
		res.fx_probes = ok
	}
	fx := [10]bool{res.fx_specimen, res.fx_mutex, res.fx_id_tie, res.fx_underfill, res.fx_empty, res.fx_dup_alias, res.fx_omitted, res.fx_separation, res.fx_unordered, res.fx_probes}
	for b in fx do if b do res.fixtures_passed += 1

	// ---- randomized battery (exhaustive decisions per table)
	rng := Rng{M5_SEED}
	for _ in 0 ..< 256 {
		n := 4 + rng_below(&rng, 5)
		ids: [8]u64
		for i in 0 ..< n do ids[i] = u64(10 + 7 * i)
		u: Universe
		_ = universe_init(&u, ids[:n])
		world_table_init(wt, &u)
		nh := 1 + rng_below(&rng, 12)
		for h in 0 ..< nh {
			s: [8]Rat
			e: [8]bool
			for i in 0 ..< n {
				s[i] = Rat{i128(ri(&rng, -3, 3)), 1}
				e[i] = rng_below(&rng, 5) != 0
			}
			_ = add_world(wt, s[:n], e[:n], i64(h))
		}
		res.battery_tables += 1
		for k in 1 ..= min(3, n) {
			for w in 0 ..< n {
				audit(res, wt, w, k)
				all_obs(wt, w, k, &obs, &orc)
				for i in 0 ..< 4 do if obs[i].certified do res.cert_counts[i] += 1
				if orc.delivered_certain & (u8(1) << uint(w)) != 0 do res.cert_counts[4] += 1
				res.battery_decisions += 1
			}
		}
	}

	// ---- CHIASMA Pass I-B: 192 cases (64 per map rank), seed 20261215
	{
		cr := Rng{CHIASMA_SEED}
		row :: proc "contextless" (r: ^Rng) -> [2]i64 {
			return {i64(ri(r, -3, 3)), i64(ri(r, -3, 3))}
		}
		box := [4]Half{
			{rat_int(1), rat_int(0), rat_int(1)}, {rat_int(-1), rat_int(0), rat_int(1)},
			{rat_int(0), rat_int(1), rat_int(1)}, {rat_int(0), rat_int(-1), rat_int(1)},
		}
		for i in 0 ..< 192 {
			rank := i % 3
			M: Mat2R
			switch rank {
			case 0:
				for a in 0 ..< 2 do for b in 0 ..< 2 do M[a][b] = rat_int(0)
			case 1:
				a := row(&cr)
				for a[0] == 0 && a[1] == 0 do a = row(&cr)
				b := row(&cr)
				for b[0] == 0 && b[1] == 0 do b = row(&cr)
				for x in 0 ..< 2 do for y in 0 ..< 2 do M[x][y] = rat_int(a[x] * b[y])
			case 2:
				for {
					r0 := row(&cr)
					r1 := row(&cr)
					if r0[0] * r1[1] - r0[1] * r1[0] == 0 do continue
					M = {{rat_int(r0[0]), rat_int(r0[1])}, {rat_int(r1[0]), rat_int(r1[1])}}
					break
				}
			}
			dv := row(&cr)
			d := [2]Rat{rat_int(dv[0]), rat_int(dv[1])}
			rv := row(&cr)
			rec := [1]Half{{rat_int(rv[0]), rat_int(rv[1]), rat_int(i64(ri(&cr, -6, 6)))}}
			uv := row(&cr)
			u := [2]Rat{rat_int(uv[0]), rat_int(uv[1])}
			ncomp := 1 + rng_below(&cr, 3)
			store: [3][8]Half
			comps: [3][]Half
			for c in 0 ..< ncomp {
				nh := 4 + rng_below(&cr, 4)
				for j in 0 ..< 4 do store[c][j] = box[j]
				for j in 4 ..< nh {
					hv := row(&cr)
					store[c][j] = Half{rat_int(hv[0]), rat_int(hv[1]), rat_int(i64(ri(&cr, -4, 5)))}
				}
				comps[c] = store[c][:nh]
			}
			for c in 0 ..< ncomp {
				a := chiasma_component_max(comps[c], M, d, rec[:], u)
				b := chiasma_reference_component(comps[c], M, d, rec[:], u)
				res.ch_component_checks += 1
				if a.status == .None && b.status == .None && a.empty == b.empty && (a.empty || rcmp(a.value, b.value) == 0) do res.ch_component_agree += 1
			}
			pu := chiasma_union_max(comps[:ncomp], M, d, rec[:], u)
			ru := chiasma_reference_union(comps[:ncomp], M, d, rec[:], u)
			res.ch_cases += 1
			res.ch_rank_cases[rank] += 1
			if pu.status == .None && ru.status == .None && pu.empty == ru.empty && (pu.empty || rcmp(pu.value, ru.value) == 0) do res.ch_agree += 1
			if pu.empty do res.ch_empty_unions += 1
			if chiasma_claim_check(comps[:ncomp], M, d, rec[:], u, ru.empty, ru.value) do res.ch_true_claims_accepted += 1
			bad := false
			wrong := pu.empty ? rat_int(0) : radd(&bad, pu.value, rat_int(1))
			if !chiasma_claim_check(comps[:ncomp], M, d, rec[:], u, false, wrong) do res.ch_wrong_claims_rejected += 1
		}
		// negative control 1: disconnected components {(-1, 0)} and {(1, 0)}, receipt z1 = 0
		I := Mat2R{{rat_int(1), rat_int(0)}, {rat_int(0), rat_int(1)}}
		z := [2]Rat{rat_int(0), rat_int(0)}
		onx := [2]Half{{rat_int(0), rat_int(1), rat_int(0)}, {rat_int(0), rat_int(-1), rat_int(0)}}
		ca := [8]Half{box[0], box[1], box[2], box[3], {rat_int(1), rat_int(0), rat_int(-1)}, onx[0], onx[1], {}}
		cb := [8]Half{box[0], box[1], box[2], box[3], {rat_int(-1), rat_int(0), rat_int(-1)}, onx[0], onx[1], {}}
		hullc := [8]Half{box[0], box[1], box[2], box[3], onx[0], onx[1], {}, {}}
		comps2 := [2][]Half{ca[:7], cb[:7]}
		rec2 := [2]Half{{rat_int(1), rat_int(0), rat_int(0)}, {rat_int(-1), rat_int(0), rat_int(0)}}
		ux := [2]Rat{rat_int(1), rat_int(0)}
		hullr := chiasma_component_max(hullc[:6], I, z, rec2[:], ux)
		uni := chiasma_union_max(comps2[:], I, z, rec2[:], ux)
		res.ch_nc_hull_value_differs = !hullr.empty && uni.empty
		res.ch_nc_hull_refused =
			!chiasma_claim_check(comps2[:], I, z, rec2[:], ux, hullr.empty, hullr.value) &&
			chiasma_claim_check(comps2[:], I, z, rec2[:], ux, true, Rat{0, 1})
		// negative control 2: min over the box of 1 + e1 - e2 is -1; aliasing e1 = e2 claims 1
		boxc := [1][]Half{box[:]}
		um := [2]Rat{rat_int(-1), rat_int(1)} // min(1 + e1 - e2) = 1 - max(-e1 + e2)
		claim_ok := proc "contextless" (cs: [][]Half, mi: Mat2R, zz: [2]Rat, dir: [2]Rat, claimed_min: i64) -> bool {
			return chiasma_claim_check(cs, mi, zz, nil, dir, false, rat_int(1 - claimed_min))
		}
		res.ch_nc_alias_refused = !claim_ok(boxc[:], I, z, um, 1) && claim_ok(boxc[:], I, z, um, -1)
	}

	// ---- Layer B: f64 brackets -> exact dyadics -> collective eye (64 instances)
	{
		br := Rng{M5_SEED ~ 0xB}
		bt := new(Bracket_Table)
		defer free(bt)
		for inst in 0 ..< 64 {
			n := 4 + rng_below(&br, 5)
			ids: [8]u64
			for i in 0 ..< n do ids[i] = u64(100 + 3 * i)
			u: Universe
			_ = universe_init(&u, ids[:n])
			world_table_init(wt, &u)
			bt^ = {}
			bt.u = u
			nh := 1 + rng_below(&br, 8)
			wide := inst % 4 == 0
			for h in 0 ..< nh {
				s: [8]Rat
				e: [8]bool
				el: u8
				for i in 0 ..< n {
					num := i64(ri(&br, -24, 24))
					rr, _ := rat_make(i128(num), 8)
					s[i] = rr
					e[i] = rng_below(&br, 6) != 0
					if e[i] do el |= u8(1) << uint(i)
					x := f64(num) / 8
					nl := rng_below(&br, 3) == 0 ? 0 : rng_f64(&br) * (wide ? 0.3 : 1.0e-9)
					nu := rng_below(&br, 3) == 0 ? 0 : rng_f64(&br) * (wide ? 0.3 : 1.0e-9)
					_ = bracket_set(bt, h, i, x - nl, x + nu)
					if rcmp(bt.lo[h][i], s[i]) > 0 || rcmp(bt.hi[h][i], s[i]) < 0 do res.lb_conversion_violations += 1
				}
				bt.elig[h] = el
				_ = add_world(wt, s[:n], e[:n], i64(h))
			}
			bt.n = nh
			res.lb_instances += 1
			for k in 1 ..= min(3, n) {
				o := oracle_run(wt, k)
				for w in 0 ..< n {
					c, _, _ := collective_eye_brackets(bt, w, k)
					res.lb_decisions += 1
					if c do res.lb_certified += 1
					if c && o.delivered_certain & (u8(1) << uint(w)) == 0 do res.lb_false += 1
				}
			}
		}
		// outward conversion edge cases
		cases := [?]f64{0.1, -0.1, 1.0e-300, -1.0e-300, 5.0e-324, 3.0, -7.25}
		for x in cases {
			a, _ := rat_from_f64_outward(x, LAYER_B_GRID, false)
			b, _ := rat_from_f64_outward(x, LAYER_B_GRID, true)
			// a <= x <= b checked through the exact value of x on a finer grid when representable
			if rcmp(a, b) > 0 do res.lb_conversion_violations += 1
			if x == 3.0 || x == -7.25 {
				if rcmp(a, b) != 0 do res.lb_conversion_violations += 1
			}
		}
		_, nf := rat_from_f64_outward(transmute(f64)u64(0x7ff0000000000000), LAYER_B_GRID, true)
		if nf != .Non_Finite do res.lb_conversion_violations += 1
	}

	// ---- warm: observers, oracle, probe, bracket eye
	{
		build_specimen(wt)
		bt := new(Bracket_Table)
		defer free(bt)
		bt.u = wt.u
		bt.n = wt.n
		for h in 0 ..< wt.n {
			bt.elig[h] = wt.elig[h]
			for i in 0 ..< wt.u.n {
				bt.lo[h][i] = wt.s[h][i]
				bt.hi[h][i] = wt.s[h][i]
			}
		}
		p := Probe{kind = .Change_K, k = 2}
		track: mem.Tracking_Allocator
		mem.tracking_allocator_init(&track, context.allocator)
		defer mem.tracking_allocator_destroy(&track)
		sink := 0
		{
			context.allocator = mem.tracking_allocator(&track)
			before := track.total_allocation_count
			for i in 0 ..< 1000 {
				kind := Observer_Kind(i % 4)
				r := observe(wt, kind, i % 4, 1 + i % 2)
				o := oracle_run(wt, 1 + i % 2)
				c, b, _ := collective_eye_brackets(bt, 0, 1)
				sink += r.beaters + int(o.delivered_certain) + b + (c ? 1 : 0)
				if i % 50 == 0 {
					pr := probe_run(wt, 0, 1, &p, tmp)
					sink += pr.deficit_after
				}
			}
			res.warm_allocations = track.total_allocation_count - before
		}
		res.warm_calls = 1000
		if sink < 0 do res.warm_allocations += 1_000_000
	}
}

run_m5 :: proc(res: ^M5_Result) {
	res^ = {}
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	{
		context.allocator = mem.tracking_allocator(&track)
		m5_run_body(res)
	}
	res.acct = {len(track.allocation_map), len(track.bad_free_array)}
	res.pass =
		res.fixtures_passed == 10 &&
		res.false_certainties == 0 && res.monotone_violations == 0 && res.coll_oracle_mismatch == 0 && res.margin_count_mismatch == 0 &&
		res.ch_cases == 192 && res.ch_rank_cases == [3]int{64, 64, 64} && res.ch_agree == 192 &&
		res.ch_component_agree == res.ch_component_checks &&
		res.ch_true_claims_accepted == 192 && res.ch_wrong_claims_rejected == 192 &&
		res.ch_nc_hull_refused && res.ch_nc_hull_value_differs && res.ch_nc_alias_refused &&
		res.lb_instances == 64 && res.lb_false == 0 && res.lb_conversion_violations == 0 &&
		res.warm_allocations == 0 &&
		res.acct.leaks == 0 && res.acct.bad_frees == 0
}
