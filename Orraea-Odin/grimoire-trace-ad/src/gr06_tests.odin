package grimoire_trace_ad

// GR06 F1 adversarial & charter gauntlet T1..T8. 100% must pass before any sweep.
// T1..T5 live here; T6..T8 are in gr06_tests2.odin (they need the autodidact).

import "core:fmt"
import kt "../../kitsune-trace/src"

Trap :: struct {
	id:      string,
	title:   string,
	checks:  int,
	fails:   int,
	details: [dynamic]string,
	notes:   [dynamic]string,
}

expect :: proc(t: ^Trap, cond: bool, msg: string, args: ..any) {
	t.checks += 1
	if !cond {
		t.fails += 1
		if len(t.details) < 16 {append(&t.details, fmt.aprintf(msg, ..args))}
	}
}

trap_passed :: proc(t: ^Trap) -> bool {
	return t.fails == 0 && t.checks > 0
}

@(private = "file")
spine_set :: proc(sp: ^Spine, i: int, R, W: u64, tag: u16 = 0) {
	sp.R[i] = R
	sp.W[i] = W
	sp.tag[i] = tag
	if i + 1 > sp.n {sp.n = i + 1}
}

@(private = "file")
bit :: #force_inline proc(b: u64) -> u64 {return u64(1) << b}

// ---- T1 Par-sibling guard poisoning -------------------------------------------------------
trap_t1 :: proc() -> Trap {
	t := Trap{id = "T1", title = "Par-sibling guard poisoning (concurrent branch writes G(phi))"}
	sp: Spine
	ov: Overlay
	ov_init(&ov, &sp)
	defer ov_destroy(&ov)
	rng := rng_make(0x7101)

	G1 := bit(20)
	// (a) first sibling writes the guard variable
	sp.n = 0
	spine_set(&sp, 0, 0, G1, 1)
	spine_set(&sp, 1, bit(21), 0, 2)
	spine_set(&sp, 2, 0, bit(22), 3)
	spine_set(&sp, 3, 0, bit(23), 4)
	root := ov_build(&ov, 0, 4, .Balanced, &rng)
	_, e := ov_relax_pair(&ov, root, 0, Relax_Witness{guard_mask = G1, grounding = .Precondition})
	expect(&t, e == .Guard_Poisoned, "(a) first sibling writes G: got %v", e)
	// (b) second sibling writes the guard variable
	spine_set(&sp, 1, 0, G1, 2)
	_, e = ov_relax_pair(&ov, root, 0, Relax_Witness{guard_mask = G1, grounding = .Precondition})
	expect(&t, e == .Guard_Poisoned, "(b) second sibling writes G: got %v", e)
	// (c) control: guard on an untouched bit is accepted
	_, e = ov_relax_pair(&ov, root, 0, Relax_Witness{guard_mask = bit(30), grounding = .Precondition})
	expect(&t, e == .None, "(c) untouched guard accepted: got %v", e)
	// (d) plain Par with a raw footprint conflict -> Causal_Conflict
	l0 := ov_mk_leaf(&ov, 0)
	l1 := ov_mk_leaf(&ov, 1)
	_, e = ov_par_plain(&ov, l0, l1)
	expect(&t, e == .Causal_Conflict, "(d) raw conflict Par: got %v", e)
	// (e) plain Par where a branch carries guard G and the other writes G
	sp.n = 0
	spine_set(&sp, 0, bit(40), bit(41), 1)
	spine_set(&sp, 1, 0, bit(42), 2)
	spine_set(&sp, 2, 0, G1, 3)
	spine_set(&sp, 3, bit(50), 0, 4)
	ov_reset(&ov, &sp)
	rt := ov_build(&ov, 0, 4, .Balanced, &rng)
	r2, e2 := ov_relax_pair(&ov, rt, 0, Relax_Witness{guard_mask = G1, grounding = .Precondition}) // events 0,1 do not write G1
	expect(&t, e2 == .None, "(e0) guarded pair accepted: got %v", e2)
	// the Par atom is the leftmost two events of r2
	parA, _, es := ov_split(&ov, r2, 2)
	expect(&t, !es && parA != NIL, "(e1) Par atom extracted")
	leafW := ov_mk_leaf(&ov, 2) // writes G1
	_, e = ov_par_plain(&ov, parA, leafW)
	expect(&t, e == .Guard_Poisoned, "(e) plain Par: guarded branch vs guard writer: got %v", e)
	// (f) fuzz against an independent reference
	bad := 0
	for it in 0 ..< 4000 {
		sp.n = 0
		wa := rng_next(&rng) & 0xFF
		wb := rng_next(&rng) & 0xFF
		g := rng_next(&rng) & 0xFF
		ra := rng_next(&rng) & 0xFF
		rb := rng_next(&rng) & 0xFF
		spine_set(&sp, 0, ra << 20, wa << 20, 1)
		spine_set(&sp, 1, rb << 20, wb << 20, 2)
		spine_set(&sp, 2, 0, bit(60), 3)
		ov_reset(&ov, &sp)
		rr := ov_build(&ov, 0, 3, .Balanced, &rng)
		_, ee := ov_relax_pair(&ov, rr, 0, Relax_Witness{guard_mask = g << 20, grounding = .Precondition})
		want := Overlay_Err.Guard_Poisoned if (g & (wa | wb)) != 0 else Overlay_Err.None
		if ee != want {bad += 1}
		_ = it
	}
	expect(&t, bad == 0, "(f) fuzz 4000 trials: %d mismatches vs reference", bad)
	return t
}

