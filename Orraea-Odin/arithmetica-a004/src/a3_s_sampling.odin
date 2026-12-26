package arithmetica_a004

// ============================================================================
// ARITHMETICA-a003 · Chamber S (B3-R): sampling integrity for failed-order LCM
// Three sampling contracts (U uniform over the full unit group, R restricted to
// nontrivial bases, L the a002 biased sampler kept as a LABELLED CONTROL), each
// with and without replacement where applicable. The exhaustive theorem oracle
// is kept. A base is "failing" when its order is odd or a^(r/2) = -1 (mod N).
// No division or remainder operators in this file (hot file).
// ============================================================================

S_SEEDS    :: 1024
S_NN       :: 5
S_NK       :: 5
S_MAXB     :: 64

S_C_U :: u8(0)
S_C_R :: u8(1)
S_C_L :: u8(2)

S_OUT_RECOVERED    :: i32(0)
S_OUT_NOT_OBSERVED :: i32(1)
S_OUT_OP_FAILED    :: i32(2)

S_Ns := [S_NN]u32{21, 15, 85, 51, 291}
S_Ks := [S_NK]int{2, 4, 8, 16, 64}

S_Table :: struct {
	N          : u32,
	phi        : int,
	units      : [192]u16,
	rlist      : [192]u16,
	n_r        : int,
	ord        : [291]u16,
	isfail     : [291]bool,
	isunit     : [291]bool,
	lambda     : u32,
	lam_fail   : u32,
	n_fail     : int,
	fail_bases : [8]u16,
	l_support  : [291]bool,
	l_support_n: int,
	llist      : [192]u16,
}

S_Cell :: struct {
	nidx     : u8,
	contract : u8,
	repl     : u8,
	kidx     : u8,
}

S_Ctx :: struct {
	base    : A3_Ctx,
	tables  : [S_NN]S_Table,
	cells   : []S_Cell,
	samples : []u16, // total * S_MAXB
	wit     : []A3_Witness,
	wit_max : []A3_Witness,
}

s_mult_order :: proc "contextless" (a, N: u32, mr: A3_Mod_Recip) -> u32 {
	cur := a
	r: u32 = 1
	for cur != 1 && r < 512 {
		cur = a3_rem_fast(cur * a, mr)
		r += 1
	}
	return r
}

s_is_fail :: proc "contextless" (a, N, r: u32, mr: A3_Mod_Recip) -> bool {
	if (r & 1) == 1 { return true }
	half := a3_mod_pow_fast(a, r >> 1, mr)
	return half == N - 1
}

// the a002 biased sampler (kept verbatim in behaviour): a0 uniform in [2, N-2], bump to next coprime
s_draw_l :: proc "contextless" (rng: ^A3_Rng, N: u32) -> u32 {
	a := 2 + a3_rng_range(rng, N - 3)
	for a3_gcd_bin(a, N) != 1 {
		a += 1
		if a >= N { a = 2 }
	}
	return a
}

s_build_table :: proc "contextless" (t: ^S_Table, N: u32) {
	t^ = {}
	t.N = N
	mr := a3_make_mod_recip(N)
	t.lambda = 1
	t.lam_fail = 1
	for a in u32(1) ..< N {
		if a3_gcd_bin(a, N) != 1 { continue }
		t.units[t.phi] = u16(a)
		t.phi += 1
		t.isunit[a] = true
		r := s_mult_order(a, N, mr)
		t.ord[a] = u16(r)
		t.lambda = a3_lcm_u32(t.lambda, r)
		if s_is_fail(a, N, r, mr) {
			t.isfail[a] = true
			t.lam_fail = a3_lcm_u32(t.lam_fail, r)
			t.fail_bases[t.n_fail] = u16(a)
			t.n_fail += 1
		}
		if a != 1 && a != N - 1 {
			t.rlist[t.n_r] = u16(a)
			t.n_r += 1
		}
	}
	// support of the biased sampler: image of a0 in [2, N-2] under the bump map
	for a0 in u32(2) ..= N - 2 {
		a := a0
		for a3_gcd_bin(a, N) != 1 {
			a += 1
			if a >= N { a = 2 }
		}
		if !t.l_support[a] {
			t.l_support[a] = true
			t.llist[t.l_support_n] = u16(a)
			t.l_support_n += 1
		}
	}
}

s_support_size :: proc "contextless" (t: ^S_Table, contract: u8) -> int {
	switch contract {
	case S_C_U: return t.phi
	case S_C_R: return t.n_r
	}
	return t.l_support_n
}

s_build_cells :: proc(cells: ^[dynamic]S_Cell, tables: ^[S_NN]S_Table) {
	for n in 0 ..< S_NN {
		for c in 0 ..< 3 {
			for rp in 0 ..< 2 {
				for ki in 0 ..< S_NK {
					if rp == 1 && S_Ks[ki] > s_support_size(&tables[n], u8(c)) { continue }
					append(cells, S_Cell{nidx = u8(n), contract = u8(c), repl = u8(rp), kidx = u8(ki)})
				}
			}
		}
	}
}

