package dmo

// ============================================================================
// DMO-00A · Exact Partition Refinement (M1 & M2) & Shortest Distinguishing Witness
// Implements collision-free signature canonicalization:
//   P_{k+1}(m) = (P_k(m), (P_k(T_u(m)))_{u in U})
// Stops at exact stabilization (or horizon limit). Never relies on lossy hashes!
// Zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

Spectrum_Result :: struct {
	n_physical:   int,
	n_reachable:  int,
	n_obs_k0:     int,
	n_dyn:        int,
	stab_horizon: int,
	counts_k:     [dynamic]int, // exact |M / ~_k| for k = 0, 1, ..., stab_horizon
	// First distinguishing witness between two states that merge at k=0 but split at k>=1
	has_witness:  bool,
	wit_s1:       int,
	wit_s2:       int,
	wit_k:        int,
	wit_u_seq:    [16]u8,
	wit_u_len:    int,
	wit_o1:       int,
	wit_o2:       int,
}

spectrum_destroy :: proc(sr: ^Spectrum_Result) {
	delete(sr.counts_k)
	sr^ = {}
}

// Collision-free Moore partition refinement over reachable subset of `f`!
compute_dev_spectrum :: proc(f: ^Fsm, max_k: int = 20, use_reach: bool = true) -> (sr: Spectrum_Result) {
	sr.n_physical = f.n_states
	reach, n_reach := fsm_reachable_mask(f)
	defer delete(reach)
	sr.n_reachable = n_reach

	active := make([dynamic]int, 0, n_reach if use_reach else f.n_states)
	defer delete(active)
	for s in 0 ..< f.n_states {
		if !use_reach || reach[s] { append(&active, s) }
	}
	n := len(active)

	// Map state -> current class ID (initial P_0 = exact output value)
	cls := make([]int, f.n_states)
	next_cls := make([]int, f.n_states)
	defer delete(cls); defer delete(next_cls)
	for i in 0 ..< f.n_states { cls[i] = -1 }

	rep_out := make([dynamic]int, 0, n)
	defer delete(rep_out)
	for s in active {
		ov := f.out_val[s]
		found := -1
		for c in 0 ..< len(rep_out) {
			if rep_out[c] == ov { found = c; break }
		}
		if found < 0 { found = len(rep_out); append(&rep_out, ov) }
		cls[s] = found
	}
	cur_c := len(rep_out)
	sr.n_obs_k0 = cur_c
	append(&sr.counts_k, cur_c)

	// Snapshot class per active state for witness tracing
	k0_cls := make([]int, f.n_states)
	defer delete(k0_cls)
	for i in 0 ..< f.n_states { k0_cls[i] = cls[i] }

	// Flat exact tuple table: stride = 1 + f.n_inputs (exact comparison, ZERO hash collision risk!)
	stride := 1 + f.n_inputs
	rep_tuples := make([]int, n * stride)
	cur_tuple := make([]int, stride)
	defer delete(rep_tuples); defer delete(cur_tuple)

	sr.stab_horizon = 0
	for k in 0 ..< max_k {
		n_rep := 0
		for s in active {
			cur_tuple[0] = cls[s]
			for u in 0 ..< f.n_inputs {
				ns := fsm_step(f, s, u)
				cur_tuple[1 + u] = cls[ns]
			}
			found := -1
			for c in 0 ..< n_rep {
				base := c * stride
				eq := true
				for j in 0 ..< stride {
					if rep_tuples[base + j] != cur_tuple[j] { eq = false; break }
				}
				if eq { found = c; break }
			}
			if found < 0 {
				base := n_rep * stride
				for j in 0 ..< stride { rep_tuples[base + j] = cur_tuple[j] }
				found = n_rep
				n_rep += 1
			}
			next_cls[s] = found
		}
		// Copy next_cls -> cls
		for s in active { cls[s] = next_cls[s] }
		if n_rep == cur_c {
			// Exact stabilization!
			break
		}
		// Capture earliest witness pair (same k=0 output, newly split at horizon k+1)!
		if !sr.has_witness {
			outer: for i in 0 ..< n {
				s1 := active[i]
				for j in i + 1 ..< n {
					s2 := active[j]
					if k0_cls[s1] == k0_cls[s2] && cls[s1] != cls[s2] {
						sr.has_witness = true
						sr.wit_s1 = s1; sr.wit_s2 = s2
						sr.wit_k = k + 1
						// Trace shortest distinguishing input sequence via BFS on product (s1, s2)!
						find_shortest_witness(f, s1, s2, sr.wit_k, &sr.wit_u_seq, &sr.wit_u_len, &sr.wit_o1, &sr.wit_o2)
						break outer
					}
				}
			}
		}
		cur_c = n_rep
		sr.stab_horizon = k + 1
		append(&sr.counts_k, cur_c)
	}
	sr.n_dyn = cur_c
	return sr
}

// BFS over product state pairs (s1, s2) to recover exact shortest distinguishing input sequence!
find_shortest_witness :: proc(
	f: ^Fsm,
	start1, start2: int,
	max_depth: int,
	out_seq: ^[16]u8,
	out_len: ^int,
	out_o1: ^int,
	out_o2: ^int,
) {
	out_len^ = 0
	if max_depth <= 0 || f.n_states > 256 { return }
	Node :: struct { s1, s2, parent: i32, u: u8, depth: u8 }
	cap_q := 4096
	q := make([dynamic]Node, 0, cap_q)
	defer delete(q)
	append(&q, Node{i32(start1), i32(start2), -1, 0, 0})
	// Small visited bitset indexed by s1*n + s2 when n <= 64
	vis: []bool = nil
	if f.n_states <= 64 { vis = make([]bool, f.n_states * f.n_states); vis[start1 * f.n_states + start2] = true }
	defer if vis != nil { delete(vis) }

	head := 0
	for head < len(q) {
		cur := q[head]
		if f.out_val[cur.s1] != f.out_val[cur.s2] {
			out_o1^ = f.out_val[cur.s1]
			out_o2^ = f.out_val[cur.s2]
			d := int(cur.depth)
			if d > 16 { d = 16 }
			out_len^ = d
			idx := head
			for p := d - 1; p >= 0; p -= 1 {
				out_seq[p] = q[idx].u
				idx = int(q[idx].parent)
			}
			return
		}
		if int(cur.depth) < max_depth && len(q) < cap_q - f.n_inputs {
			for u in 0 ..< f.n_inputs {
				n1 := fsm_step(f, int(cur.s1), u)
				n2 := fsm_step(f, int(cur.s2), u)
				if vis != nil {
					key := n1 * f.n_states + n2
					if vis[key] { continue }
					vis[key] = true
				}
				append(&q, Node{i32(n1), i32(n2), i32(head), u8(u), cur.depth + 1})
			}
		}
		head += 1
	}
}

// Check refinement monotonicity: does fine partition strictly/weakly refine coarse?
is_refinement :: proc(coarse_cls, fine_cls: []int) -> bool {
	n := len(coarse_cls)
	if n != len(fine_cls) { return false }
	// For every pair (i, j), fine[i] == fine[j] => coarse[i] == coarse[j]
	for i in 0 ..< n {
		if fine_cls[i] < 0 { continue }
		for j in i + 1 ..< n {
			if fine_cls[j] < 0 { continue }
			if fine_cls[i] == fine_cls[j] && coarse_cls[i] != coarse_cls[j] {
				return false
			}
		}
	}
	return true
}

// Verify exact partition equality (up to relabeling)
partitions_equal :: proc(a, b: []int) -> bool {
	return is_refinement(a, b) && is_refinement(b, a)
}