// ---- T2 Cross-lens guard poisoning --------------------------------------------------------
trap_t2 :: proc() -> Trap {
	t := Trap{id = "T2", title = "Cross-lens guard poisoning via R_eff / W_eff (.Lens_Observer_Conflict)"}
	sp: Spine
	ov: Overlay
	ov_init(&ov, &sp)
	defer ov_destroy(&ov)
	rng := rng_make(0x7102)
	K1 := bit(40)

	mk :: proc(sp: ^Spine) {
		sp.n = 0
		for i in 0 ..< 8 {
			spine_set(sp, i, 0, bit(u64(10 + i)), u16(i))
		}
	}
	// (a) earlier lens-collapsed K_1 blocks a later guard that reads it
	mk(&sp)
	ov_reset(&ov, &sp)
	root := ov_build(&ov, 0, 8, .Balanced, &rng)
	r1, e := ov_relax_pair(&ov, root, 0, Relax_Witness{collapsed_mask = K1, grounding = .Tautology})
	expect(&t, e == .None, "(a0) K_1 relax accepted: got %v", e)
	_, e = ov_relax_pair(&ov, r1, 4, Relax_Witness{guard_mask = K1, grounding = .Precondition})
	expect(&t, e == .Lens_Observer_Conflict, "(a) later guard reads earlier K_1: got %v", e)
	// (b) a guard on another bit is fine
	_, e = ov_relax_pair(&ov, r1, 4, Relax_Witness{guard_mask = bit(41), grounding = .Precondition})
	expect(&t, e == .None, "(b) unrelated guard accepted: got %v", e)
	// (c) downstream observer reads K: R_eff(suffix) & K != 0
	mk(&sp)
	spine_set(&sp, 6, K1, bit(16), 6)
	ov_reset(&ov, &sp)
	root = ov_build(&ov, 0, 8, .Balanced, &rng)
	_, e = ov_relax_pair(&ov, root, 0, Relax_Witness{collapsed_mask = K1, grounding = .Tautology})
	expect(&t, e == .Lens_Observer_Conflict, "(c) suffix observer reads K: got %v", e)
	// (d) R_eff includes subtree guards: a suffix Par whose witness guard is K1
	mk(&sp)
	ov_reset(&ov, &sp)
	root = ov_build(&ov, 0, 8, .Balanced, &rng)
	rg, eg := ov_relax_pair(&ov, root, 6, Relax_Witness{guard_mask = K1, grounding = .Precondition})
	expect(&t, eg == .None, "(d0) suffix guarded Par accepted: got %v", eg)
	_, e = ov_relax_pair(&ov, rg, 0, Relax_Witness{collapsed_mask = K1, grounding = .Tautology})
	expect(&t, e == .Lens_Observer_Conflict, "(d) K vs suffix guard through R_eff: got %v", e)
	// (e) fuzz vs reference: conflict iff (guard & K_prefix) | (collapsed & (R|G)_suffix)
	bad := 0
	for it in 0 ..< 4000 {
		sp.n = 0
		kp := (rng_next(&rng) & 0xFF) << 40
		sg := (rng_next(&rng) & 0xFF) << 40
		sr := (rng_next(&rng) & 0xFF) << 40
		g := (rng_next(&rng) & 0xFF) << 40
		c := (rng_next(&rng) & 0xFF) << 40
		// events: 0,1 pair that collapses kp ; 2,3 target pair ; 4 suffix reader ; 5,6 suffix guarded pair
		for i in 0 ..< 8 {spine_set(&sp, i, 0, bit(u64(10 + i)), u16(i))}
		spine_set(&sp, 4, sr, bit(14), 4)
		ov_reset(&ov, &sp)
		rr := ov_build(&ov, 0, 8, .Balanced, &rng)
		rr1, e1 := ov_relax_pair(&ov, rr, 5, Relax_Witness{guard_mask = sg, grounding = .Precondition}) // suffix guard
		if e1 != .None {continue}
		rr2, e2 := ov_relax_pair(&ov, rr1, 0, Relax_Witness{collapsed_mask = kp, grounding = .Tautology}) // prefix collapsed
		// reference for the prefix relax: suffix R|G = sr | sg
		want2 := Overlay_Err.Lens_Observer_Conflict if (kp & (sr | sg)) != 0 else Overlay_Err.None
		if e2 != want2 {bad += 1;continue}
		if e2 != .None {continue}
		_, e3 := ov_relax_pair(&ov, rr2, 2, Relax_Witness{guard_mask = g, collapsed_mask = c, grounding = .Precondition})
		want3 := Overlay_Err.None
		if (g & kp) != 0 || (c & (sr | sg)) != 0 {want3 = .Lens_Observer_Conflict}
		if e3 != want3 {bad += 1}
		_ = it
	}
	expect(&t, bad == 0, "(e) fuzz 4000 trials: %d mismatches vs reference", bad)
	return t
}

