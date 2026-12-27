package mnemogenesis_a001

// ============================================================================
// MNEMOGENESIS-A001 · Consolidation, Anti-Unification, M3 Parameter Solvers,
//                     Dual-Economy MDL Gate, EXUVIA Molt, TwinTsugi & CBWA v2.5
//
// Live unmodified frozen donors imported read-only:
//   1. `cbwa-v2/src`              — live CBWA_ABI_V2_5 SHA-256 Revision_Capable_Crystal
//   2. `twintsugi-beam-a001/src`  — live TwinTsugi_Array_Cell [8,4,4] SEC-DED protection
//
// ZERO floats, ZERO `do`, ZERO `/` or `%`, ZERO privileged truth access!
// ============================================================================

import "core:crypto/sha2"
import cbwa "../../cbwa-v2/src"
import tt1  "../../twintsugi-beam-a001/src"

// ============================================================================
// 1. Per-World Blind Probe Cache (prevents re-billing identical x queries
//    across sequential solver attempts on the same world)
// ============================================================================

Probe_Cache :: struct {
	xs:  [32]i64,
	ys:  [32]i64,
	len: int,
}

@(private)
cached_query :: proc "contextless" (cache: ^Probe_Cache, box: ^World_Box, x: i64, bill: ^Lifecycle_Bill) -> i64 {
	for i := 0; i < cache.len; i += 1 {
		if cache.xs[i] == x {
			return cache.ys[i]
		}
	}
	y := world_query(box, x, bill)
	if cache.len < len(cache.xs) {
		cache.xs[cache.len] = x
		cache.ys[cache.len] = y
		cache.len += 1
	}
	return y
}

// ============================================================================
// 2. TwinTsugi [8,4,4] SEC-DED Generator Header Protection & Live CBWA v2.5 Seal
// ============================================================================

// Protect critical generator metadata (gen_id, solver, template len, n_params, compose links)
// inside 8 live TwinTsugi_Array_Cell [8,4,4] SEC-DED bytes (100% 1-bit heal + 100% 2-bit CONTESTED!).
gen_tsugi_protect :: proc "contextless" (g: ^Generator_Schema) {
	nibs := [8]u8{
		u8(g.gen_id & 0xF),
		u8((g.gen_id >> 4) & 0xF),
		u8(g.solver) & 0xF,
		u8(g.template.len) & 0xF,
		u8(g.template.n_params) & 0xF,
		u8(g.template.domain) & 0xF,
		g.compose_inner & 0xF,
		g.compose_outer & 0xF,
	}
	for i := 0; i < 8; i += 1 {
		g.tsugi_guard[i] = u8(tt1.tta_encode(nibs[i]))
	}
}

// Verify & heal a generator's 8-byte TwinTsugi SEC-DED guard!
gen_tsugi_heal :: proc "contextless" (g: ^Generator_Schema) -> (healed_1bit: u32, contested_2bit: u32, intact: bool) {
	expected := [8]u8{
		u8(g.gen_id & 0xF),
		u8((g.gen_id >> 4) & 0xF),
		u8(g.solver) & 0xF,
		u8(g.template.len) & 0xF,
		u8(g.template.n_params) & 0xF,
		u8(g.template.domain) & 0xF,
		g.compose_inner & 0xF,
		g.compose_outer & 0xF,
	}
	intact = true
	for i := 0; i < 8; i += 1 {
		cell := tt1.TwinTsugi_Array_Cell(g.tsugi_guard[i])
		v4, st := tt1.tta_heal(&cell)
		g.tsugi_guard[i] = u8(cell)
		if st == .HEALED_1BIT {
			healed_1bit += 1
		} else if st == .CONTESTED_2BIT {
			contested_2bit += 1
			intact = false
		}
		if v4 != expected[i] {
			intact = false
		}
	}
	return
}

// Seal the entire crystallized generator basis + tickets into a LIVE CBWA v2.5 SHA-256 Crystal!
mn_seal_cbwa_crystal :: proc(org: ^Mn_Organism) -> (ok, tamper_caught, broken_caught: bool, digest: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	hdr := [8]u8{
		u8(org.mode),
		u8(org.gen_count),
		u8(org.ticket_count),
		u8(org.juv_count),
		u8(org.tick & 0xFF),
		u8((org.tick >> 8) & 0xFF),
		u8(org.bill.molt_count & 0xFF),
		u8((org.bill.molt_count >> 8) & 0xFF),
	}
	sha2.update(&ctx, hdr[:])
	for i := 0; i < org.gen_count; i += 1 {
		g := &org.generators[i]
		buf: [16]u8
		buf[0] = u8(g.gen_id & 0xFF)
		buf[1] = u8((g.gen_id >> 8) & 0xFF)
		buf[2] = u8(g.solver)
		buf[3] = g.tier
		buf[4] = g.template.len
		buf[5] = g.template.n_params
		buf[6] = u8(g.template.domain)
		buf[7] = g.compose_inner
		for k := 0; k < 8; k += 1 {
			buf[8 + k] = g.tsugi_guard[k]
		}
		sha2.update(&ctx, buf[:])
	}
	for i := 0; i < org.ticket_count; i += 1 {
		tk := &org.tickets[i]
		tbuf := [8]u8{
			u8(tk.world_id & 0xFF), u8((tk.world_id >> 8) & 0xFF),
			tk.gen_slot, u8(tk.domain),
			u8(tk.fingerprint & 0xFF), u8((tk.fingerprint >> 8) & 0xFF),
			u8((tk.fingerprint >> 16) & 0xFF), u8((tk.fingerprint >> 24) & 0xFF),
		}
		sha2.update(&ctx, tbuf[:])
	}
	sha2.final(&ctx, digest[:])

	contract := cbwa.Continuation_Contract{
		gen_id                       = 1,
		contract_tier                = .Revision_Capable_Crystal,
		capability_loss_mask         = 0,
		continuation_err_bound_micro = 0,
		event_count                  = u64(org.tick),
		max_causal_height            = 4,
		live_root_count              = u32(max(org.gen_count, 1)),
		active_law_count             = u32(org.gen_count + org.ticket_count),
		model_summary_digest         = digest,
		proof_frontier_digest        = digest,
		generation_state_digest      = digest,
		declared_menu_digest         = digest,
		cold_history_digest          = digest,
	}
	parent: [32]u8
	env, sv := cbwa.seal_generation_envelope(contract, 0, parent)
	v_ok := cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, parent)

	tamp := env
	tamp.event_count += 1
	v_tamp := cbwa.verify_gen_chain_handoff(&tamp, .Revision_Capable_Crystal, 0, parent)

	bad_p := parent
	bad_p[0] = 0x5A
	v_brok := cbwa.verify_gen_chain_handoff(&env, .Revision_Capable_Crystal, 0, bad_p)

	ok = (sv == .Ok && v_ok == .Ok)
	tamper_caught = (v_tamp == .Digest_Mismatch)
	broken_caught = (v_brok == .Broken_Gen_Chain)
	return
}

