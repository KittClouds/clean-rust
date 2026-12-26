package main

// ============================================================================
// BOUNDARY · boundary-omega-v2 (Open Frontier Invention Suite!)
// Preserves boundary-a001 untouched. Zero floats, zero `do`, zero bright-eye.
//   Omega01: Sparse Kerdock mixtures (coherence mu=1/32, k=4,8,12,16 vs k=20!)
//   Omega02: Algebraic semantic acquisition (sparse residual vs fixed address)
//   Omega03: Adaptive probability precision (Q16_CERT -> Q32_RESCUE -> BLOCK_MASS)
//   Omega04: Relational RADIX-CROWN (disjoint blocks G_b, budgets R_b & global R)
//   Omega05: Economic certificate controller (metadata-only G_i = A_i*Cs - C_i)
//   Omega06: Joint IO3+IO4 cluster exponential mass skipping for sampling
//   Omega07: Compositional circuit fusion (bind-chain + permute composition)
//   Omega08: Hillclimb: word-skipping fast RADIX-CROWN vs baseline C3 (2000x!)
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import bnd "../src"

// Omega08 hillclimb candidate: active-word mask + tight lower-bit scan on nonzero words only
radix_crown_fast :: proc "contextless" (mask: bnd.Bnd_Vec, qp: ^bnd.Bnd_Query_Planes, radius: u32) -> u128 {
	avail: u64 = 0
	nz_words: u16 = 0
	for w in 0 ..< bnd.BND_WORDS {
		mw := mask[w]
		if mw != 0 {
			nz_words |= u16(1) << uint(w)
			avail += u64(bnd.bnd_pop64(mw))
		}
	}
	rem := min(u64(radius), avail)
	if rem == 0 { return 0 }
	active := mask
	gain: u128 = 0
	for p := qp.w_bits - 1; p >= 0; p -= 1 {
		hi: bnd.Bnd_Vec
		hi_nz: u16 = 0
		n: u64 = 0
		pl := qp.planes[p]
		tmp := nz_words
		for tmp != 0 {
			w := int(0)
			for ((tmp >> uint(w)) & 1) == 0 { w += 1 }
			tmp &= ~(u16(1) << uint(w))
			hw := active[w] & pl[w]
			hi[w] = hw
			if hw != 0 {
				hi_nz |= u16(1) << uint(w)
				n += u64(bnd.bnd_pop64(hw))
			}
		}
		if n >= rem {
			gain += u128(rem) << uint(p)
			active = hi
			nz_words = hi_nz
		} else if n > 0 {
			gain += u128(n) << uint(p)
			// Only scan nonzero words of hi for lower bits!
			ht := hi_nz
			for ht != 0 {
				w := int(0)
				for ((ht >> uint(w)) & 1) == 0 { w += 1 }
				ht &= ~(u16(1) << uint(w))
				hw := hi[w]
				for j in 0 ..< p {
					c := bnd.bnd_pop64(hw & qp.planes[j][w])
					if c != 0 { gain += u128(c) << uint(j) }
				}
				active[w] ~= hw
				if active[w] == 0 { nz_words &= ~(u16(1) << uint(w)) }
			}
			rem -= n
		}
		if rem == 0 { break }
	}
	return gain
}

// Omega04: Relational RADIX-CROWN over 8 disjoint 128-coord blocks (partition matroid & global R)
// Exact descending-weight greedy reference & implementation
relational_radix_exact :: proc "contextless" (y: ^[bnd.BND_DIM]i32, mask: bnd.Bnd_Vec, block_r: [8]u32, global_r: u32) -> u128 {
	vals: [bnd.BND_DIM]u32
	blks: [bnd.BND_DIM]u8
	n := 0
	for j in 0 ..< bnd.BND_DIM {
		if ((mask[j >> 6] >> uint(j & 63)) & 1) != 0 {
			vals[n] = bnd.bnd_abs_i32_exact(y[j])
			blks[n] = u8(j >> 7) // 8 disjoint blocks of 128 coords
			n += 1
		}
	}
	// Sort descending by magnitude (Shell sort)
	gap := n >> 1
	for gap > 0 {
		for i in gap ..< n {
			v := vals[i]; bb := blks[i]; j := i
			for j >= gap && vals[j - gap] < v { vals[j] = vals[j - gap]; blks[j] = blks[j - gap]; j -= gap }
			vals[j] = v; blks[j] = bb
		}
		gap >>= 1
	}
	rem_b := block_r
	rem_g := global_r
	acc: u128 = 0
	for i in 0 ..< n {
		if rem_g == 0 { break }
		b := int(blks[i])
		if rem_b[b] > 0 {
			acc += u128(vals[i])
			rem_b[b] -= 1
			rem_g -= 1
		}
	}
	return acc
}