// operator under test: LCM of orders via gcd (a3_lcm_u32)
// reference on the sample: prime-power factor method (independent algorithm)
s_ref_lcm :: proc "contextless" (orders: []u32) -> u32 {
	res: u32 = 1
	for p in u32(2) ..= 193 {
		mr := a3_make_mod_recip(p)
		composite := false
		for q in u32(2) ..< p {
			if a3_rem_fast(p, a3_make_mod_recip(q)) == 0 { composite = true; break }
		}
		if composite { continue }
		best_e: u32 = 0
		for o in orders {
			x := o
			e: u32 = 0
			for x > 1 && a3_rem_fast(x, mr) == 0 {
				x = u32(a3_div_i128_pos(i128(x), i128(p)))
				e += 1
			}
			if e > best_e { best_e = e }
		}
		for _ in 0 ..< best_e { res *= p }
	}
	return res
}

A3_OP_S_LCM  :: u16(20)
A3_OP_S_MAX  :: u16(21)

S_Res :: struct {
	refused       : bool,
	lcm_fail      : u32,
	lcm_all       : u32,
	max_fail      : u32,
	sum_ord       : u32,
	distinct_fail : int,
	last_change   : int,
	n_fo          : int,
	ref           : u32,
	n_lcm_calls   : u32,
}

// the operator: validates input, accumulates order LCMs of failing bases (and the sham MAX)
s_operate :: proc "contextless" (t: ^S_Table, bases: []u16, res: ^S_Res) {
	res^ = {}
	res.lcm_fail = 1; res.lcm_all = 1; res.max_fail = 1; res.last_change = -1
	for b in bases {
		if b < 1 || u32(b) >= t.N || !t.isunit[b] { res.refused = true; return }
	}
	fail_orders: [64]u32
	seen_fail: [291]bool
	for i in 0 ..< len(bases) {
		a := u32(bases[i])
		r := u32(t.ord[a])
		res.sum_ord += r
		res.lcm_all = a3_lcm_u32(res.lcm_all, r)
		res.n_lcm_calls += 1
		if t.isfail[a] {
			nl := a3_lcm_u32(res.lcm_fail, r)
			res.n_lcm_calls += 1
			if nl != res.lcm_fail { res.last_change = i }
			res.lcm_fail = nl
			if r > res.max_fail { res.max_fail = r }
			fail_orders[res.n_fo] = r
			res.n_fo += 1
			if !seen_fail[a] { seen_fail[a] = true; res.distinct_fail += 1 }
		}
	}
	res.ref = s_ref_lcm(fail_orders[0:res.n_fo])
}

S_Out :: struct {
	rec     : A3_Episode_Rec_64,
	wit     : A3_Witness,
	wit_max : A3_Witness,
	bases   : [64]u16,
	k_eff   : int,
}