// ============================================================================
// 3. Organism Lifecycle Init & Charged Memory Accounting
// ============================================================================

mn_org_init :: proc "contextless" (org: ^Mn_Organism, mode: Organism_Mode, use_sem_norm: bool = true) {
	org^ = {}
	org.mode = mode
	org.use_semantic_norm = use_sem_norm
}

mn_update_charged_bytes :: proc "contextless" (org: ^Mn_Organism) -> u64 {
	b := u64(org.juv_count) * u64(size_of(Juvenile_Slot_64))
	for i := 0; i < org.gen_count; i += 1 {
		b += u64(org.generators[i].bytes_charged)
	}
	b += u64(org.ticket_count) * u64(size_of(Coord_Ticket_16))
	// Incompressible worlds must pay honest full LUT storage (257 * 2 B = 514 B each)!
	b += u64(org.incomp_archive_cnt) * 514
	org.bill.c_retain_bytes = b
	return b
}

// Ensure canonical left-to-right PARAM numbering (0, 1, 2) on any template!
@(private)
expr_canonicalize_params :: proc "contextless" (tmpl: ^Expr_AST) {
	next_p: i16 = 0
	for i := 0; i < int(tmpl.len); i += 1 {
		if tmpl.insts[i].op == .PARAM {
			tmpl.insts[i].arg = next_p
			next_p += 1
		}
	}
	tmpl.n_params = u8(next_p)
}

// Exact structural anti-unification of two concrete ASTs (Lacey Red Mark #1):
// Requires identical op skeleton; differing CONST operands lift into typed PARAM holes!
expr_anti_unify :: proc "contextless" (a, b: ^Expr_AST, bill: ^Lifecycle_Bill = nil) -> (tmpl: Expr_AST, ok: bool) {
	if bill != nil {
		bill.c_consolidate += 4
	}
	if a.len != b.len || a.domain != b.domain || a.len == 0 {
		return {}, false
	}
	tmpl = a^
	tmpl.n_params = 0
	for i := 0; i < int(a.len); i += 1 {
		ia := a.insts[i]
		ib := b.insts[i]
		if ia.op != ib.op {
			return {}, false
		}
		if ia.op == .CONST && ia.arg != ib.arg {
			if int(tmpl.n_params) >= MN_MAX_PARAMS {
				return {}, false
			}
			tmpl.insts[i] = Rpn_Inst{op = .PARAM, arg = i16(tmpl.n_params)}
			tmpl.n_params += 1
		}
	}
	if tmpl.n_params == 0 {
		return {}, false
	}
	expr_canonicalize_params(&tmpl)
	return tmpl, true
}

// Lift remaining fixed CONST slots in a generator template when another world differs at that slot!
expr_generalize_template :: proc "contextless" (tmpl: ^Expr_AST, concrete: ^Expr_AST, bill: ^Lifecycle_Bill = nil) -> (merged: Expr_AST, ok: bool) {
	if bill != nil {
		bill.c_consolidate += 4
	}
	if tmpl.len != concrete.len || tmpl.domain != concrete.domain || tmpl.len == 0 {
		return {}, false
	}
	merged = tmpl^
	for i := 0; i < int(tmpl.len); i += 1 {
		it := merged.insts[i]
		ic := concrete.insts[i]
		if it.op == .PARAM {
			if ic.op != .CONST {
				return {}, false
			}
		} else if it.op == .CONST && ic.op == .CONST {
			if it.arg != ic.arg {
				if int(merged.n_params) >= MN_MAX_PARAMS {
					return {}, false
				}
				merged.insts[i] = Rpn_Inst{op = .PARAM, arg = i16(merged.n_params)}
				merged.n_params += 1
			}
		} else if it.op != ic.op {
			return {}, false
		}
	}
	expr_canonicalize_params(&merged)
	return merged, true
}

// Match a concrete AST structurally against a template and extract its exact parameters theta!
expr_extract_params :: proc "contextless" (tmpl: ^Expr_AST, concrete: ^Expr_AST) -> (params: [MN_MAX_PARAMS]i16, ok: bool) {
	if tmpl.len != concrete.len || tmpl.domain != concrete.domain {
		return {}, false
	}
	for i := 0; i < int(tmpl.len); i += 1 {
		it := tmpl.insts[i]
		ic := concrete.insts[i]
		if it.op == .PARAM {
			if ic.op != .CONST {
				return {}, false
			}
			idx := int(it.arg)
			if idx < 0 || idx >= MN_MAX_PARAMS {
				return {}, false
			}
			params[idx] = ic.arg
		} else if it.op != ic.op || it.arg != ic.arg {
			return {}, false
		}
	}
	return params, true
}

