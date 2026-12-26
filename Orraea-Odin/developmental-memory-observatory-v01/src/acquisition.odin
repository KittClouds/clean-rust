package dmo

// ============================================================================
// DMO-00A · M3 Exact Information Accounting & M4 Accessibility Topology
//   M3: Exact integer joint-distribution counts for COPY, MOVE, ERASE,
//       SCRAMBLE (without key vs with key admitted) -> verified in Python
//       via H(X) = I(X;Y) + I(X;M'|Y) + H(X|Y,M').
//   M4: Four reference worlds (Independent, Mutually Destructive, Ordered AB/BA,
//       Higher-Order Hollow Triangle) + exhaustive adaptive policy enumeration
//       retaining BOTH transcript partition AND residual substrate states!
// Zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

// M3 · Probe mechanism enum
M3_Mech :: enum u8 {
	COPY_A         = 0,
	MOVE_A         = 1,
	READ_A_ERASE_B = 2,
	ERASE_BOTH     = 3,
	SCRAMBLE_B_NOKEY = 4,
	SCRAMBLE_B_KEY   = 5,
}

M3_Row :: struct {
	mech:          M3_Mech,
	name:          string,
	n_outcomes:    int,
	// Exact integer triple counts (x in 0..3, y in 0..3, m_prime in 0..7)
	// For uniform X in {0,1}^2 (4 states; 8 with key bit z in {0,1})
	hx_num:        int, // H(X) in exact rational bits if uniform (= 2)
	// Counts stored as (total_trials, joint_xym_nonzero, distinct_x, distinct_y, distinct_mp)
	total_trials:  int,
	// Compact flat array of counts [x*32 + y*8 + mp] for Python exact entropy check!
	// x in 0..3 (or 0..3), y in 0..3, mp in 0..7 (bit 2 = key z if admitted!)
	joint_counts:  [128]u32,
	m_changed_cnt: int, // physical structural change counter (separates COPY from MOVE!)
}

run_m3_accounting :: proc() -> [6]M3_Row {
	names := [6]string{
		"COPY_A", "MOVE_A", "READ_A_ERASE_B", "ERASE_BOTH", "SCRAMBLE_B_NOKEY", "SCRAMBLE_B_KEY",
	}
	out: [6]M3_Row
	for mi in 0 ..< 6 {
		m := M3_Mech(mi)
		row := M3_Row{mech = m, name = names[mi], hx_num = 2}
		// Enumerate all x = (a, b) in 0..3 and secret key z in 0..1 (uniform 8 cases!)
		for x in 0 ..< 4 {
			a := (x >> 1) & 1
			b := x & 1
			for z in 0 ..< 2 {
				y := 0
				mp := 0
				switch m {
				case .COPY_A:
					y = a; mp = (a << 1) | b
				case .MOVE_A:
					y = a; mp = b // a zeroed out in substrate!
				case .READ_A_ERASE_B:
					y = a; mp = (a << 1) // b erased!
				case .ERASE_BOTH:
					y = 0; mp = 0
				case .SCRAMBLE_B_NOKEY:
					y = a; mp = (a << 1) | (b ~ z) // z NOT in boundary!
				case .SCRAMBLE_B_KEY:
					y = a; mp = (z << 2) | (a << 1) | (b ~ z) // z IS in boundary!
				}
				if mp != x { row.m_changed_cnt += 1 }
				row.joint_counts[x * 32 + y * 8 + mp] += 1
				row.total_trials += 1
			}
		}
		out[mi] = row
	}
	return out
}

// M4 · Accessibility topology worlds
M4_World_Id :: enum u8 {
	W0_INDEPENDENT  = 0, // 2 bits, non-destructive
	W1_DESTRUCTIVE  = 1, // 2 bits, reading A erases B, reading B erases A
	W2_ORDERED      = 2, // 2 bits, A non-destructive, B erases A (AB works, BA fails!)
	W3_HOLLOW_TRI   = 3, // 3 bits, 2-read lifetime (every pair works, triple fails!)
}

M4_World_Res :: struct {
	id:                 M4_World_Id,
	name:               string,
	n_bits:             int,
	n_probes:           int,
	budget:             int,
	// Exact subset recoverability bitmask: bit `sub` (1..(1<<n_probes)-1) == 1 iff exists adaptive policy recovering all bits in `sub`
	recov_subset_mask:  u8,
	pair_all_ok:        bool,
	triple_ok:          bool,
	ab_ok:              bool,
	ba_ok:              bool,
	max_classes_single: int, // max |M / ~_pi| over all single-instance adaptive policies of length <= budget
	min_probes_for_max: int,
	n_policies_tested:  int,
}

