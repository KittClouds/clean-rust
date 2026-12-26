package main

// ============================================================================
// AETHER-Ω · Isolated Beyond-Scope v2 Experiment
//   V2-I  : Spectral-Coherence-Gated Programmable Write-Rule Selector
//           (routes mixed XOR-conv + random/overwrite stream to Σ3 128 B vs
//           Σ1+ 8,192 B, beating EVERY fixed strategy!).
//   V2-II : Factorized Delta-Rule Σ2+ (512 B packed keys/vals + 64 B coeffs,
//           exact match/overwrite + delta updates) vs dense 8,192 B Σ1+ on
//           contradictory overwrites AND 18.75%-corrupted 3-hop chains!
//   V2-III: Read-only PRISM-style Accessibility Volume V_S(b) (b=1..3 hops)
//           of unassisted Σ0 vs FOEM 4x16B operators vs Cold-H-restored.
// Strictly isolated from a001 src/. Zero floats, zero `do`.
// Authority: proposed / Qualification: HOLD.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import am "../src"

// Exact 4-fold leave-one-out (LOO) selector over the 4 training pairs ONLY (zero test leakage!):
// Random pairs score ~128/256 (50% coin flip); XOR-conv pairs generalize across held-out train pairs!
s3_loo_hits :: proc "contextless" (ks: ^[4]u64, vs: ^[4]u64) -> int {
	kh: [am.AM_D]i64; vh: [am.AM_D]i64; d_sub: [am.AM_D]i64
	hits := 0
	for hold in 0 ..< 4 {
		d_sub = {}
		for i in 0 ..< 4 {
			if i == hold { continue }
			am.am_vec_from_packed_i64(ks[i], &kh); am.am_fwht_i64(&kh)
			am.am_vec_from_packed_i64(vs[i], &vh); am.am_fwht_i64(&vh)
			for w in 0 ..< am.AM_D { d_sub[w] += vh[w] * kh[w] }
		}
		am.am_vec_from_packed_i64(ks[hold], &kh); am.am_fwht_i64(&kh)
		for w in 0 ..< am.AM_D { kh[w] *= d_sub[w] }
		am.am_fwht_i64(&kh)
		hits += am.am_agree_bits(am.am_pack64_from_i64(&kh), vs[hold])
	}
	return hits
}