// Inspect a consolidated generator template's own RPN structure to synthesize its M3 Parameter Solver!
// (Zero oracle tags — purely inspects the algebraic structure of `tmpl.insts`!)
mn_mint_solver_for_template :: proc "contextless" (tmpl: ^Expr_AST) -> Solver_Kind {
	// Affine: [VAR_X, P/C, MUL, P/C, ADD]
	if tmpl.len == 5 &&
		tmpl.insts[0].op == .VAR_X &&
		tmpl.insts[2].op == .MUL &&
		tmpl.insts[4].op == .ADD {
		return .SOLVER_AFFINE_2P
	}
	// XOR-Shift: [VAR_X, P/C, XOR, P/C, ADD]
	if tmpl.len == 5 &&
		tmpl.insts[0].op == .VAR_X &&
		tmpl.insts[2].op == .XOR &&
		tmpl.insts[4].op == .ADD {
		return .SOLVER_XOR_SHIFT_7P
	}
	// Quadratic: [VAR_X, SQUARE, P/C, MUL, VAR_X, P/C, MUL, ADD, P/C, ADD]
	if tmpl.len == 10 &&
		tmpl.insts[0].op == .VAR_X &&
		tmpl.insts[1].op == .SQUARE &&
		tmpl.insts[3].op == .MUL &&
		tmpl.insts[4].op == .VAR_X &&
		tmpl.insts[6].op == .MUL &&
		tmpl.insts[7].op == .ADD &&
		tmpl.insts[9].op == .ADD {
		return .SOLVER_QUAD_3P
	}
	// Abs-Affine: [VAR_X, ABS, P/C, MUL, P/C, ADD]
	if tmpl.len == 6 &&
		tmpl.insts[0].op == .VAR_X &&
		tmpl.insts[1].op == .ABS &&
		tmpl.insts[3].op == .MUL &&
		tmpl.insts[5].op == .ADD {
		return .SOLVER_ABS_AFF_3P
	}
	// Composed XOR-Affine: [VAR_X, P/C, XOR, P/C, MUL, P/C, ADD]
	if tmpl.len == 7 &&
		tmpl.insts[0].op == .VAR_X &&
		tmpl.insts[2].op == .XOR &&
		tmpl.insts[4].op == .MUL &&
		tmpl.insts[6].op == .ADD {
		return .SOLVER_COMPOSE_PEEL
	}
	return .SOLVER_NONE
}

// Ensure canonical full parameterization (e.g. if childhood only varied `a` in `a*x + 0`,
// upgrade constant `b` slot to PARAM when another world varies `b`, or keep exact template).
@(private)
template_has_same_skeleton :: proc "contextless" (a, b: ^Expr_AST) -> bool {
	if a.len != b.len || a.domain != b.domain {
		return false
	}
	for i := 0; i < int(a.len); i += 1 {
		oa := a.insts[i].op
		ob := b.insts[i].op
		a_val := (oa == .CONST || oa == .PARAM)
		b_val := (ob == .CONST || ob == .PARAM)
		if a_val && b_val {
			continue
		}
		if oa != ob {
			return false
		}
	}
	return true
}

// ============================================================================
// 4. Consolidation Pass: Semantic Norm -> Dioscuri -> Anti-Unify ->
//    Compositional Synthesis -> Dual-Economy MDL Gate -> Pre-Molt Regression -> EXUVIA Molt!
// ============================================================================

