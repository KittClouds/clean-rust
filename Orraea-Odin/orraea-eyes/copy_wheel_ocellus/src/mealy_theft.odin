package copy_wheel_ocellus

// ============================================================================
// Blade 3: Active Chow W-Method Mealy L* (with Rivest-Schapire Binary-Search
// Counterexample Distillation!) + Exact Integer Counter-Policy Bellman DP +
// Passive No-Reset Guarded Merger (mallabor-a002 P6 control).
// Zero floats, zero heap allocations.
// ============================================================================

mealy_run_word :: proc "contextless" (m: ^Mealy_Model, word: []u8, out_seq: []u8) -> int {
	q := m.init_state
	n := min(len(word), len(out_seq))
	for i in 0 ..< n {
		a := word[i]
		out_seq[i] = m.out[q][a]
		q = m.trans[q][a]
	}
	return n
}

mealy_last_output :: proc "contextless" (m: ^Mealy_Model, word: []u8) -> u8 {
	if len(word) == 0 {
		return 0
	}
	q := m.init_state
	for i in 0 ..< len(word) - 1 {
		q = m.trans[q][word[i]]
	}
	return m.out[q][word[len(word) - 1]]
}

// Fang's canonical 4-state X1 Piton Thief (hidden cooldown state q3).
make_piton_thief_mealy :: proc "contextless" () -> Mealy_Model {
	m := Mealy_Model{n_states = 4, n_inputs = 3, init_state = 0}
	m.trans[0] = {0, 1, 0, 0}
	m.trans[1] = {2, 2, 0, 0}
	m.trans[2] = {0, 0, 3, 0}
	m.trans[3] = {0, 0, 0, 0}
	m.out[0]   = {0, 0, 0, 0}
	m.out[1]   = {0, 0, 0, 0}
	m.out[2]   = {1, 1, 2, 0}
	m.out[3]   = {0, 0, 0, 0}
	return m
}

fang_piton_reward :: #force_inline proc "contextless" (action, thief_out: u8) -> i64 {
	_ = action
	if thief_out == 2 {
		return 15 // CAUGHT_RED_HANDED
	}
	if thief_out == 1 {
		return -10 // STEAL_PITON
	}
	return -1 // tick cost
}

MAX_WORD_LEN :: 12
MAX_S_WORDS  :: 64
MAX_E_WORDS  :: 48

Mealy_Word :: struct {
	len:  u8,
	data: [MAX_WORD_LEN]u8,
}

@(private)
word_concat :: proc "contextless" (a, b: Mealy_Word) -> (Mealy_Word, bool) {
	if int(a.len) + int(b.len) > MAX_WORD_LEN {
		return {}, false
	}
	out := a
	for i in 0 ..< int(b.len) {
		out.data[int(a.len) + i] = b.data[i]
	}
	out.len = a.len + b.len
	return out, true
}

@(private)
word_append :: proc "contextless" (a: Mealy_Word, sym: u8) -> (Mealy_Word, bool) {
	if int(a.len) + 1 > MAX_WORD_LEN {
		return {}, false
	}
	out := a
	out.data[a.len] = sym
	out.len = a.len + 1
	return out, true
}

@(private)
word_prepend :: proc "contextless" (sym: u8, a: Mealy_Word) -> (Mealy_Word, bool) {
	if int(a.len) + 1 > MAX_WORD_LEN {
		return {}, false
	}
	out: Mealy_Word
	out.data[0] = sym
	for i in 0 ..< int(a.len) {
		out.data[1 + i] = a.data[i]
	}
	out.len = a.len + 1
	return out, true
}

@(private)
word_eq :: #force_inline proc "contextless" (a, b: Mealy_Word) -> bool {
	if a.len != b.len {
		return false
	}
	for i in 0 ..< int(a.len) {
		if a.data[i] != b.data[i] {
			return false
		}
	}
	return true
}