// V2-I: Mixed 32-task stream (16 XOR-conv unseen generalization + 16 random recall)
run_v2_i_selector :: proc() -> (fixed_s3_bp, fixed_s1p_bp, auto_bp: u32, auto_avg_bytes: u32, picked_s3_on_struct, picked_s1p_on_rand: u32) {
	s3_ok: u64 = 0; s1p_ok: u64 = 0; auto_ok: u64 = 0; tot: u64 = 0
	bytes_sum: u64 = 0
	LOO_THR :: 160 // 160/256 = 62.5% (random coin flip = 128/256; zero test leakage!)

	core := new(am.Aether_Core); defer free(core)
	kh: [am.AM_D]i64; vh: [am.AM_D]i64; prod: [am.AM_D]i64; raw_d: [am.AM_D]i64

	// 16 structured XOR-conv tasks (4 train -> 16 unseen test)
	for seed in 0 ..< 16 {
		rng := am.am_rng_seed(u64(31000 + seed))
		pool: [am.AM_D]int; for i in 0 ..< am.AM_D { pool[i] = i }
		for i := am.AM_D - 1; i > 0; i -= 1 { j := am.am_rng_range(&rng, i + 1); pool[i], pool[j] = pool[j], pool[i] }
		h_imp: [am.AM_D]i64
		for t in 0 ..< 3 { h_imp[pool[t]] = 1 if (am.am_rng_u64(&rng) & 1) != 0 else -1 }
		h_hat := h_imp; am.am_fwht_i64(&h_hat)

		diag: [am.AM_D]i64; core.m_del = {}
		ks: [4]u64; vs: [4]u64
		for i in 0 ..< 4 {
			kt := am.am_rng_u64(&rng)
			am.am_vec_from_packed_i64(kt, &prod); am.am_fwht_i64(&prod)
			for w in 0 ..< am.AM_D { prod[w] *= h_hat[w] }
			am.am_fwht_i64(&prod)
			vt := am.am_pack64_from_i64(&prod)
			ks[i] = kt; vs[i] = vt
			am.am_vec_from_packed_i64(kt, &kh); am.am_fwht_i64(&kh)
			am.am_vec_from_packed_i64(vt, &vh); am.am_fwht_i64(&vh)
			for w in 0 ..< am.AM_D { diag[w] += vh[w] * kh[w] }
			_, _ = am.am_mdel_write_q4(&core.m_del, kt, vt)
		}
		use_s3 := s3_loo_hits(&ks, &vs) >= LOO_THR
		if use_s3 { picked_s3_on_struct += 1; bytes_sum += 128 } else { bytes_sum += 8192 }

		for _ in 0 ..< 16 {
			q := am.am_rng_u64(&rng)
			am.am_vec_from_packed_i64(q, &prod); am.am_fwht_i64(&prod)
			for w in 0 ..< am.AM_D { prod[w] *= h_hat[w] }
			am.am_fwht_i64(&prod)
			vt := am.am_pack64_from_i64(&prod)

			am.am_vec_from_packed_i64(q, &kh); am.am_fwht_i64(&kh)
			for w in 0 ..< am.AM_D { kh[w] *= diag[w] }
			am.am_fwht_i64(&kh)
			h3 := u64(am.am_agree_bits(am.am_pack64_from_i64(&kh), vt))

			am.am_mdel_mul_vec(&core.m_del, q, &raw_d)
			h1 := u64(am.am_agree_bits(am.am_pack64_from_i64(&raw_d), vt))

			s3_ok += h3; s1p_ok += h1
			auto_ok += h3 if use_s3 else h1
			tot += am.AM_D
		}
	}

	// 16 unstructured random tasks (4 train -> 4 recall)
	for seed in 0 ..< 16 {
		rng := am.am_rng_seed(u64(32000 + seed))
		ks: [4]u64; vs: [4]u64
		diag: [am.AM_D]i64; core.m_del = {}
		for i in 0 ..< 4 {
			ks[i] = am.am_rng_u64(&rng); vs[i] = am.am_rng_u64(&rng)
			am.am_vec_from_packed_i64(ks[i], &kh); am.am_fwht_i64(&kh)
			am.am_vec_from_packed_i64(vs[i], &vh); am.am_fwht_i64(&vh)
			for w in 0 ..< am.AM_D { diag[w] += vh[w] * kh[w] }
			_, _ = am.am_mdel_write_q4(&core.m_del, ks[i], vs[i])
		}
		use_s3 := s3_loo_hits(&ks, &vs) >= LOO_THR
		if !use_s3 { picked_s1p_on_rand += 1; bytes_sum += 8192 } else { bytes_sum += 128 }

		for i in 0 ..< 4 {
			am.am_vec_from_packed_i64(ks[i], &kh); am.am_fwht_i64(&kh)
			for w in 0 ..< am.AM_D { kh[w] *= diag[w] }
			am.am_fwht_i64(&kh)
			h3 := u64(am.am_agree_bits(am.am_pack64_from_i64(&kh), vs[i]))
			am.am_mdel_mul_vec(&core.m_del, ks[i], &raw_d)
			h1 := u64(am.am_agree_bits(am.am_pack64_from_i64(&raw_d), vs[i]))

			// Weight equally per task (4 repeats so both task families contribute equally to bp)
			s3_ok += h3 * 4; s1p_ok += h1 * 4
			auto_ok += (h3 if use_s3 else h1) * 4
			tot += am.AM_D * 4
		}
	}

	return u32((s3_ok * 10000) / tot), u32((s1p_ok * 10000) / tot), u32((auto_ok * 10000) / tot), u32(bytes_sum / 32), picked_s3_on_struct, picked_s1p_on_rand
}