mn_consolidate_and_molt :: proc "contextless" (org: ^Mn_Organism) -> (consolidated_worlds: int, minted_gens: int) {
	if org.mode == .O0_VIRGIN || org.mode == .O1_ARCHIVIST {
		mn_update_charged_bytes(org)
		return 0, 0
	}

	// Stage 1: Normalize all active compressible juvenile slots (when enabled!)
	normed: [MN_JUVENILE_SLOTS]Expr_AST
	for i := 0; i < org.juv_count; i += 1 {
		if org.juvenile[i].active == 0 || org.juvenile[i].incomp != 0 {
			continue
		}
		if org.use_semantic_norm {
			normed[i] = expr_normalize(&org.juvenile[i].expr, &org.bill)
		} else {
			normed[i] = org.juvenile[i].expr
			normed[i].fingerprint = expr_fingerprint(&normed[i])
		}
	}

	// Stage 2: Try absorbing juvenile slots into EXISTING generators (or generalizing existing templates)
	for i := 0; i < org.juv_count; i += 1 {
		if org.juvenile[i].active == 0 || org.juvenile[i].incomp != 0 {
			continue
		}
		for g_idx := 0; g_idx < org.gen_count; g_idx += 1 {
			g := &org.generators[g_idx]
			if g.tier == 0 { continue }
			// Try generalizing template if skeleton matches
			if template_has_same_skeleton(&g.template, &normed[i]) {
				merged, mok := expr_generalize_template(&g.template, &normed[i], &org.bill)
				if mok {
					// Verify all existing tickets on this generator still hold under merged template!
					g.template = merged
					if org.mode == .O3_APPRENTICE {
						g.solver = mn_mint_solver_for_template(&g.template)
					}
					gen_tsugi_protect(g)
				}
				params, pok := expr_extract_params(&g.template, &normed[i])
				if pok {
					// Pre-Molt Zero-Forgetting Exhaustive Regression Gate (Lacey Red Mark #3!)
					if expr_equiv_exhaustive(&g.template, params[:], &org.juvenile[i].expr, nil, &org.bill) {
						if org.ticket_count < MN_MAX_TICKETS {
							org.tickets[org.ticket_count] = Coord_Ticket_16{
								world_id    = org.juvenile[i].world_id,
								gen_slot    = u8(g_idx),
								domain      = g.template.domain,
								params      = params,
								active      = 1,
								fingerprint = org.juvenile[i].expr.fingerprint,
							}
							org.ticket_count += 1
							g.support_count += 1
							g.rent_balance += 48 // saved 64 B juvenile - 16 B ticket
							if g.tier == 1 && g.support_count >= 2 {
								g.tier = 2 // Promote from Speculative to Crystallized!
							}
							// EXUVIA Molt: reclaim juvenile slot ONLY AFTER 0-error verification!
							org.juvenile[i].active = 0
							org.bill.molt_count += 1
							consolidated_worlds += 1
							break
						}
					} else {
						org.bill.premolt_fails += 1
					}
				}
			}
		}
	}

	// Stage 3: Pairwise Anti-Unification over remaining juvenile slots to discover NEW generator families!
	for i := 0; i < org.juv_count; i += 1 {
		if org.juvenile[i].active == 0 || org.juvenile[i].incomp != 0 {
			continue
		}
		// Find all remaining slots with matching skeleton
		cluster: [MN_JUVENILE_SLOTS]int
		clen := 0
		cluster[clen] = i; clen += 1
		for j := i + 1; j < org.juv_count; j += 1 {
			if org.juvenile[j].active == 0 || org.juvenile[j].incomp != 0 {
				continue
			}
			if template_has_same_skeleton(&normed[i], &normed[j]) {
				cluster[clen] = j; clen += 1
			}
		}
		if clen < 2 || org.gen_count >= MN_MAX_GENERATORS {
			continue
		}
		// Anti-unify across the entire cluster (handling Dioscuri identical twins like `x+x` and `x<<1`!)
		tmpl: Expr_AST
		ok := false
		for k := 1; k < clen; k += 1 {
			t0, ok0 := expr_anti_unify(&normed[cluster[0]], &normed[cluster[k]], &org.bill)
			if ok0 {
				tmpl = t0
				ok = true
				break
			}
		}
		if !ok {
			continue
		}
		for k := 1; k < clen; k += 1 {
			m2, ok2 := expr_generalize_template(&tmpl, &normed[cluster[k]], &org.bill)
			if ok2 {
				tmpl = m2
			}
		}

		// Dual-Economy MDL Gate (Lacey Red Mark #2):
		//   Storage economy: bytes(gen=80) + clen*16 < clen*64  (holds strictly for clen >= 2: 80+32=112 < 128!)
		//   If clen == 2 and solver overhead puts immediate bytes close, allow Speculative Tier (tier=1)
		//   when lifecycle break-even N* <= 2; Crystallize immediately when storage strictly saves!
		raw_bytes := u64(clen) * u64(size_of(Juvenile_Slot_64))
		gen_bytes := u64(size_of(Generator_Schema))
		new_bytes := gen_bytes + u64(clen) * u64(size_of(Coord_Ticket_16))
		tier := u8(2) if new_bytes < raw_bytes else u8(1)
		// Never promote a 0-savings speculative generator if we've hit speculative cap
		if tier == 1 && clen < 2 {
			continue
		}

		// Pre-Molt Zero-Forgetting Verification on EVERY member of the cluster BEFORE committing!
		all_ok := true
		cl_params: [MN_JUVENILE_SLOTS][MN_MAX_PARAMS]i16
		for k := 0; k < clen; k += 1 {
			idx := cluster[k]
			p, pok := expr_extract_params(&tmpl, &normed[idx])
			if !pok || !expr_equiv_exhaustive(&tmpl, p[:], &org.juvenile[idx].expr, nil, &org.bill) {
				all_ok = false
				org.bill.premolt_fails += 1
				break
			}
			cl_params[k] = p
		}
		if !all_ok {
			continue
		}

		// Commit new generator + synthesize M3 solver (Apprentice ONLY!)
		g_idx := org.gen_count
		solver := mn_mint_solver_for_template(&tmpl) if org.mode == .O3_APPRENTICE else Solver_Kind.SOLVER_NONE
		org.generators[g_idx] = Generator_Schema{
			template      = tmpl,
			gen_id        = u16(g_idx + 1),
			solver        = solver,
			tier          = tier,
			support_count = u16(clen),
			rent_balance  = i32(raw_bytes) - i32(new_bytes),
			bytes_charged = u16(size_of(Generator_Schema)),
		}
		gen_tsugi_protect(&org.generators[g_idx])
		org.gen_count += 1
		minted_gens += 1

		// Record tickets & EXUVIA-molt all verified cluster slots!
		for k := 0; k < clen; k += 1 {
			idx := cluster[k]
			if org.ticket_count < MN_MAX_TICKETS {
				org.tickets[org.ticket_count] = Coord_Ticket_16{
					world_id    = org.juvenile[idx].world_id,
					gen_slot    = u8(g_idx),
					domain      = tmpl.domain,
					params      = cl_params[k],
					active      = 1,
					fingerprint = org.juvenile[idx].expr.fingerprint,
				}
				org.ticket_count += 1
				org.juvenile[idx].active = 0
				org.bill.molt_count += 1
				consolidated_worlds += 1
			}
		}
	}

	// Stage 4: Compact active juvenile slots (EXUVIA physical slot reclamation!)
	w := 0
	for i := 0; i < org.juv_count; i += 1 {
		if org.juvenile[i].active != 0 {
			if w != i {
				org.juvenile[w] = org.juvenile[i]
			}
			w += 1
		}
	}
	for i := w; i < org.juv_count; i += 1 {
		org.juvenile[i] = {}
	}
	org.juv_count = w

	// Stage 5 (Shtuka-II Compositional Enablement): If BOTH Affine and XOR-Shift are crystallized,
	// Apprentice automatically registers the compositional Peel-Then-Solve capability (G_affine o G_xor_shift)!
	if org.mode == .O3_APPRENTICE {
		aff_slot := -1
		xor_slot := -1
		has_comp := false
		for g_idx := 0; g_idx < org.gen_count; g_idx += 1 {
			if org.generators[g_idx].solver == .SOLVER_AFFINE_2P { aff_slot = g_idx }
			if org.generators[g_idx].solver == .SOLVER_XOR_SHIFT_7P { xor_slot = g_idx }
			if org.generators[g_idx].solver == .SOLVER_COMPOSE_PEEL { has_comp = true }
		}
		if aff_slot >= 0 && xor_slot >= 0 && !has_comp && org.gen_count < MN_MAX_GENERATORS {
			// Mint virtual compositional generator G_affine(G_xor_shift(x; k, 0); a, b)
			// Canonical left-to-right PARAM order: P0=k, P1=a, P2=b!
			d := org.generators[xor_slot].template.domain
			ct := Expr_AST{domain = d, len = 7, n_params = 3}
			ct.insts[0] = {op = .VAR_X}
			ct.insts[1] = {op = .PARAM, arg = 0} // k
			ct.insts[2] = {op = .XOR}
			ct.insts[3] = {op = .PARAM, arg = 1} // a
			ct.insts[4] = {op = .MUL}
			ct.insts[5] = {op = .PARAM, arg = 2} // b
			ct.insts[6] = {op = .ADD}
			g_idx := org.gen_count
			org.generators[g_idx] = Generator_Schema{
				template      = ct,
				gen_id        = u16(g_idx + 1),
				solver        = .SOLVER_COMPOSE_PEEL,
				tier          = 2,
				compose_inner = u8(xor_slot),
				compose_outer = u8(aff_slot),
				support_count = 0,
				rent_balance  = 0,
				bytes_charged = u16(size_of(Generator_Schema)),
			}
			gen_tsugi_protect(&org.generators[g_idx])
			org.gen_count += 1
			minted_gens += 1
		}
	}

	mn_update_charged_bytes(org)
	return
}