// ---- T3 Vanishing anchor rollback ---------------------------------------------------------
trap_t3 :: proc() -> Trap {
	t := Trap{id = "T3", title = "Vanishing anchor rollback (orig_seq_left) + exported preconditions (IS_DERIVED)"}
	sp: Spine
	ov: Overlay
	ov_init(&ov, &sp)
	defer ov_destroy(&ov)
	rng := rng_make(0x7103)
	g := bit(25)

	sp.n = 0
	for i in 0 ..< 10 {spine_set(&sp, i, 0, bit(u64(10 + i)), u16(i))}
	ov_reset(&ov, &sp)
	root := ov_build(&ov, 0, 10, .Balanced, &rng)
	base_sig := ov_signature(&ov, root, FNV_OFFSET)
	// anchored relax with a clean intervening segment
	a1, e := ov_relax_pair(&ov, root, 4, Relax_Witness{guard_mask = g, grounding = .Anchored, anchor_node_id = 0})
	expect(&t, e == .None, "(a) anchored relax accepted: got %v", e)
	// precondition relax elsewhere
	a2, e2 := ov_relax_pair(&ov, a1, 7, Relax_Witness{guard_mask = bit(26), grounding = .Precondition})
	expect(&t, e2 == .None, "(b) precondition relax accepted: got %v", e2)
	expect(&t, ov.required_pre == bit(26), "(b) required_preconditions exported to root: %x", ov.required_pre)
	derived := 0
	for w in ov.wits {if w.is_derived {derived += 1}}
	expect(&t, derived == 1, "(b) exactly one IS_DERIVED witness: %d", derived)
	// intervening writer of the guard poisons an anchored relax
	// (c) is checked on a freshly built rope (leaf summaries are captured at build time)
	{
		spine_set(&sp, 1, 0, g, 1)
		ov_reset(&ov, &sp)
		rc := ov_build(&ov, 0, 10, .Balanced, &rng)
		_, ec := ov_relax_pair(&ov, rc, 2, Relax_Witness{guard_mask = g, grounding = .Anchored, anchor_node_id = 0})
		expect(&t, ec == .Guard_Poisoned, "(c) intervening write to G: got %v", ec)
		spine_set(&sp, 1, 0, bit(11), 1)
		ov_reset(&ov, &sp)
		root = ov_build(&ov, 0, 10, .Balanced, &rng)
		a1, _ = ov_relax_pair(&ov, root, 4, Relax_Witness{guard_mask = g, grounding = .Anchored, anchor_node_id = 0})
		a2, _ = ov_relax_pair(&ov, a1, 7, Relax_Witness{guard_mask = bit(26), grounding = .Precondition})
	}
	// bad anchors / groundings
	_, e = ov_relax_pair(&ov, a2, 2, Relax_Witness{guard_mask = g, grounding = .Anchored, anchor_node_id = 6})
	expect(&t, e == .Anchor_Missing, "(d) anchor after the pair: got %v", e)
	_, e = ov_relax_pair(&ov, a2, 2, Relax_Witness{guard_mask = g, grounding = .Tautology})
	expect(&t, e == .Bad_Grounding, "(e) tautology with a guard: got %v", e)
	// retract the anchor: dependent Par snaps back, the precondition Par stays
	r3, n := ov_retract_anchor(&ov, a2, 0)
	expect(&t, n == 1, "(f) one anchored Par snapped back: %d", n)
	// compare with a fresh tree that only has the precondition relax
	ov_reset(&ov, &sp)
	fr := ov_build(&ov, 0, 10, .Right_Deep, &rng)
	fr2, e3 := ov_relax_pair(&ov, fr, 7, Relax_Witness{guard_mask = bit(26), grounding = .Precondition})
	expect(&t, e3 == .None, "(g0) fresh relax: %v", e3)
	_ = r3
	_ = fr2
	_ = base_sig
	// (g) structural exactness on a fresh overlay (ids were reset): replay and compare signatures
	ov_reset(&ov, &sp)
	rt := ov_build(&ov, 0, 10, .Balanced, &rng)
	b1, _ := ov_relax_pair(&ov, rt, 4, Relax_Witness{guard_mask = g, grounding = .Anchored, anchor_node_id = 0})
	b2, _ := ov_relax_pair(&ov, b1, 7, Relax_Witness{guard_mask = bit(26), grounding = .Precondition})
	b3, nb := ov_retract_anchor(&ov, b2, 0)
	sig_after := ov_signature(&ov, b3, FNV_OFFSET)
	ov_reset(&ov, &sp)
	rf := ov_build(&ov, 0, 10, .Left_Deep, &rng)
	rf2, _ := ov_relax_pair(&ov, rf, 7, Relax_Witness{guard_mask = bit(26), grounding = .Precondition})
	sig_want := ov_signature(&ov, rf2, FNV_OFFSET)
	expect(&t, nb == 1 && sig_after == sig_want, "(g) pomset after retraction == fresh pomset without the anchored relax (n=%d)", nb)
	expect(&t, ov.sibling_recomputed == 0, "(g) sibling_recomputed == 0: %d", ov.sibling_recomputed)

	// (h) real documents: anchor on event 0, relax every REG pair, retract, pomset must equal the base
	docp := new(Doc)
	defer free(docp)
	unsound := 0
	docs := 0
	for s in 0 ..< 300 {
		gen_doc(docp, u64(40000 + s), .A)
		spine_from_doc(&sp, docp)
		if sp.n < 6 {continue}
		ov_reset(&ov, &sp)
		rb := ov_build(&ov, 0, sp.n, .Balanced, &rng)
		base := ov_r2_key(&ov, rb)
		bsig := ov_signature(&ov, rb, FNV_OFFSET)
		r := rb
		for i := 2; i + 1 < sp.n; i += 1 {
			if docp.ev[i].op == .Mention && docp.ev[i + 1].op == .Mention && docp.ev[i].slot != docp.ev[i + 1].slot {
				nr, ee := ov_relax_pair(&ov, r, i, Relax_Witness{collapsed_mask = REG_BIT, grounding = .Anchored, anchor_node_id = 0})
				if ee == .None {r = nr;i += 1}
			}
		}
		r, _ = ov_retract_anchor(&ov, r, 0)
		k2 := ov_r2_key(&ov, r)
		if k2 != base || ov_signature(&ov, r, FNV_OFFSET) != bsig {unsound += 1}
		docs += 1
	}
	expect(&t, unsound == 0, "(h) %d/%d real documents differ from the base pomset after retraction", unsound, docs)
	expect(&t, ov.sibling_recomputed == 0, "(h) sibling_recomputed == 0: %d", ov.sibling_recomputed)
	return t
}

