package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import hl "../src"

corrupt_vec :: proc "contextless" (v: hl.Holo_Vec, pct: int, rng: ^hl.Holo_Rng) -> hl.Holo_Vec {
	if pct <= 0 { return v }
	out := v
	n_flips := (hl.HOLO_DIM * pct) / 100
	used: [hl.HOLO_DIM]bool
	for _ in 0 ..< n_flips {
		p := int(hl.holo_rng_u64(rng) % hl.HOLO_DIM)
		for used[p] { p = (p + 1) & 1023 }
		used[p] = true
		out[p >> 6] ~= u64(1) << uint(p & 63)
	}
	return out
}

build_cold_fixture :: proc() -> (m: hl.Holo_Mother_64, r: hl.Holo_Receipt_64, st: hl.Holo_State_64, snap: [8]u64) {
	m = hl.holo_make_mother()
	r = hl.Holo_Receipt_64{
		magic_ver = hl.HOLO_MAGIC, belnap = hl.HOLO_BELNAP_TRUE,
		flags = hl.HOLO_FLAG_ZERO_FLOAT | hl.HOLO_FLAG_GF2_SIGN | hl.HOLO_FLAG_SDM_ISO | hl.HOLO_FLAG_VDC_ZERO_M | hl.HOLO_FLAG_RES_RELUP,
		bug0_fixed_ok = 16, sdm_route_25 = 64, sdm_recall_25 = 49, sdm_adv_ood_fp = 0,
		res_v48_exact = 31, res_v48_wrong = 0, res_v48_unres = 1, hop_upsert_ok = 8,
		prng_state = 0x2026_1222_0707_0001,
	}
	r.checksum_crc32 = hl.holo_crc32_bytes(([^]u8)(&r)[:40])
	st = hl.Holo_State_64{
		prng_s0 = 0x1111_2222_3333_4444, prng_s1 = 0x5555_6666_7777_8888,
		write_clock = 1024, k_decay = 6, tau_sq = 18, match_dot_thr = 768, conv_dot_thr = 560, hop_len = 32,
	}
	for i in 0 ..< 8 { snap[i] = 0x484F_0000_0000_0000 + u64(i * 313) }
	return
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, ok := strconv.parse_u64(args[3]); if !ok { os.exit(2) }
		m, r, st, snap := build_cold_fixture()
		if args[1] == "--cold-write" {
			res := hl.holo_cold_write(args[2], &m, &r, &st, &snap, u32(hz))
			if !res.ok { os.exit(3) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		} else if args[1] == "--cold-verify" {
			res := hl.holo_cold_verify(args[2], &m, &r, &st, &snap, u32(hz))
			if !res.ok { os.exit(4) }
			fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n", res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
			os.exit(0)
		} else {
			bad_s := snap; bad_s[4] ~= 1
			res := hl.holo_cold_verify(args[2], &m, &r, &st, &bad_s, u32(hz))
			if res.ok { os.exit(5) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d snap_ok=%v\n", hz, res.snap_ok)
			os.exit(0)
		}
	}

	out_dir := args[1] if len(args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }
	rng := hl.holo_rng_seed(20261222)

	// ---- A01: Bug 0 reproduction (0/16 vs 16/16!) ----
	V_CAP :: 512
	cb := make([]hl.Holo_Vec, V_CAP); defer delete(cb)
	for i in 0 ..< V_CAP { cb[i] = hl.holo_rng_vec(&rng) }
	k16: [16]hl.Holo_Vec; v16: [16]int; acc_b0: [hl.HOLO_DIM]i32
	for i in 0 ..< 16 {
		k16[i] = hl.holo_rng_vec(&rng); v16[i] = int(hl.holo_rng_u64(&rng) % V_CAP)
		p := hl.holo_bind_gf2(k16[i], cb[v16[i]]); hl.holo_add_hv_i32(acc_b0[:], p[:], 1)
	}
	b0_bad := 0; b0_good := 0; ub: [hl.HOLO_DIM]i32
	for i in 0 ..< 16 {
		hl.holo_unbind_i32_bug0(acc_b0[:], k16[i], ub[:])
		if bi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb); bi == v16[i] { b0_bad += 1 }
		hl.holo_unbind_i32_gf2(acc_b0[:], k16[i], ub[:])
		if bi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb); bi == v16[i] { b0_good += 1 }
	}

	// ---- A02: Capacity ladder N in {8, 16, 32, 64, 128, 256} (basis points) ----
	Ns := [6]int{8, 16, 32, 64, 128, 256}
	cap_bin: [6]int; cap_i32: [6]int; cap_sdm: [6]int; cap_hop: [6]int
	for ni in 0 ..< 6 {
		N := Ns[ni]
		ks := make([]hl.Holo_Vec, N); defer delete(ks)
		vs := make([]int, N); defer delete(vs)
		acc1d: [hl.HOLO_DIM]i32
		banks: [16][hl.HOLO_DIM]i32
		hop: hl.Holo_Hopfield; defer hl.holo_hop_destroy(&hop)
		for i in 0 ..< N {
			ks[i] = hl.holo_rng_vec(&rng); vs[i] = int(hl.holo_rng_u64(&rng) % V_CAP)
			p := hl.holo_bind_gf2(ks[i], cb[vs[i]])
			hl.holo_add_hv_i32(acc1d[:], p[:], 1)
			hl.holo_add_hv_i32(banks[ks[i][0] & 15][:], p[:], 1)
			hl.holo_hop_append(&hop, ks[i], cb[vs[i]])
		}
		bin1d := hl.holo_binarize_i32_gf2(acc1d[:])
		qn := min(N, 64)
		hb := 0; hi := 0; hs := 0; hh := 0
		uh: [hl.HOLO_DIM]i32
		for qi in 0 ..< qn {
			k := ks[qi]; vid := vs[qi]
			if bi, _ := hl.holo_cleanup_bin_top1(hl.holo_bind_gf2(k, bin1d), cb); bi == vid { hb += 1 }
			hl.holo_unbind_i32_gf2(acc1d[:], k, ub[:])
			if bi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb); bi == vid { hi += 1 }
			hl.holo_unbind_i32_gf2(banks[k[0] & 15][:], k, ub[:])
			if bi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb); bi == vid { hs += 1 }
			_, _ = hl.holo_hop_query(&hop, k, 6, 0, uh[:])
			if bi, _, _ := hl.holo_cleanup_i32_top1(uh[:], cb); bi == vid { hh += 1 }
		}
		cap_bin[ni] = (hb * 10000) / qn; cap_i32[ni] = (hi * 10000) / qn
		cap_sdm[ni] = (hs * 10000) / qn; cap_hop[ni] = (hh * 10000) / qn
	}

	// ---- A03: Decayed-bank overwrite negative ghost vs amplitude-estimated delta (64 trials!) ----
	cb256 := cb[:256]
	ghost_blind: i64 = 0; ghost_est: i64 = 0; ov_est_ok := 0; unt_est_ok := 0
	for _ in 0 ..< 64 {
		ks: [12]hl.Holo_Vec; vo: [12]int
		m_b: [hl.HOLO_DIM]i32; m_e: [hl.HOLO_DIM]i32
		for i in 0 ..< 12 {
			ks[i] = hl.holo_rng_vec(&rng); vo[i] = int(hl.holo_rng_u64(&rng) % 256)
			hl.holo_decay_mulshift_i32(m_b[:], 61440)
			hl.holo_decay_mulshift_i32(m_e[:], 61440)
			p := hl.holo_bind_gf2(ks[i], cb256[vo[i]])
			hl.holo_add_hv_i32(m_b[:], p[:], 1024)
			hl.holo_add_hv_i32(m_e[:], p[:], 1024)
		}
		vn := (vo[2] + 1 + int(hl.holo_rng_u64(&rng) % 255)) % 256
		// Blind -1024 subtract
		hl.holo_unbind_i32_gf2(m_b[:], ks[2], ub[:])
		oi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb256)
		po := hl.holo_bind_gf2(ks[2], cb256[oi]); pn := hl.holo_bind_gf2(ks[2], cb256[vn])
		hl.holo_add_hv_i32(m_b[:], po[:], -1024); hl.holo_add_hv_i32(m_b[:], pn[:], 1024)
		hl.holo_unbind_i32_gf2(m_b[:], ks[2], ub[:])
		dv := cb256[vo[2]]; db := hl.holo_dot_i32_hv_gf2(ub[:], dv[:])
		ghost_blind += -db if db < 0 else db
		// Amplitude-estimated delta
		_, _, _ = hl.holo_projected_delta_overwrite(m_e[:], ks[2], cb256[vn], cb256, 1024, 16)
		hl.holo_unbind_i32_gf2(m_e[:], ks[2], ub[:])
		de := hl.holo_dot_i32_hv_gf2(ub[:], dv[:])
		ghost_est += -de if de < 0 else de
		if bi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb256); bi == vn { ov_est_ok += 1 }
		for i in 0 ..< 12 {
			if i == 2 { continue }
			hl.holo_unbind_i32_gf2(m_e[:], ks[i], ub[:])
			if bi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb256); bi == vo[i] { unt_est_ok += 1 }
		}
	}

	// ---- A04 & A05: HOLO-SDM16 (isolated 896b, Hadamard-128) + noise + OOD ----
	sdm: hl.Holo_SDM16; hl.holo_sdm16_init(&sdm)
	had := hl.holo_build_had128_table()
	k_had: [128]hl.Holo_Vec; v_had: [128]int; b_had: [128]int
	hop_n: hl.Holo_Hopfield; defer hl.holo_hop_destroy(&hop_n)
	for i in 0 ..< 128 {
		k := hl.holo_rng_vec(&rng); bt := int(hl.holo_rng_u64(&rng) % 16)
		k[0] = had[bt][0]; k[1] = had[bt][1]
		k_had[i] = k; b_had[i] = bt; v_had[i] = int(hl.holo_rng_u64(&rng) % 256)
		hl.holo_sdm16_store(&sdm, bt, k, cb256[v_had[i]], 1, 0)
		hl.holo_hop_append(&hop_n, k, cb256[v_had[i]])
	}
	noises := [4]int{0, 15, 25, 35}
	rt_ok: [4]int; rc_ok: [4]int; hp_ok: [4]int
	for ni in 0 ..< 4 {
		for qi in 0 ..< 64 {
			idx := (qi * 2) & 127
			kn := corrupt_vec(k_had[idx], noises[ni], &rng)
			adm, bi, _, bk := hl.holo_sdm16_query(&sdm, kn, cb256, 18)
			if bk == b_had[idx] { rt_ok[ni] += 1 }
			if adm && bi == v_had[idx] { rc_ok[ni] += 1 }
			uh: [hl.HOLO_DIM]i32
			ah, _ := hl.holo_hop_query(&hop_n, kn, 6, 220, uh[:])
			if ah { if hbi, _, _ := hl.holo_cleanup_i32_top1(uh[:], cb256); hbi == v_had[idx] { hp_ok[ni] += 1 } }
		}
	}
	ood_rand := 0; ood_adv := 0; ood_hop := 0
	for _ in 0 ..< 128 {
		ko := hl.holo_rng_vec(&rng)
		if adm, _, _, _ := hl.holo_sdm16_query(&sdm, ko, cb256, 18); adm { ood_rand += 1 }
		ko2 := hl.holo_rng_vec(&rng); b2 := int(hl.holo_rng_u64(&rng) % 16); ko2[0] = had[b2][0]; ko2[1] = had[b2][1]
		if adm, _, _, _ := hl.holo_sdm16_query(&sdm, ko2, cb256, 18); adm { ood_adv += 1 }
		uh: [hl.HOLO_DIM]i32
		if ah, _ := hl.holo_hop_query(&hop_n, ko, 6, 220, uh[:]); ah { ood_hop += 1 }
	}

	// ---- A06: Long-horizon committed-clock VdC (0 mul, 0 extra RAM) vs W=1024 mul-shift (k=4,6,8) ----
	ks_d := make([]hl.Holo_Vec, 1024); defer delete(ks_d)
	vs_d := make([]int, 1024); defer delete(vs_d)
	for i in 0 ..< 1024 { ks_d[i] = hl.holo_rng_vec(&rng); vs_d[i] = int(hl.holo_rng_u64(&rng) % 256) }
	ks_list := [3]uint{4, 6, 8}; h_list := [3]int{16, 32, 48}
	dec_max_o: [3]i32; dec_max_v: [3]i32; dec_rec_o: [3]int; dec_rec_v: [3]int
	for di in 0 ..< 3 {
		ksh := ks_list[di]; hz := h_list[di]
		alpha := i64(65536 - (1 << (16 - ksh)))
		mo: [hl.HOLO_DIM]i32; mv: [hl.HOLO_DIM]i32
		for t in 0 ..< 1024 {
			p := hl.holo_bind_gf2(ks_d[t], cb256[vs_d[t]])
			hl.holo_decay_mulshift_i32(mo[:], alpha); hl.holo_add_hv_i32(mo[:], p[:], 1024)
			hl.holo_decay_vdc_i32(mv[:], u32(t), ksh); hl.holo_add_hv_i32(mv[:], p[:], 32)
			for j in 0 ..< hl.HOLO_DIM {
				ao := -mo[j] if mo[j] < 0 else mo[j]; av := -mv[j] if mv[j] < 0 else mv[j]
				if ao > dec_max_o[di] { dec_max_o[di] = ao }
				if av > dec_max_v[di] { dec_max_v[di] = av }
			}
		}
		ro := 0; rv := 0
		for t := 1024 - hz; t < 1024; t += 1 {
			hl.holo_unbind_i32_gf2(mo[:], ks_d[t], ub[:])
			if bi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb256); bi == vs_d[t] { ro += 1 }
			hl.holo_unbind_i32_gf2(mv[:], ks_d[t], ub[:])
			if bi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb256); bi == vs_d[t] { rv += 1 }
		}
		dec_rec_o[di] = ro; dec_rec_v[di] = rv
	}

	// ---- A07: Hopfield append-only overwrite failure vs in-place upsert rescue + neighbor collision check ----
	hop_dup: hl.Holo_Hopfield; defer hl.holo_hop_destroy(&hop_dup)
	hop_up: hl.Holo_Hopfield; defer hl.holo_hop_destroy(&hop_up)
	k32: [32]hl.Holo_Vec; vo32: [32]int; vn8: [8]int
	for i in 0 ..< 32 {
		k32[i] = hl.holo_rng_vec(&rng); vo32[i] = int(hl.holo_rng_u64(&rng) % 64)
		hl.holo_hop_append(&hop_dup, k32[i], cb[vo32[i]])
		_, _, _ = hl.holo_hop_upsert(&hop_up, k32[i], cb[vo32[i]], 768)
	}
	for i in 0 ..< 8 {
		vn8[i] = (vo32[i] + 1 + int(hl.holo_rng_u64(&rng) % 63)) % 64
		hl.holo_hop_append(&hop_dup, k32[i], cb[vn8[i]])
		_, _, _ = hl.holo_hop_upsert(&hop_up, k32[i], cb[vn8[i]], 768)
	}
	hop_dup_ov := 0; hop_up_ov := 0
	for i in 0 ..< 8 {
		uh: [hl.HOLO_DIM]i32
		_, _ = hl.holo_hop_query(&hop_dup, k32[i], 6, 220, uh[:])
		if bi, _, _ := hl.holo_cleanup_i32_top1(uh[:], cb[:64]); bi == vn8[i] { hop_dup_ov += 1 }
		_, _ = hl.holo_hop_query(&hop_up, k32[i], 6, 220, uh[:])
		if bi, _, _ := hl.holo_cleanup_i32_top1(uh[:], cb[:64]); bi == vn8[i] { hop_up_ov += 1 }
	}
	// Collision witness: distinct key at dot=800 (>= 768) triggers non-exact overwrite warning!
	k_near := corrupt_vec(k32[0], 10, &rng) // ~820 dot >= 768, distinct identity!
	_, col_rep, col_exact := hl.holo_hop_upsert(&hop_up, k_near, cb[0], 768)

	// ---- A08/A09: RESONATOR-RELU+ (V=16,32,48,64 clean + V=32 15% noise) + MITM control + OOD ----
	regimes := [5][2]int{{16,0},{32,0},{48,0},{32,15},{64,0}}
	res_ex: [5]int; res_sw: [5]int; res_un: [5]int; res_dots: [5]u64; mitm_ops_48: u64 = 0
	t_res48_ns: u64 = 0; t_mitm48_ns: u64 = 0
	for ri in 0 ..< 5 {
		Vf := regimes[ri][0]; npct := regimes[ri][1]
		cba := make([]hl.Holo_Vec, Vf); defer delete(cba)
		cbb := make([]hl.Holo_Vec, Vf); defer delete(cbb)
		cbc := make([]hl.Holo_Vec, Vf); defer delete(cbc)
		for i in 0 ..< Vf { cba[i] = hl.holo_rng_vec(&rng); cbb[i] = hl.holo_rng_vec(&rng); cbc[i] = hl.holo_rng_vec(&rng) }
		iters := 24; restarts := 8 if Vf >= 64 else 6
		t0 := time.now()
		for tr in 0 ..< 32 {
			ta := int(hl.holo_rng_u64(&rng) % u64(Vf))
			tb := int(hl.holo_rng_u64(&rng) % u64(Vf))
			tc := int(hl.holo_rng_u64(&rng) % u64(Vf))
			comp := hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_rot_left_16(cba[ta], 2), hl.holo_rot_left_16(cbb[tb], 1)), cbc[tc])
			if npct > 0 { comp = corrupt_vec(comp, npct, &rng) }
			rr := hl.holo_factorize_3(comp, cba, cbb, cbc, .RELU_PLUS, iters, restarts, 560, u64(1000 + tr))
			res_dots[ri] += rr.dots_paid
			if rr.cert == .EXACT || rr.cert == .COMPATIBLE {
				if rr.ia == ta && rr.ib == tb && rr.ic == tc { res_ex[ri] += 1 }
				else { res_sw[ri] += 1 }
			} else { res_un[ri] += 1 }
			if Vf == 48 && npct == 0 && tr < 8 {
				tm0 := time.now()
				_, _, _, _, ops := hl.holo_mitm_exact_3(comp, cba, cbb, cbc)
				t_mitm48_ns += u64(time.duration_nanoseconds(time.since(tm0)))
				mitm_ops_48 += ops
			}
		}
		if Vf == 48 && npct == 0 { t_res48_ns = u64(time.duration_nanoseconds(time.since(t0))) }
	}
	// OOD garbage composite -> MUST return UNRESOLVED
	cba16 := cb[:16]; cbb16 := cb[16:32]; cbc16 := cb[32:48]
	ood_res := hl.holo_factorize_3(hl.holo_rng_vec(&rng), cba16, cbb16, cbc16, .RELU_PLUS, 12, 2, 560, 0xBEEF)

	// Deterministic JSON receipt
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"holo-a001-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"holo-a001\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	strings.write_string(&sb, "  \"zero_float\": true,\n")
	strings.write_string(&sb, "  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&sb, "  \"sdm16_bytes\": %d,\n", size_of(hl.Holo_SDM16))
	fmt.sbprintf(&sb, "  \"a01_bug0_n16\": {{\"legacy_bad\": %d, \"gf2_fixed\": %d}},\n", b0_bad, b0_good)
	fmt.sbprintf(&sb, "  \"a02_cap_bp_1d_bin\": [%d,%d,%d,%d,%d,%d],\n", cap_bin[0], cap_bin[1], cap_bin[2], cap_bin[3], cap_bin[4], cap_bin[5])
	fmt.sbprintf(&sb, "  \"a02_cap_bp_1d_i32\": [%d,%d,%d,%d,%d,%d],\n", cap_i32[0], cap_i32[1], cap_i32[2], cap_i32[3], cap_i32[4], cap_i32[5])
	fmt.sbprintf(&sb, "  \"a02_cap_bp_sdm16b\": [%d,%d,%d,%d,%d,%d],\n", cap_sdm[0], cap_sdm[1], cap_sdm[2], cap_sdm[3], cap_sdm[4], cap_sdm[5])
	fmt.sbprintf(&sb, "  \"a02_cap_bp_hopexp\": [%d,%d,%d,%d,%d,%d],\n", cap_hop[0], cap_hop[1], cap_hop[2], cap_hop[3], cap_hop[4], cap_hop[5])
	fmt.sbprintf(&sb, "  \"a03_decayed_overwrite_64\": {{\"ghost_blind_mean\": %d, \"ghost_est_mean\": %d, \"ov_est_ok\": %d, \"unt_est_ok\": %d}},\n", ghost_blind/64, ghost_est/64, ov_est_ok, unt_est_ok)
	fmt.sbprintf(&sb, "  \"a04_sdm_had128\": {{\"route_64\": [%d,%d,%d,%d], \"recall_64\": [%d,%d,%d,%d], \"hop_64\": [%d,%d,%d,%d], \"ood_rand_128\": %d, \"ood_adv_hdr_128\": %d, \"ood_hop_128\": %d}},\n",
		rt_ok[0], rt_ok[1], rt_ok[2], rt_ok[3], rc_ok[0], rc_ok[1], rc_ok[2], rc_ok[3], hp_ok[0], hp_ok[1], hp_ok[2], hp_ok[3], ood_rand, ood_adv, ood_hop)
	fmt.sbprintf(&sb, "  \"a06_vdc_decay_1024\": {{\"orig_max\": [%d,%d,%d], \"vdc_max\": [%d,%d,%d], \"orig_rec\": [%d,%d,%d], \"vdc_rec\": [%d,%d,%d]}},\n",
		dec_max_o[0], dec_max_o[1], dec_max_o[2], dec_max_v[0], dec_max_v[1], dec_max_v[2], dec_rec_o[0], dec_rec_o[1], dec_rec_o[2], dec_rec_v[0], dec_rec_v[1], dec_rec_v[2])
	fmt.sbprintf(&sb, "  \"a07_hop_upsert\": {{\"dup_ov_8\": %d, \"upsert_ov_8\": %d, \"len_upsert\": %d, \"collision_replaced\": %v, \"collision_exact_key\": %v}},\n",
		hop_dup_ov, hop_up_ov, len(hop_up.keys), col_rep, col_exact)
	fmt.sbprintf(&sb, "  \"a08_resonator_relup\": {{\"v16\": [%d,%d,%d,%d], \"v32\": [%d,%d,%d,%d], \"v48\": [%d,%d,%d,%d], \"v32_n15\": [%d,%d,%d,%d], \"v64\": [%d,%d,%d,%d], \"ood_is_unresolved\": %v, \"mitm48_avg_ops_8\": %d}}\n",
		res_ex[0], res_sw[0], res_un[0], res_dots[0]/32,
		res_ex[1], res_sw[1], res_un[1], res_dots[1]/32,
		res_ex[2], res_sw[2], res_un[2], res_dots[2]/32,
		res_ex[3], res_sw[3], res_un[3], res_dots[3]/32,
		res_ex[4], res_sw[4], res_un[4], res_dots[4]/32,
		ood_res.cert == .UNRESOLVED, mitm_ops_48/8)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\HOLO-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintf(&bsb, "kernel,trials,elapsed_ns\n")
	fmt.sbprintf(&bsb, "resonator_relup_v48,32,%d\n", t_res48_ns)
	fmt.sbprintf(&bsb, "mitm_exact_v48,8,%d\n", t_mitm48_ns)
	_ = os.write_entire_file(fmt.tprintf("%s\\HOLO-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))
	fmt.printf("HOLO_A001_DONE b0=%d/%d ghost=%d->%d sdm25=%d/%d(adv=%d) hop_up=%d/%d res48=%d/%d/%d(dots=%d,mitm=%d) v64=%d/%d/%d ood_unres=%v\n",
		b0_bad, b0_good, ghost_blind/64, ghost_est/64, rt_ok[2], rc_ok[2], ood_adv, hop_dup_ov, hop_up_ov,
		res_ex[2], res_sw[2], res_un[2], res_dots[2]/32, mitm_ops_48/8, res_ex[4], res_sw[4], res_un[4], ood_res.cert == .UNRESOLVED)
}