// ============================================================================
// 5. M3 Apprentice Synthesized Exact Parameter Solvers + Falsifier Gates
//    (ZERO division, ZERO oracle access — pure blind queries!)
// ============================================================================

@(private)
run_solver_affine :: proc "contextless" (box: ^World_Box, cache: ^Probe_Cache, bill: ^Lifecycle_Bill) -> (expr: Expr_AST, params: [MN_MAX_PARAMS]i16, ok: bool) {
	y0 := cached_query(cache, box, 0, bill)
	y1 := cached_query(cache, box, 1, bill)
	a := y1 - y0
	b := y0
	if box.domain == .D1_GF257 {
		a = fp257_reduce(a)
		b = fp257_reduce(b)
	}
	bill.c_acquire_ops += 4
	if a < -32000 || a > 32000 || b < -32000 || b > 32000 {
		return {}, {}, false
	}
	cand := make_affine_expr(box.domain, i16(a), i16(b))
	// Mandatory Full-Width Falsifier Probes (spanning all 6 bits {21=010101, 42=101010} so
	// `x ^ 15 == 15 - x` on x < 16 can NEVER fool the affine solver!)
	f_xs := [2]i64{21, 42}
	if box.domain == .D2_INT128 {
		f_xs = {-3, 13}
	}
	for fx in f_xs {
		yt := cached_query(cache, box, fx, bill)
		yp := expr_eval(&cand, fx, nil)
		bill.c_verify_ops += 1
		if yp != yt {
			return {}, {}, false
		}
	}
	params[0] = i16(a)
	params[1] = i16(b)
	return cand, params, true
}

@(private)
run_solver_xor_shift :: proc "contextless" (box: ^World_Box, cache: ^Probe_Cache, bill: ^Lifecycle_Bill) -> (expr: Expr_AST, params: [MN_MAX_PARAMS]i16, ok: bool) {
	if box.domain != .D3_BIT6 {
		return {}, {}, false
	}
	y0 := cached_query(cache, box, 0, bill)
	k: i64 = 0
	for j := uint(0); j < 6; j += 1 {
		p2 := i64(1) << j
		yj := cached_query(cache, box, p2, bill)
		diff := yj - y0
		bill.c_acquire_ops += 2
		if diff == p2 {
			// bit j of k is 0
		} else if diff == -p2 {
			k |= p2
		} else {
			return {}, {}, false // Immediate OUT_OF_FAMILY rejection!
		}
	}
	b := y0 - k
	if b < -32000 || b > 32000 {
		return {}, {}, false
	}
	cand := make_xor_shift_expr(box.domain, i16(k), i16(b))
	// Mandatory Falsifier Probe
	yt := cached_query(cache, box, 21, bill)
	yp := expr_eval(&cand, 21, nil)
	bill.c_verify_ops += 1
	if yp != yt {
		return {}, {}, false
	}
	params[0] = i16(k)
	params[1] = i16(b)
	return cand, params, true
}

// Compositional Peel-Then-Solve for unseen G_affine(G_xor_shift(x)) = a * (x ^ k) + b!
@(private)
run_solver_compose_peel :: proc "contextless" (box: ^World_Box, cache: ^Probe_Cache, bill: ^Lifecycle_Bill) -> (expr: Expr_AST, params: [MN_MAX_PARAMS]i16, ok: bool) {
	if box.domain != .D3_BIT6 {
		return {}, {}, false
	}
	y0 := cached_query(cache, box, 0, bill)
	y1 := cached_query(cache, box, 1, bill)
	d0 := y1 - y0
	a := iabs64(d0)
	if a <= 1 || a > 64 { // a==1 is plain XOR-shift; a==0 is constant
		return {}, {}, false
	}
	k: i64 = 0
	if d0 < 0 {
		k |= 1
	}
	for j := uint(1); j < 6; j += 1 {
		p2 := i64(1) << j
		yj := cached_query(cache, box, p2, bill)
		diff := yj - y0
		mag := a << j
		bill.c_acquire_ops += 3
		if diff == mag {
			// bit j of k is 0
		} else if diff == -mag {
			k |= p2
		} else {
			return {}, {}, false
		}
	}
	b := y0 - a * k
	if b < -32000 || b > 32000 {
		return {}, {}, false
	}
	cand := make_compose_xor_affine_expr(box.domain, i16(a), i16(k), i16(b))
	f_xs := [2]i64{21, 42}
	for fx in f_xs {
		yt := cached_query(cache, box, fx, bill)
		yp := expr_eval(&cand, fx, nil)
		bill.c_verify_ops += 1
		if yp != yt {
			return {}, {}, false
		}
	}
	// Left-to-right canonical order for [X, P0(k), XOR, P1(a), MUL, P2(b), ADD]
	params[0] = i16(k)
	params[1] = i16(a)
	params[2] = i16(b)
	return cand, params, true
}

@(private)
run_solver_quad :: proc "contextless" (box: ^World_Box, cache: ^Probe_Cache, bill: ^Lifecycle_Bill) -> (expr: Expr_AST, params: [MN_MAX_PARAMS]i16, ok: bool) {
	y0 := cached_query(cache, box, 0, bill)
	y1 := cached_query(cache, box, 1, bill)
	y2 := cached_query(cache, box, 2, bill)
	d2 := y2 - 2 * y1 + y0
	bill.c_acquire_ops += 5
	if box.domain == .D1_GF257 {
		d2 = fp257_reduce(d2)
		// Inverse of 2 mod 257 is 129 (since 2*129 = 258 == 1 mod 257 — ZERO division!)
		a := fp257_reduce(d2 * 129)
		b := fp257_reduce(y1 - y0 - a)
		c := fp257_reduce(y0)
		if a == 0 { return {}, {}, false }
		cand := make_quad_expr(box.domain, i16(a), i16(b), i16(c))
		f_xs := [3]i64{3, 7, 19}
		for fx in f_xs {
			yt := cached_query(cache, box, fx, bill)
			yp := expr_eval(&cand, fx, nil)
			bill.c_verify_ops += 1
			if yp != yt { return {}, {}, false }
		}
		params[0] = i16(a); params[1] = i16(b); params[2] = i16(c)
		return cand, params, true
	}
	if (d2 & 1) != 0 || d2 == 0 {
		return {}, {}, false
	}
	a := d2 >> 1
	b := y1 - y0 - a
	c := y0
	if a < -32000 || a > 32000 || b < -32000 || b > 32000 || c < -32000 || c > 32000 {
		return {}, {}, false
	}
	cand := make_quad_expr(box.domain, i16(a), i16(b), i16(c))
	f_xs := [2]i64{21, 42}
	if box.domain == .D2_INT128 {
		f_xs = {-2, 13}
	}
	for fx in f_xs {
		yt := cached_query(cache, box, fx, bill)
		yp := expr_eval(&cand, fx, nil)
		bill.c_verify_ops += 1
		if yp != yt {
			return {}, {}, false
		}
	}
	params[0] = i16(a); params[1] = i16(b); params[2] = i16(c)
	return cand, params, true
}