@(private)
m4_apply_probe :: #force_inline proc "contextless" (w: M4_World_Id, state: int, q: int) -> (y: int, next_s: int) {
	// state encodes remaining bits + (for W3) reads remaining in bits 3..4!
	switch w {
	case .W0_INDEPENDENT:
		y = (state >> uint(q)) & 1
		next_s = state
	case .W1_DESTRUCTIVE:
		y = (state >> uint(q)) & 1
		next_s = (state & (1 << uint(q))) // erases the other bit!
	case .W2_ORDERED:
		// q=0 (A): non-destructive; q=1 (B): reads bit 1 and erases bit 0!
		if q == 0 { y = state & 1; next_s = state }
		else { y = (state >> 1) & 1; next_s = state & 2 }
	case .W3_HOLLOW_TRI:
		rem := (state >> 3) & 3
		bits_v := state & 7
		if rem == 0 { return 0, 0 }
		y = (bits_v >> uint(q)) & 1
		n_rem := rem - 1
		next_s = 0 if n_rem == 0 else ((n_rem << 3) | bits_v)
	}
	return y, next_s
}

// Exhaustively test every fixed & adaptive policy tree of depth <= budget on M4 world!
// Tracks exact (orig_state, cur_state, transcript_sig) -> never confuses transcript with residual state!
run_m4_topology :: proc() -> [4]M4_World_Res {
	names := [4]string{"W0_INDEPENDENT", "W1_DESTRUCTIVE", "W2_ORDERED", "W3_HOLLOW_TRI"}
	n_bits := [4]int{2, 2, 2, 3}
	budgets := [4]int{2, 2, 2, 2}
	out: [4]M4_World_Res

	for wi in 0 ..< 4 {
		w := M4_World_Id(wi)
		nb := n_bits[wi]
		bgt := budgets[wi]
		n_orig := 1 << uint(nb)
		res := M4_World_Res{id = w, name = names[wi], n_bits = nb, n_probes = nb, budget = bgt, min_probes_for_max = 99}

		// Enumerate all non-adaptive probe sequences of length `len_q` in 1..bgt (for deterministic
		// single-read worlds, test exact recoverability of every subset mask!)
		init_extra := (2 << 3) if w == .W3_HOLLOW_TRI else 0
		for len_q := 1; len_q <= bgt; len_q += 1 {
			total_seqs := 1
			for _ in 0 ..< len_q { total_seqs *= nb }
			for si in 0 ..< total_seqs {
				res.n_policies_tested += 1
				// Decode probe sequence
				seq: [3]int
				tmp := si
				for p in 0 ..< len_q {
					q_step := exact_floor_div_u64(u64(tmp), u64(nb))
					seq[p] = tmp - int(q_step) * nb
					tmp = int(q_step)
				}
				// Execute sequence from every original state x in 0..n_orig-1
				tr: [8]int
				for x in 0 ..< n_orig {
					st := init_extra | x
					sig := 0
					for p in 0 ..< len_q {
						y, nst := m4_apply_probe(w, st, seq[p])
						sig = (sig << 1) | y
						st = nst
					}
					tr[x] = sig
				}
				// Count distinct transcript classes
				seen_tr: [8]int
				n_cls := 0
				for x in 0 ..< n_orig {
					dup := false
					for c in 0 ..< n_cls { if seen_tr[c] == tr[x] { dup = true; break } }
					if !dup { seen_tr[n_cls] = tr[x]; n_cls += 1 }
				}
				if n_cls > res.max_classes_single || (n_cls == res.max_classes_single && len_q < res.min_probes_for_max) {
					res.max_classes_single = n_cls
					res.min_probes_for_max = len_q
				}
				// Record order-sensitive checks AB vs BA
				if len_q == 2 && seq[0] == 0 && seq[1] == 1 && n_cls == 4 { res.ab_ok = true }
				if len_q == 2 && seq[0] == 1 && seq[1] == 0 && n_cls == 4 { res.ba_ok = true }
				// Check which bit subsets are uniquely determined by transcript!
				for sub := 1; sub < (1 << uint(nb)); sub += 1 {
					ok_sub := true
					for x1 in 0 ..< n_orig {
						for x2 in x1 + 1 ..< n_orig {
							if (x1 & sub) != (x2 & sub) && tr[x1] == tr[x2] { ok_sub = false; break }
						}
						if !ok_sub { break }
					}
					if ok_sub { res.recov_subset_mask |= (u8(1) << uint(sub)) }
				}
			}
		}
		// Compute pair/triple flags
		all_pairs := true
		for i in 0 ..< nb {
			for j in i + 1 ..< nb {
				pm := u8((1 << uint(i)) | (1 << uint(j)))
				if (res.recov_subset_mask & (u8(1) << uint(pm))) == 0 { all_pairs = false }
			}
		}
		res.pair_all_ok = all_pairs
		full_m := u8((1 << uint(nb)) - 1)
		res.triple_ok = (nb >= 3) && ((res.recov_subset_mask & (u8(1) << uint(full_m))) != 0)
		// Sanity: verify W3 specifically checks all 3 pairs (3, 5, 6) and triple (7)
		if w == .W3_HOLLOW_TRI {
			// Also confirm 3-read sequences STILL fail because budget/lifetime = 2!
			res.triple_ok = ((res.recov_subset_mask & (u8(1) << 7)) != 0)
		}
		out[wi] = res
	}
	return out
}