// ---- T4 AVL-rotation invariance -----------------------------------------------------------
trap_t4 :: proc() -> Trap {
	t := Trap{id = "T4", title = "AVL-rotation invariance of FNF R2 keys across rope shapes"}
	sp: Spine
	ov: Overlay
	ov_init(&ov, &sp)
	defer ov_destroy(&ov)
	rng := rng_make(0x7104)
	docp := new(Doc)
	defer free(docp)
	shapes := [?]Shape{.Balanced, .Left_Deep, .Right_Deep, .Random, .Incremental_Join}
	diffs := 0
	layer_diffs := 0
	docs := 0
	tot_edges := 0
	for s in 0 ..< 400 {
		gen_doc(docp, u64(40000 + s), Regime(s % 3))
		spine_from_doc(&sp, docp)
		if sp.n < 4 {continue}
		docs += 1
		var_keys: [len(shapes)]R2_Key
		var_sigs: [len(shapes)]u64
		for sh, si in shapes {
			ov_reset(&ov, &sp)
			r := ov_build(&ov, 0, sp.n, sh, &rng)
			if sh == .Random {
				// extra random restructure: re-join in a different order via split/join
				k := i32(1 + rng_below(&rng, sp.n - 1))
				a, b, e := ov_split(&ov, r, k)
				if !e {r = ov_join(&ov, a, b)}
			}
			for i := 0; i + 1 < sp.n; i += 1 {
				if docp.ev[i].op == .Mention && docp.ev[i + 1].op == .Mention && docp.ev[i].slot != docp.ev[i + 1].slot {
					nr, ee := ov_relax_pair(&ov, r, i, Relax_Witness{collapsed_mask = REG_BIT, grounding = .Tautology})
					if ee == .None {r = nr;i += 1}
				}
			}
			var_keys[si] = ov_r2_key(&ov, r)
			var_sigs[si] = ov_signature(&ov, r, FNV_OFFSET)
		}
		for si in 1 ..< len(shapes) {
			if var_keys[si] != var_keys[0] || var_sigs[si] != var_sigs[0] {diffs += 1}
		}
		tot_edges += var_keys[0].edges
		// cross-check the unrelaxed layering against the real kitsune Foata normalizer
		ov_reset(&ov, &sp)
		r0 := ov_build(&ov, 0, sp.n, .Balanced, &rng)
		lay: [MAX_EV]i32
		ov_layers(&ov, r0, lay[:sp.n])
		fn := kt.fnf_init()
		evs: [MAX_EV]kt.Trace_Event
		spine_trace_events(&sp, evs[:])
		for i in 0 ..< sp.n {
			li := kt.fnf_push(&fn, evs[i])
			if i32(li) != lay[i] {layer_diffs += 1}
		}
		kt.fnf_destroy(&fn)
	}
	expect(&t, docs >= 350, "documents exercised: %d", docs)
	expect(&t, diffs == 0, "R2 key / pomset signature diffs across %d shapes: %d", len(shapes), diffs)
	expect(&t, layer_diffs == 0, "layer diffs against kitsune FNF: %d", layer_diffs)
	expect(&t, tot_edges > 0, "non-trivial edge population: %d", tot_edges)
	return t
}

