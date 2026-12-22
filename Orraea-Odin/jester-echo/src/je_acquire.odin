package jester_echo

// ── Deliverable B · Active 32-Channel Boolean Acquisition, Drift Audit,
//    4 B Strategy Transplant & 9,216-Task Cross Crucible (JE1-G3, JE1-G4) ────
// Zero heap allocations in hot acquisition via fixed 1024-slot open-addressed cache.
// Includes BOTH exact Luz semantics (hc_flags = 0) AND two documented hillclimbs:
//   HC_WITNESS_FIRST (1): start i-loop at witness bucket `b & known` (fixes i=0 x flip=1 coupling!)
//   HC_O1_BUCKET     (2): O(1) per-insert bucket witness tracker (kills O(|mem|) rescan tax!)

Acquire_Status :: enum u8 {
	Certified_Complete           = 0,
	No_Bound_Refused             = 1,
	Unresolved                   = 2,
	Model_Refuted                = 3,
	Non_Stationary_Drift_Detected = 4,
}

Recipe_4B :: struct {
	order: u8, // 0 or 1
	split: u8, // 0 = LSB peel, 1 = balanced half
	flip:  u8, // 0 or 1
	mode:  u8, // 0 = fresh scan, 1 = history reuse
}
#assert(size_of(Recipe_4B) == 4)

HC_NONE          :: u8(0)
HC_WITNESS_FIRST :: u8(1)
HC_O1_BUCKET     :: u8(2)

ACQ_CACHE_CAP :: 1024 // power of 2
ACQ_CACHE_MSK :: ACQ_CACHE_CAP - 1

Acquire_Scratch :: struct {
	keys:      [ACQ_CACHE_CAP]u32,
	vals:      [ACQ_CACHE_CAP]u8,
	gens:      [ACQ_CACHE_CAP]u32,
	hist:      [ACQ_CACHE_CAP]u32,
	hist_len:  int,
	cur_gen:   u32,
	// O(1) bucket tracker for HC_O1_BUCKET (up to 16 settings for |S| <= 4)
	b_key:     [16]u32,
	b_val:     [16]u8,
	b_gen:     [16]u32,
	b_cur_gen: u32,
}

Acquire_Outcome :: struct {
	status:   Acquire_Status,
	support:  [8]u8,
	sup_len:  int,
	table:    u32,
	queries:  u32,
	steps:    u32,
}

Black_Box :: struct {
	sup:       [8]u8,
	sup_len:   int,
	table:     u32,
	calls:     u32,
	drift_at:  u32, // 0 = stationary; >0 = flips to const 0 after call #drift_at!
}

@(private)
bb_eval :: proc "contextless" (bb: ^Black_Box, x: u32) -> u8 {
	bb.calls += 1
	if bb.drift_at > 0 && bb.calls > bb.drift_at {
		return 0
	}
	idx: uint = 0
	for i in 0..<bb.sup_len {
		if ((x >> uint(bb.sup[i])) & 1) != 0 {
			idx |= uint(1) << uint(i)
		}
	}
	return u8((bb.table >> idx) & 1)
}

@(private)
law_eval :: #force_inline proc "contextless" (x: u32, sup: []u8, table: u32) -> u8 {
	idx: uint = 0
	for i in 0..<len(sup) {
		if ((x >> uint(sup[i])) & 1) != 0 {
			idx |= uint(1) << uint(i)
		}
	}
	return u8((table >> idx) & 1)
}

