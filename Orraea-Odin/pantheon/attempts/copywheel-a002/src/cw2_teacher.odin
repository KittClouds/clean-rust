package pantheon_copywheel_a002

// ============================================================================
// PANTHEON-COPYWHEEL-a002: Strict Blind Teacher Boundary
// Learners may ONLY call teacher_eval(t, x, bill) and optional reset hooks.
// Truth fields are private to evaluator / teacher construction.
// ============================================================================

Cw2_Teacher :: struct {
	p             : u64,
	n_dim         : int,
	terms         : [MAX_TERMS]Cw2_Term,
	len           : int,
	// Optional adversarial fault injection (invisible to learner)
	corrupt_at    : int,    // -1 disables; otherwise corrupts call index == corrupt_at
	corrupt_delta : u64,
	noise_bound   : u64,    // 0 disables; otherwise adds deterministic noise in [0, noise_bound]
	out_of_family : bool,   // if true, adds non-polynomial pseudo-random mixing
	shift_at      : int,    // -1 disables; otherwise switches to terms2 at call index >= shift_at
	terms2        : [MAX_TERMS]Cw2_Term,
	len2          : int,
	call_count    : int,
	noise_rng     : Cw2_Rng,
}

cw2_teacher_init :: proc "contextless" (p: u64, n_dim: int, terms: []Cw2_Term) -> Cw2_Teacher {
	t := Cw2_Teacher{
		p          = p,
		n_dim      = n_dim,
		len        = len(terms),
		corrupt_at = -1,
		shift_at   = -1,
		noise_rng  = cw2_rng_init(0xA002_F00D),
	}
	for i in 0 ..< len(terms) {
		t.terms[i] = terms[i]
	}
	return t
}

cw2_teacher_eval :: proc "contextless" (t: ^Cw2_Teacher, x: []u64, bill: ^Cw2_Bill) -> u64 {
	bill.teacher_calls += 1
	bill.distinct_queries += 1
	idx := t.call_count
	t.call_count += 1

	active_terms := t.terms[:t.len]
	if t.shift_at >= 0 && idx >= t.shift_at {
		active_terms = t.terms2[:t.len2]
	}

	acc: u64 = 0
	for i in 0 ..< len(active_terms) {
		prod := active_terms[i].coeff % t.p
		for j in 0 ..< int(active_terms[i].deg) {
			prod = fp_mul(prod, x[active_terms[i].vars[j]] % t.p, t.p)
		}
		acc = fp_add(acc, prod, t.p)
	}
	if t.out_of_family {
		mix: u64 = 0x517C_C1B7_2722_0A95
		for i in 0 ..< min(len(x), 8) {
			mix = cw2_mix64(mix, x[i] + u64(i * 17 + idx))
		}
		acc = fp_add(acc, mix % t.p, t.p)
	}
	if t.corrupt_at >= 0 && idx == t.corrupt_at {
		acc = fp_add(acc, t.corrupt_delta, t.p)
	}
	if t.noise_bound > 0 {
		acc = fp_add(acc, cw2_rng_range(&t.noise_rng, t.noise_bound + 1), t.p)
	}
	return acc
}

// Post-hoc independent evaluator: checks teacher-free model against fresh random dense probes
cw2_eval_matches_truth :: proc "contextless" (
	m      : ^Cw2_Poly_Model,
	truth  : []Cw2_Term,
	p      : u64,
	n_dim  : int,
	probes : int,
	rng    : ^Cw2_Rng,
	x_buf  : []u64,
) -> (exact_terms: bool, pred_ok: bool) {
	exact_terms = cw2_terms_equal(m.terms[:m.len], truth)
	pred_ok = true
	for _ in 0 ..< probes {
		for i in 0 ..< n_dim {
			x_buf[i] = cw2_rng_range(rng, p)
		}
		pm := cw2_model_eval(m, x_buf)
		pt: u64 = 0
		for i in 0 ..< len(truth) {
			prod := truth[i].coeff % p
			for j in 0 ..< int(truth[i].deg) {
				prod = fp_mul(prod, x_buf[truth[i].vars[j]] % p, p)
			}
			pt = fp_add(pt, prod, p)
		}
		if pm != pt {
			pred_ok = false
			break
		}
	}
	return exact_terms, pred_ok
}
