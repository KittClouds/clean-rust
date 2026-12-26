package aether_mnemosyne

// ============================================================================
// AM-G2 · Σ3 Conjugate Walsh-Hadamard Diagonal Memory (128 B vs 8,192 B!)
// Exact unnormalized integer FWHT satisfying FWHT(FWHT(v)) == d * v (0 floats).
// Structured XOR-convolution generalizes zero-shot from 4 -> 32 unseen queries;
// unstructured random negative control proves basis selection must be gated!
// ============================================================================

AM_Spectral_Result :: struct {
	fwht_involution_mismatches: u32,
	struct_s0_hits:             u32,
	struct_s1p_hits:            u32,
	struct_s3_hits:             u32,
	struct_total_bits:          u32,
	rand_s1p_hits:              u32,
	rand_s3_hits:               u32,
	rand_total_bits:            u32,
	diag_payload_bytes:         u32,
	dense_payload_bytes:        u32,
	max_abs_diag:               i64,
	struct_coherence_q8:        u32,
	rand_coherence_q8:          u32,
}

am_fwht_i64 :: proc "contextless" (a: ^[AM_D]i64) {
	h := 1
	for h < AM_D {
		step := h * 2
		for i := 0; i < AM_D; i += step {
			for j in 0 ..< h {
				u := a[i + j]
				v := a[i + j + h]
				a[i + j] = u + v
				a[i + j + h] = u - v
			}
		}
		h = step
	}
}

am_vec_from_packed_i64 :: #force_inline proc "contextless" (p: u64, dst: ^[AM_D]i64) {
	for i in 0 ..< AM_D {
		dst[i] = 1 if ((p >> uint(i)) & 1) != 0 else -1
	}
}

// Compute exact integer spectral concentration ratio (max |d_w| * 256 / mean |d_w|) in Q8
am_spectral_coherence_q8 :: proc "contextless" (diag: ^[AM_D]i64) -> u32 {
	mx: i64 = 0
	sum_a: i64 = 0
	for w in 0 ..< AM_D {
		av := -diag[w] if diag[w] < 0 else diag[w]
		if av > mx { mx = av }
		sum_a += av
	}
	if sum_a == 0 { return 0 }
	return u32((mx * AM_D * 256) / sum_a)
}