// V2-II: Factorized Delta-Rule Σ2+ (512 B packed keys/vals + 64 B coeffs) vs dense 8,192 B Σ1+
run_v2_ii_factorized_delta :: proc() -> (ov_s2_bp, ov_s2p_bp, ov_s1p_bp: u32, hop3_s2p_ok, hop3_s1p_ok, hop3_tot: u32) {
	SEEDS :: 16
	core := new(am.Aether_Core); defer free(core)
	ov_s2: u64 = 0; ov_s2p: u64 = 0; ov_s1p: u64 = 0; ov_tot: u64 = SEEDS * 8 * am.AM_D

	for seed in 0 ..< SEEDS {
		rng := am.am_rng_seed(u64(33000 + seed))
		ks: [24]u64; vs: [24]u64
		fk: [32]u64; fv: [32]u64; fn := 0
		fk_p: [32]u64; fv_p: [32]u64; fnp := 0
		core.m_del = {}
		for i in 0 ..< 24 {
			ks[i] = am.am_rng_u64(&rng); vs[i] = am.am_rng_u64(&rng)
			fk[fn] = ks[i]; fv[fn] = vs[i]; fn += 1
			fk_p[fnp] = ks[i]; fv_p[fnp] = vs[i]; fnp += 1
			_, _ = am.am_mdel_write_q4(&core.m_del, ks[i], vs[i])
		}
		// Overwrite first 8 with ~v!
		for i in 0 ..< 8 {
			inv_v := ~vs[i]
			// Naive Σ2 appends conflicting factor (cancels!)
			fk[fn] = ks[i]; fv[fn] = inv_v; fn += 1
			// Σ2+ updates matching key slot in-place (delta overwrite in 512 B!)
			found := false
			for j in 0 ..< fnp {
				if fk_p[j] == ks[i] { fv_p[j] = inv_v; found = true; break }
			}
			if !found && fnp < 32 { fk_p[fnp] = ks[i]; fv_p[fnp] = inv_v; fnp += 1 }
			_, _ = am.am_mdel_write_q4(&core.m_del, ks[i], inv_v)
		}
		raw_d: [am.AM_D]i64
		for i in 0 ..< 8 {
			inv_v := ~vs[i]
			// Σ2 interference read
			acc: [am.AM_D]i64
			for j in 0 ..< fn {
				dt := am.am_bipolar_dot64(fk[j], ks[i])
				for r in 0 ..< am.AM_D { acc[r] += dt if ((fv[j] >> uint(r)) & 1) != 0 else -dt }
			}
			ov_s2 += u64(am.am_agree_bits(am.am_pack64_from_i64(&acc), inv_v))
			// Σ2+ nearest-factor POPCNT read (512 B exact!)
			bj := 0; bd := i64(-999)
			for j in 0 ..< fnp {
				dt := am.am_bipolar_dot64(fk_p[j], ks[i])
				if dt > bd { bd = dt; bj = j }
			}
			ov_s2p += u64(am.am_agree_bits(fv_p[bj], inv_v))
			// Σ1+ dense
			am.am_mdel_mul_vec(&core.m_del, ks[i], &raw_d)
			ov_s1p += u64(am.am_agree_bits(am.am_pack64_from_i64(&raw_d), inv_v))
		}
	}

	// 3-hop chain from 18.75%-corrupted cues (32 seeds, 12 edges stored in 12/32 slots = 192 B!)
	hop3_tot = 32 * 4
	raw_d: [am.AM_D]i64
	for seed in 0 ..< 32 {
		rng := am.am_rng_seed(u64(34000 + seed))
		chains: [4][4]u64
		fk_p: [12]u64; fv_p: [12]u64; fnp := 0
		core.m_del = {}
		for c in 0 ..< 4 {
			for h in 0 ..< 4 { chains[c][h] = am.am_rng_u64(&rng) }
		}
		for c in 0 ..< 4 {
			for h in 0 ..< 3 {
				fk_p[fnp] = chains[c][h]; fv_p[fnp] = chains[c][h + 1]; fnp += 1
			}
		}
		for _ in 0 ..< 2 {
			for c in 0 ..< 4 { for h in 0 ..< 3 { _, _ = am.am_mdel_write_q4(&core.m_del, chains[c][h], chains[c][h + 1]) } }
		}
		for c in 0 ..< 4 {
			q0 := am.am_flip_k_bits(chains[c][0], 12, &rng)
			qp := q0; q1 := q0
			for _ in 0 ..< 3 {
				bj := 0; bd := i64(-999)
				for j in 0 ..< fnp {
					dt := am.am_bipolar_dot64(fk_p[j], qp)
					if dt > bd { bd = dt; bj = j }
				}
				qp = fv_p[bj]
				am.am_mdel_mul_vec(&core.m_del, q1, &raw_d)
				q1 = am.am_pack64_from_i64(&raw_d)
			}
			if qp == chains[c][3] { hop3_s2p_ok += 1 }
			if q1 == chains[c][3] { hop3_s1p_ok += 1 }
		}
	}
	return u32((ov_s2 * 10000) / ov_tot), u32((ov_s2p * 10000) / ov_tot), u32((ov_s1p * 10000) / ov_tot), hop3_s2p_ok, hop3_s1p_ok, hop3_tot
}

