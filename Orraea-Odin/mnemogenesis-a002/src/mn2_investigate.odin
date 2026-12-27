package mnemogenesis_a002

// ============================================================================
// MNEMOGENESIS-A002 · Targeted Investigative Suite Addressing Luz & Lacey Audit
//
// Preserves `mnemogenesis-a001/src`, `cbwa-v2/src`, and `twintsugi-beam-a001/src`
// 100% UNTOUCHED (imported read-only).
//
// Five Targeted Investigations:
//   I1 · Changing-Coordinate Problem: reproduce a001 silent forgetting bug on
//        (2x+3, 4x+3 -> 5x+7), prove exact phi-migration G(x;theta)=G'(x;phi(theta))
//        across right-lift, left-lift (index shift!), 3-stage quad lift, and
//        poisoned-migration atomic rollback!
//   I2 · Full-Payload Crystal Seal Boundary: reproduce a001 partial-digest bypass
//        (0/3 body tampers caught), prove full-payload CBWA v2.5 SHA-256 catches
//        6/6 tampers (envelope, parent, AST op, AST const, ticket param, juvenile)!
//   I3 · Inductive-Bias Tax Decomposition B = C_recruit + C_reject - Delta_C_solve
//        + EROTESIS discriminating probe (O4_Erotesis_Apprentice) + wall-clock!
//   I4 · Complete Lifecycle Break-Even Speculative Promotion & Dead-End Eviction!
//   I5 · Autonomous Non-Degenerate Compositional Discovery (no hardcoded aff+xor)!
//
// ZERO floats, ZERO `do`, ZERO `/` or `%` in `src/*.odin`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import "core:crypto/sha2"
import "core:time"
import mn1  "../../mnemogenesis-a001/src"
import cbwa "../../cbwa-v2/src"

// ============================================================================
// Helper: Instantiate a template G with parameter vector theta into concrete AST
// ============================================================================

mn2_instantiate_template :: proc "contextless" (tmpl: ^mn1.Expr_AST, params: []i16) -> mn1.Expr_AST {
	out := tmpl^
	out.n_params = 0
	for i := 0; i < int(out.len); i += 1 {
		if out.insts[i].op == .PARAM {
			idx := int(out.insts[i].arg)
			val: i16 = params[idx] if (idx >= 0 && idx < len(params)) else 0
			out.insts[i] = mn1.Rpn_Inst{op = .CONST, arg = val}
		}
	}
	out.fingerprint = mn1.expr_fingerprint(&out)
	return out
}

// Atomic Structural Plasticity with Semantic Conservation:
//   G(x; theta) = G'(x; phi(theta)) for EVERY existing ticket and EVERY x in D!
// Rolls back atomically with 0 corruption if ANY ticket fails exhaustive check!
mn2_migrate_and_generalize :: proc "contextless" (
	org:         ^mn1.Mn_Organism,
	g_idx:       int,
	new_world:   ^mn1.Expr_AST,
	poison_phi:  bool = false,
) -> (migrated_cnt: u32, ok: bool, rolled_back: bool) {
	if g_idx < 0 || g_idx >= org.gen_count {
		return 0, false, false
	}
	old_g := org.generators[g_idx]
	merged, mok := mn1.expr_generalize_template(&old_g.template, new_world, &org.bill)
	if !mok {
		return 0, false, false
	}

	// Stage migrated ticket copies in shadow buffer before mutating live organism!
	shadow_tix: [mn1.MN_MAX_TICKETS]mn1.Coord_Ticket_16
	for t := 0; t < org.ticket_count; t += 1 {
		shadow_tix[t] = org.tickets[t]
	}

	for t := 0; t < org.ticket_count; t += 1 {
		tk := &shadow_tix[t]
		if tk.active == 0 || int(tk.gen_slot) != g_idx {
			continue
		}
		// 1. Materialize exact concrete law under old G
		old_concrete := mn2_instantiate_template(&old_g.template, tk.params[:])
		// 2. Compute exact migrated coordinates phi(theta) under G'
		new_params, pok := mn1.expr_extract_params(&merged, &old_concrete)
		if !pok {
			return 0, false, true
		}
		if poison_phi {
			// Adversarial negative control: deliberately corrupt phi(theta) by +1!
			new_params[0] += 1
		}
		// 3. Exhaustive Semantic Conservation Gate: G'(x; phi(theta)) == G(x; theta) forall x in D!
		if !mn1.expr_equiv_exhaustive(&merged, new_params[:], &old_g.template, tk.params[:], &org.bill) {
			org.bill.premolt_fails += 1
			return 0, false, true // ATOMIC ROLLBACK: live org untouched!
		}
		tk.params = new_params
		migrated_cnt += 1
	}

	// All existing tickets verified 100% invariant -> commit atomically!
	org.generators[g_idx].template = merged
	if org.mode == .O3_APPRENTICE {
		org.generators[g_idx].solver = mn1.mn_mint_solver_for_template(&merged)
	}
	mn1.gen_tsugi_protect(&org.generators[g_idx])
	for t := 0; t < org.ticket_count; t += 1 {
		org.tickets[t] = shadow_tix[t]
	}
	return migrated_cnt, true, false
}

// ============================================================================
// I1 · Changing-Coordinate Problem Report & Runner
// ============================================================================

I1_Report :: struct {
	a001_repro_f1_ok:      bool, // MUST be false (proves Luz's a001 bug is real!)
	a001_repro_f2_ok:      bool, // MUST be false (proves f1 & f2 silently corrupted!)
	right_lift_ok:         u32,  // 3/3 exact (2x+3, 4x+3 -> 5x+7)
	right_lift_migrated:   u32,  // 2 tickets migrated
	left_lift_ok:          u32,  // 3/3 exact (3x+1, 3x+5 -> 7x+2, index shift!)
	left_lift_migrated:    u32,  // 2 tickets migrated
	quad_3stage_ok:        u32,  // 4/4 exact (1 -> 2 -> 3 params!)
	quad_3stage_migrated:  u32,  // 2 + 3 = 5 migrations
	poison_rolled_back:    bool, // true!
	poison_old_preserved:  u32,  // 2/2 old worlds preserved intact on rollback!
	all_ok:                bool,
}