// ---- T5 Stratified discharge & suffix observer rollback -----------------------------------
Mini :: struct {
	op:   Op,
	slot: u8,
	cue:  u16,
}

@(private = "file")
mini_doc :: proc(d: ^Doc, specs: []Mini) {
	d^ = {}
	d.n = i32(len(specs))
	for s, i in specs {
		d.ev[i] = Ev{op = s.op, slot = s.slot, cue = s.cue, surf = s.slot}
		d.tr[i] = Truth{ent = i8(s.slot), ent2 = -1}
		if int(s.slot) + 1 > int(d.n_slot) {d.n_slot = i32(s.slot) + 1}
	}
}

Verify_Ctx :: struct {
	d:   ^Doc,
	keys: Keys,
}

@(private = "file")
verify_obs :: proc(user: rawptr, pos: int, appended_ev: int) -> bool {
	c := cast(^Verify_Ctx)user
	return oracle_commutes_adjacent(c.d, &c.keys, pos, appended_ev + 1)
}

@(private = "file")
collect_par :: proc(o: ^Overlay, id: Node_Id, out: ^[dynamic]int) {
	if id == NIL {return}
	n := o.nodes[id]
	switch n.kind {
	case .Leaf:
	case .Par:
		append(out, int(n.lo))
	case .Seq:
		collect_par(o, n.l, out)
		collect_par(o, n.r, out)
	}
}