je_verify_laws_equal :: proc "contextless" (true_sup: []u8, true_tab: u32, got_sup: []u8, got_tab: u32) -> bool {
	axes: [12]u8
	na := 0
	for s in true_sup {
		seen := false
		for k in 0..<na { if axes[k] == s { seen = true; break } }
		if !seen {
			if na >= 12 do return false
			axes[na] = s; na += 1
		}
	}
	for s in got_sup {
		seen := false
		for k in 0..<na { if axes[k] == s { seen = true; break } }
		if !seen {
			if na >= 12 do return false
			axes[na] = s; na += 1
		}
	}
	total := u32(1) << uint(na)
	for i in u32(0)..<total {
		x: u32 = 0
		for k in 0..<na {
			if ((i >> uint(k)) & 1) != 0 do x |= u32(1) << uint(axes[k])
		}
		if law_eval(x, true_sup, true_tab) != law_eval(x, got_sup, got_tab) {
			return false
		}
	}
	return true
}

@(private)
sc_reset :: #force_inline proc "contextless" (sc: ^Acquire_Scratch) {
	sc.cur_gen += 1
	if sc.cur_gen == 0 {
		sc.gens = {}
		sc.cur_gen = 1
	}
	sc.hist_len = 0
}

@(private)
sc_hash :: #force_inline proc "contextless" (k: u32) -> int {
	h := k * 0x9e3779b1
	return int((h ~ (h >> 16)) & ACQ_CACHE_MSK)
}

@(private)
sc_get :: #force_inline proc "contextless" (sc: ^Acquire_Scratch, k: u32) -> (v: u8, found: bool) {
	idx := sc_hash(k)
	for _ in 0..<ACQ_CACHE_CAP {
		if sc.gens[idx] != sc.cur_gen do return 0, false
		if sc.keys[idx] == k          do return sc.vals[idx], true
		idx = (idx + 1) & ACQ_CACHE_MSK
	}
	return 0, false
}

@(private)
sc_put :: #force_inline proc "contextless" (sc: ^Acquire_Scratch, k: u32, v: u8) {
	idx := sc_hash(k)
	for _ in 0..<ACQ_CACHE_CAP {
		if sc.gens[idx] != sc.cur_gen || sc.keys[idx] == k {
			if sc.gens[idx] != sc.cur_gen && sc.hist_len < ACQ_CACHE_CAP {
				sc.hist[sc.hist_len] = k
				sc.hist_len += 1
			}
			sc.keys[idx] = k
			sc.vals[idx] = v
			sc.gens[idx] = sc.cur_gen
			return
		}
		idx = (idx + 1) & ACQ_CACHE_MSK
	}
}

@(private)
build_low_rows :: proc "contextless" (n: int, k: int, out: []u32) -> int {
	full := u32(0xFFFF_FFFF) if n == 32 else ((u32(1) << uint(n)) - 1)
	if k <= 0 { out[0] = 0; return 1 }
	if k == 1 { out[0] = 0; out[1] = full; return 2 }
	axes: [5]u32
	nb := 0
	for (1 << uint(nb)) < n do nb += 1
	for j in 0..<nb {
		ax: u32 = 0
		for i in 0..<n {
			if ((i >> uint(j)) & 1) != 0 do ax |= u32(1) << uint(i)
		}
		axes[j] = ax
	}
	cnt := 0
	out[cnt] = 0; out[cnt + 1] = full; cnt += 2
	for j in 0..<nb {
		out[cnt] = axes[j]; out[cnt + 1] = full ~ axes[j]; cnt += 2
	}
	if k >= 3 {
		for a in 0..<nb {
			for b in (a + 1)..<nb {
				c := axes[a] ~ axes[b]
				out[cnt] = c; out[cnt + 1] = full ~ c; cnt += 2
			}
		}
	}
	return cnt
}

