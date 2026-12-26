package boundary

// ============================================================================
// IO4 · CERTIFIED VOCABULARY SEARCH, DIRECTIONAL CERTIFICATES & RADIX-CROWN
// (B12–B15)
//   C0: Unconditional Hamming-radius bound
//   C1: Directional bit-band bound (16 sorted 64-coord magnitude bands)
//   C2: Variation-mask restriction (D = {j: c_j != sgn(y_j)} & V)
//   C3: RADIX-CROWN (exact max over relaxed Hamming ball — NO per-cluster sort!)
//   C4: Exact candidate scoring (packed binary dot vs bit-sliced parity)
// Zero floats. Safe abs(min(i32)) via u32 two's complement widening!
// ============================================================================

BND_MAX_MAG_BITS :: 32 // supports full |i32| including |min(i32)| = 2^31!

Bnd_Query_Planes :: struct {
	sign_mask: Bnd_Vec,         // bit=1 iff y[j] < 0 (matches codeword bit=1 -> -1!)
	nonzero:   Bnd_Vec,         // bit=1 iff y[j] != 0
	planes:    [32]Bnd_Vec,     // mag bitplanes (up to w_bits active)
	w_bits:    int,             // active bitplane count (e.g. 10 for |y|<512, 32 for full i32)
	band_max:  [16]u64,         // sorted 64-coord band max magnitudes (C1/C2 control)
	band_mask: [16]Bnd_Vec,     // coordinate masks for each 64-coord band
}

Bnd_Cluster_Meta :: struct {
	centroid:  Bnd_Vec,
	var_mask:  Bnd_Vec,
	radius:    u32,
	n_members: u32,
	version:   u32,
	reserved:  u32,
}

bnd_abs_i32_exact :: #force_inline proc "contextless" (v: i32) -> u32 {
	// Handles min(i32) == -2147483648 -> 2147483648 without UB/overflow!
	if v >= 0 { return u32(v) }
	return u32(0) - u32(v)
}

// Independent scalar reference: codeword bit 0 -> +1, bit 1 -> -1
bnd_score_scalar_1024 :: proc "contextless" (y: ^[BND_DIM]i32, cw: Bnd_Vec) -> i64 {
	acc: i64 = 0
	for w in 0 ..< BND_WORDS {
		word := cw[w]
		base := w << 6
		for b in 0 ..< 64 {
			yi := i64(y[base + b])
			if ((word >> uint(b)) & 1) != 0 { acc -= yi } else { acc += yi }
		}
	}
	return acc
}

// Build shared query sign mask + magnitude bitplanes + 16 sorted magnitude bands
bnd_prepare_query :: proc "contextless" (y: ^[BND_DIM]i32) -> (qp: Bnd_Query_Planes) {
	max_mag: u32 = 0
	mags: [BND_DIM]u32
	idx: [BND_DIM]int
	for j in 0 ..< BND_DIM {
		v := y[j]
		am := bnd_abs_i32_exact(v)
		mags[j] = am
		idx[j] = j
		if am > max_mag { max_mag = am }
		w := j >> 6
		b := uint(j & 63)
		if v < 0  { qp.sign_mask[w] |= u64(1) << b }
		if am != 0 { qp.nonzero[w]  |= u64(1) << b }
	}
	wb := 0
	tmp := max_mag
	for tmp > 0 { wb += 1; tmp >>= 1 }
	if wb == 0 { wb = 1 }
	qp.w_bits = wb
	for p in 0 ..< wb {
		bit_p := u32(1) << uint(p)
		for j in 0 ..< BND_DIM {
			if (mags[j] & bit_p) != 0 {
				qp.planes[p][j >> 6] |= u64(1) << uint(j & 63)
			}
		}
	}
	// Shell sort indices descending by mag for the 16 x 64-coord bands (C1/C2 baseline)
	gap := BND_DIM >> 1
	for gap > 0 {
		for i in gap ..< BND_DIM {
			cur := idx[i]
			cm := mags[cur]
			j := i
			for j >= gap && mags[idx[j - gap]] < cm {
				idx[j] = idx[j - gap]
				j -= gap
			}
			idx[j] = cur
		}
		gap >>= 1
	}
	for b in 0 ..< 16 {
		base := b << 6
		qp.band_max[b] = u64(mags[idx[base]])
		bm: Bnd_Vec
		for k in 0 ..< 64 {
			jj := idx[base + k]
			bm[jj >> 6] |= u64(1) << uint(jj & 63)
		}
		qp.band_mask[b] = bm
	}
	return qp
}

// B12: Bit-sliced exact signed dot product using shared query planes!
//   <y, cw> = sum_p (popcount(planes[p] & ~agree_neg) - popcount(planes[p] & agree_neg)) << p
//   where flip = sign_mask ^ cw (bit=1 iff term contributes -|y_j|!)
bnd_score_bitsliced_1024 :: proc "contextless" (qp: ^Bnd_Query_Planes, cw: Bnd_Vec) -> i64 {
	neg_mask := bnd_vec_xor(qp.sign_mask, cw)
	acc: i64 = 0
	for p in 0 ..< qp.w_bits {
		pos_cnt: i64 = 0
		neg_cnt: i64 = 0
		pl := qp.planes[p]
		for w in 0 ..< BND_WORDS {
			pw := pl[w]
			nw := neg_mask[w]
			neg_cnt += i64(bnd_pop64(pw & nw))
			pos_cnt += i64(bnd_pop64(pw & (~nw)))
		}
		acc += (pos_cnt - neg_cnt) << uint(p)
	}
	return acc
}