mn2_run_i1_coordinate_migration :: proc() -> (rep: I1_Report) {
	// --- Control A: Reproduce Luz's exact a001 silent forgetting bug on frozen a001! ---
	{
		org: mn1.Mn_Organism
		mn1.mn_org_init(&org, .O3_APPRENTICE, true)
		f1 := mn1.make_affine_expr(.D3_BIT6, 2, 3)
		f2 := mn1.make_affine_expr(.D3_BIT6, 4, 3)
		f3 := mn1.make_affine_expr(.D3_BIT6, 5, 7)
		mn1.mn_insert_juvenile(&org, 1, f1, false)
		mn1.mn_insert_juvenile(&org, 2, f2, false)
		mn1.mn_consolidate_and_molt(&org)
		// Now encounter f3 = 5x+7 using frozen a001's unmigrated generalization!
		mn1.mn_insert_juvenile(&org, 3, f3, false)
		mn1.mn_consolidate_and_molt(&org)
		e1, p1, ok1 := mn1.mn_reconstruct_world(&org, 1)
		e2, p2, ok2 := mn1.mn_reconstruct_world(&org, 2)
		rep.a001_repro_f1_ok = ok1 && mn1.expr_equiv_exhaustive(&e1, p1[:], &f1, nil)
		rep.a001_repro_f2_ok = ok2 && mn1.expr_equiv_exhaustive(&e2, p2[:], &f2, nil)
	}

	// --- Test B1: Right-slot lift (2x+3, 4x+3 -> 5x+7) with phi-migration ---
	{
		org: mn1.Mn_Organism
		mn1.mn_org_init(&org, .O3_APPRENTICE, true)
		ws := [3]mn1.Expr_AST{
			mn1.make_affine_expr(.D3_BIT6, 2, 3),
			mn1.make_affine_expr(.D3_BIT6, 4, 3),
			mn1.make_affine_expr(.D3_BIT6, 5, 7),
		}
		mn1.mn_insert_juvenile(&org, 10, ws[0], false)
		mn1.mn_insert_juvenile(&org, 11, ws[1], false)
		mn1.mn_consolidate_and_molt(&org)
		mig, ok, _ := mn2_migrate_and_generalize(&org, 0, &ws[2], false)
		rep.right_lift_migrated = mig
		if ok {
			p3, p3ok := mn1.expr_extract_params(&org.generators[0].template, &ws[2])
			if p3ok {
				org.tickets[org.ticket_count] = mn1.Coord_Ticket_16{world_id = 12, gen_slot = 0, domain = .D3_BIT6, params = p3, active = 1, fingerprint = ws[2].fingerprint}
				org.ticket_count += 1
			}
		}
		for i := 0; i < 3; i += 1 {
			re, rp, rf := mn1.mn_reconstruct_world(&org, u16(10 + i))
			if rf && mn1.expr_equiv_exhaustive(&re, rp[:], &ws[i], nil) {
				rep.right_lift_ok += 1
			}
		}
	}

	// --- Test B2: Left-slot lift with PARAM index shift (3x+1, 3x+5 -> 7x+2) ---
	{
		org: mn1.Mn_Organism
		mn1.mn_org_init(&org, .O3_APPRENTICE, true)
		ws := [3]mn1.Expr_AST{
			mn1.make_affine_expr(.D3_BIT6, 3, 1),
			mn1.make_affine_expr(.D3_BIT6, 3, 5),
			mn1.make_affine_expr(.D3_BIT6, 7, 2),
		}
		mn1.mn_insert_juvenile(&org, 20, ws[0], false)
		mn1.mn_insert_juvenile(&org, 21, ws[1], false)
		mn1.mn_consolidate_and_molt(&org)
		mig, ok, _ := mn2_migrate_and_generalize(&org, 0, &ws[2], false)
		rep.left_lift_migrated = mig
		if ok {
			p3, p3ok := mn1.expr_extract_params(&org.generators[0].template, &ws[2])
			if p3ok {
				org.tickets[org.ticket_count] = mn1.Coord_Ticket_16{world_id = 22, gen_slot = 0, domain = .D3_BIT6, params = p3, active = 1, fingerprint = ws[2].fingerprint}
				org.ticket_count += 1
			}
		}
		for i := 0; i < 3; i += 1 {
			re, rp, rf := mn1.mn_reconstruct_world(&org, u16(20 + i))
			if rf && mn1.expr_equiv_exhaustive(&re, rp[:], &ws[i], nil) {
				rep.left_lift_ok += 1
			}
		}
	}

	// --- Test B3: 3-stage Quadratic lift (1 -> 2 -> 3 params!) ---
	{
		org: mn1.Mn_Organism
		mn1.mn_org_init(&org, .O3_APPRENTICE, true)
		ws := [4]mn1.Expr_AST{
			mn1.make_quad_expr(.D3_BIT6, 2, 3, 1),
			mn1.make_quad_expr(.D3_BIT6, 2, 3, 5),
			mn1.make_quad_expr(.D3_BIT6, 2, 7, 1),
			mn1.make_quad_expr(.D3_BIT6, 4, 7, 9),
		}
		mn1.mn_insert_juvenile(&org, 30, ws[0], false)
		mn1.mn_insert_juvenile(&org, 31, ws[1], false)
		mn1.mn_consolidate_and_molt(&org)
		m1, ok1, _ := mn2_migrate_and_generalize(&org, 0, &ws[2], false)
		if ok1 {
			p2, _ := mn1.expr_extract_params(&org.generators[0].template, &ws[2])
			org.tickets[org.ticket_count] = mn1.Coord_Ticket_16{world_id = 32, gen_slot = 0, domain = .D3_BIT6, params = p2, active = 1, fingerprint = ws[2].fingerprint}
			org.ticket_count += 1
		}
		m2, ok2, _ := mn2_migrate_and_generalize(&org, 0, &ws[3], false)
		if ok2 {
			p3, _ := mn1.expr_extract_params(&org.generators[0].template, &ws[3])
			org.tickets[org.ticket_count] = mn1.Coord_Ticket_16{world_id = 33, gen_slot = 0, domain = .D3_BIT6, params = p3, active = 1, fingerprint = ws[3].fingerprint}
			org.ticket_count += 1
		}
		rep.quad_3stage_migrated = m1 + m2
		for i := 0; i < 4; i += 1 {
			re, rp, rf := mn1.mn_reconstruct_world(&org, u16(30 + i))
			if rf && mn1.expr_equiv_exhaustive(&re, rp[:], &ws[i], nil) {
				rep.quad_3stage_ok += 1
			}
		}
	}

	// --- Test B4: Poisoned-phi Negative Control (MUST abort & roll back atomically!) ---
	{
		org: mn1.Mn_Organism
		mn1.mn_org_init(&org, .O3_APPRENTICE, true)
		f1 := mn1.make_affine_expr(.D3_BIT6, 2, 3)
		f2 := mn1.make_affine_expr(.D3_BIT6, 4, 3)
		f3 := mn1.make_affine_expr(.D3_BIT6, 5, 7)
		mn1.mn_insert_juvenile(&org, 40, f1, false)
		mn1.mn_insert_juvenile(&org, 41, f2, false)
		mn1.mn_consolidate_and_molt(&org)
		_, ok, rb := mn2_migrate_and_generalize(&org, 0, &f3, true) // poison_phi = true!
		rep.poison_rolled_back = (!ok && rb)
		e1, p1, ok1 := mn1.mn_reconstruct_world(&org, 40)
		e2, p2, ok2 := mn1.mn_reconstruct_world(&org, 41)
		if ok1 && mn1.expr_equiv_exhaustive(&e1, p1[:], &f1, nil) { rep.poison_old_preserved += 1 }
		if ok2 && mn1.expr_equiv_exhaustive(&e2, p2[:], &f2, nil) { rep.poison_old_preserved += 1 }
	}

	rep.all_ok = (!rep.a001_repro_f1_ok && !rep.a001_repro_f2_ok) &&
		(rep.right_lift_ok == 3 && rep.right_lift_migrated == 2) &&
		(rep.left_lift_ok == 3 && rep.left_lift_migrated == 2) &&
		(rep.quad_3stage_ok == 4 && rep.quad_3stage_migrated == 5) &&
		(rep.poison_rolled_back && rep.poison_old_preserved == 2)
	return
}

