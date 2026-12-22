package prism

// ============================================================================
// Chambers P0 (Conservation), P1 (Reversible Lenses), P2 (Spare & Charged Frames)
// Exact exhaustive integer verification over 100% of F_2^n \ {0} for n=6, 8, 12
// (63, 255, 4,095 linear functions). Zero floats, zero heap allocs.
// ============================================================================

PRISM_P0P2_Dim_Result :: struct {
	dim_n:               int,
	pop_total:           u32,
	tot_fixed:           u64,
	tot_lens_c1:         u64,
	tot_frame:           u64,
	tot_frame_ch:        u64,
	conservation_ok:     bool,
	easier_ne_harder_ok: bool,
	crossover_ok:        bool,
	vol_fixed:           [13]u32,
	vol_lens_c1:         [13]u32,
	vol_frame:           [13]u32,
	vol_frame_ch:        [13]u32,
}

PRISM_P0P2_Report :: struct {
	dims:     [3]PRISM_P0P2_Dim_Result, // n=6, 8, 12
	all_ok:   bool,
	rnd_ok:   int,
	rnd_tot:  int,
}

// Exhaustively verify generating function Z_G(z) = (1+z)^n - 1 for a basis G in GL(n, F_2).
pr_check_conservation_gf :: proc "contextless" (g: PRISM_GF2_Mat, expected: ^[13]u32) -> (ok: bool, digest: u64) {
	inv, iok := pr_gf2_inv(g)
	if !iok { return false, 0 }
	git := pr_gf2_transpose(inv)
	hist: [13]u32
	n_all := (1 << uint(g.n)) - 1
	digest = 0x5030_0001_0000_0000 | u64(g.n)
	for a in 1..=n_all {
		w := pr_pop16(pr_gf2_apply_vec(git, u16(a)))
		hist[w] += 1
		digest = pr_mix64(digest, u64(a) | (u64(w) << 16))
	}
	for w in 0..=g.n {
		if hist[w] != expected[w] { return false, digest }
	}
	return true, digest
}