s_run_episode :: proc "contextless" (ctx: ^S_Ctx, cell_id: int, seed: u32, mother_ok: bool) -> (o: S_Out) {
	cell := ctx.cells[cell_id]
	t := &ctx.tables[cell.nidx]
	N := t.N
	k := S_Ks[cell.kidx]
	rng := a3_rng_init(A3_SALT_S ~ (u64(cell_id) << 32) ~ u64(seed))
	wor := cell.repl == 1
	n_sup := s_support_size(t, cell.contract)
	pool: [192]u16
	if wor {
		switch cell.contract {
		case S_C_U: for i in 0 ..< t.phi { pool[i] = t.units[i] }
		case S_C_R: for i in 0 ..< t.n_r { pool[i] = t.rlist[i] }
		case S_C_L: for i in 0 ..< t.l_support_n { pool[i] = t.llist[i] }
		}
	}
	seen: [291]bool
	n_distinct_units := 0
	got := 0
	if cell.contract == S_C_L && wor {
		// redraw until k distinct biased draws (support is large enough by cell construction)
		tries := 0
		for got < k && tries < 100000 {
			tries += 1
			a := s_draw_l(&rng, N)
			if !seen[a] { seen[a] = true; o.bases[got] = u16(a); got += 1 }
		}
	} else if wor {
		for i in 0 ..< k {
			j := i + int(a3_rng_range(&rng, u32(n_sup - i)))
			tmp := pool[i]; pool[i] = pool[j]; pool[j] = tmp
			o.bases[i] = pool[i]
			seen[pool[i]] = true
			got += 1
		}
	} else {
		for _ in 0 ..< k {
			var_a: u32
			switch cell.contract {
			case S_C_U: var_a = u32(t.units[a3_rng_range(&rng, u32(t.phi))])
			case S_C_R: var_a = u32(t.rlist[a3_rng_range(&rng, u32(t.n_r))])
			case S_C_L: var_a = s_draw_l(&rng, N)
			}
			o.bases[got] = u16(var_a)
			seen[var_a] = true
			got += 1
		}
	}
	o.k_eff = got

	// measure (operator under test, with input validation)
	sres: S_Res
	s_operate(t, o.bases[0:got], &sres)
	lcm_fail := sres.lcm_fail
	lcm_all := sres.lcm_all
	max_fail := sres.max_fail
	sum_ord := sres.sum_ord
	distinct_fail := sres.distinct_fail
	last_change := sres.last_change
	n_fo := sres.n_fo
	for a in 1 ..< int(N) {
		if seen[a] && t.isunit[a] { n_distinct_units += 1 }
	}
	ref := sres.ref
	sufficient := ref == t.lam_fail
	out_lcm := S_OUT_NOT_OBSERVED
	if sufficient { out_lcm = S_OUT_RECOVERED if lcm_fail == t.lam_fail else S_OUT_OP_FAILED }
	out_max := S_OUT_NOT_OBSERVED
	if sufficient { out_max = S_OUT_RECOVERED if max_fail == t.lam_fail else S_OUT_OP_FAILED }
	win := got >> 1
	if win < 1 { win = 1 }
	naive_claim := (got - 1 - last_change) >= win
	guard_auth := n_distinct_units == t.phi
	flags: u16 = 0
	if mother_ok { flags |= A3_FLAG_MOTHER_OK }
	if !guard_auth { flags |= A3_FLAG_UNOBS_REFUSED | A3_FLAG_SAT_REFUSED }
	if naive_claim { flags |= u16(1 << 8) }   // naive stable-LCM saturation claim
	if guard_auth  { flags |= u16(1 << 9) }   // guard authorization (full unit-group coverage certificate)
	if lcm_fail == t.lam_fail { flags |= u16(1 << 10) } // recovered
	if distinct_fail > 0 { flags |= u16(1 << 11) }      // informative base observed
	if sufficient { flags |= u16(1 << 12) }
	cap_lcm_f: u32 = lcm_fail
	in_dig: u64 = 0xCBF2_9CE4_8422_2325
	for i in 0 ..< got {
		in_dig = (in_dig ~ u64(o.bases[i] & 0xFF)) * 0x0000_0100_0000_01B3
		in_dig = (in_dig ~ u64(o.bases[i] >> 8)) * 0x0000_0100_0000_01B3
	}
	out_dig := a3_mix64(u64(lcm_fail), u64(lcm_all))
	inter := a3_mix64(u64(ref), u64(distinct_fail) ~ (u64(u32(last_change + 1)) << 16))
	o.rec = A3_Episode_Rec_64{
		block_id        = 3,
		world_variant   = cell.nidx,
		policy_or_mode  = cell.contract * 2 + cell.repl,
		aux_tag         = cell.kidx,
		status_code     = 1 if lcm_fail == t.lam_fail else 0,
		verdict_tag     = u8(out_lcm) | (u8(out_max) << 4),
		flags           = flags,
		seed_id         = seed,
		ticks_or_probes = u32(got),
		billed_evals    = sum_ord,
		metric_a_i32    = i32(cap_lcm_f),
		metric_b_i32    = i32(distinct_fail),
		metric_c_i32    = i32(lcm_all),
		metric_d_i32    = i32(max_fail),
		metric_e_i32    = i32(n_distinct_units),
		capsule_digest  = in_dig,
		etho_digest     = out_dig,
		final_state_h   = inter,
	}
	o.wit = A3_Witness{
		in_digest = in_dig, out_digest = out_dig, inter_digest = inter,
		cnt = {u32(got), u32(n_fo), sum_ord, u32(ref)},
		op_id = A3_OP_S_LCM, executed = 1,
	}
	o.wit_max = A3_Witness{
		in_digest = in_dig, out_digest = a3_mix64(u64(max_fail), 0), inter_digest = inter,
		cnt = {u32(got), u32(n_fo), 0, 0},
		op_id = A3_OP_S_MAX, executed = 1,
	}
	return o
}

s_run_range :: proc(out: []A3_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^S_Ctx)(ctx_ptr)
	mw := ctx.base.boot.mother_words
	for idx in lo ..< hi {
		cell_id := idx >> 10
		seed := u32(idx & 1023)
		m_check := a3_make_mother()
		m_w := a3_mother_words(&m_check)
		eo := s_run_episode(ctx, cell_id, seed, a3_mother_eq(&m_w, &mw))
		out[idx] = eo.rec
		for i in 0 ..< S_MAXB { ctx.samples[idx * S_MAXB + i] = eo.bases[i] }
		ctx.wit[idx] = eo.wit
		ctx.wit_max[idx] = eo.wit_max
	}
}