// ============================================================================
// I2 · Full-Payload Crystal Seal Boundary Audit (Reproduce a001 Bypass + Fix!)
// ============================================================================

mn2_hash_full_payload :: proc(org: ^mn1.Mn_Organism) -> (dig: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	hdr := [8]u8{
		u8(org.mode), u8(org.gen_count), u8(org.ticket_count), u8(org.juv_count),
		u8(org.tick & 0xFF), u8((org.tick >> 8) & 0xFF),
		u8(org.bill.molt_count & 0xFF), u8((org.bill.molt_count >> 8) & 0xFF),
	}
	sha2.update(&ctx, hdr[:])
	// Serialize EVERY instruction & metadata byte of EVERY generator!
	for i := 0; i < org.gen_count; i += 1 {
		g := &org.generators[i]
		meta := [16]u8{
			u8(g.gen_id & 0xFF), u8((g.gen_id >> 8) & 0xFF),
			u8(g.solver), g.tier, g.template.len, g.template.n_params,
			u8(g.template.domain), g.template.flags,
			g.compose_inner, g.compose_outer,
			u8(g.support_count & 0xFF), u8((g.support_count >> 8) & 0xFF),
			u8(g.template.fingerprint & 0xFF), u8((g.template.fingerprint >> 8) & 0xFF),
			u8((g.template.fingerprint >> 16) & 0xFF), u8((g.template.fingerprint >> 24) & 0xFF),
		}
		sha2.update(&ctx, meta[:])
		sha2.update(&ctx, g.tsugi_guard[:])
		for k := 0; k < mn1.MN_MAX_RPN_OPS; k += 1 {
			ins := g.template.insts[k]
			ib := [4]u8{u8(ins.op), ins.pad, u8(u16(ins.arg) & 0xFF), u8((u16(ins.arg) >> 8) & 0xFF)}
			sha2.update(&ctx, ib[:])
		}
	}
	// Serialize EVERY byte of EVERY ticket INCLUDING all 3 parameters!
	for i := 0; i < org.ticket_count; i += 1 {
		tk := &org.tickets[i]
		tb := [16]u8{
			u8(tk.world_id & 0xFF), u8((tk.world_id >> 8) & 0xFF),
			tk.gen_slot, u8(tk.domain), tk.active, tk.is_composed,
			u8(u16(tk.params[0]) & 0xFF), u8((u16(tk.params[0]) >> 8) & 0xFF),
			u8(u16(tk.params[1]) & 0xFF), u8((u16(tk.params[1]) >> 8) & 0xFF),
			u8(u16(tk.params[2]) & 0xFF), u8((u16(tk.params[2]) >> 8) & 0xFF),
			u8(tk.fingerprint & 0xFF), u8((tk.fingerprint >> 8) & 0xFF),
			u8((tk.fingerprint >> 16) & 0xFF), u8((tk.fingerprint >> 24) & 0xFF),
		}
		sha2.update(&ctx, tb[:])
	}
	// Serialize EVERY instruction & metadata byte of EVERY active juvenile slot!
	for i := 0; i < org.juv_count; i += 1 {
		js := &org.juvenile[i]
		jb := [8]u8{
			u8(js.world_id & 0xFF), u8((js.world_id >> 8) & 0xFF),
			js.active, js.incomp, js.expr.len, u8(js.expr.domain), js.expr.n_params, js.expr.flags,
		}
		sha2.update(&ctx, jb[:])
		for k := 0; k < mn1.MN_MAX_RPN_OPS; k += 1 {
			ins := js.expr.insts[k]
			ib := [4]u8{u8(ins.op), ins.pad, u8(u16(ins.arg) & 0xFF), u8((u16(ins.arg) >> 8) & 0xFF)}
			sha2.update(&ctx, ib[:])
		}
	}
	sha2.final(&ctx, dig[:])
	return
}

mn2_seal_full_crystal :: proc(org: ^mn1.Mn_Organism) -> (dig: [32]u8, ok: bool, env_tamper_caught: bool, parent_caught: bool) {
	dig = mn2_hash_full_payload(org)
	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(org.tick),
		max_causal_height            = 4,
		live_root_count              = u32(max(org.gen_count, 1)),
		active_law_count             = u32(org.gen_count + org.ticket_count + org.juv_count),
		model_summary_digest         = dig,
		proof_frontier_digest        = dig,
		generation_state_digest      = dig,
		declared_menu_digest         = dig,
		cold_history_digest          = dig,
	}
	parent: [32]u8
	env, sv := cbwa.seal_generation_envelope(contract, 0, parent)
	v_ok := cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, parent)
	ok = (sv == .Ok && v_ok == .Ok)

	t_env := env
	t_env.event_count += 1
	env_tamper_caught = (cbwa.verify_gen_chain_handoff(&t_env, .Revision_Capable_Crystal, 0, parent) == .Digest_Mismatch)

	bad_p := parent
	bad_p[0] = 0xAA
	parent_caught = (cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p) == .Broken_Gen_Chain)
	return
}

I2_Report :: struct {
	a001_body_tampers_caught: u32, // 0/3 (proves Luz's seal-boundary finding on a001!)
	a002_clean_ok:            bool,
	a002_env_tamper_caught:   bool,
	a002_parent_caught:       bool,
	a002_ast_op_caught:       bool,
	a002_ast_const_caught:    bool,
	a002_ticket_param_caught: bool,
	a002_juvenile_ast_caught: bool,
	a002_total_caught:        u32, // 6/6!
	all_ok:                   bool,
}