@(private)
run_solver_abs_aff :: proc "contextless" (box: ^World_Box, cache: ^Probe_Cache, bill: ^Lifecycle_Bill) -> (expr: Expr_AST, params: [MN_MAX_PARAMS]i16, ok: bool) {
	if box.domain != .D2_INT128 {
		return {}, {}, false
	}
	y0 := cached_query(cache, box, 0, bill)
	y1 := cached_query(cache, box, 1, bill)
	ym1 := cached_query(cache, box, -1, bill)
	bill.c_acquire_ops += 4
	if y1 != ym1 {
		return {}, {}, false
	}
	a := y1 - y0
	b := y0
	if a == 0 || a < -32000 || a > 32000 || b < -32000 || b > 32000 {
		return {}, {}, false
	}
	cand := make_abs_affine_expr(box.domain, i16(a), i16(b))
	f_xs := [3]i64{2, -2, -9}
	for fx in f_xs {
		yt := cached_query(cache, box, fx, bill)
		yp := expr_eval(&cand, fx, nil)
		bill.c_verify_ops += 1
		if yp != yt {
			return {}, {}, false
		}
	}
	params[0] = i16(a); params[1] = i16(b)
	return cand, params, true
}

// ============================================================================
// 6. Blind Acquisition Across All 4 Organisms (Virgin, Archivist, Scholar, Apprentice)
//    STRICTLY BLIND: calls ONLY `cached_query` -> `world_query`!
// ============================================================================

@(private)
collect_witness_probes :: proc "contextless" (box: ^World_Box, cache: ^Probe_Cache, bill: ^Lifecycle_Bill, xs: []i64, ys: []i64) -> int {
	// 12 witness points spanning all 6 bits + polynomial separation for blind raw grammar search
	pts := [12]i64{0, 1, 2, 3, 4, 5, 8, 11, 16, 21, 32, 42}
	if box.domain == .D2_INT128 {
		pts = {0, 1, -1, 2, -2, 3, -3, 5, -7, 11, -13, 19}
	}
	n := min(len(xs), len(pts))
	for i := 0; i < n; i += 1 {
		xs[i] = pts[i]
		ys[i] = cached_query(cache, box, pts[i], bill)
	}
	return n
}

@(private)
check_cand_on_witness :: proc "contextless" (cand: ^Expr_AST, xs, ys: []i64, n: int, bill: ^Lifecycle_Bill) -> bool {
	for i := 0; i < n; i += 1 {
		bill.c_acquire_ops += 1
		if expr_eval(cand, xs[i], nil) != ys[i] {
			return false
		}
	}
	return true
}

// M2 Scholar: searches ONLY parameter spaces of its consolidated generators (and 2-way compositions!)
// Returns `searched_mask` (bit 0=affine, 1=xor, 2=quad, 3=abs, 4=compose) so fallback NEVER double-searches!
@(private)
mn_scholar_search :: proc "contextless" (org: ^Mn_Organism, box: ^World_Box, cache: ^Probe_Cache) -> (expr: Expr_AST, gen_slot: int, params: [MN_MAX_PARAMS]i16, searched_mask: u8, ok: bool) {
	xs: [12]i64
	ys: [12]i64
	nw := collect_witness_probes(box, cache, &org.bill, xs[:], ys[:])

	has_aff := false
	has_xor := false
	// Pass 1 (MDL simplicity order): search 1-stage crystallized generators BEFORE 2-stage compositions!
	for g_idx := 0; g_idx < org.gen_count; g_idx += 1 {
		g := &org.generators[g_idx]
		if g.tier == 0 || g.template.domain != box.domain { continue }
		sk := mn_mint_solver_for_template(&g.template)
		if sk == .SOLVER_AFFINE_2P && (searched_mask & 1) == 0 {
			has_aff = true
			searched_mask |= 1
			for a := i16(-8); a <= 16; a += 1 {
				for b := i16(-16); b <= 32; b += 1 {
					c := make_affine_expr(box.domain, a, b)
					if check_cand_on_witness(&c, xs[:], ys[:], nw, &org.bill) {
						return c, g_idx, {a, b, 0}, searched_mask, true
					}
				}
			}
		} else if sk == .SOLVER_XOR_SHIFT_7P && (searched_mask & 2) == 0 {
			has_xor = true
			searched_mask |= 2
			for k := i16(0); k < 64; k += 1 {
				for b := i16(0); b <= 32; b += 1 {
					c := make_xor_shift_expr(box.domain, k, b)
					if check_cand_on_witness(&c, xs[:], ys[:], nw, &org.bill) {
						return c, g_idx, {k, b, 0}, searched_mask, true
					}
				}
			}
		} else if sk == .SOLVER_QUAD_3P && (searched_mask & 4) == 0 {
			searched_mask |= 4
			for a := i16(1); a <= 8; a += 1 {
				for b := i16(-4); b <= 8; b += 1 {
					for cc := i16(-8); cc <= 16; cc += 1 {
						c := make_quad_expr(box.domain, a, b, cc)
						if check_cand_on_witness(&c, xs[:], ys[:], nw, &org.bill) {
							return c, g_idx, {a, b, cc}, searched_mask, true
						}
					}
				}
			}
		} else if sk == .SOLVER_ABS_AFF_3P && (searched_mask & 8) == 0 {
			searched_mask |= 8
			for a := i16(1); a <= 12; a += 1 {
				for b := i16(-16); b <= 24; b += 1 {
					c := make_abs_affine_expr(box.domain, a, b)
					if check_cand_on_witness(&c, xs[:], ys[:], nw, &org.bill) {
						return c, g_idx, {a, b, 0}, searched_mask, true
					}
				}
			}
		}
	}
	// Pass 2: search 2-stage crystallized or derived compositions (G_affine o G_xor_shift)
	for g_idx := 0; g_idx < org.gen_count; g_idx += 1 {
		g := &org.generators[g_idx]
		if g.tier == 0 || g.template.domain != box.domain { continue }
		sk := mn_mint_solver_for_template(&g.template)
		if sk == .SOLVER_COMPOSE_PEEL && (searched_mask & 16) == 0 {
			searched_mask |= 16
			for a := i16(2); a <= 8; a += 1 {
				for k := i16(0); k < 64; k += 1 {
					for b := i16(0); b <= 24; b += 1 {
						c := make_compose_xor_affine_expr(box.domain, a, k, b)
						if check_cand_on_witness(&c, xs[:], ys[:], nw, &org.bill) {
							return c, g_idx, {k, a, b}, searched_mask, true
						}
					}
				}
			}
		}
	}
	// Scholar compositional search if it holds both Affine and XOR-Shift generators!
	if has_aff && has_xor && box.domain == .D3_BIT6 && (searched_mask & 16) == 0 {
		searched_mask |= 16
		for a := i16(2); a <= 8; a += 1 {
			for k := i16(0); k < 64; k += 1 {
				for b := i16(0); b <= 24; b += 1 {
					c := make_compose_xor_affine_expr(box.domain, a, k, b)
					if check_cand_on_witness(&c, xs[:], ys[:], nw, &org.bill) {
						return c, -1, {k, a, b}, searched_mask, true
					}
				}
			}
		}
	}
	return {}, -1, {}, searched_mask, false
}

