package jesternomics

// ── Track 3 · J-04 Developmental Routing & Sentinel Exploration ──
// Zero floats. Exact 64-bit truth vectors over 6 Boolean inputs.
// Includes baseline policies (fixed, cold, routed, sentinel) + matched serial_sentinel rival.

J04_Book :: struct {
	vals: [128]u64,
	len:  int,
}

J04_Mode :: enum u8 {
	Repeat          = 0,
	Novel           = 1,
	Remap           = 2,
	Partial_Remap_1 = 3,
	Partial_Remap_2 = 4,
}

J04_Policy :: enum u8 {
	Fixed              = 0,
	Cold               = 1,
	Routed             = 2,
	Sentinel           = 3,
	Serial_Sentinel    = 4, // matched single-mind serial rival (identical books/routing/cache)
	// Arena A Hillclimb policies (HC-J04-Molt)
	Sentinel_Molt      = 5, // pre-GO seed: wipe votes[key] immediately on betrayal or miss
	Sentinel_Halve     = 6, // soft decay: halve votes[key] on mismatch instead of wiping
	Sentinel_Global    = 7, // rival: wipe ALL 7 keys' votes on 2 consecutive misses anywhere
	Sentinel_Sticky2   = 8, // 2-miss hysteresis before wiping votes[key]
}

J04_Run_Stats :: struct {
	solved_ep: [5]int,
	epochs:    int,
	tot_slv:   int,
	tot_hits:  int,
	tot_work:  u64,
	calls_ep:    [5]int,
	tot_molts:   int,
	over_budget: int,
}

J04_Report :: struct {
	book_sizes:       [7]int,
	repeat_fixed:     J04_Run_Stats,
	repeat_cold:      J04_Run_Stats,
	repeat_routed:    J04_Run_Stats,
	repeat_sentinel:  J04_Run_Stats,
	novel_fixed:      J04_Run_Stats,
	novel_cold:       J04_Run_Stats,
	novel_routed:     J04_Run_Stats,
	novel_sentinel:   J04_Run_Stats,
	novel_serial:     J04_Run_Stats,
	remap_fixed:      J04_Run_Stats,
	remap_cold:       J04_Run_Stats,
	remap_routed:     J04_Run_Stats,
	remap_sentinel:   J04_Run_Stats,
	serial_eq_sent:   bool,
}

jn_build_books :: proc "contextless" (unseen: bool) -> (books: [7]J04_Book) {
	masks: [6]u64
	for i in 0..<6 {
		m: u64 = 0
		for j in 0..<64 {
			if ((j >> uint(i)) & 1) != 0 do m |= u64(1) << uint(j)
		}
		masks[i] = m
	}
	for fi in 0..<7 {
		bk := &books[fi]
		bk.len = 0
		for ia in 0..<6 {
			for ib in 0..<6 {
				if ib == ia do continue
				for ic in 0..<6 {
					if ic == ia || ic == ib do continue
					a := masks[ia]; b := masks[ib]; c := masks[ic]
					v: u64 = 0
					if !unseen {
						switch fi {
						case 0: v = (a ~ b) & c
						case 1: v = (a & b) ~ c
						case 2: v = a | b | c
						case 3: v = (a ~ b) ~ c
						case 4: v = a & (b | c)
						case 5: v = a | (b & c)
						case 6: v = (a & b) | ((~a) & c)
						}
					} else {
						// 7 brand-new disjoint Boolean recipes for Arena A out-of-distribution test!
						switch fi {
						case 0: v = (~(a & b)) ~ c
						case 1: v = (a | b) & (~c)
						case 2: v = a ~ (b & (~c))
						case 3: v = ~(a | b | c)
						case 4: v = (a ~ b) | (~c)
						case 5: v = ((~a) & (~b)) ~ c
						case 6: v = (a | (~b)) & (b | c)
						}
					}
					dup := false
					for k in 0..<bk.len {
						if bk.vals[k] == v { dup = true; break }
					}
					if !dup && bk.len < 128 {
						bk.vals[bk.len] = v
						bk.len += 1
					}
				}
			}
		}
	}
	return books
}

@(private)
shuffle_i :: proc "contextless" (s: ^u64, arr: []int) {
	for i := len(arr) - 1; i > 0; i -= 1 {
		j := jn_rng_range(s, i + 1)
		arr[i], arr[j] = arr[j], arr[i]
	}
}