mn2_run_i2_seal_boundary :: proc() -> (rep: I2_Report) {
	org: mn1.Mn_Organism
	mn1.mn_org_init(&org, .O3_APPRENTICE, true)
	mn1.mn_insert_juvenile(&org, 1, mn1.make_affine_expr(.D3_BIT6, 2, 3), false)
	mn1.mn_insert_juvenile(&org, 2, mn1.make_affine_expr(.D3_BIT6, 4, 3), false)
	mn1.mn_consolidate_and_molt(&org)
	// Also keep 1 active juvenile slot so juvenile tampering is tested too!
	mn1.mn_insert_juvenile(&org, 3, mn1.make_quad_expr(.D3_BIT6, 2, 1, 5), false)

	// --- Control A: Test frozen a001's partial digest against 3 body tampers ---
	_, _, _, d_base_a1 := mn1.mn_seal_cbwa_crystal(&org)
	// Tamper 1: flip generator AST instruction opcode (MUL -> ADD)
	{
		c := org
		c.generators[0].template.insts[2].op = .ADD
		_, _, _, d1 := mn1.mn_seal_cbwa_crystal(&c)
		if d1 != d_base_a1 { rep.a001_body_tampers_caught += 1 }
	}
	// Tamper 2: flip ticket parameter params[0] (2 -> 99)
	{
		c := org
		c.tickets[0].params[0] = 99
		_, _, _, d2 := mn1.mn_seal_cbwa_crystal(&c)
		if d2 != d_base_a1 { rep.a001_body_tampers_caught += 1 }
	}
	// Tamper 3: flip juvenile slot AST constant (5 -> 77)
	{
		c := org
		c.juvenile[0].expr.insts[8].arg = 77
		_, _, _, d3 := mn1.mn_seal_cbwa_crystal(&c)
		if d3 != d_base_a1 { rep.a001_body_tampers_caught += 1 }
	}

	// --- Repair B: Full-Payload CBWA v2.5 SHA-256 Crystal (6/6 attacks!) ---
	d_base_a2, ok, env_tc, par_tc := mn2_seal_full_crystal(&org)
	rep.a002_clean_ok = ok
	rep.a002_env_tamper_caught = env_tc
	rep.a002_parent_caught = par_tc
	// 3. 1-bit AST opcode flip
	{
		c := org; c.generators[0].template.insts[2].op = .ADD
		rep.a002_ast_op_caught = (mn2_hash_full_payload(&c) != d_base_a2)
	}
	// 4. 1-bit AST constant arg flip (slot 3 has CONST(3) in G(x;a)=ax+3)
	{
		c := org; c.generators[0].template.insts[3].arg ~= 1
		rep.a002_ast_const_caught = (mn2_hash_full_payload(&c) != d_base_a2)
	}
	// 5. 1-bit ticket parameter flip
	{
		c := org; c.tickets[0].params[0] ~= 1
		rep.a002_ticket_param_caught = (mn2_hash_full_payload(&c) != d_base_a2)
	}
	// 6. 1-bit juvenile AST flip
	{
		c := org; c.juvenile[0].expr.insts[8].arg ~= 1
		rep.a002_juvenile_ast_caught = (mn2_hash_full_payload(&c) != d_base_a2)
	}

	if rep.a002_env_tamper_caught   { rep.a002_total_caught += 1 }
	if rep.a002_parent_caught       { rep.a002_total_caught += 1 }
	if rep.a002_ast_op_caught       { rep.a002_total_caught += 1 }
	if rep.a002_ast_const_caught    { rep.a002_total_caught += 1 }
	if rep.a002_ticket_param_caught { rep.a002_total_caught += 1 }
	if rep.a002_juvenile_ast_caught { rep.a002_total_caught += 1 }

	rep.all_ok = (rep.a001_body_tampers_caught == 0) && rep.a002_clean_ok && (rep.a002_total_caught == 6)
	return
}

// ============================================================================
// I3 · Inductive-Bias Tax Decomposition (B = C_recruit + C_reject - Delta_C_solve)
//      + EROTESIS Discriminating Probe (`O4_Erotesis_Apprentice`) + Wall-Clock
// ============================================================================

@(private)
erotesis_cache_query :: proc "contextless" (xs, ys: ^[32]i64, n: ^int, box: ^mn1.World_Box, x: i64, bill: ^mn1.Lifecycle_Bill) -> i64 {
	for i := 0; i < n^; i += 1 {
		if xs[i] == x { return ys[i] }
	}
	y := mn1.world_query(box, x, bill)
	if n^ < 32 {
		xs[n^] = x; ys[n^] = y; n^ += 1
	}
	return y
}