am_run_spectral_bench :: proc "contextless" (core: ^Aether_Core) -> (res: AM_Spectral_Result) {
	res.diag_payload_bytes = AM_D * 2          // 128 B ([64]i16)
	res.dense_payload_bytes = AM_D * AM_D * 2  // 8,192 B ([64][64]i16)

	// 1. Exact involution test: FWHT(FWHT(v)) == 64 * v
	vrng := am_rng_seed(7777)
	orig: [AM_D]i64
	work: [AM_D]i64
	for _ in 0 ..< 16 {
		am_vec_from_packed_i64(am_rng_u64(&vrng), &orig)
		work = orig
		am_fwht_i64(&work)
		am_fwht_i64(&work)
		for i in 0 ..< AM_D {
			if work[i] != orig[i] * AM_D {
				res.fwht_involution_mismatches += 1
			}
		}
	}

	SEEDS :: 16
	res.struct_total_bits = u32(SEEDS * 32 * AM_D)
	res.rand_total_bits = u32(SEEDS * 4 * AM_D)
	coh_s_sum: u64 = 0
	coh_r_sum: u64 = 0

	for seed in 0 ..< SEEDS {
		rng := am_rng_seed(u64(7000 + seed))
		// Pick 3 distinct taps for sparse impulse h in {-1, 0, +1}^64
		pool: [AM_D]int
		for i in 0 ..< AM_D { pool[i] = i }
		for i := AM_D - 1; i > 0; i -= 1 {
			j := am_rng_range(&rng, i + 1)
			pool[i], pool[j] = pool[j], pool[i]
		}
		h_imp: [AM_D]i64
		for t in 0 ..< 3 {
			h_imp[pool[t]] = 1 if (am_rng_u64(&rng) & 1) != 0 else -1
		}
		h_hat := h_imp
		am_fwht_i64(&h_hat)

		k_tr: [4]u64
		v_tr: [4]u64
		diag_s: [AM_D]i64
		core.m_del = {}
		kh: [AM_D]i64
		vh: [AM_D]i64
		prod: [AM_D]i64

		for i in 0 ..< 4 {
			kt := am_rng_u64(&rng)
			am_vec_from_packed_i64(kt, &prod)
			am_fwht_i64(&prod)
			for w in 0 ..< AM_D { prod[w] *= h_hat[w] }
			am_fwht_i64(&prod)
			vt := am_pack64_from_i64(&prod)
			k_tr[i] = kt
			v_tr[i] = vt
			am_vec_from_packed_i64(kt, &kh); am_fwht_i64(&kh)
			am_vec_from_packed_i64(vt, &vh); am_fwht_i64(&vh)
			for w in 0 ..< AM_D { diag_s[w] += vh[w] * kh[w] }
			_, _ = am_mdel_write_q4(&core.m_del, kt, vt)
		}
		// Copy into core.wht_diag ([64]i16 = 128 B exact!)
		for w in 0 ..< AM_D {
			av := -diag_s[w] if diag_s[w] < 0 else diag_s[w]
			if av > res.max_abs_diag { res.max_abs_diag = av }
			core.wht_diag[w] = i16(diag_s[w])
		}
		coh_s_sum += u64(am_spectral_coherence_q8(&diag_s))

		// Test on 32 COMPLETELY UNSEEN queries!
		raw_d: [AM_D]i64
		for _ in 0 ..< 32 {
			q := am_rng_u64(&rng)
			am_vec_from_packed_i64(q, &prod)
			am_fwht_i64(&prod)
			for w in 0 ..< AM_D { prod[w] *= h_hat[w] }
			am_fwht_i64(&prod)
			vt := am_pack64_from_i64(&prod)

			// Σ3 recall using 128 B core.wht_diag!
			am_vec_from_packed_i64(q, &kh)
			am_fwht_i64(&kh)
			for w in 0 ..< AM_D { kh[w] *= i64(core.wht_diag[w]) }
			am_fwht_i64(&kh)
			res.struct_s3_hits += u32(am_agree_bits(am_pack64_from_i64(&kh), vt))

			// Σ1+ dense recall (8,192 B)
			am_mdel_mul_vec(&core.m_del, q, &raw_d)
			res.struct_s1p_hits += u32(am_agree_bits(am_pack64_from_i64(&raw_d), vt))

			// Σ0 nearest neighbor among the 4 seen keys
			best_j := 0
			best_dt := i64(-999)
			for j in 0 ..< 4 {
				dt := am_bipolar_dot64(k_tr[j], q)
				if dt > best_dt { best_dt = dt; best_j = j }
			}
			res.struct_s0_hits += u32(am_agree_bits(v_tr[best_j], vt))
		}

		// Negative control: 4 unstructured random (k, v) pairs!
		v_rand: [4]u64
		diag_r: [AM_D]i64
		core.m_del = {}
		for i in 0 ..< 4 {
			vr := am_rng_u64(&rng)
			v_rand[i] = vr
			am_vec_from_packed_i64(k_tr[i], &kh); am_fwht_i64(&kh)
			am_vec_from_packed_i64(vr, &vh); am_fwht_i64(&vh)
			for w in 0 ..< AM_D { diag_r[w] += vh[w] * kh[w] }
			_, _ = am_mdel_write_q4(&core.m_del, k_tr[i], vr)
		}
		coh_r_sum += u64(am_spectral_coherence_q8(&diag_r))
		for i in 0 ..< 4 {
			am_vec_from_packed_i64(k_tr[i], &kh)
			am_fwht_i64(&kh)
			for w in 0 ..< AM_D { kh[w] *= diag_r[w] }
			am_fwht_i64(&kh)
			res.rand_s3_hits += u32(am_agree_bits(am_pack64_from_i64(&kh), v_rand[i]))
			am_mdel_mul_vec(&core.m_del, k_tr[i], &raw_d)
			res.rand_s1p_hits += u32(am_agree_bits(am_pack64_from_i64(&raw_d), v_rand[i]))
		}
	}
	res.struct_coherence_q8 = u32(coh_s_sum / SEEDS)
	res.rand_coherence_q8 = u32(coh_r_sum / SEEDS)
	return res
}