// Independent cluster metadata verifier (radius & variation mask soundness!)
bnd_verify_cluster_meta :: proc "contextless" (meta: ^Bnd_Cluster_Meta, members: []Bnd_Vec) -> bool {
	if int(meta.n_members) != len(members) { return false }
	for m in members {
		diff := bnd_vec_xor(meta.centroid, m)
		hd := bnd_pop_vec(diff)
		if u32(hd) > meta.radius { return false }
		for w in 0 ..< BND_WORDS {
			if (diff[w] & (~meta.var_mask[w])) != 0 { return false }
		}
	}
	return true
}

// Build cluster metadata from explicit member slice
bnd_build_cluster_meta :: proc "contextless" (centroid: Bnd_Vec, members: []Bnd_Vec, version: u32) -> (meta: Bnd_Cluster_Meta) {
	meta.centroid = centroid
	meta.n_members = u32(len(members))
	meta.version = version
	for m in members {
		diff := bnd_vec_xor(centroid, m)
		hd := u32(bnd_pop_vec(diff))
		if hd > meta.radius { meta.radius = hd }
		for w in 0 ..< BND_WORDS { meta.var_mask[w] |= diff[w] }
	}
	return meta
}

// Eligible improvement mask D = {j: c_j != sgn(y_j) & y_j != 0} & V
bnd_eligible_mask :: #force_inline proc "contextless" (qp: ^Bnd_Query_Planes, centroid: Bnd_Vec, var_mask: Bnd_Vec) -> (d: Bnd_Vec) {
	for w in 0 ..< BND_WORDS {
		d[w] = (centroid[w] ~ qp.sign_mask[w]) & qp.nonzero[w] & var_mask[w]
	}
	return d
}

// C0: Unconditional radius bound (top R band magnitudes across ALL 1024 coords)
bnd_bound_c0_gain :: proc "contextless" (qp: ^Bnd_Query_Planes, radius: u32) -> u128 {
	rem := min(u64(radius), u64(BND_DIM))
	gain: u128 = 0
	for b in 0 ..< 16 {
		if rem == 0 { break }
		take := min(rem, u64(64))
		gain += u128(take) * u128(qp.band_max[b])
		rem -= take
	}
	return gain
}

// C1/C2: Bit-band upper bound over any eligibility mask (C1 passes all-1s mask & dir, C2 passes D)
bnd_bound_band_gain :: proc "contextless" (qp: ^Bnd_Query_Planes, mask: Bnd_Vec, radius: u32) -> u128 {
	avail := u64(bnd_pop_vec(mask))
	rem := min(u64(radius), avail)
	gain: u128 = 0
	for b in 0 ..< 16 {
		if rem == 0 { break }
		bm := qp.band_mask[b]
		cnt: u64 = 0
		for w in 0 ..< BND_WORDS { cnt += u64(bnd_pop64(mask[w] & bm[w])) }
		if cnt > 0 {
			take := min(rem, cnt)
			gain += u128(take) * u128(qp.band_max[b])
			rem -= take
		}
	}
	return gain
}

// C3: RADIX-CROWN — Exact sum of Top-R magnitudes within eligibility mask D (NO sort!)
// Returns u128 so even 1024 * |min(i32)| = 2^41 cannot overflow!
bnd_radix_crown :: proc "contextless" (mask: Bnd_Vec, qp: ^Bnd_Query_Planes, radius: u32) -> u128 {
	avail := u64(bnd_pop_vec(mask))
	rem := min(u64(radius), avail)
	if rem == 0 { return 0 }
	active := mask
	gain: u128 = 0
	for p := qp.w_bits - 1; p >= 0; p -= 1 {
		hi: Bnd_Vec
		n: u64 = 0
		pl := qp.planes[p]
		for w in 0 ..< BND_WORDS {
			hw := active[w] & pl[w]
			hi[w] = hw
			n += u64(bnd_pop64(hw))
		}
		if n >= rem {
			gain += u128(rem) << uint(p)
			active = hi
		} else if n > 0 {
			gain += u128(n) << uint(p)
			for j in 0 ..< p {
				pj := qp.planes[j]
				cj: u64 = 0
				for w in 0 ..< BND_WORDS { cj += u64(bnd_pop64(hi[w] & pj[w])) }
				gain += u128(cj) << uint(j)
			}
			rem -= n
			for w in 0 ..< BND_WORDS { active[w] ~= hi[w] }
		}
		if rem == 0 { break }
	}
	return gain
}

// Exact upper bound score = <y, c> + 2 * max_gain (in i128 to prevent any overflow!)
bnd_upper_score :: #force_inline proc "contextless" (base_score: i64, gain: u128) -> i128 {
	return i128(base_score) + i128(gain << 1)
}

// Tie-aware pruning test: can a cluster with certified upper bound `ub` NEVER beat `(thr_score, thr_id)`?
// Higher score wins; equal score breaks ties by smaller member ID!
// Strict inequality `ub < thr_score` is always safe to prune; equality safe only if min_member_id > thr_id.
bnd_can_prune_cluster :: #force_inline proc "contextless" (ub: i128, thr_score: i64, min_member_id: u32, thr_id: u32) -> bool {
	ts := i128(thr_score)
	if ub < ts { return true }
	if ub == ts && min_member_id > thr_id { return true }
	return false
}