pr_run_p0_p2 :: proc "contextless" (core: ^PRISM_Observatory_Core) -> (rep: PRISM_P0P2_Report) {
	ns := [3]int{6, 8, 12}
	rng := pr_rng_seed(0x5030_2026)
	rep.all_ok = true

	for di in 0..<3 {
		n := ns[di]
		n_all := (1 << uint(n)) - 1
		dres := &rep.dims[di]
		dres.dim_n = n
		dres.pop_total = u32(n_all)

		// Closed-form expected histogram (1+z)^n - 1
		exp_hist: [13]u32
		for w in 1..=n { exp_hist[w] = u32(pr_comb(n, w)) }

		// Exhaustively accumulate P0 (Fixed), P1 (Pivot Involution {I, G}, c_tog=1),
		// P2 (Spare-Wing Frame I U {1^n}), and Charged Frame (+1 carry rent on every law)
		core.hist_fixed = {}
		core.hist_lens  = {}
		core.hist_frame = {}
		a_star := u16(n_all)
		g_piv := pr_gf2_make_row_inv(a_star, n)
		g_inv, _ := pr_gf2_inv(g_piv)
		git := pr_gf2_transpose(g_inv)
		c_tog := 1

		for a in 1..=n_all {
			au := u16(a)
			wf := pr_pop16(au)
			wg := pr_pop16(pr_gf2_apply_vec(git, au))
			wl := wf if wf < c_tog + wg else c_tog + wg
			// Spare-Wing Frame with all-ones extra atom: min(wf, 1 + (n - wf))
			wfr := wf if wf < 1 + (n - wf) else 1 + (n - wf)
			core.hist_fixed[wf] += 1
			core.hist_lens[wl]  += 1
			core.hist_frame[wfr] += 1
			dres.tot_fixed    += u64(wf)
			dres.tot_lens_c1  += u64(wl)
			dres.tot_frame    += u64(wfr)
			dres.tot_frame_ch += u64(wfr + 1)
		}

		// Verify P0 histogram & exact conservation across pivot involution + 4 random GL(n, F_2)
		cons_ok := true
		for w in 0..=n {
			if core.hist_fixed[w] != exp_hist[w] { cons_ok = false }
		}
		ok_piv, dig_piv := pr_check_conservation_gf(g_piv, &exp_hist)
		if !ok_piv { cons_ok = false }
		rep.rnd_tot += 1
		if ok_piv { rep.rnd_ok += 1 }
		for _ in 0..<4 {
			rm := pr_gf2_rand_invertible(&rng, n)
			okr, _ := pr_check_conservation_gf(rm, &exp_hist)
			rep.rnd_tot += 1
			if okr { rep.rnd_ok += 1 } else { cons_ok = false }
		}
		dres.conservation_ok = cons_ok

		// Negative control: verify arbitrary non-involution G can have easier != harder
		// while still conserving Z_G(z) identically!
		enh_ok := false
		for _ in 0..<16 {
			rm := pr_gf2_rand_invertible(&rng, n)
			rm2 := pr_gf2_mul(rm, rm)
			if pr_gf2_eq(rm2, pr_gf2_eye(n)) { continue }
			rm_inv, rok := pr_gf2_inv(rm)
			if !rok { continue }
			rmit := pr_gf2_transpose(rm_inv)
			easier, harder := 0, 0
			for a in 1..=n_all {
				w0 := pr_pop16(u16(a))
				w1 := pr_pop16(pr_gf2_apply_vec(rmit, u16(a)))
				if w1 < w0 { easier += 1 } else if w1 > w0 { harder += 1 }
			}
			if easier != harder {
				enh_ok = true
				break
			}
		}
		dres.easier_ne_harder_ok = enh_ok

		// Accessibility Volume curves V_S(b) for b = 1..n
		for b in 1..=n {
			vf, vl, vfr, vfc: u32 = 0, 0, 0, 0
			for k in 1..=n {
				if k <= b {
					vf  += core.hist_fixed[k]
					vl  += core.hist_lens[k]
					vfr += core.hist_frame[k]
				}
				if k + 1 <= b {
					vfc += core.hist_frame[k]
				}
			}
			dres.vol_fixed[b]    = vf
			dres.vol_lens_c1[b]  = vl
			dres.vol_frame[b]    = vfr
			dres.vol_frame_ch[b] = vfc
		}

		// Verify Charged-Frame Crossover:
		//   For ALL b <= n/2: Lens strictly beats Charged Frame!
		//   At b == n/2 + 1: Charged Frame reaches 100% (pop_total)!
		cross_ok := true
		for b in 1..=(n / 2) {
			if dres.vol_lens_c1[b] <= dres.vol_frame_ch[b] { cross_ok = false }
		}
		if dres.vol_frame_ch[n / 2 + 1] != u32(n_all) { cross_ok = false }
		dres.crossover_ok = cross_ok

		// Emit 3 cache-line profile receipts (Fixed, Rev Lens, Charged Frame)
		b_lo := n / 2
		b_hi := n / 2 + 1
		pr_emit_profile(core, PRISM_Profile_Receipt_64{
			magic_ver        = PRISM_MAGIC,
			chamber_id       = PRISM_CH_P0,
			specimen_kind    = PRISM_SK_FIXED_BASIS,
			dim_n            = u8(n),
			belnap_status    = 1 if cons_ok else 3,
			pop_total        = u32(n_all),
			finite_reachable = u32(n_all),
			vol_b_low        = dres.vol_fixed[b_lo],
			vol_b_high       = dres.vol_fixed[b_hi],
			total_rep_cost   = dres.tot_fixed,
			total_dev_cost   = dres.tot_fixed,
			total_real_cost  = dres.tot_fixed,
			custody_digest   = dig_piv,
		})
		pr_emit_profile(core, PRISM_Profile_Receipt_64{
			magic_ver        = PRISM_MAGIC,
			chamber_id       = PRISM_CH_P1,
			specimen_kind    = PRISM_SK_REV_LENS,
			dim_n            = u8(n),
			belnap_status    = 1 if cons_ok else 3,
			pop_total        = u32(n_all),
			finite_reachable = u32(n_all),
			vol_b_low        = dres.vol_lens_c1[b_lo],
			vol_b_high       = dres.vol_lens_c1[b_hi],
			total_rep_cost   = dres.tot_lens_c1,
			total_dev_cost   = dres.tot_lens_c1,
			total_real_cost  = dres.tot_lens_c1,
			custody_digest   = pr_mix64(dig_piv, dres.tot_lens_c1),
		})
		pr_emit_profile(core, PRISM_Profile_Receipt_64{
			magic_ver        = PRISM_MAGIC,
			chamber_id       = PRISM_CH_P2,
			specimen_kind    = PRISM_SK_CHARGED_FRAME,
			dim_n            = u8(n),
			belnap_status    = 1 if cross_ok else 2,
			pop_total        = u32(n_all),
			finite_reachable = u32(n_all),
			vol_b_low        = dres.vol_frame_ch[b_lo],
			vol_b_high       = dres.vol_frame_ch[b_hi],
			total_rep_cost   = dres.tot_frame_ch,
			total_dev_cost   = dres.tot_frame_ch,
			total_real_cost  = dres.tot_frame_ch,
			custody_digest   = pr_mix64(dig_piv, dres.tot_frame_ch),
		})

		if !cons_ok || !cross_ok || !enh_ok { rep.all_ok = false }
	}

	// Exact totals check (n=6: 192/178/154; n=8: 1024/948/837; n=12: 24576/22828/20618)
	if rep.dims[0].tot_fixed != 192 || rep.dims[0].tot_lens_c1 != 178 || rep.dims[0].tot_frame != 154 { rep.all_ok = false }
	if rep.dims[1].tot_fixed != 1024 || rep.dims[1].tot_lens_c1 != 948 || rep.dims[1].tot_frame != 837 { rep.all_ok = false }
	if rep.dims[2].tot_fixed != 24576 || rep.dims[2].tot_lens_c1 != 22828 || rep.dims[2].tot_frame != 20618 { rep.all_ok = false }
	return rep
}