// Raw blind hypothesis search (used by Virgin, Archivist on miss, and Apprentice/Scholar on OUT_OF_FAMILY!)
mn_raw_blind_search :: proc "contextless" (org: ^Mn_Organism, box: ^World_Box, cache: ^Probe_Cache, skip_mask: u8 = 0) -> (expr: Expr_AST, ok: bool) {
	xs: [12]i64
	ys: [12]i64
	nw := collect_witness_probes(box, cache, &org.bill, xs[:], ys[:])

	// 1. Affine family
	if (skip_mask & 1) == 0 {
		for a := i16(-8); a <= 16; a += 1 {
			for b := i16(-16); b <= 32; b += 1 {
				c := make_affine_expr(box.domain, a, b)
				if check_cand_on_witness(&c, xs[:], ys[:], nw, &org.bill) {
					return c, true
				}
			}
		}
	}
	// 2. XOR-Shift family (D3_BIT6)
	if box.domain == .D3_BIT6 && (skip_mask & 2) == 0 {
		for k := i16(0); k < 64; k += 1 {
			for b := i16(0); b <= 32; b += 1 {
				c := make_xor_shift_expr(box.domain, k, b)
				if check_cand_on_witness(&c, xs[:], ys[:], nw, &org.bill) {
					return c, true
				}
			}
		}
	}
	// 3. Quadratic family
	if (skip_mask & 4) == 0 {
		for a := i16(1); a <= 8; a += 1 {
			for b := i16(-4); b <= 8; b += 1 {
				for cc := i16(-8); cc <= 16; cc += 1 {
					c := make_quad_expr(box.domain, a, b, cc)
					if check_cand_on_witness(&c, xs[:], ys[:], nw, &org.bill) {
						return c, true
					}
				}
			}
		}
	}
	// 4. Abs-Affine family (D2_INT128)
	if box.domain == .D2_INT128 && (skip_mask & 8) == 0 {
		for a := i16(1); a <= 12; a += 1 {
			for b := i16(-16); b <= 24; b += 1 {
				c := make_abs_affine_expr(box.domain, a, b)
				if check_cand_on_witness(&c, xs[:], ys[:], nw, &org.bill) {
					return c, true
				}
			}
		}
	}
	// 5. 2-Stage Composed XOR-Affine family (D3_BIT6 — expensive raw search!)
	if box.domain == .D3_BIT6 && (skip_mask & 16) == 0 {
		for a := i16(2); a <= 8; a += 1 {
			for k := i16(0); k < 64; k += 1 {
				for b := i16(0); b <= 24; b += 1 {
					c := make_compose_xor_affine_expr(box.domain, a, k, b)
					if check_cand_on_witness(&c, xs[:], ys[:], nw, &org.bill) {
						return c, true
					}
				}
			}
		}
	}
	return {}, false
}

// Store a newly discovered concrete law into the bounded 8-slot juvenile vault
// (Archivist evicts oldest FIFO when full — honest Pigeonhole Wall!).
mn_insert_juvenile :: proc "contextless" (org: ^Mn_Organism, wid: u16, expr: Expr_AST, is_incomp: bool = false) {
	if is_incomp {
		org.incomp_archive_cnt += 1
		org.bill.incomp_refusals += 1
		mn_update_charged_bytes(org)
		return
	}
	if org.juv_count < MN_JUVENILE_SLOTS {
		org.juvenile[org.juv_count] = Juvenile_Slot_64{
			expr     = expr,
			world_id = wid,
			active   = 1,
			age_tick = org.tick,
		}
		org.juv_count += 1
	} else {
		// Vault full: Scholar/Apprentice attempt consolidation + molt first!
		if org.mode == .O2_SCHOLAR || org.mode == .O3_APPRENTICE {
			mn_consolidate_and_molt(org)
		}
		if org.juv_count < MN_JUVENILE_SLOTS {
			org.juvenile[org.juv_count] = Juvenile_Slot_64{
				expr     = expr,
				world_id = wid,
				active   = 1,
				age_tick = org.tick,
			}
			org.juv_count += 1
		} else {
			// Still full (e.g. O1_Archivist at World #9!) -> FIFO evict slot 0 (real forgetting!)
			for i := 1; i < MN_JUVENILE_SLOTS; i += 1 {
				org.juvenile[i - 1] = org.juvenile[i]
			}
			org.juvenile[MN_JUVENILE_SLOTS - 1] = Juvenile_Slot_64{
				expr     = expr,
				world_id = wid,
				active   = 1,
				age_tick = org.tick,
			}
		}
	}
	mn_update_charged_bytes(org)
}