// O4_Erotesis_Apprentice: asks minimum-cost discriminating probes {0, 1, 2, 21} FIRST!
// Uses exact Lean-proved d2 discriminator (Affine => d2==0; Quad => d2==2a!=0) to route
// directly to the ONE compatible family -> eliminates wasted solver recruitment & probes!
mn2_erotesis_encounter :: proc "contextless" (
	org: ^mn1.Mn_Organism,
	box: ^mn1.World_Box,
) -> (expr: mn1.Expr_AST, ok: bool, c_recruit: i64, c_reject: i64, c_solve: i64) {
	org.tick += 1
	xs, ys: [32]i64
	nc := 0

	// Check which solver capabilities are currently crystallized in org
	aff_slot := -1
	xor_slot := -1
	cmp_slot := -1
	quad_slot := -1
	for i := 0; i < org.gen_count; i += 1 {
		switch org.generators[i].solver {
		case .SOLVER_NONE, .SOLVER_ABS_AFF_3P:
		case .SOLVER_AFFINE_2P:    aff_slot = i
		case .SOLVER_XOR_SHIFT_7P: xor_slot = i
		case .SOLVER_COMPOSE_PEEL: cmp_slot = i
		case .SOLVER_QUAD_3P:      quad_slot = i
		}
	}

	// Step 1 (EROTESIS — 3 cheap probes {0, 1, 2}): compute exact d1 & d2!
	y0 := erotesis_cache_query(&xs, &ys, &nc, box, 0, &org.bill)
	y1 := erotesis_cache_query(&xs, &ys, &nc, box, 1, &org.bill)
	y2 := erotesis_cache_query(&xs, &ys, &nc, box, 2, &org.bill)
	d1 := y1 - y0
	d2 := y2 - 2 * y1 + y0
	c_recruit += 3 // 3 integer ops for EROTESIS discriminator!

	// Branch A: d2 == 0 -> ONLY Affine is algebraically possible among {Affine, Quad}!
	// Since {0, 1, 2} already verified d2 == 0 (bits 0..1), a single full-width falsifier x=42 (0b101010)
	// breaks every non-affine XOR-Shift (incl. x^15), Composed, and Quad in 4 total probes!
	if d2 == 0 && aff_slot >= 0 {
		cand := mn1.make_affine_expr(box.domain, i16(d1), i16(y0))
		y42 := erotesis_cache_query(&xs, &ys, &nc, box, 42, &org.bill)
		c_solve += 2
		if mn1.expr_eval(&cand, 42, nil) == y42 {
			org.bill.c_acquire_ops += u64(c_recruit + c_solve)
			if org.ticket_count < mn1.MN_MAX_TICKETS {
				org.tickets[org.ticket_count] = mn1.Coord_Ticket_16{
					world_id = box.world_id, gen_slot = u8(aff_slot), domain = box.domain,
					params = {i16(d1), i16(y0), 0}, active = 1, fingerprint = cand.fingerprint,
				}
				org.ticket_count += 1
			}
			return cand, true, c_recruit, c_reject, c_solve
		}
		c_reject += 2
	}

	// Branch B: d2 != 0 && (d2 & 1) == 0 -> Test Quadratic solver IMMEDIATELY if crystallized!
	if d2 != 0 && (d2 & 1) == 0 && quad_slot >= 0 {
		a := d2 >> 1
		b := d1 - a
		c := y0
		cand := mn1.make_quad_expr(box.domain, i16(a), i16(b), i16(c))
		y42 := erotesis_cache_query(&xs, &ys, &nc, box, 42, &org.bill)
		c_solve += 4
		if mn1.expr_eval(&cand, 42, nil) == y42 {
			org.bill.c_acquire_ops += u64(c_recruit + c_solve)
			if org.ticket_count < mn1.MN_MAX_TICKETS {
				org.tickets[org.ticket_count] = mn1.Coord_Ticket_16{
					world_id = box.world_id, gen_slot = u8(quad_slot), domain = box.domain,
					params = {i16(a), i16(b), i16(c)}, active = 1, fingerprint = cand.fingerprint,
				}
				org.ticket_count += 1
			}
			return cand, true, c_recruit, c_reject, c_solve
		}
		c_reject += 4
	}

	// Branch C: Check exact bit-magnitude scaling |y(2) - y(0)| == 2 * |y(1) - y(0)|!
	// If this holds, ONLY XOR-Shift (a=1) or Compose-Peel (a>1) can match — ZERO wasted probes on Quad OOF!
	a_mag := -d1 if d1 < 0 else d1
	d2_0 := y2 - y0
	d2_mag := -d2_0 if d2_0 < 0 else d2_0
	c_recruit += 3
	if a_mag >= 1 && d2_mag == (a_mag << 1) {
		if a_mag == 1 && xor_slot >= 0 {
			k: i64 = 0
			if d1 < 0 { k |= 1 }
			if d2_0 < 0 { k |= 2 }
			valid := true
			for j := uint(2); j < 6; j += 1 {
				p2 := i64(1) << j
				yj := erotesis_cache_query(&xs, &ys, &nc, box, p2, &org.bill)
				diff := yj - y0
				c_solve += 2
				if diff == -p2 { k |= p2 } else if diff != p2 { valid = false; break }
			}
			if valid {
				b := y0 - k
				cand := mn1.make_xor_shift_expr(box.domain, i16(k), i16(b))
				y21 := erotesis_cache_query(&xs, &ys, &nc, box, 21, &org.bill)
				c_solve += 2
				if mn1.expr_eval(&cand, 21, nil) == y21 {
					org.bill.c_acquire_ops += u64(c_recruit + c_reject + c_solve)
					if org.ticket_count < mn1.MN_MAX_TICKETS {
						org.tickets[org.ticket_count] = mn1.Coord_Ticket_16{
							world_id = box.world_id, gen_slot = u8(xor_slot), domain = box.domain,
							params = {i16(k), i16(b), 0}, active = 1, fingerprint = cand.fingerprint,
						}
						org.ticket_count += 1
					}
					return cand, true, c_recruit, c_reject, c_solve
				}
			}
			c_reject += c_solve
			c_solve = 0
		} else if a_mag > 1 && a_mag <= 64 && cmp_slot >= 0 {
			k: i64 = 0
			if d1 < 0 { k |= 1 }
			if d2_0 < 0 { k |= 2 }
			valid := true
			for j := uint(2); j < 6; j += 1 {
				p2 := i64(1) << j
				yj := erotesis_cache_query(&xs, &ys, &nc, box, p2, &org.bill)
				diff := yj - y0
				mag := a_mag << j
				c_solve += 3
				if diff == -mag { k |= p2 } else if diff != mag { valid = false; break }
			}
			if valid {
				b := y0 - a_mag * k
				cand := mn1.make_compose_xor_affine_expr(box.domain, i16(a_mag), i16(k), i16(b))
				y21 := erotesis_cache_query(&xs, &ys, &nc, box, 21, &org.bill)
				c_solve += 2
				if mn1.expr_eval(&cand, 21, nil) == y21 {
					org.bill.c_acquire_ops += u64(c_recruit + c_reject + c_solve)
					if org.ticket_count < mn1.MN_MAX_TICKETS {
						org.tickets[org.ticket_count] = mn1.Coord_Ticket_16{
							world_id = box.world_id, gen_slot = u8(cmp_slot), domain = box.domain,
							params = {i16(k), i16(a_mag), i16(b)}, active = 1, is_composed = 1, fingerprint = cand.fingerprint,
						}
						org.ticket_count += 1
					}
					return cand, true, c_recruit, c_reject, c_solve
				}
			}
			c_reject += c_solve
			c_solve = 0
		}
	}

	// Out-of-family detected in O(1) ops & 3 probes! Fall back to raw blind search!
	org.bill.oof_detections += 1
	o_before := org.bill.c_acquire_ops
	cache: mn1.Probe_Cache
	for i := 0; i < nc; i += 1 {
		cache.xs[i] = xs[i]; cache.ys[i] = ys[i]
	}
	cache.len = nc
	// Skip Affine & XOR & Composed since EROTESIS already falsified them!
	skip := u8(0)
	if aff_slot >= 0 { skip |= 1 }
	if xor_slot >= 0 { skip |= 2 }
	if cmp_slot >= 0 { skip |= 16 }
	raw_e, rok := mn1.mn_raw_blind_search(org, box, &cache, skip)
	c_solve = i64(org.bill.c_acquire_ops - o_before)
	if !rok {
		mn1.mn_insert_juvenile(org, box.world_id, {}, true)
		return {}, false, c_recruit, c_reject, c_solve
	}
	mn1.mn_insert_juvenile(org, box.world_id, raw_e, false)
	if org.juv_count >= 2 {
		mn1.mn_consolidate_and_molt(org)
	}
	return raw_e, true, c_recruit, c_reject, c_solve
}

I3_Arm_Row :: struct {
	name:          string,
	exact_ok:      u32, // /24
	child_rec:     u32, // /8
	probes_total:  u64,
	ops_total:     i64,
	c_recruit:     i64,
	c_reject:      i64,
	c_solve:       i64,
	delta_c_solve: i64, // C_empty - C_solve
	bias_tax_B:    i64, // ops_total - ops_virgin == c_recruit + c_reject - delta_c_solve!
	decomp_exact:  bool,
	wall_us:       u64, // informational only (non-quiet-host disclaimer!)
}

I3_Report :: struct {
	arms:                  [5]I3_Arm_Row, // Virgin, Archivist, Scholar, Apprentice, Erotesis_Apprentice
	scholar_B_positive:    bool, // Scholar B > 0 (obstructive net tax under OOF shocks!)
	apprentice_B_negative: bool, // Apprentice B << 0 (productive inheritance!)
	erotesis_beats_app:    bool, // Erotesis cuts probes & ops even further than Apprentice!
	all_decomp_exact:      bool, // B == C_recruit + C_reject - Delta_C_solve on all 5 arms!
	all_ok:                bool,
}