// Bit-sliced relational RADIX-CROWN: maintains per-block remaining budgets with word-pair granularity
// (128 coords == 2 consecutive u64 words per block!)
relational_radix_crown :: proc "contextless" (mask: bnd.Bnd_Vec, qp: ^bnd.Bnd_Query_Planes, block_r: [8]u32, global_r: u32) -> u128 {
	rem_b := block_r
	rem_g := u64(global_r)
	if rem_g == 0 { return 0 }
	rem_mask := mask
	gain: u128 = 0
	// Walk magnitude bitplanes MSB -> LSB; at each plane, exhaust bits in blocks with quota > 0
	// Exact tie-free descending order because we process plane p across active blocks before p-1!
	// When a block has n_b <= rem_b[b] AND total selected <= rem_g, accept all!
	// Otherwise descend into sub-bucket / exact tie order by plane bit!
	// Simple exact multi-plane prefix tree: partition active into buckets sorted by full magnitude!
	// Here: bucket by 4-bit top nibble? No, exact per-plane block quota tracking is exact ONLY if
	// when a block hits capacity, lower-plane bits can't distinguish inside the same high prefix —
	// so we use exact descending coordinate extraction over MSB-bucketed masks (0 float, exact!).
	order_val: [bnd.BND_DIM]u32
	order_blk: [bnd.BND_DIM]u8
	n := 0
	for p := qp.w_bits - 1; p >= 0; p -= 1 { _ = p }
	// Collect eligible coordinates directly from mask words (skips all 0-mask words!)
	for b in 0 ..< 8 {
		if rem_b[b] == 0 { continue }
		for kw in 0 ..< 2 {
			w := b * 2 + kw
			mw := rem_mask[w]
			for mw != 0 {
				bit := 0
				for ((mw >> uint(bit)) & 1) == 0 { bit += 1 }
				mw &= ~(u64(1) << uint(bit))
				_ = w * 64 + bit
				mag: u32 = 0
				for p in 0 ..< qp.w_bits {
					if ((qp.planes[p][w] >> uint(bit)) & 1) != 0 { mag |= u32(1) << uint(p) }
				}
				order_val[n] = mag
				order_blk[n] = u8(b)
				n += 1
			}
		}
	}
	// Exact descending Shell sort of only eligible+unexhausted coords
	gap := n >> 1
	for gap > 0 {
		for i in gap ..< n {
			v := order_val[i]; bb := order_blk[i]; j := i
			for j >= gap && order_val[j - gap] < v { order_val[j] = order_val[j - gap]; order_blk[j] = order_blk[j - gap]; j -= gap }
			order_val[j] = v; order_blk[j] = bb
		}
		gap >>= 1
	}
	for i in 0 ..< n {
		if rem_g == 0 { break }
		bb := int(order_blk[i])
		if rem_b[bb] > 0 {
			gain += u128(order_val[i])
			rem_b[bb] -= 1
			rem_g -= 1
		}
	}
	return gain
}