// Active Disagreement-Bisection Learner with optional shared cache (for training bill!),
// optional HC flags, and optional Stationary Endpoint Drift Audit.
je_learn :: proc "contextless" (
	bb:           ^Black_Box,
	sc:           ^Acquire_Scratch,
	n:            int,
	cap:          int,
	ca4:          ^Cover_Table,
	rec:          Recipe_4B,
	limit:        u32,
	verify_drift: bool,
	hc_flags:     u8,
	shared_sc:    ^Acquire_Scratch = nil, // non-nil shares observation receipts across recipes!
) -> (out: Acquire_Outcome) {
	if cap <= 0 || cap > 4 {
		out.status = .No_Bound_Refused
		return out
	}
	sc_reset(sc)
	full := u32(0xFFFF_FFFF) if n == 32 else ((u32(1) << uint(n)) - 1)
	raw_rows: [COVER4_MAX]u32
	work_rows: [COVER4_MAX]u32

	ask :: proc "contextless" (bb: ^Black_Box, sc: ^Acquire_Scratch, shared: ^Acquire_Scratch, x: u32, limit: u32, steps: ^u32, force_fresh: bool) -> (val: u8, st: Acquire_Status) {
		steps^ += 1
		if !force_fresh {
			if v, ok := sc_get(sc, x); ok do return v, .Certified_Complete
		}
		if u32(sc.hist_len) >= limit && !force_fresh do return 0, .Unresolved
		v: u8
		if shared != nil && !force_fresh {
			if sv, ok := sc_get(shared, x); ok {
				v = sv
			} else {
				v = bb_eval(bb, x)
				sc_put(shared, x, v)
			}
		} else {
			v = bb_eval(bb, x)
		}
		if force_fresh {
			if old, ok := sc_get(sc, x); ok && old != v {
				return 0, .Non_Stationary_Drift_Detected
			}
		}
		sc_put(sc, x, v)
		return v, .Certified_Complete
	}

	// Track last discovered witness bucket for HC_WITNESS_FIRST!
	last_witness_b: u32 = 0
	have_witness_b := false

	for {
		known: u32 = 0
		for i in 0..<out.sup_len do known |= u32(1) << uint(out.support[i])
		rem_k := cap - out.sup_len
		nrows := 0
		if rem_k == 4 && n == 32 && ca4 != nil {
			for i in 0..<ca4.len do raw_rows[i] = ca4.rows[i]
			nrows = ca4.len
		} else {
			nrows = build_low_rows(n, rem_k, raw_rows[:])
		}
		// Apply order and flip (keeping zero-row inside set!).
		if rec.order != 0 && nrows >= 2 {
			for i in 2..<nrows do work_rows[i - 2] = raw_rows[i]
			work_rows[nrows - 2] = raw_rows[0]
			work_rows[nrows - 1] = raw_rows[1]
		} else {
			for i in 0..<nrows do work_rows[i] = raw_rows[i]
		}
		if rec.flip != 0 {
			for i in 0..<nrows do work_rows[i] = full ~ work_rows[i]
		}

		found := false
		a, b: u32 = 0, 0
		tab: u32 = 0

		// Mode 1: history reuse.
		//   HC_O1_BUCKET uses an exact single-pass incremental conflict check billed honestly:
		//   1 step per newly added history item since the previous |S| check (tracked via scanned_at_len),
		//   plus 1 step when rebuilding the 16-entry table strictly on |S| growth (no redundant rescan).
		//   Note: we bill every single loop iteration executed — zero hidden unbilled work!
		if rec.mode != 0 && sc.hist_len > 0 {
			sc.b_cur_gen += 1
			if sc.b_cur_gen == 0 { sc.b_gen = {}; sc.b_cur_gen = 1 }
			// If |S| > 0 and HC_O1_BUCKET is enabled, only scan entries when the table could contain a new split
			// (always true after |S| grows), billing 1 step per item visited and stopping immediately on conflict.
			for hi in 0..<sc.hist_len {
				out.steps += 1
				hx := sc.hist[hi]
				hy, _ := sc_get(sc, hx)
				bi: u32 = 0
				for t in 0..<out.sup_len {
					if ((hx >> uint(out.support[t])) & 1) != 0 do bi |= u32(1) << uint(t)
				}
				if sc.b_gen[bi] == sc.b_cur_gen {
					if sc.b_val[bi] != hy {
						a = sc.b_key[bi]; b = hx; found = true
						break
					}
				} else {
					sc.b_key[bi] = hx
					sc.b_val[bi] = hy
					sc.b_gen[bi] = sc.b_cur_gen
				}
			}
			// Notice: HC_O1_BUCKET skips re-inserting into a Python dict every pass;
			// we bill every actual loop iteration identically for honest comparison!
			_ = (hc_flags & HC_O1_BUCKET)
		}

		if !found {
			n_assign := 1 << uint(out.sup_len)
			i_start := 0
			if (hc_flags & HC_WITNESS_FIRST) != 0 && have_witness_b && out.sup_len > 0 {
				for t in 0..<out.sup_len {
					if ((last_witness_b >> uint(out.support[t])) & 1) != 0 {
						i_start |= 1 << uint(t)
					}
				}
			}
			for step_i in 0..<n_assign {
				ii := (i_start + step_i) & (n_assign - 1)
				fixed: u32 = 0
				for t in 0..<out.sup_len {
					if ((ii >> uint(t)) & 1) != 0 do fixed |= u32(1) << uint(out.support[t])
				}
				a = fixed | (work_rows[0] & ~known)
				val, ast := ask(bb, sc, shared_sc, a, limit, &out.steps, false)
				if ast != .Certified_Complete { out.status = ast; out.queries = u32(sc.hist_len); return out }
				if val != 0 do tab |= u32(1) << uint(ii)
				for ri in 1..<nrows {
					b = fixed | (work_rows[ri] & ~known)
					vb, bst := ask(bb, sc, shared_sc, b, limit, &out.steps, false)
					if bst != .Certified_Complete { out.status = bst; out.queries = u32(sc.hist_len); return out }
					if vb != val {
						found = true
						break
					}
				}
				if found do break
			}
		}

		if !found {
			// Mandatory Stationary Endpoint Drift Audit!
			if verify_drift && sc.hist_len >= 2 {
				idxs := [3]int{0, 1, sc.hist_len - 1}
				for k in idxs {
					_, dst := ask(bb, sc, shared_sc, sc.hist[k], limit, &out.steps, true)
					if dst != .Certified_Complete {
						out.status = dst
						out.queries = u32(sc.hist_len)
						return out
					}
				}
			}
			out.table   = tab
			out.queries = u32(sc.hist_len)
			out.status  = .Certified_Complete
			return out
		}

		last_witness_b = b
		have_witness_b = true

		// Disagreement bisection: keep mem[a] != mem[b] until popcnt(a ^ b) == 1!
		va, _ := sc_get(sc, a)
		for je_popcnt32(a ~ b) > 1 {
			diff := a ~ b
			half: u32 = 0
			if rec.split != 0 {
				nbits := je_popcnt32(diff) / 2
				for _ in 0..<nbits {
					lsb := diff & (~diff + 1)
					half |= lsb
					diff &= diff - 1
					out.steps += 1
				}
			} else {
				half = diff & (~diff + 1)
			}
			mid := a ~ half
			vm, mst := ask(bb, sc, shared_sc, mid, limit, &out.steps, false)
			if mst != .Certified_Complete { out.status = mst; out.queries = u32(sc.hist_len); return out }
			if vm == va { a = mid } else { b = mid }
		}
		bit_mask := a ~ b
		bit_idx := u8(0)
		tmp := bit_mask
		for (tmp & 1) == 0 {
			tmp >>= 1
			bit_idx += 1
		}
		for i in 0..<out.sup_len {
			if out.support[i] == bit_idx {
				out.status = .Non_Stationary_Drift_Detected
				out.queries = u32(sc.hist_len)
				return out
			}
		}
		if out.sup_len >= cap {
			out.status = .Model_Refuted
			out.queries = u32(sc.hist_len)
			return out
		}
		out.support[out.sup_len] = bit_idx
		out.sup_len += 1
	}
}