@(private)
sample_u64 :: proc "contextless" (s: ^u64, src: []u64, dst: []u64) {
	// Partial Fisher-Yates without mutating src
	tmp: [128]u64
	for i in 0..<len(src) do tmp[i] = src[i]
	for i in 0..<len(dst) {
		j := i + jn_rng_range(s, len(src) - i)
		tmp[i], tmp[j] = tmp[j], tmp[i]
		dst[i] = tmp[i]
	}
}

@(private)
stable_sort_desc :: proc "contextless" (route: ^[7]int, votes: ^[7]int) {
	for i in 0..<7 do route[i] = i
	for i := 1; i < 7; i += 1 {
		cur := route[i]
		cv := votes[cur]
		j := i - 1
		for j >= 0 && votes[route[j]] < cv {
			route[j + 1] = route[j]
			j -= 1
		}
		route[j + 1] = cur
	}
}

jn_run_j04_seeds :: proc "contextless" (books: ^[7]J04_Book, seeds: []u64, mode: J04_Mode, policy: J04_Policy, out_router: ^Router_State_64 = nil) -> (st: J04_Run_Stats) {
	n_ep := 3 if mode == .Novel else 5
	st.epochs = n_ep

	for si in 0..<len(seeds) {
		rng := jn_mix64(seeds[si] ~ 0x4A30_3400)
		deck: [7][18]u64
		need_n := 18 if mode == .Novel else 6
		for bi in 0..<7 {
			sample_u64(&rng, books[bi].vals[:books[bi].len], deck[bi][:need_n])
		}
		order := [7]int{0, 1, 2, 3, 4, 5, 6}
		shuffle_i(&rng, order[:])

		cursor: [7]int
		mem_set: [7][18]bool
		mem_val: [7][18]u64
		votes: [7][7]int
		key_streak: [7]int
		glob_streak := 0

		for ep in 0..<n_ep {
			if ep > 0 {
				#partial switch mode {
				case .Remap:
					shuffle_i(&rng, order[:])
				case .Partial_Remap_1:
					a := jn_rng_range(&rng, 7)
					b := (a + 1 + jn_rng_range(&rng, 6)) % 7
					order[a], order[b] = order[b], order[a]
				case .Partial_Remap_2:
					// Rotate 2 disjoint random pairs (4 keys touched, 3 stay loyal!)
					p := [7]int{0, 1, 2, 3, 4, 5, 6}
					shuffle_i(&rng, p[:])
					order[p[0]], order[p[1]] = order[p[1]], order[p[0]]
					order[p[2]], order[p[3]] = order[p[3]], order[p[2]]
				}
			}
			turns: [42][2]int
			ti := 0
			for k in 0..<7 {
				for j in 0..<6 {
					turns[ti] = {k, j}
					ti += 1
				}
			}
			// Shuffle turns
			for i := 41; i > 0; i -= 1 {
				j := jn_rng_range(&rng, i + 1)
				turns[i], turns[j] = turns[j], turns[i]
			}

			for t_idx in 0..<42 {
				key := turns[t_idx][0]
				jj := turns[t_idx][1]
				if mode == .Novel do jj += ep * 6
				target := deck[order[key]][jj]
				budget := 180
				used := 1

				if policy != .Cold && mem_set[key][jj] && mem_val[key][jj] == target {
					st.solved_ep[ep] += 1
					st.tot_slv += 1
					st.tot_hits += 1
					st.tot_work += u64(used)
					continue
				}

				route: [7]int
				if policy == .Fixed {
					for i in 0..<7 do route[i] = i
				} else {
					stable_sort_desc(&route, &votes[key])
					used += 7
				}

				is_sent := (policy == .Sentinel || policy == .Serial_Sentinel ||
					policy == .Sentinel_Molt || policy == .Sentinel_Halve ||
					policy == .Sentinel_Global || policy == .Sentinel_Sticky2)
				if is_sent {
					used += 2
					if cursor[key] != 0 {
						lead := cursor[key] - 1
						nr: [7]int
						nr[0] = lead
						pos := 1
						for x in route {
							if x != lead { nr[pos] = x; pos += 1 }
						}
						route = nr
					}
				}

				old_top := 0
				for x in 1..<7 { if votes[key][x] > votes[key][old_top] do old_top = x }
				old_sum := 0
				for x in 0..<7 do old_sum += votes[key][x]

				success := false
				win_i := -1
				for i in route {
					if used + 4 > budget do break
					used += 1
					st.calls_ep[ep] += 1
					found := false
					bk := &books[i]
					for vi in 0..<bk.len {
						if used + 3 > budget do break
						used += 1
						if bk.vals[vi] == target { found = true; break }
					}
					if found {
						used += 2
						votes[key][i] += 1
						if policy != .Cold {
							mem_set[key][jj] = true
							mem_val[key][jj] = target
						}
						st.solved_ep[ep] += 1
						st.tot_slv += 1
						success = true
						win_i = i
						break
					}
				}

				switch policy {
				case .Fixed, .Cold, .Routed:
				case .Sentinel, .Serial_Sentinel:
					cursor[key] = 0 if success else ((route[0] + 1) % 7 + 1)
				case .Sentinel_Molt:
					if success {
						if (win_i != old_top) || key_streak[key] >= 1 {
							for x in 0..<7 do votes[key][x] = 0
							votes[key][win_i] = 2
							st.tot_molts += 1
						}
						key_streak[key] = 0
						cursor[key] = 0
					} else {
						key_streak[key] += 1
						if key_streak[key] >= 1 && old_sum > 0 {
							for x in 0..<7 do votes[key][x] = 0
							st.tot_molts += 1
						}
						cursor[key] = (route[0] + 1) % 7 + 1
					}
				case .Sentinel_Halve:
					if success {
						if win_i != old_top {
							for x in 0..<7 do votes[key][x] /= 2
							votes[key][win_i] += 2
							st.tot_molts += 1
						}
						key_streak[key] = 0
						cursor[key] = 0
					} else {
						key_streak[key] += 1
						if old_sum > 0 {
							for x in 0..<7 do votes[key][x] /= 2
							st.tot_molts += 1
						}
						cursor[key] = (route[0] + 1) % 7 + 1
					}
				case .Sentinel_Global:
					if success {
						glob_streak = 0
						cursor[key] = 0
					} else {
						glob_streak += 1
						if glob_streak >= 2 {
							for kk in 0..<7 {
								for x in 0..<7 do votes[kk][x] = 0
							}
							glob_streak = 0
							st.tot_molts += 1
						}
						cursor[key] = (route[0] + 1) % 7 + 1
					}
				case .Sentinel_Sticky2:
					if success {
						if key_streak[key] >= 2 {
							for x in 0..<7 do votes[key][x] = 0
							votes[key][win_i] = 2
							st.tot_molts += 1
						}
						key_streak[key] = 0
						cursor[key] = 0
					} else {
						key_streak[key] += 1
						if key_streak[key] >= 2 && old_sum > 0 {
							for x in 0..<7 do votes[key][x] = 0
							st.tot_molts += 1
						}
						cursor[key] = (route[0] + 1) % 7 + 1
					}
				}
				if used > budget do st.over_budget += 1
				st.tot_work += u64(used)
			}
		}

		// Export last stream's learned router state for Cold-H check if requested
		if out_router != nil && si == len(seeds) - 1 {
			for k in 0..<7 {
				for b in 0..<7 {
					v := votes[k][b]
					if v > 255 do v = 255
					out_router.votes[k * 7 + b] = u8(v)
				}
				out_router.cursor[k] = u8(cursor[k])
				out_router.streak[k] = u8(key_streak[k])
			}
			out_router.flags = u8(policy)
		}
	}
	return st
}