// Active Chow W-Method Mealy L* learner with Rivest-Schapire binary-search
// counterexample distillation (Expansion #1: adds 1 minimal distinguishing suffix
// per counterexample instead of all |ce| suffixes!).
lstar_mealy_wmethod :: proc "contextless" (
	teacher:     ^Mealy_Model,
	extra_depth: int = 2,
	max_rounds:  int = 64,
) -> (hyp: Mealy_Model, queries: u32, ok: bool) {
	if teacher == nil || teacher.n_inputs == 0 || teacher.n_inputs > MAX_MEALY_IN {
		return {}, 0, false
	}
	n_in := int(teacher.n_inputs)
	s_list: [MAX_S_WORDS]Mealy_Word
	e_list: [MAX_E_WORDS]Mealy_Word
	s_cnt := 1 // s_list[0] = empty word
	e_cnt := 0
	for a in 0 ..< n_in {
		e_list[e_cnt] = Mealy_Word{len = 1}
		e_list[e_cnt].data[0] = u8(a)
		e_cnt += 1
	}

	// Helpers
	row_of :: proc "contextless" (teacher: ^Mealy_Model, u: Mealy_Word, e_list: ^[MAX_E_WORDS]Mealy_Word, e_cnt: int, queries: ^u32) -> [MAX_E_WORDS]u8 {
		r: [MAX_E_WORDS]u8
		for ei in 0 ..< e_cnt {
			w, ok_c := word_concat(u, e_list[ei])
			if ok_c {
				r[ei] = mealy_last_output(teacher, w.data[:w.len])
				queries^ += 1
			}
		}
		return r
	}
	rows_eq :: proc "contextless" (a, b: [MAX_E_WORDS]u8, e_cnt: int) -> bool {
		for i in 0 ..< e_cnt {
			if a[i] != b[i] {
				return false
			}
		}
		return true
	}

	for _ in 0 ..< max_rounds {
		// 1. Closure & Consistency
		changed := true
		for changed {
			changed = false
			s_rows: [MAX_S_WORDS][MAX_E_WORDS]u8
			for i in 0 ..< s_cnt {
				s_rows[i] = row_of(teacher, s_list[i], &e_list, e_cnt, &queries)
			}
			// Closure
			for i := 0; i < s_cnt; i += 1 {
				for a in 0 ..< n_in {
					ua, ok_a := word_append(s_list[i], u8(a))
					if !ok_a {
						continue
					}
					ru := row_of(teacher, ua, &e_list, e_cnt, &queries)
					matched := false
					for j in 0 ..< s_cnt {
						if rows_eq(ru, s_rows[j], e_cnt) {
							matched = true
							break
						}
					}
					if !matched {
						if s_cnt >= MAX_S_WORDS {
							return {}, queries, false
						}
						s_list[s_cnt] = ua
						s_rows[s_cnt] = ru
						s_cnt += 1
						changed = true
					}
				}
			}
			// Consistency
			for i in 0 ..< s_cnt {
				if changed {
					break
				}
				for j := i + 1; j < s_cnt; j += 1 {
					if !rows_eq(s_rows[i], s_rows[j], e_cnt) {
						continue
					}
					for a in 0 ..< n_in {
						u1, ok1 := word_append(s_list[i], u8(a))
						u2, ok2 := word_append(s_list[j], u8(a))
						if !ok1 || !ok2 {
							continue
						}
						r1 := row_of(teacher, u1, &e_list, e_cnt, &queries)
						r2 := row_of(teacher, u2, &e_list, e_cnt, &queries)
						if !rows_eq(r1, r2, e_cnt) {
							for ei in 0 ..< e_cnt {
								if r1[ei] != r2[ei] {
									ne, ok_e := word_prepend(u8(a), e_list[ei])
									if ok_e && e_cnt < MAX_E_WORDS {
										dup := false
										for ek in 0 ..< e_cnt {
											if word_eq(e_list[ek], ne) {
												dup = true
												break
											}
										}
										if !dup {
											e_list[e_cnt] = ne
											e_cnt += 1
											changed = true
										}
									}
									break
								}
							}
							if changed {
								break
							}
						}
					}
					if changed {
						break
					}
				}
			}
		}

		// 2. Build canonical minimal hypothesis Mealy machine
		reps: [MAX_MEALY_Q]Mealy_Word
		rep_rows: [MAX_MEALY_Q][MAX_E_WORDS]u8
		q_cnt := 0
		for i in 0 ..< s_cnt {
			ri := row_of(teacher, s_list[i], &e_list, e_cnt, &queries)
			found := false
			for q in 0 ..< q_cnt {
				if rows_eq(ri, rep_rows[q], e_cnt) {
					found = true
					break
				}
			}
			if !found {
				if q_cnt >= MAX_MEALY_Q {
					return {}, queries, false
				}
				reps[q_cnt] = s_list[i]
				rep_rows[q_cnt] = ri
				q_cnt += 1
			}
		}
		hyp = Mealy_Model{n_states = u8(q_cnt), n_inputs = u8(n_in)}
		r0 := row_of(teacher, Mealy_Word{}, &e_list, e_cnt, &queries)
		for q in 0 ..< q_cnt {
			if rows_eq(r0, rep_rows[q], e_cnt) {
				hyp.init_state = u8(q)
				break
			}
		}
		for q in 0 ..< q_cnt {
			for a in 0 ..< n_in {
				sa, _ := word_append(reps[q], u8(a))
				hyp.out[q][a] = mealy_last_output(teacher, sa.data[:sa.len])
				queries += 1
				rsa := row_of(teacher, sa, &e_list, e_cnt, &queries)
				for q2 in 0 ..< q_cnt {
					if rows_eq(rsa, rep_rows[q2], e_cnt) {
						hyp.trans[q][a] = u8(q2)
						break
					}
				}
			}
		}

		// 3. Chow's W-Method equivalence oracle: test s + mid(len 1..extra_depth) + e
		ce: Mealy_Word
		found_ce := false
		for depth := 1; depth <= extra_depth && !found_ce; depth += 1 {
			total_mids := 1
			for _ in 0 ..< depth {
				total_mids *= n_in
			}
			for qi in 0 ..< q_cnt {
				if found_ce {
					break
				}
				for mc in 0 ..< total_mids {
					if found_ce {
						break
					}
					w := reps[qi]
					tmp := mc
					ok_w := true
					for _ in 0 ..< depth {
						sym := u8(tmp % n_in)
						tmp /= n_in
						wn, ok_a := word_append(w, sym)
						if !ok_a {
							ok_w = false
							break
						}
						w = wn
					}
					if !ok_w {
						continue
					}
					for ei in 0 ..< e_cnt {
						full, ok_f := word_concat(w, e_list[ei])
						if !ok_f {
							continue
						}
						t_out := mealy_last_output(teacher, full.data[:full.len])
						queries += 1
						h_out := mealy_last_output(&hyp, full.data[:full.len])
						if t_out != h_out {
							ce = full
							found_ce = true
							break
						}
					}
				}
			}
		}
		if !found_ce {
			return hyp, queries, true
		}

		// 4. Rivest-Schapire binary-search counterexample distillation:
		//    Find minimal suffix d such that running prefix through hyp lands in a state
		//    disagreeing with teacher on suffix d, and add ONLY that 1 suffix to E!
		added_rs := false
		if ce.len >= 2 {
			// Helper: evaluate teacher(access(hyp_state(ce[:pos])) + ce[pos:])
			lo := 0
			hi := int(ce.len) - 1
			eval_split :: proc "contextless" (teacher: ^Mealy_Model, hyp: ^Mealy_Model, reps: ^[MAX_MEALY_Q]Mealy_Word, ce: Mealy_Word, pos: int, queries: ^u32) -> bool {
				q := hyp.init_state
				for i in 0 ..< pos {
					q = hyp.trans[q][ce.data[i]]
				}
				suf: Mealy_Word
				for i := pos; i < int(ce.len); i += 1 {
					suf.data[i - pos] = ce.data[i]
				}
				suf.len = u8(int(ce.len) - pos)
				probe, ok_p := word_concat(reps[q], suf)
				if !ok_p {
					return false
				}
				to := mealy_last_output(teacher, probe.data[:probe.len])
				queries^ += 1
				ho := mealy_last_output(hyp, probe.data[:probe.len])
				return to == ho
			}
			for lo + 1 < hi {
				mid := (lo + hi) / 2
				if eval_split(teacher, &hyp, &reps, ce, mid, &queries) {
					hi = mid
				} else {
					lo = mid
				}
			}
			// Distinguishing suffix is ce[hi:] (or ce[lo:] if hi==ce.len-1 agrees differently).
			suf: Mealy_Word
			start_p := hi
			for i := start_p; i < int(ce.len); i += 1 {
				suf.data[i - start_p] = ce.data[i]
			}
			suf.len = u8(int(ce.len) - start_p)
			if suf.len > 0 && e_cnt < MAX_E_WORDS {
				dup := false
				for ek in 0 ..< e_cnt {
					if word_eq(e_list[ek], suf) {
						dup = true
						break
					}
				}
				if !dup {
					e_list[e_cnt] = suf
					e_cnt += 1
					added_rs = true
				}
			}
		}
		if !added_rs {
			// Fallback: add shortest unseen suffix of ce.
			for k := 1; k <= int(ce.len) && e_cnt < MAX_E_WORDS; k += 1 {
				suf: Mealy_Word
				for i in 0 ..< k {
					suf.data[i] = ce.data[int(ce.len) - k + i]
				}
				suf.len = u8(k)
				dup := false
				for ek in 0 ..< e_cnt {
					if word_eq(e_list[ek], suf) {
						dup = true
						break
					}
				}
				if !dup {
					e_list[e_cnt] = suf
					e_cnt += 1
					break
				}
			}
		}
	}
	return hyp, queries, true
}