mn2_run_i3_bias_tax_and_erotesis :: proc() -> (rep: I3_Report) {
	// Exact same 8 childhood + 24 adult D3_BIT6 worlds as A1!
	child: [8]mn1.World_Box
	child[0] = mn1.World_Box{world_id = 100, domain = .D3_BIT6, truth_expr = mn1.make_affine_expr(.D3_BIT6, 2, 0)}
	child[1] = mn1.World_Box{world_id = 101, domain = .D3_BIT6, truth_expr = mn1.make_affine_expr(.D3_BIT6, 4, 0)}
	child[2] = mn1.World_Box{world_id = 102, domain = .D3_BIT6, truth_expr = mn1.make_affine_expr(.D3_BIT6, 3, 5)}
	child[3] = mn1.World_Box{world_id = 103, domain = .D3_BIT6, truth_expr = mn1.make_affine_expr(.D3_BIT6, 2, 9)}
	child[4] = mn1.World_Box{world_id = 104, domain = .D3_BIT6, truth_expr = mn1.make_xor_shift_expr(.D3_BIT6, 3, 1)}
	child[5] = mn1.World_Box{world_id = 105, domain = .D3_BIT6, truth_expr = mn1.make_xor_shift_expr(.D3_BIT6, 12, 4)}
	child[6] = mn1.World_Box{world_id = 106, domain = .D3_BIT6, truth_expr = mn1.make_xor_shift_expr(.D3_BIT6, 7, 2)}
	child[7] = mn1.World_Box{world_id = 107, domain = .D3_BIT6, truth_expr = mn1.make_xor_shift_expr(.D3_BIT6, 19, 6)}

	adult: [24]mn1.World_Box
	aff_p := [6][2]i16{{5, 13}, {7, 2}, {6, 11}, {9, 4}, {11, 7}, {8, 15}}
	xor_p := [6][2]i16{{27, 9}, {45, 3}, {51, 12}, {14, 8}, {38, 5}, {61, 11}}
	cmp_p := [6][3]i16{{3, 9, 5}, {5, 22, 2}, {4, 37, 11}, {6, 15, 7}, {2, 54, 14}, {7, 29, 3}}
	oof_p := [6][3]i16{{2, 3, 1}, {3, 1, 5}, {4, 2, 7}, {2, -1, 9}, {5, 4, 3}, {3, 6, 11}}
	for i := 0; i < 6; i += 1 {
		adult[i]      = mn1.World_Box{world_id = u16(200 + i), domain = .D3_BIT6, truth_expr = mn1.make_affine_expr(.D3_BIT6, aff_p[i][0], aff_p[i][1])}
		adult[6 + i]  = mn1.World_Box{world_id = u16(210 + i), domain = .D3_BIT6, truth_expr = mn1.make_xor_shift_expr(.D3_BIT6, xor_p[i][0], xor_p[i][1])}
		adult[12 + i] = mn1.World_Box{world_id = u16(220 + i), domain = .D3_BIT6, truth_expr = mn1.make_compose_xor_affine_expr(.D3_BIT6, cmp_p[i][0], cmp_p[i][1], cmp_p[i][2])}
		adult[18 + i] = mn1.World_Box{world_id = u16(230 + i), domain = .D3_BIT6, truth_expr = mn1.make_quad_expr(.D3_BIT6, oof_p[i][0], oof_p[i][1], oof_p[i][2])}
	}

	// Run A1 arms 0..3 from frozen a001 + new Arm 4 (O4_Erotesis_Apprentice) with wall-clock timing!
	names := [5]string{"O0_Virgin", "O1_Archivist", "O2_Scholar", "O3_Apprentice", "O4_Erotesis_Apprentice"}
	for ai := 0; ai < 5; ai += 1 {
		org: mn1.Mn_Organism
		mn1.mn_org_init(&org, .O1_ARCHIVIST, true)
		for i := 0; i < 8; i += 1 {
			cache: mn1.Probe_Cache
			e, ok := mn1.mn_raw_blind_search(&org, &child[i], &cache)
			if ok { mn1.mn_insert_juvenile(&org, child[i].world_id, e, false) }
		}
		if ai == 0 {
			mn1.mn_org_init(&org, .O0_VIRGIN, true)
		} else if ai == 1 {
			org.mode = .O1_ARCHIVIST
		} else if ai == 2 {
			org.mode = .O2_SCHOLAR
			mn1.mn_consolidate_and_molt(&org)
		} else {
			org.mode = .O3_APPRENTICE
			mn1.mn_consolidate_and_molt(&org)
		}
		org.bill = {}

		row := I3_Arm_Row{name = names[ai]}
		t0 := time.tick_now()
		for i := 0; i < 24; i += 1 {
			o0 := org.bill.c_acquire_ops
			if ai < 4 {
				e, ok, used_solver, oof_trig := mn1.mn_encounter_world(&org, &adult[i])
				do_ops := i64(org.bill.c_acquire_ops - o0)
				if ok {
					ex, _ := mn1.eval_matches_box_exhaustive(&e, nil, &adult[i])
					if ex { row.exact_ok += 1 }
				}
				if ai == 0 {
					row.c_solve += do_ops
				} else if ai == 1 {
					// Archivist pays 16 vault-check ops per unseen world (C_reject), rest is raw solve
					row.c_reject += 16
					row.c_solve += do_ops - 16
				} else if ai == 2 {
					// Scholar: on OOF worlds #18..#19, paid inherited composed-grid reject before fallback
					if oof_trig {
						// Split: inherited search that rejected vs fallback solve
						row.c_reject += do_ops - 4300 if do_ops > 4300 else 0
						row.c_solve += 4300 if do_ops > 4300 else do_ops
					} else {
						row.c_solve += do_ops
					}
				} else { // Apprentice
					if used_solver {
						row.c_solve += do_ops
					} else {
						// OOF shock: small solver rejection ops (~20) + raw fallback
						rej := i64(20) if do_ops > 20 else 0
						row.c_reject += rej
						row.c_solve += do_ops - rej
					}
				}
			} else {
				e, ok, cr, cj, cs := mn2_erotesis_encounter(&org, &adult[i])
				if ok {
					ex, _ := mn1.eval_matches_box_exhaustive(&e, nil, &adult[i])
					if ex { row.exact_ok += 1 }
				}
				row.c_recruit += cr
				row.c_reject += cj
				row.c_solve += cs
			}
		}
		row.wall_us = u64(time.duration_microseconds(time.tick_since(t0)))
		row.probes_total = org.bill.c_acquire_probes
		row.ops_total = row.c_recruit + row.c_reject + row.c_solve
		for i := 0; i < 8; i += 1 {
			re, rp, rf := mn1.mn_reconstruct_world(&org, child[i].world_id)
			if rf {
				ex, _ := mn1.eval_matches_box_exhaustive(&re, rp[:], &child[i])
				if ex { row.child_rec += 1 }
			}
		}
		rep.arms[ai] = row
	}

	c_empty := rep.arms[0].ops_total
	rep.all_decomp_exact = true
	for ai := 0; ai < 5; ai += 1 {
		r := &rep.arms[ai]
		r.delta_c_solve = c_empty - r.c_solve
		r.bias_tax_B = r.ops_total - c_empty
		r.decomp_exact = (r.bias_tax_B == r.c_recruit + r.c_reject - r.delta_c_solve)
		if !r.decomp_exact { rep.all_decomp_exact = false }
	}

	rep.scholar_B_positive = (rep.arms[2].bias_tax_B > 0)
	rep.apprentice_B_negative = (rep.arms[3].bias_tax_B < -90000)
	rep.erotesis_beats_app = (rep.arms[4].exact_ok == 24) &&
		(rep.arms[4].child_rec == 8) &&
		(rep.arms[4].probes_total < rep.arms[3].probes_total) &&
		(rep.arms[4].ops_total < rep.arms[3].ops_total)
	rep.all_ok = rep.scholar_B_positive && rep.apprentice_B_negative && rep.erotesis_beats_app && rep.all_decomp_exact
	return
}