trap_t5 :: proc() -> Trap {
	t := Trap{id = "T5", title = "Stratified discharge and suffix observer rollback (sibling_recomputed == 0)"}
	sp: Spine
	ov: Overlay
	ov_init(&ov, &sp)
	defer ov_destroy(&ov)
	d := new(Doc)
	defer free(d)
	ctx := Verify_Ctx{d = d}

	// (a) parent P_pi = relaxed REG pair; a later mention overwrites REG: concretely re-verified, discharged
	mini_doc(d, []Mini{{.Mention, 0, 201}, {.Mention, 1, 202}, {.Mention, 2, 203}, {.Pron, 0, 0}})
	observable_keys(d, &ctx.keys)
	spine_from_doc(&sp, d)
	ov_reset(&ov, &sp)
	root := ov_build(&ov, 0, 2, .Balanced, nil)
	e: Overlay_Err
	dis, rolled: int
	root, e = ov_relax_pair(&ov, root, 0, Relax_Witness{collapsed_mask = REG_BIT, grounding = .Tautology})
	expect(&t, e == .None, "(a0) abstract P_pi relax: %v", e)
	root, dis, rolled, _ = ov_append_event(&ov, root, 2, verify_obs, &ctx)
	expect(&t, dis == 1 && rolled == 0, "(a) overwriting mention discharges P_pi: discharged=%d rolled=%d", dis, rolled)
	root, dis, rolled, _ = ov_append_event(&ov, root, 3, verify_obs, &ctx)
	expect(&t, dis == 0 && rolled == 0, "(a2) later PRON observer needs no rollback after discharge: d=%d r=%d", dis, rolled)
	ppos := make([dynamic]int, 0, 4, context.temp_allocator)
	collect_par(&ov, root, &ppos)
	expect(&t, len(ppos) == 1, "(a3) discharged Par survives: %d", len(ppos))
	// exact oracle agrees the swap is harmless on the full document
	okeys: Keys
	oracle_keys(d, &okeys)
	expect(&t, oracle_commutes_adjacent(d, &okeys, 0), "(a4) exact oracle: pair commutes on the full document")

	// (b) conflicting observer appended after an UNDISCHARGED parent: rollback
	mini_doc(d, []Mini{{.Mention, 0, 201}, {.Mention, 1, 202}, {.Pron, 0, 0}})
	observable_keys(d, &ctx.keys)
	spine_from_doc(&sp, d)
	ov_reset(&ov, &sp)
	root = ov_build(&ov, 0, 2, .Balanced, nil)
	root, e = ov_relax_pair(&ov, root, 0, Relax_Witness{collapsed_mask = REG_BIT, grounding = .Tautology})
	expect(&t, e == .None, "(b0) abstract relax: %v", e)
	root, dis, rolled, _ = ov_append_event(&ov, root, 2, verify_obs, &ctx)
	expect(&t, dis == 0 && rolled == 1, "(b) PRON after undischarged P_pi rolls back: d=%d r=%d", dis, rolled)
	ppos = make([dynamic]int, 0, 4, context.temp_allocator)
	collect_par(&ov, root, &ppos)
	expect(&t, len(ppos) == 0, "(b2) no Par remains after rollback: %d", len(ppos))
	oracle_keys(d, &okeys)
	expect(&t, !oracle_commutes_adjacent(d, &okeys, 0), "(b3) exact oracle: that swap would have been unsound")

	// (c) unsound-discharge attempt without a concrete pass is refused
	_, e = ov_discharge(&ov, root, 0, false)
	expect(&t, e == .Unsupported_Discharge, "(c) discharge without concrete verification refused: %v", e)

	// (d) property test on real documents
	rng := rng_make(0x7105)
	unsound := 0
	n_dis, n_rb, n_par, docs := 0, 0, 0, 0
	for s in 0 ..< 600 {
		gen_doc(d, u64(40000 + s), Regime(s % 3))
		spine_from_doc(&sp, d)
		observable_keys(d, &ctx.keys)
		ov_reset(&ov, &sp)
		r := NIL
		for i in 0 ..< sp.n {
			nr, dd, rb, _ := ov_append_event(&ov, r, i, verify_obs, &ctx)
			r = nr
			n_dis += dd
			n_rb += rb
			if i >= 1 && d.ev[i - 1].op == .Mention && d.ev[i].op == .Mention && d.ev[i - 1].slot != d.ev[i].slot {
				x, ee := ov_relax_pair(&ov, r, i - 1, Relax_Witness{collapsed_mask = REG_BIT, grounding = .Tautology})
				if ee == .None {r = x}
			}
		}
		pp := make([dynamic]int, 0, 8, context.temp_allocator)
		collect_par(&ov, r, &pp)
		oracle_keys(d, &okeys)
		for p in pp {
			n_par += 1
			if !oracle_commutes_adjacent(d, &okeys, p) {unsound += 1}
		}
		docs += 1
		free_all(context.temp_allocator)
		_ = rng
	}
	expect(&t, unsound == 0, "(d) unsound surviving Par vs exact oracle: %d of %d (docs=%d)", unsound, n_par, docs)
	expect(&t, n_dis > 0 && n_rb > 0 && n_par > 0, "(d) machinery exercised: discharged=%d rolled=%d surviving=%d", n_dis, n_rb, n_par)
	expect(&t, ov.sibling_recomputed == 0, "(d) sibling_recomputed == 0: %d (path_rebuilt=%d)", ov.sibling_recomputed, ov.path_rebuilt)
	return t
}