// Exact finite-horizon integer counter-policy Bellman DP over a stolen Mealy machine.
solve_counter_policy_dp :: proc "contextless" (
	m:       ^Mealy_Model,
	horizon: int,
	reward:  proc "contextless" (action, obs_out: u8) -> i64,
) -> (dp: DP_Policy, ok: bool) {
	if m == nil || m.n_states == 0 || m.n_states > MAX_MEALY_Q || horizon <= 0 || horizon > 32 {
		return dp, false
	}
	dp.horizon = u8(horizon)
	dp.n_states = m.n_states
	Q := int(m.n_states)
	n_in := int(m.n_inputs)
	for h := 1; h <= horizon; h += 1 {
		for q in 0 ..< Q {
			best_v := min(i64) / 4
			best_a: u8 = 0
			for a in 0 ..< n_in {
				o := m.out[q][a]
				qn := int(m.trans[q][a])
				val := reward(u8(a), o) + dp.v[h - 1][qn]
				if val > best_v {
					best_v = val
					best_a = u8(a)
				}
			}
			dp.v[h][q] = best_v
			dp.pi[h - 1][q] = best_a
		}
	}
	dp.opt_val = dp.v[horizon][int(m.init_state)]
	return dp, true
}

// Passive no-reset guarded merger (mallabor-a002 P6 control):
// Merges histories u, v IFF they share >= min_overlap observed suffixes with 0 disagreements.
Suffix_Obs :: struct {
	word:   u32, // packed suffix code
	has:    bool,
	output: u8,
}

guarded_can_merge :: proc "contextless" (obs_u, obs_v: []Suffix_Obs, min_overlap: int = 2) -> Passive_Merge_Status {
	common := 0
	for u in obs_u {
		if !u.has {
			continue
		}
		for v in obs_v {
			if !v.has || v.word != u.word {
				continue
			}
			common += 1
			if v.output != u.output {
				return .Suffix_Conflict
			}
		}
	}
	if common < min_overlap {
		return .Insufficient_Overlap
	}
	return .Guarded_Compatible
}