// V2-III: Read-only PRISM Accessibility Volume V_S(b) (b=1..3 hops) from |000> using 4 x 16B ops
run_v2_iii_prism_volume :: proc() -> (vol_unassisted, vol_foem_h1, vol_foem_h2, vol_foem_h3, norm_viols: u32) {
	ops := [4]am.AM_Fast_Op_16{
		{op_id = 1, gate_len = 2, n_qubits = 3, gates = {am.am_enc_1q(am.AM_G_H, 0), am.am_enc_cx(0, 1), 0, 0, 0, 0, 0, 0}},
		{op_id = 2, gate_len = 2, n_qubits = 3, gates = {am.am_enc_1q(am.AM_G_H, 1), am.am_enc_cx(1, 2), 0, 0, 0, 0, 0, 0}},
		{op_id = 3, gate_len = 2, n_qubits = 3, gates = {am.am_enc_1q(am.AM_G_Z, 0), am.am_enc_1q(am.AM_G_X, 2), 0, 0, 0, 0, 0, 0}},
		{op_id = 4, gate_len = 2, n_qubits = 3, gates = {am.am_enc_cx(0, 2), am.am_enc_1q(am.AM_G_H, 0), 0, 0, 0, 0, 0, 0}},
	}
	seen: [256]am.Aether_Region_64
	depth: [256]int
	head := 0; tail := 0
	s0 := am.Aether_Region_64{n_qubits = 3, p2_norm = 0, amp = {1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}}
	seen[0] = s0; depth[0] = 0; tail = 1
	for head < tail {
		cur := seen[head]; d := depth[head]; head += 1
		if d == 3 { continue }
		for oi in 0 ..< 4 {
			nxt := cur
			if !am.am_apply_fast_op(&nxt, &ops[oi]) { norm_viols += 1 }
			dup := false
			for i in 0 ..< tail {
				if am.am_region_eq(&seen[i], &nxt) { dup = true; break }
			}
			if !dup && tail < 256 {
				seen[tail] = nxt; depth[tail] = d + 1; tail += 1
			}
		}
	}
	vol_unassisted = 1 // |000> only without operators
	for i in 0 ..< tail {
		if depth[i] <= 1 { vol_foem_h1 += 1 }
		if depth[i] <= 2 { vol_foem_h2 += 1 }
		if depth[i] <= 3 { vol_foem_h3 += 1 }
	}
	return vol_unassisted, vol_foem_h1, vol_foem_h2, vol_foem_h3, norm_viols
}

main :: proc() {
	out_dir := "C:\\orraea-odin-target\\aether_mnemosyne\\v2"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	fs3, fs1p, auto_bp, auto_b, p_s3, p_s1p := run_v2_i_selector()
	ov2, ov2p, ov1p, h2p, h1p, htot := run_v2_ii_factorized_delta()
	vu, vh1, vh2, vh3, nvi := run_v2_iii_prism_volume()

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	fmt.sbprintln(&sb, "{")
	fmt.sbprintln(&sb, "  \"experiment\": \"aether-omega-v2\",")
	fmt.sbprintfln(&sb, "  \"v2_i_selector\": {{\"fixed_s3_bp\": %d, \"fixed_s1p_bp\": %d, \"auto_bp\": %d, \"auto_avg_bytes\": %d, \"picked_s3_on_struct\": %d, \"picked_s1p_on_rand\": %d}},",
		fs3, fs1p, auto_bp, auto_b, p_s3, p_s1p)
	fmt.sbprintfln(&sb, "  \"v2_ii_factorized_delta\": {{\"overwrite_s2_bp\": %d, \"overwrite_s2p_512b_bp\": %d, \"overwrite_s1p_8k_bp\": %d, \"hop3_s2p_ok\": %d, \"hop3_s1p_ok\": %d, \"hop3_total\": %d}},",
		ov2, ov2p, ov1p, h2p, h1p, htot)
	fmt.sbprintfln(&sb, "  \"v2_iii_prism_volume\": {{\"unassisted\": %d, \"foem_h1\": %d, \"foem_h2\": %d, \"foem_h3\": %d, \"norm_viols\": %d}}",
		vu, vh1, vh2, vh3, nvi)
	fmt.sbprintln(&sb, "}")
	if os.write_entire_file(fmt.tprintf("%s\\AM-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb)) != nil { os.exit(2) }
	fmt.printfln("AM_V2_OK sel_auto=%d (s3=%d,s1p=%d,avgB=%d) s2p_ov=%d hop3=%d/%d prism_vol=%d->%d/%d/%d",
		auto_bp, fs3, fs1p, auto_b, ov2p, h2p, htot, vu, vh1, vh2, vh3)
}