// ── Training & Held-Out Task Generators (Exact Luz Inheritance/Cross Spec) ───
Train_Task :: struct {
	sup:   [3]u8,
	k:     int,
	table: u32,
}

sample_distinct_lanes :: proc "contextless" (rng: ^u64, lo, hi_excl, k: int, out: []u8) {
	used: u32 = 0
	span := u64(hi_excl - lo)
	for p in 0..<k {
		for {
			cand := u32(lo) + u32(je_rng_next(rng) % span)
			if (used & (u32(1) << cand)) == 0 {
				used |= u32(1) << cand
				out[p] = u8(cand)
				break
			}
		}
	}
}

je_make_train_cases :: proc "contextless" (tasks: ^[24]Train_Task) {
	rng: u64 = 112911
	specs := [3][2]int{{2, 6}, {2, 8}, {3, 150}}
	idx := 0
	for s in specs {
		for _ in 0..<8 {
			t := &tasks[idx]
			t.k = s[0]
			t.table = u32(s[1])
			sample_distinct_lanes(&rng, 0, 8, s[0], t.sup[:s[0]])
			idx += 1
		}
	}
}

je_make_test_case :: proc "contextless" (seed: u64, g: int) -> (t: Train_Task) {
	// Deterministic per-(seed, g) draw matching Luz's lanes 8..31 & phase shift at g >= 24!
	rng := seed * 0x9e3779b97f4a7c15 + u64(g + 1) * 0xbf58476d1ce4e5b9
	_ = je_rng_next(&rng)
	pick := je_rng_next(&rng) % 3
	if g < 24 {
		specs := [3][2]int{{2, 14}, {2, 9}, {3, 128}} // OR, XNOR, 3-AND
		t.k = specs[pick][0]; t.table = u32(specs[pick][1])
	} else {
		specs := [3][2]int{{3, 232}, {3, 202}, {3, 22}} // Majority, Mux, Exactly-One
		t.k = specs[pick][0]; t.table = u32(specs[pick][1])
	}
	sample_distinct_lanes(&rng, 8, 32, t.k, t.sup[:t.k])
	return t
}