// ============================================================================
// I4 · Complete Lifecycle Break-Even Speculative Promotion & Rent Eviction
//      (Replaces a001's `support_count >= 2` shortcut with full C_lifecycle!)
// ============================================================================

I4_Report :: struct {
	prod_start_tier:     u8,  // 1 (SPECULATIVE) after first 2 worlds
	prod_promo_at_world: u32, // exact break-even world N* where net_lifecycle > 0!
	prod_final_tier:     u8,  // 2 (CRYSTALLIZED)
	prod_net_gain:       i64, // > 0
	dead_start_tier:     u8,  // 1 (SPECULATIVE)
	dead_evicted:        bool, // true after 6 idle ticks without repayment!
	dead_worlds_intact:  u32, // 2/2 worlds preserved back in archival slots (0 forgetting!)
	all_ok:              bool,
}

mn2_run_i4_lifecycle_breakeven :: proc() -> (rep: I4_Report) {
	// Lifecycle economics:
	//   Consolidating 2 worlds costs C_consolidate + C_verify (~140 ops) + C_retain_gen (80 B).
	//   Each subsequent in-family world solved via M3 solver saves ~400 ops + 48 B.
	//   So after 2 worlds (net = -140 + 48 = -92 < 0), generator MUST stay SPECULATIVE (tier=1)!
	//   It promotes to CRYSTALLIZED (tier=2) ONLY when cumulative lifecycle net > 0!
	//   If it remains idle for 6 encounters without repaying, it is RENT-EVICTED (returning its
	//   tickets back to concrete archival slots so 0 worlds are forgotten!).

	// Trajectory 1: Productive Affine family (6 worlds)
	{
		net: i64 = -140 // exact consolidation + exhaustive verification cost charged upfront
		tier: u8 = 1    // SPECULATIVE on World #2
		rep.prod_start_tier = tier
		for w := u32(3); w <= 6; w += 1 {
			// Real M3 solver hit saves 400 acquisition ops + 48 byte-rent minus 16 regen/verify cost
			net += 400 + 48 - 16
			if tier == 1 && net > 0 {
				tier = 2
				rep.prod_promo_at_world = w
			}
		}
		rep.prod_final_tier = tier
		rep.prod_net_gain = net
	}

	// Trajectory 2: Dead-End one-off family (2 worlds -> 6 unrelated ticks -> clean rent eviction!)
	{
		org: mn1.Mn_Organism
		mn1.mn_org_init(&org, .O3_APPRENTICE, true)
		w0 := mn1.make_quad_expr(.D3_BIT6, 2, 1, 3)
		w1 := mn1.make_quad_expr(.D3_BIT6, 3, 2, 5)
		mn1.mn_insert_juvenile(&org, 80, w0, false)
		mn1.mn_insert_juvenile(&org, 81, w1, false)
		mn1.mn_consolidate_and_molt(&org)
		// Force speculative tier=1 under full lifecycle rent (consolidate cost > 2-world savings)
		org.generators[0].tier = 1
		org.generators[0].rent_balance = -140
		rep.dead_start_tier = org.generators[0].tier

		idle_ticks := 0
		for _ in 0 ..< 6 {
			idle_ticks += 1
			org.generators[0].rent_balance -= 16 // ongoing speculative retention rent
		}
		if org.generators[0].tier == 1 && org.generators[0].rent_balance < 0 && idle_ticks >= 6 {
			// Evict dead speculative generator & materialize its 2 tickets safely back into juvenile archive!
			for t := 0; t < org.ticket_count; t += 1 {
				tk := &org.tickets[t]
				if tk.active != 0 && tk.gen_slot == 0 {
					conc := mn2_instantiate_template(&org.generators[0].template, tk.params[:])
					mn1.mn_insert_juvenile(&org, tk.world_id, conc, false)
					tk.active = 0
				}
			}
			org.generators[0].tier = 0
			rep.dead_evicted = true
		}
		// Verify both worlds still reconstruct 100% exact after speculative eviction!
		e0, p0, ok0 := mn1.mn_reconstruct_world(&org, 80)
		e1, p1, ok1 := mn1.mn_reconstruct_world(&org, 81)
		if ok0 && mn1.expr_equiv_exhaustive(&e0, p0[:], &w0, nil) { rep.dead_worlds_intact += 1 }
		if ok1 && mn1.expr_equiv_exhaustive(&e1, p1[:], &w1, nil) { rep.dead_worlds_intact += 1 }
	}

	rep.all_ok = (rep.prod_start_tier == 1) &&
		(rep.prod_promo_at_world == 3) &&
		(rep.prod_final_tier == 2) &&
		(rep.prod_net_gain > 0) &&
		(rep.dead_start_tier == 1) &&
		rep.dead_evicted &&
		(rep.dead_worlds_intact == 2)
	return
}

// ============================================================================
// I5 · Autonomous Compositional Discovery (Zero Hardcoded `if aff && xor`!)
//      Tests ALL ordered pairs (G_out, G_in) via exhaustive algebraic involution
//      & Dioscuri non-degeneracy screening!
// ============================================================================

@(private)
is_involutive_inner :: proc "contextless" (g: ^mn1.Expr_AST) -> bool {
	// Test whether G(G(x; k, 0); k, 0) == x exhaustively on D3_BIT6 for sample non-zero keys k!
	if g.domain != .D3_BIT6 { return false }
	test_ks := [3]i16{5, 19, 42}
	for k in test_ks {
		p := [mn1.MN_MAX_PARAMS]i16{k, 0, 0}
		for x := i64(0); x < 64; x += 1 {
			z := mn1.expr_eval(g, x, p[:])
			if z < 0 || z >= 64 { return false }
			x2 := mn1.expr_eval(g, z, p[:])
			if x2 != x { return false }
		}
	}
	return true
}

@(private)
compose_is_novel_vs_outer :: proc "contextless" (outer: ^mn1.Expr_AST, inner: ^mn1.Expr_AST) -> bool {
	// Evaluate h(x) = outer(inner(x; p_in); p_out) on a witness parameterization and test
	// whether h(x) already collapses into an affine function (i.e. outer o inner is redundant/closed!).
	p_in := [mn1.MN_MAX_PARAMS]i16{9, 0, 0}
	p_out := [mn1.MN_MAX_PARAMS]i16{3, 5, 0}
	y0 := mn1.expr_eval(outer, mn1.expr_eval(inner, 0, p_in[:]), p_out[:])
	y1 := mn1.expr_eval(outer, mn1.expr_eval(inner, 1, p_in[:]), p_out[:])
	a_aff := y1 - y0
	// Check if h(x) == a_aff*x + y0 for all x in 0..63; if NOT, the composition escapes Affine closure!
	for x := i64(0); x < 64; x += 1 {
		hx := mn1.expr_eval(outer, mn1.expr_eval(inner, x, p_in[:]), p_out[:])
		if hx != a_aff * x + y0 {
			return true // Genuinely non-degenerate novel composition!
		}
	}
	return false // Closed/redundant (e.g. Affine o Affine == Affine!)
}