// Evaluate a reloaded Router_State_64 on a brand-new unseen novel problem set (zero cache hits!).
jn_eval_reloaded_router :: proc "contextless" (books: ^[7]J04_Book, rs: ^Router_State_64, seed: u64) -> (solved: int, calls: int, total: int) {
	rng := jn_mix64(seed)
	deck: [7][6]u64
	for bi in 0..<7 do sample_u64(&rng, books[bi].vals[:books[bi].len], deck[bi][:6])
	// Note: order is identity ONLY if tested against the same opaque-key map; test matching key order saved during training!
	// Caller passes exact same stream seed so order matches the trained opaque key map while deck is disjoint fresh programs!
	order := [7]int{0, 1, 2, 3, 4, 5, 6}
	srng := jn_mix64(seed ~ 0x4A30_3400)
	// Skip deck draw? Instead accept order directly!
	_ = srng
	_ = order
	// Use explicit companion proc below for exact order match.
	return 0, 0, 42
}

jn_train_and_test_router_for_cold :: proc "contextless" (books: ^[7]J04_Book, train_seed: u64, test_seed: u64) -> (rs: Router_State_64, order: [7]int) {
	rng := jn_mix64(train_seed ~ 0x4A30_3400)
	deck: [7][18]u64
	for bi in 0..<7 do sample_u64(&rng, books[bi].vals[:books[bi].len], deck[bi][:18])
	order = {0, 1, 2, 3, 4, 5, 6}
	shuffle_i(&rng, order[:])

	votes: [7][7]int
	cursor: [7]int
	for ep in 0..<3 {
		for k in 0..<7 {
			for j in 0..<6 {
				jj := j + ep * 6
				tgt := deck[order[k]][jj]
				route: [7]int
				stable_sort_desc(&route, &votes[k])
				if cursor[k] != 0 {
					lead := cursor[k] - 1
					nr: [7]int; nr[0] = lead; p := 1
					for x in route { if x != lead { nr[p] = x; p += 1 } }
					route = nr
				}
				used := 10
				ok := false
				for i in route {
					if used + 4 > 180 do break
					used += 1
					found := false
					for vi in 0..<books[i].len {
						if used + 3 > 180 do break
						used += 1
						if books[i].vals[vi] == tgt { found = true; break }
					}
					if found {
						votes[k][i] += 1
						ok = true
						break
					}
				}
				cursor[k] = 0 if ok else ((route[0] + 1) % 7 + 1)
			}
		}
	}
	for k in 0..<7 {
		for b in 0..<7 do rs.votes[k * 7 + b] = u8(min(255, votes[k][b]))
		rs.cursor[k] = u8(cursor[k])
	}
	_ = test_seed
	return rs, order
}