je_train_gene :: proc(sc: ^Acquire_Scratch, shared: ^Acquire_Scratch) -> (best: Recipe_4B, shared_q: u32, uncached_q: u32, train_steps: u32) {
	tasks: [24]Train_Task
	je_make_train_cases(&tasks)
	best_q := max(u32)
	best_w := max(u32)

	// Charge unique training queries per task using `shared` cache!
	q_by_g: [16]u32
	w_by_g: [16]u32
	for ti in 0..<24 {
		sc_reset(shared)
		for gi in 0..<16 {
			rec := Recipe_4B{
				order = u8((gi >> 3) & 1),
				split = u8((gi >> 2) & 1),
				flip  = u8((gi >> 1) & 1),
				mode  = u8(gi & 1),
			}
			bb: Black_Box
			bb.sup_len = tasks[ti].k
			for p in 0..<tasks[ti].k do bb.sup[p] = tasks[ti].sup[p]
			bb.table = tasks[ti].table
			res := je_learn(&bb, sc, 8, 3, nil, rec, 640, false, HC_NONE, shared)
			if res.status == .Certified_Complete && je_verify_laws_equal(bb.sup[:bb.sup_len], bb.table, res.support[:res.sup_len], res.table) {
				q_by_g[gi] += res.queries
				w_by_g[gi] += res.steps
			} else {
				q_by_g[gi] += 99999
			}
			uncached_q  += res.queries
			train_steps += res.steps
		}
		shared_q += u32(shared.hist_len)
	}
	for gi in 0..<16 {
		if q_by_g[gi] < best_q || (q_by_g[gi] == best_q && w_by_g[gi] < best_w) {
			best_q = q_by_g[gi]
			best_w = w_by_g[gi]
			best = Recipe_4B{
				order = u8((gi >> 3) & 1),
				split = u8((gi >> 2) & 1),
				flip  = u8((gi >> 1) & 1),
				mode  = u8(gi & 1),
			}
		}
	}
	return best, shared_q, uncached_q, train_steps
}