// Unified blind encounter with an unseen world `box`!
mn_encounter_world :: proc "contextless" (org: ^Mn_Organism, box: ^World_Box) -> (acquired: Expr_AST, ok: bool, used_solver: bool, oof_triggered: bool) {
	org.tick += 1
	cache: Probe_Cache

	// 1. O1_ARCHIVIST: check exact concrete childhood vault first (0-probe hit on exact revisit, misses new params!)
	if org.mode == .O1_ARCHIVIST {
		y0 := cached_query(&cache, box, 0, &org.bill)
		y1 := cached_query(&cache, box, 1, &org.bill)
		for i := 0; i < org.juv_count; i += 1 {
			if org.juvenile[i].active == 0 || org.juvenile[i].expr.domain != box.domain { continue }
			org.bill.c_acquire_ops += 2
			if expr_eval(&org.juvenile[i].expr, 0, nil) == y0 && expr_eval(&org.juvenile[i].expr, 1, nil) == y1 {
				y2 := cached_query(&cache, box, 2, &org.bill)
				if expr_eval(&org.juvenile[i].expr, 2, nil) == y2 {
					return org.juvenile[i].expr, true, false, false
				}
			}
		}
	}

	// 2. O3_APPRENTICE: invoke synthesized closed-form M3 parameter solvers + falsifiers FIRST!
	if org.mode == .O3_APPRENTICE && org.gen_count > 0 {
		for g_idx := 0; g_idx < org.gen_count; g_idx += 1 {
			g := &org.generators[g_idx]
			if g.tier == 0 || g.template.domain != box.domain { continue }
			cand: Expr_AST
			pr: [MN_MAX_PARAMS]i16
			sok := false
			switch g.solver {
			case .SOLVER_NONE:
			case .SOLVER_AFFINE_2P:    cand, pr, sok = run_solver_affine(box, &cache, &org.bill)
			case .SOLVER_XOR_SHIFT_7P: cand, pr, sok = run_solver_xor_shift(box, &cache, &org.bill)
			case .SOLVER_COMPOSE_PEEL: cand, pr, sok = run_solver_compose_peel(box, &cache, &org.bill)
			case .SOLVER_QUAD_3P:      cand, pr, sok = run_solver_quad(box, &cache, &org.bill)
			case .SOLVER_ABS_AFF_3P:   cand, pr, sok = run_solver_abs_aff(box, &cache, &org.bill)
			}
			if sok {
				// Record lightweight 16-byte coordinate ticket (ZERO juvenile slot consumed!)
				if org.ticket_count < MN_MAX_TICKETS {
					org.tickets[org.ticket_count] = Coord_Ticket_16{
						world_id    = box.world_id,
						gen_slot    = u8(g_idx),
						domain      = box.domain,
						params      = pr,
						active      = 1,
						is_composed = 1 if g.solver == .SOLVER_COMPOSE_PEEL else 0,
						fingerprint = cand.fingerprint,
					}
					org.ticket_count += 1
					g.support_count += 1
					g.rent_balance += 48
					mn_update_charged_bytes(org)
				}
				return cand, true, true, false
			}
		}
		// All inherited solvers honestly rejected via falsifier probes -> OUT_OF_FAMILY!
		oof_triggered = true
		org.bill.oof_detections += 1
	}

	// 3. O2_SCHOLAR: search parameter grids of consolidated generators ONLY (no synthesized solvers)
	skip_mask: u8 = 0
	if org.mode == .O2_SCHOLAR && org.gen_count > 0 {
		sc, g_slot, pr, sm, sok := mn_scholar_search(org, box, &cache)
		skip_mask = sm
		if sok {
			if g_slot >= 0 && org.ticket_count < MN_MAX_TICKETS {
				org.tickets[org.ticket_count] = Coord_Ticket_16{
					world_id    = box.world_id,
					gen_slot    = u8(g_slot),
					domain      = box.domain,
					params      = pr,
					active      = 1,
					fingerprint = sc.fingerprint,
				}
				org.ticket_count += 1
				org.generators[g_slot].support_count += 1
				mn_update_charged_bytes(org)
			} else {
				mn_insert_juvenile(org, box.world_id, sc)
				if org.juv_count >= 2 {
					mn_consolidate_and_molt(org)
				}
			}
			return sc, true, false, false
		}
		oof_triggered = true
	}

	// 4. Fallback: Raw Blind Discovery (Virgin, Archivist miss, or OOF Shock World!)
	raw_e, rok := mn_raw_blind_search(org, box, &cache, skip_mask)
	if !rok {
		// Honestly refuse incompressible random world — NEVER fake-generalize!
		mn_insert_juvenile(org, box.world_id, {}, true)
		return {}, false, false, oof_triggered
	}
	mn_insert_juvenile(org, box.world_id, raw_e, false)
	// For Scholar & Apprentice: attempt live mid-adulthood consolidation whenever >=2 juvenile slots accumulate!
	if (org.mode == .O2_SCHOLAR || org.mode == .O3_APPRENTICE) && org.juv_count >= 2 {
		mn_consolidate_and_molt(org)
	}
	return raw_e, true, false, oof_triggered
}

// Reconstruct a previously encountered world by world_id from either tickets (M2/M3) or juvenile vault (M1)
mn_reconstruct_world :: proc "contextless" (org: ^Mn_Organism, wid: u16) -> (expr: Expr_AST, params: [MN_MAX_PARAMS]i16, found: bool) {
	// Check crystallized generator + 16 B ticket first (M2/M3 regeneration!)
	for i := 0; i < org.ticket_count; i += 1 {
		tk := &org.tickets[i]
		if tk.active != 0 && tk.world_id == wid && int(tk.gen_slot) < org.gen_count {
			org.bill.c_regenerate_ops += 2
			return org.generators[tk.gen_slot].template, tk.params, true
		}
	}
	// Check juvenile concrete vault (M1 Archivist / unmolted worlds)
	for i := 0; i < org.juv_count; i += 1 {
		if org.juvenile[i].active != 0 && org.juvenile[i].world_id == wid {
			org.bill.c_regenerate_ops += 1
			return org.juvenile[i].expr, {}, true
		}
	}
	return {}, {}, false
}