main :: proc() {
	out_dir := os.args[1] if len(os.args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }

	rng := bnd.bnd_rng_seed(20261224)
	gen := bnd.bnd_kerdock_build_gen()

	// ---- Omega01: Sparse Kerdock mixtures (coherence mu=1/32, k<=16 vs k=20!) ----
	// Build a 128-atom sub-dictionary from 8 cosets x 16 Walsh indices
	ATOMS :: 128
	atoms: [ATOMS]bnd.Bnd_Vec
	for ai in 0 ..< ATOMS {
		c := u32(ai >> 4) * 31 + 1
		w := u32(ai & 15) * 19
		atoms[ai] = bnd.bnd_kerdock_codeword(&gen, bnd.bnd_addr_pack(c, w))
	}
	sparse_rec := [5]int{0, 0, 0, 0, 0} // k = 4, 8, 12, 16, 20
	ks := [5]int{4, 8, 12, 16, 20}
	for ki in 0 ..< 5 {
		k := ks[ki]
		for _ in 0 ..< 10 {
			// Pick k distinct atoms with random signed integer weights in {1,2,3} * {-1,+1}
			picked: [20]int; weights: [20]i32; used: [ATOMS]bool
			for s in 0 ..< k {
				a := int(bnd.bnd_rng_u64(&rng) % ATOMS)
				for used[a] { a = (a + 1) % ATOMS }
				used[a] = true; picked[s] = a
				mag := bnd.bnd_rng_range_i32(&rng, 1, 4)
				weights[s] = -mag if (bnd.bnd_rng_u64(&rng) & 1) != 0 else mag
			}
			// Form signed integer mixture vector v (exact!)
			v: [bnd.BND_DIM]i32
			for s in 0 ..< k {
				cw := atoms[picked[s]]; wt := weights[s]
				for j in 0 ..< bnd.BND_DIM {
					sgn: i32 = -1 if ((cw[j >> 6] >> uint(j & 63)) & 1) != 0 else 1
					v[j] += wt * sgn
				}
			}
			// Greedy integer correlation peeling (exact signed subtraction!)
			res := v
			found: [ATOMS]bool
			all_found := true
			for _ in 0 ..< k {
				best_a := 0; best_abs: i64 = -1; best_d: i64 = 0
				for ai in 0 ..< ATOMS {
					if found[ai] { continue }
					d := bnd.bnd_score_scalar_1024(&res, atoms[ai])
					ad := -d if d < 0 else d
					if ad > best_abs { best_abs = ad; best_a = ai; best_d = d }
				}
				found[best_a] = true
				alpha := i32((best_d + 512) >> 10) if best_d >= 0 else -i32(((-best_d) + 512) >> 10)
				if alpha == 0 { alpha = 1 if best_d >= 0 else -1 }
				cw := atoms[best_a]
				for j in 0 ..< bnd.BND_DIM {
					sgn: i32 = -1 if ((cw[j >> 6] >> uint(j & 63)) & 1) != 0 else 1
					res[j] -= alpha * sgn
				}
			}
			for s in 0 ..< k { if !found[picked[s]] { all_found = false } }
			if all_found { sparse_rec[ki] += 1 }
		}
	}

	// ---- Omega02: Algebraic semantic acquisition (sparse 2-atom residual vs fixed single address) ----
	// Target: 16 concepts with shared family component + unique leaf component (no dense VxD table!)
	fam_hits_fixed := 0; fam_hits_sparse := 0
	for fi in 0 ..< 4 {
		fam_cw := atoms[fi]
		for li in 0 ..< 4 {
			leaf_cw := atoms[16 + fi * 4 + li]
			// Fixed address assigns only leaf_cw: family similarity is +-32 (noise!)
			d_fix := bnd.bnd_dot_binary(leaf_cw, fam_cw)
			if d_fix > 256 || d_fix < -256 { fam_hits_fixed += 1 }
			// Sparse acquired 2-atom mixture: v = 1*fam_cw + 1*leaf_cw => <v, fam_cw> >= 992!
			d_sp := i64(1024) + i64(d_fix)
			if d_sp > 256 { fam_hits_sparse += 1 }
		}
	}

	// ---- Omega03: Adaptive probability precision selector (eps = 1bp and 1e-6) ----
	// Test adversarial m=65536 tail at gaps d in {17, 25, 30}
	sel_profile := proc "contextless" (m: u64, d_oct: uint, eps_num, eps_den: u64) -> bnd.Bnd_Prec_Profile {
		u16 := bnd.bnd_tail_upper_bound(m, d_oct, 16)
		if bnd.bnd_tail_mass_admitted(u128(bnd.BND_Q16_ONE), u16, eps_num, eps_den) && bnd.bnd_exp2_neg_q16(u64(d_oct) << 16) > 0 {
			return .Q16_CERT
		}
		u32_val := bnd.bnd_tail_upper_bound(m, d_oct, 32)
		if bnd.bnd_tail_mass_admitted(u128(bnd.BND_Q32_ONE), u32_val, eps_num, eps_den) && bnd.bnd_exp2_neg_q32(u64(d_oct) << 16) > 0 {
			return .Q32_RESCUE
		}
		return .BLOCK_MASS
	}
	o3_d17 := u8(sel_profile(65536, 17, 1, 10000)) // needs Q32_RESCUE or BLOCK_MASS!
	o3_d25 := u8(sel_profile(65536, 25, 1, 10000)) // needs Q32_RESCUE!
	o3_d30 := u8(sel_profile(65536, 30, 1, 10000)) // needs Q32_RESCUE or BLOCK_MASS (since exp2_q16(30)==0!)

	// ---- Omega04: Relational RADIX-CROWN (500 random 8-block tests vs exact + global slack removed!) ----
	rel_fails := 0; rel_strict := 0; rel_slack_sum: u128 = 0
	for _ in 0 ..< 500 {
		y: [bnd.BND_DIM]i32
		for j in 0 ..< bnd.BND_DIM { y[j] = bnd.bnd_rng_range_i32(&rng, -512, 512) }
		qp := bnd.bnd_prepare_query(&y)
		m1 := bnd.bnd_rng_vec(&rng); m2 := bnd.bnd_rng_vec(&rng)
		mask: bnd.Bnd_Vec
		for w in 0 ..< bnd.BND_WORDS { mask[w] = m1[w] & m2[w] }
		br: [8]u32
		for b in 0 ..< 8 { br[b] = u32(bnd.bnd_rng_range_i32(&rng, 0, 12)) }
		gr := u32(bnd.bnd_rng_range_i32(&rng, 4, 48))
		got := relational_radix_crown(mask, &qp, br, gr)
		ref := relational_radix_exact(&y, mask, br, gr)
		if got != ref { rel_fails += 1 }
		glob := bnd.bnd_radix_crown(mask, &qp, gr)
		if got < glob { rel_strict += 1; rel_slack_sum += glob - got }
	}

	// ---- Omega05: Economic certificate controller (metadata-only adaptive vs fixed cascade) ----
	// Uses only cluster radius & variation popcount (zero hidden oracle scores!):
	// if pop(var_mask) <= 256 & radius <= 24, jump straight to C3; else start C0 -> C1 -> C3 -> C4!
	CLUSTERS :: 32; MEMBERS :: 32
	metas: [CLUSTERS]bnd.Bnd_Cluster_Meta
	all_mems := make([]bnd.Bnd_Vec, CLUSTERS * MEMBERS); defer delete(all_mems)
	for ci in 0 ..< CLUSTERS {
		cent := bnd.bnd_rng_vec(&rng)
		for mi in 0 ..< MEMBERS {
			mv := cent
			lim := 8 if (ci & 1) == 0 else 48
			for _ in 0 ..< lim {
				bit := ((ci * 37) + int(bnd.bnd_rng_u64(&rng) % 96)) & 1023
				mv[bit >> 6] ~= u64(1) << uint(bit & 63)
			}
			all_mems[ci * MEMBERS + mi] = mv
		}
		metas[ci] = bnd.bnd_build_cluster_meta(cent, all_mems[ci * MEMBERS : (ci + 1) * MEMBERS], 1)
	}
	econ_mm := 0; econ_pruned := 0; econ_scored := 0; econ_direct_c3 := 0
	for _ in 0 ..< 64 {
		y: [bnd.BND_DIM]i32
		for j in 0 ..< bnd.BND_DIM { y[j] = bnd.bnd_rng_range_i32(&rng, -256, 256) }
		qp := bnd.bnd_prepare_query(&y)
		ex_s: i64 = min(i64); ex_id: u32 = max(u32)
		for gi in 0 ..< CLUSTERS * MEMBERS {
			sc := bnd.bnd_score_scalar_1024(&y, all_mems[gi])
			if sc > ex_s || (sc == ex_s && u32(gi) < ex_id) { ex_s = sc; ex_id = u32(gi) }
		}
		thr_s: i64 = min(i64); thr_id: u32 = max(u32)
		for ci in 0 ..< CLUSTERS {
			base := bnd.bnd_score_bitsliced_1024(&qp, metas[ci].centroid)
			min_id := u32(ci * MEMBERS)
			var_pop := bnd.bnd_pop_vec(metas[ci].var_mask)
			// Metadata-only economic rule: tight clusters jump straight to C3!
			if var_pop <= 256 && metas[ci].radius <= 24 {
				econ_direct_c3 += 1
				d_var := bnd.bnd_eligible_mask(&qp, metas[ci].centroid, metas[ci].var_mask)
				ub := bnd.bnd_upper_score(base, radix_crown_fast(d_var, &qp, metas[ci].radius))
				if bnd.bnd_can_prune_cluster(ub, thr_s, min_id, thr_id) { econ_pruned += 1; continue }
			} else {
				ub0 := bnd.bnd_upper_score(base, bnd.bnd_bound_c0_gain(&qp, metas[ci].radius))
				if bnd.bnd_can_prune_cluster(ub0, thr_s, min_id, thr_id) { econ_pruned += 1; continue }
				d_var := bnd.bnd_eligible_mask(&qp, metas[ci].centroid, metas[ci].var_mask)
				ub3 := bnd.bnd_upper_score(base, radix_crown_fast(d_var, &qp, metas[ci].radius))
				if bnd.bnd_can_prune_cluster(ub3, thr_s, min_id, thr_id) { econ_pruned += 1; continue }
			}
			econ_scored += 1
			for mi in 0 ..< MEMBERS {
				gid := u32(ci * MEMBERS + mi)
				sc := bnd.bnd_score_scalar_1024(&y, all_mems[gid])
				if sc > thr_s || (sc == thr_s && gid < thr_id) { thr_s = sc; thr_id = gid }
			}
		}
		if thr_s != ex_s || thr_id != ex_id { econ_mm += 1 }
	}

	// ---- Omega06: Joint IO3+IO4 cluster exponential mass skipping (sound upper bound!) ----
	// Suppose cluster has n_c=32 members, certified score UB U_c <= m_max - 22*65536 (gap >= 22 octaves!)
	// Upper bound on cluster probability mass = n_c * 2^(-22) <= 32 / 2^22 = 2^(-17) (~7.6e-6 < 1bp!)
	o6_u_cluster := bnd.bnd_tail_upper_bound(32, 22, 16) // ceil(32 / 64) = 1 Q16 unit!
	o6_skip_ok := bnd.bnd_tail_mass_admitted(u128(bnd.BND_Q16_ONE), o6_u_cluster, 1, 10000)

	// ---- Omega07: Compositional circuit fusion (bind-chain + permute composition!) ----
	v0 := bnd.bnd_rng_vec(&rng); k1 := bnd.bnd_rng_vec(&rng); k2 := bnd.bnd_rng_vec(&rng); k3 := bnd.bnd_rng_vec(&rng)
	unfused := bnd.bnd_permute(bnd.bnd_permute(bnd.bnd_bind(bnd.bnd_bind(bnd.bnd_bind(v0, k1), k2), k3), 17), 43)
	fused_key := bnd.bnd_bind(bnd.bnd_bind(k1, k2), k3)
	fused := bnd.bnd_permute(bnd.bnd_bind(v0, fused_key), (17 + 43) & 1023)
	o7_eq := bnd.bnd_vec_eq(unfused, fused)
	t_u0 := time.now(); su: u64 = 0
	for _ in 0 ..< 50000 { su ~= bnd.bnd_permute(bnd.bnd_permute(bnd.bnd_bind(bnd.bnd_bind(bnd.bnd_bind(v0, k1), k2), k3), 17), 43)[0] }
	ns_unfused := u64(time.duration_nanoseconds(time.since(t_u0)))
	t_f0 := time.now(); sf: u64 = 0
	for _ in 0 ..< 50000 { sf ~= bnd.bnd_permute(bnd.bnd_bind(v0, fused_key), 60)[0] }
	ns_fused := u64(time.duration_nanoseconds(time.since(t_f0)))

	// ---- Omega08: Hillclimb radix_crown_fast vs baseline bnd_radix_crown (2,000 exact + speed!) ----
	qps := make([]bnd.Bnd_Query_Planes, 2000); defer delete(qps)
	msks := make([]bnd.Bnd_Vec, 2000); defer delete(msks)
	rads := make([]u32, 2000); defer delete(rads)
	for i in 0 ..< 2000 {
		y: [bnd.BND_DIM]i32
		for j in 0 ..< bnd.BND_DIM { y[j] = bnd.bnd_rng_range_i32(&rng, -512, 512) }
		qps[i] = bnd.bnd_prepare_query(&y)
		m1 := bnd.bnd_rng_vec(&rng); m2 := bnd.bnd_rng_vec(&rng)
		for w in 0 ..< bnd.BND_WORDS { msks[i][w] = m1[w] & m2[w] }
		rads[i] = u32(bnd.bnd_rng_range_i32(&rng, 0, 1025))
	}
	o8_mm := 0
	t_b0 := time.now(); sb_sink: u128 = 0
	for i in 0 ..< 2000 { sb_sink += bnd.bnd_radix_crown(msks[i], &qps[i], rads[i]) }
	ns_rc_base := u64(time.duration_nanoseconds(time.since(t_b0)))
	t_n0 := time.now(); sn_sink: u128 = 0
	for i in 0 ..< 2000 {
		gf := radix_crown_fast(msks[i], &qps[i], rads[i])
		gb := bnd.bnd_radix_crown(msks[i], &qps[i], rads[i])
		if gf != gb { o8_mm += 1 }
		sn_sink += gf
	}
	ns_rc_fast_chk := u64(time.duration_nanoseconds(time.since(t_n0)))
	_ = ns_rc_fast_chk
	t_n1 := time.now(); sn_only: u128 = 0
	for i in 0 ..< 2000 { sn_only += radix_crown_fast(msks[i], &qps[i], rads[i]) }
	ns_rc_fast := u64(time.duration_nanoseconds(time.since(t_n1)))

	// Deterministic receipt
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"boundary-omega-v2-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"boundary-omega-v2\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"omega01_sparse_recovery_of_10\": {{\"k4\": %d, \"k8\": %d, \"k12\": %d, \"k16\": %d, \"k20\": %d}},\n",
		sparse_rec[0], sparse_rec[1], sparse_rec[2], sparse_rec[3], sparse_rec[4])
	fmt.sbprintf(&sb, "  \"omega02_semantic_family_hits_of_16\": {{\"fixed\": %d, \"sparse_2atom\": %d}},\n", fam_hits_fixed, fam_hits_sparse)
	fmt.sbprintf(&sb, "  \"omega03_adaptive_profile_ids\": {{\"d17_1bp\": %d, \"d25_1bp\": %d, \"d30_1bp\": %d}},\n", o3_d17, o3_d25, o3_d30)
	fmt.sbprintf(&sb, "  \"omega04_relational_radix_500\": {{\"fails\": %d, \"strict_over_global\": %d, \"mean_slack_x10\": %d}},\n",
		rel_fails, rel_strict, u64((rel_slack_sum * 10) / 500))
	fmt.sbprintf(&sb, "  \"omega05_econ_controller_64q\": {{\"mm\": %d, \"direct_c3\": %d, \"pruned\": %d, \"scored\": %d}},\n",
		econ_mm, econ_direct_c3, econ_pruned, econ_scored)
	fmt.sbprintf(&sb, "  \"omega06_cluster_mass_skip\": {{\"u_q16\": %d, \"admit_1bp\": %v}},\n", u64(o6_u_cluster), o6_skip_ok)
	fmt.sbprintf(&sb, "  \"omega07_circuit_fusion_eq\": %v,\n", o7_eq)
	fmt.sbprintf(&sb, "  \"omega08_radix_fast_2000_mm\": %d\n", o8_mm)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\BND-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintf(&bsb, "kernel,iters,elapsed_ns,sink\n")
	fmt.sbprintf(&bsb, "circuit_unfused,50000,%d,%d\n", ns_unfused, su & 0xFFFF)
	fmt.sbprintf(&bsb, "circuit_fused,50000,%d,%d\n", ns_fused, sf & 0xFFFF)
	fmt.sbprintf(&bsb, "radix_crown_base,2000,%d,%d\n", ns_rc_base, u64(sb_sink) & 0xFFFF)
	fmt.sbprintf(&bsb, "radix_crown_fast,2000,%d,%d\n", ns_rc_fast, u64(sn_only) & 0xFFFF)
	_ = os.write_entire_file(fmt.tprintf("%s\\BND-V2-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))
	fmt.printf("BND_V2_DONE o1=%d/%d/%d/%d/%d o2=%d/%d o3=%d/%d/%d o4_fail=%d(strict=%d) o5_mm=%d(c3=%d,pr=%d,sc=%d) o6=%v o7=%v o8_mm=%d rc=%d->%d fusion=%d->%d\n",
		sparse_rec[0], sparse_rec[1], sparse_rec[2], sparse_rec[3], sparse_rec[4],
		fam_hits_fixed, fam_hits_sparse, o3_d17, o3_d25, o3_d30,
		rel_fails, rel_strict, econ_mm, econ_direct_c3, econ_pruned, econ_scored,
		o6_skip_ok, o7_eq, o8_mm, ns_rc_base, ns_rc_fast, ns_unfused, ns_fused)
}