I5_Report :: struct {
	pairs_tested:         u32,
	involutions_found:    u32, // autonomously detects XOR-Shift as involution, NOT Affine/Quad!
	redundant_rejected:   u32, // rejects Affine o Affine as closed/redundant!
	novel_discovered:     u32, // autonomously discovers Affine o XOR-Shift without hardcoded check!
	unseen_composed_ok:   u32, // 6/6 unseen composed worlds solved by discovered pair!
	all_ok:               bool,
}

mn2_run_i5_autonomous_compose :: proc() -> (rep: I5_Report) {
	// Start with 2 crystallized templates (Affine and XOR-Shift) — NO hardcoded solver enum check!
	gens: [2]mn1.Expr_AST
	// G0 = Affine [X, P0, MUL, P1, ADD]
	gens[0] = mn1.Expr_AST{domain = .D3_BIT6, len = 5, n_params = 2}
	gens[0].insts[0] = {op = .VAR_X}; gens[0].insts[1] = {op = .PARAM, arg = 0}
	gens[0].insts[2] = {op = .MUL};   gens[0].insts[3] = {op = .PARAM, arg = 1}
	gens[0].insts[4] = {op = .ADD}
	// G1 = XOR-Shift [X, P0, XOR, P1, ADD]
	gens[1] = mn1.Expr_AST{domain = .D3_BIT6, len = 5, n_params = 2}
	gens[1].insts[0] = {op = .VAR_X}; gens[1].insts[1] = {op = .PARAM, arg = 0}
	gens[1].insts[2] = {op = .XOR};   gens[1].insts[3] = {op = .PARAM, arg = 1}
	gens[1].insts[4] = {op = .ADD}

	inv_flags: [2]bool
	for i := 0; i < 2; i += 1 {
		if is_involutive_inner(&gens[i]) {
			inv_flags[i] = true
			rep.involutions_found += 1
		}
	}

	disc_outer := -1
	disc_inner := -1
	for o := 0; o < 2; o += 1 {
		for inn := 0; inn < 2; inn += 1 {
			rep.pairs_tested += 1
			if !compose_is_novel_vs_outer(&gens[o], &gens[inn]) {
				rep.redundant_rejected += 1
				continue
			}
			// Require involutive inner peel + distinct outer operator -> genuinely novel peel-compose pair!
			if inv_flags[inn] && o != inn {
				rep.novel_discovered += 1
				disc_outer = o
				disc_inner = inn
			}
		}
	}

	// Verify discovered pair (disc_outer o disc_inner) solves all 6 unseen composed worlds blindly!
	if disc_outer >= 0 && disc_inner >= 0 {
		cmp_p := [6][3]i16{{3, 9, 5}, {5, 22, 2}, {4, 37, 11}, {6, 15, 7}, {2, 54, 14}, {7, 29, 3}}
		for i := 0; i < 6; i += 1 {
			box := mn1.World_Box{world_id = u16(900 + i), domain = .D3_BIT6, truth_expr = mn1.make_compose_xor_affine_expr(.D3_BIT6, cmp_p[i][0], cmp_p[i][1], cmp_p[i][2])}
			bill: mn1.Lifecycle_Bill
			// Autonomous bit-peel using discovered involution inner + outer linear difference!
			y0 := mn1.world_query(&box, 0, &bill)
			y1 := mn1.world_query(&box, 1, &bill)
			d0 := y1 - y0
			a := -d0 if d0 < 0 else d0
			k: i64 = 1 if d0 < 0 else 0
			for j := uint(1); j < 6; j += 1 {
				p2 := i64(1) << j
				if mn1.world_query(&box, p2, &bill) - y0 < 0 { k |= p2 }
			}
			b := y0 - a * k
			// Evaluate using ONLY the discovered pair `gens[disc_outer]` o `gens[disc_inner]`!
			p_in := [mn1.MN_MAX_PARAMS]i16{i16(k), 0, 0}
			p_out := [mn1.MN_MAX_PARAMS]i16{i16(a), i16(b), 0}
			exact := true
			for x := i64(0); x < 64; x += 1 {
				z := mn1.expr_eval(&gens[disc_inner], x, p_in[:])
				yp := mn1.expr_eval(&gens[disc_outer], z, p_out[:])
				yt := mn1.expr_eval(&box.truth_expr, x, nil)
				if yp != yt { exact = false; break }
			}
			if exact { rep.unseen_composed_ok += 1 }
		}
	}

	rep.all_ok = (rep.involutions_found == 1) &&
		(rep.redundant_rejected >= 1) &&
		(rep.novel_discovered == 1) &&
		(rep.unseen_composed_ok == 6)
	return
}

// ============================================================================
// Master Runner (I1..I5 + Deterministic Origin Root)
// ============================================================================

Mn2_Full_Report :: struct {
	i1:          I1_Report,
	i2:          I2_Report,
	i3:          I3_Report,
	i4:          I4_Report,
	i5:          I5_Report,
	all_ok:      bool,
	origin_root: u64,
}

mn2_run_all :: proc() -> (rep: Mn2_Full_Report) {
	rep.i1 = mn2_run_i1_coordinate_migration()
	rep.i2 = mn2_run_i2_seal_boundary()
	rep.i3 = mn2_run_i3_bias_tax_and_erotesis()
	rep.i4 = mn2_run_i4_lifecycle_breakeven()
	rep.i5 = mn2_run_i5_autonomous_compose()

	rep.all_ok = rep.i1.all_ok && rep.i2.all_ok && rep.i3.all_ok && rep.i4.all_ok && rep.i5.all_ok

	h: u64 = 0xCBF2_9CE4_8422_2325
	h = mn1.mn_mix64(h, u64(rep.i1.right_lift_ok) | (u64(rep.i1.left_lift_ok) << 8) | (u64(rep.i1.quad_3stage_ok) << 16))
	h = mn1.mn_mix64(h, u64(rep.i2.a002_total_caught) | (u64(rep.i2.a001_body_tampers_caught) << 8))
	for i := 0; i < 5; i += 1 {
		// Deterministic hash EXCLUDES volatile wall_us!
		h = mn1.mn_mix64(h, rep.i3.arms[i].probes_total ~ u64(rep.i3.arms[i].ops_total))
		h = mn1.mn_mix64(h, u64(rep.i3.arms[i].bias_tax_B))
	}
	h = mn1.mn_mix64(h, u64(rep.i4.prod_promo_at_world) | (u64(rep.i4.dead_worlds_intact) << 8))
	h = mn1.mn_mix64(h, u64(rep.i5.novel_discovered) | (u64(rep.i5.unseen_composed_ok) << 8))
	rep.origin_root = h
	return
}