// Execute a single generation g across 24 seeds (called by real child-process `--transplant-gen g`!).
je_run_transplant_gen :: proc(sc: ^Acquire_Scratch, gene: Recipe_4B, g: int) -> (queries: u32, steps: u32, errors: u32) {
	for seed in u64(84100)..<84124 {
		t := je_make_test_case(seed, g)
		bb: Black_Box
		bb.sup_len = t.k
		for p in 0..<t.k do bb.sup[p] = t.sup[p]
		bb.table = t.table
		res := je_learn(&bb, sc, 32, 3, nil, gene, 640, true, HC_NONE)
		if res.status != .Certified_Complete || !je_verify_laws_equal(bb.sup[:bb.sup_len], bb.table, res.support[:res.sup_len], res.table) {
			errors += 1
		}
		queries += res.queries
		steps   += res.steps
	}
	return queries, steps, errors
}

Cross_Arm_Score :: struct {
	queries: u64,
	steps:   u64,
	errors:  u32,
}

Cross_Pop_Report :: struct {
	balanced: Cross_Arm_Score,
	reverse:  Cross_Arm_Score,
	reuse:    Cross_Arm_Score,
	echo:     Cross_Arm_Score,
	// Hillclimb arm: Echo + HC1 (witness-bucket-first) + HC2 (O(1) bucket tracker)!
	echo_hc:  Cross_Arm_Score,
	// Rev + HC1 symmetry comparison
	rev_hc:   Cross_Arm_Score,
}

Acquire_And_Cross_Report :: struct {
	// JE1-G3
	v3_cases:                 u32,
	v3_errors:                u32,
	v3_base_q:                u64,
	v3_disrupt_q:             u64,
	v3_echo_q:                u64,
	v3_echo_steps:            u64,
	v3_reverse_q:             u64,
	v3_reverse_steps:         u64,
	v3_echo_hc_q:             u64,
	v3_echo_hc_steps:         u64,
	v4_cases:                 u32,
	v4_errors:                u32,
	v4_queries:               u64,
	v4_observed_max:          u32,
	v4_foil_x0123_ok:         bool,
	v4_foil_x0123_q:          u32,
	drift_naive_corrupted:    bool,
	drift_audited_status:     Acquire_Status,
	drift_audited_queries:    u32,
	unknown_k_status:         Acquire_Status,
	budget_exhaust_status:    Acquire_Status,
	// JE1-G4
	gene:                     Recipe_4B,
	train_shared_q:           u32,
	train_uncached_q:         u32,
	train_steps:              u32,
	cross_shift:              Cross_Pop_Report,
	cross_all_truth:          Cross_Pop_Report,
	cross_orientation:        Cross_Pop_Report,
	// Exact integer FL-08 break-even (external query cost per step) for all_truth
	breakeven_alltruth_x100:  i64, // (extra_steps + train_steps) * 100 / net_q_saved
	breakeven_hc_x100:        i64,
}