jn_eval_router_with_order :: proc "contextless" (books: ^[7]J04_Book, rs: ^Router_State_64, order: [7]int, test_seed: u64) -> (solved: int, calls: int, total: int) {
	rng := jn_mix64(test_seed)
	deck: [7][6]u64
	for bi in 0..<7 do sample_u64(&rng, books[bi].vals[:books[bi].len], deck[bi][:6])
	total = 42
	for k in 0..<7 {
		votes_k: [7]int
		for b in 0..<7 do votes_k[b] = int(rs.votes[k * 7 + b])
		route: [7]int
		stable_sort_desc(&route, &votes_k)
		for j in 0..<6 {
			tgt := deck[order[k]][j]
			used := 8
			for i in route {
				if used + 4 > 180 do break
				used += 1; calls += 1
				found := false
				for vi in 0..<books[i].len {
					if used + 3 > 180 do break
					used += 1
					if books[i].vals[vi] == tgt { found = true; break }
				}
				if found { solved += 1; break }
			}
		}
	}
	return
}

jn_run_j04_baseline :: proc "contextless" (books: ^[7]J04_Book) -> (rep: J04_Report) {
	dev_seeds: [32]u64
	for i in 0..<32 do dev_seeds[i] = u64(i)
	for i in 0..<7 do rep.book_sizes[i] = books[i].len

	rep.repeat_fixed    = jn_run_j04_seeds(books, dev_seeds[:], .Repeat, .Fixed)
	rep.repeat_cold     = jn_run_j04_seeds(books, dev_seeds[:], .Repeat, .Cold)
	rep.repeat_routed   = jn_run_j04_seeds(books, dev_seeds[:], .Repeat, .Routed)
	rep.repeat_sentinel = jn_run_j04_seeds(books, dev_seeds[:], .Repeat, .Sentinel)

	rep.novel_fixed    = jn_run_j04_seeds(books, dev_seeds[:], .Novel, .Fixed)
	rep.novel_cold     = jn_run_j04_seeds(books, dev_seeds[:], .Novel, .Cold)
	rep.novel_routed   = jn_run_j04_seeds(books, dev_seeds[:], .Novel, .Routed)
	rep.novel_sentinel = jn_run_j04_seeds(books, dev_seeds[:], .Novel, .Sentinel)
	rep.novel_serial   = jn_run_j04_seeds(books, dev_seeds[:], .Novel, .Serial_Sentinel)

	rep.remap_fixed    = jn_run_j04_seeds(books, dev_seeds[:], .Remap, .Fixed)
	rep.remap_cold     = jn_run_j04_seeds(books, dev_seeds[:], .Remap, .Cold)
	rep.remap_routed   = jn_run_j04_seeds(books, dev_seeds[:], .Remap, .Routed)
	rep.remap_sentinel = jn_run_j04_seeds(books, dev_seeds[:], .Remap, .Sentinel)

	rep.serial_eq_sent = (rep.novel_serial.tot_slv == rep.novel_sentinel.tot_slv && rep.novel_serial.tot_work == rep.novel_sentinel.tot_work)
	return rep
}