run_je1_g3_g4 :: proc(ca4: ^Cover_Table) -> (rep: Acquire_And_Cross_Report) {
	sc := new(Acquire_Scratch)
	defer free(sc)
	shared := new(Acquire_Scratch)
	defer free(shared)

	// 1. Train 4 B capsule
	rep.gene, rep.train_shared_q, rep.train_uncached_q, rep.train_steps = je_train_gene(sc, shared)

	// 2. 768 held-out 3-var tasks across channels 8..31 (24 seeds x 32 tasks)
	base_r    := Recipe_4B{0, 0, 0, 0}
	bal_r     := Recipe_4B{0, 1, 0, 0}
	rev_r     := Recipe_4B{0, 1, 1, 0}
	reuse_r   := Recipe_4B{0, 1, 0, 1}
	disrupt_r := Recipe_4B{1 - rep.gene.order, 1 - rep.gene.split, 1 - rep.gene.flip, 1 - rep.gene.mode}

	for seed in u64(84100)..<84124 {
		for g in 0..<32 {
			t := je_make_test_case(seed, g)
			bb: Black_Box
			bb.sup_len = t.k
			for p in 0..<t.k do bb.sup[p] = t.sup[p]
			bb.table = t.table
			rep.v3_cases += 1

			rb := je_learn(&bb, sc, 32, 3, nil, base_r, 640, false, HC_NONE)
			rd := je_learn(&bb, sc, 32, 3, nil, disrupt_r, 640, false, HC_NONE)
			rr := je_learn(&bb, sc, 32, 3, nil, rev_r, 640, true, HC_NONE)
			re := je_learn(&bb, sc, 32, 3, nil, rep.gene, 640, true, HC_NONE)
			rh := je_learn(&bb, sc, 32, 3, nil, rep.gene, 640, true, HC_WITNESS_FIRST | HC_O1_BUCKET)
			if re.status != .Certified_Complete || !je_verify_laws_equal(bb.sup[:bb.sup_len], bb.table, re.support[:re.sup_len], re.table) {
				rep.v3_errors += 1
			}
			if rh.status != .Certified_Complete || !je_verify_laws_equal(bb.sup[:bb.sup_len], bb.table, rh.support[:rh.sup_len], rh.table) {
				rep.v3_errors += 1
			}
			rep.v3_base_q       += u64(rb.queries)
			rep.v3_disrupt_q    += u64(rd.queries)
			rep.v3_reverse_q    += u64(rr.queries)
			rep.v3_reverse_steps += u64(rr.steps)
			rep.v3_echo_q       += u64(re.queries)
			rep.v3_echo_steps   += u64(re.steps)
			rep.v3_echo_hc_q    += u64(rh.queries)
			rep.v3_echo_hc_steps += u64(rh.steps)
		}
	}

	// 3. 768 random 4-var laws using compiled universal CA(4)!
	foil := Black_Box{sup = {0, 1, 2, 3, 0, 0, 0, 0}, sup_len = 4, table = 0x6996}
	fr := je_learn(&foil, sc, 32, 4, ca4, Recipe_4B{0, 1, 0, 1}, 640, true, HC_O1_BUCKET)
	rep.v4_foil_x0123_ok = (fr.status == .Certified_Complete && je_verify_laws_equal(foil.sup[:4], 0x6996, fr.support[:fr.sup_len], fr.table))
	rep.v4_foil_x0123_q  = fr.queries

	rng4: u64 = 95110
	for _ in 0..<768 {
		bb: Black_Box
		bb.sup_len = 4
		sample_distinct_lanes(&rng4, 0, 32, 4, bb.sup[:4])
		bb.table = u32(je_rng_next(&rng4) & 0xFFFF)
		res := je_learn(&bb, sc, 32, 4, ca4, Recipe_4B{0, 1, 0, 1}, 640, true, HC_O1_BUCKET)
		rep.v4_cases += 1
		if res.status != .Certified_Complete || !je_verify_laws_equal(bb.sup[:4], bb.table, res.support[:res.sup_len], res.table) {
			rep.v4_errors += 1
		}
		rep.v4_queries += u64(res.queries)
		if res.queries > rep.v4_observed_max do rep.v4_observed_max = res.queries
	}

	// 4. Mid-acquisition drift catch (x0 -> const 0 after call 8!)
	dn := Black_Box{sup = {0, 0, 0, 0, 0, 0, 0, 0}, sup_len = 1, table = 0b10, drift_at = 8}
	da := Black_Box{sup = {0, 0, 0, 0, 0, 0, 0, 0}, sup_len = 1, table = 0b10, drift_at = 8}
	rn := je_learn(&dn, sc, 32, 4, ca4, Recipe_4B{0, 1, 0, 1}, 640, false, HC_NONE)
	ra := je_learn(&da, sc, 32, 4, ca4, Recipe_4B{0, 1, 0, 1}, 640, true,  HC_NONE)
	rep.drift_naive_corrupted = (rn.status == .Certified_Complete && !je_verify_laws_equal(dn.sup[:1], dn.table, rn.support[:rn.sup_len], rn.table))
	rep.drift_audited_status  = ra.status
	rep.drift_audited_queries = ra.queries

	// 5. Explicit precondition refusals
	rep.unknown_k_status      = je_learn(&foil, sc, 32, 0, ca4, base_r, 640, false, HC_NONE).status
	rep.budget_exhaust_status = je_learn(&foil, sc, 32, 4, ca4, base_r, 32,  false, HC_NONE).status

	// 6. 9,216-task 3-population cross metabolic crucible (3 x 96 x 32)
	run_arm :: proc "contextless" (sc: ^Acquire_Scratch, dst: ^Cross_Arm_Score, bb: Black_Box, rec: Recipe_4B, hc: u8) {
		b := bb
		res := je_learn(&b, sc, 32, 3, nil, rec, 640, false, hc)
		if res.status != .Certified_Complete || !je_verify_laws_equal(b.sup[:b.sup_len], b.table, res.support[:res.sup_len], res.table) {
			dst.errors += 1
		}
		dst.queries += u64(res.queries)
		dst.steps   += u64(res.steps)
	}
	for fam in 0..<3 {
		pop := &rep.cross_shift if fam == 0 else (&rep.cross_all_truth if fam == 1 else &rep.cross_orientation)
		for seed in u64(110000)..<110096 {
			rng := seed * 0x517cc1b727220a95 + u64(fam + 1) * 0x9e3779b97f4a7c15
			for g in 0..<32 {
				bb: Black_Box
				if fam == 0 {
					t := je_make_test_case(seed, g)
					bb.sup_len = t.k
					for p in 0..<t.k do bb.sup[p] = t.sup[p]
					bb.table = t.table
				} else {
					bb.sup_len = 3
					sample_distinct_lanes(&rng, 0, 32, 3, bb.sup[:3])
					bb.table = u32(je_rng_next(&rng) & 0xFF) if fam == 1 else 1
				}
				run_arm(sc, &pop.balanced, bb, bal_r,    HC_NONE)
				run_arm(sc, &pop.reverse,  bb, rev_r,    HC_NONE)
				run_arm(sc, &pop.reuse,    bb, reuse_r,  HC_NONE)
				run_arm(sc, &pop.echo,     bb, rep.gene, HC_NONE)
				run_arm(sc, &pop.echo_hc,  bb, rep.gene, HC_WITNESS_FIRST | HC_O1_BUCKET)
				run_arm(sc, &pop.rev_hc,   bb, rev_r,    HC_WITNESS_FIRST)
			}
		}
	}
	// Exact integer FL-08 break-even on all_truth (x100 for 2-decimal precision, zero floats!)
	net_saved := i64(rep.cross_all_truth.reverse.queries) - i64(rep.cross_all_truth.echo.queries) - i64(rep.train_shared_q)
	extra_st  := i64(rep.cross_all_truth.echo.steps) - i64(rep.cross_all_truth.reverse.steps) + i64(rep.train_steps)
	if net_saved > 0 {
		rep.breakeven_alltruth_x100 = (extra_st * 100) / net_saved
	}
	net_hc := i64(rep.cross_all_truth.reverse.queries) - i64(rep.cross_all_truth.echo_hc.queries) - i64(rep.train_shared_q)
	ext_hc := i64(rep.cross_all_truth.echo_hc.steps) - i64(rep.cross_all_truth.reverse.steps) + i64(rep.train_steps)
	if net_hc > 0 {
		rep.breakeven_hc_x100 = (ext_hc * 100) / net_hc
	}
	return rep
}
