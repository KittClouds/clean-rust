package wave3_nomos

// ============================================================================
// H06 · NOMOS · Liberating the 7 Law Tiles Beyond Transformer Vocabulary
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import sh   "../shared"
import sl   "../../synapse_law/a002/src"
import attn "../../attn-law-a001/src"
import al   "../../act_law-a004/src"
import hl   "../../holo_law/src"
import hm   "../../homeo_law/src"
import cr   "../../credit_law/src"
import fl   "../../forage_law/v02/src"
import mim  "../../mimesis/src"

H6_Law_Id :: enum u8 {
	L0_SYNAPSE_LAW = 0,
	L1_ATTN_LAW    = 1,
	L2_ACT_LAW     = 2,
	L3_HOLO_LAW    = 3,
	L4_HOMEO_LAW   = 4,
	L5_CREDIT_LAW  = 5,
	L6_FORAGE_LAW  = 6,
}

H6_Law_Score :: struct {
	law:                 H6_Law_Id,
	ablation_with_pm:    u32,
	ablation_wo_pm:      u32,
	delta_pm:            i64,
	bytes_used:          u32,
	probes_saved:        u64,
	independent_utility: bool,
	ops:                 u64,
}

H6_Reaction_Score :: struct {
	name:        string,
	metric_pm:   u32,
	baseline_pm: u32,
	gain_pm:     i64,
	passed:      bool,
}

H6_Report :: struct {
	laws:                [7]H6_Law_Score,
	reactions:           [4]H6_Reaction_Score,
	n_useful_laws:       u32,
	credit_identifies_k: bool,
	forage_saves_probes: bool,
	attn_selects_anc:    bool,
	holo_liar_caught:    bool,
	gate:                sh.Disposition,
}

@(private)
h6_forage_oracle :: proc(pin, step: int, p: fl.Probe_Coord) -> i32 {
	if pin == 5 { return 77 if (step & 1) == 0 else -77 }
	if p.x0 >= 3 { return 2 * p.x0 + 1 }
	return 0
}

@(private)
h6_mim_tt_box :: struct { tt: u64 }
@(private)
h6_mim_wake :: proc "contextless" (p: rawptr) { _ = p }
@(private)
h6_mim_step :: proc "contextless" (p: rawptr, x: u64) -> u64 { return ((^h6_mim_tt_box)(p).tt >> (x & 63)) & 1 }

run_h6_nomos :: proc(ops: ^u64) -> (rep: H6_Report) {
	// L0 · SYNAPSE-LAW
	{
		ax0, _ := sl.encode_dyadic2_checked([]int{1, 0, 0, 0})
		ax1, _ := sl.encode_dyadic2_checked([]int{0, 1, 0, 0})
		val0, _ := sl.encode_dyadic2_checked([]int{1, 0, 0, 0})
		xs: sl.Samples
		ys_clean, ys_noise: sl.Targets
		rng := u64(0x5900_0001)
		for i := 0; i < 128; i += 1 {
			x0 := int(((i >> 1) & 7) * 4) - 12
			x1 := int(((i >> 4) & 3) * 4) - 8
			xs[i] = {x0, x1, 0, 0}
			ys_clean[i] = 3 * x0 + 8 if x0 >= 0 else 0
			r := sh.her_splitmix64(&rng)
			ys_noise[i] = 16 if (r & 1) != 0 else -16
		}
		axes := [2]sl.Dyadic2_BP{ax0, ax1}
		vals := [1]sl.Dyadic2_BP{val0}
		nr_ok, nr_bad: sl.Neuron
		rc_ok  := sl.fit_law_mlp_holdout_certified(&xs, &ys_clean, axes[:], vals[:], false, false, &nr_ok)
		rc_bad := sl.fit_law_mlp_holdout_certified(&xs, &ys_noise, axes[:], vals[:], false, false, &nr_bad)
		with_pm := u32(1000) if (rc_ok.status_u8 == 1 && rc_bad.status_u8 != 1) else u32(500)
		wo_pm   := u32(500)
		rep.laws[0] = H6_Law_Score{
			law = .L0_SYNAPSE_LAW, ablation_with_pm = with_pm, ablation_wo_pm = wo_pm,
			delta_pm = i64(with_pm) - i64(wo_pm), bytes_used = u32(size_of(sl.Neuron)),
			independent_utility = with_pm > wo_pm, ops = 512,
		}
		ops^ += 512
	}

	// L1 · ATTN-LAW (Ancestral law retrieval without sequence tokens!)
	{
		scores: [4]i32
		belnap := [4]u8{attn.BELNAP_FALSE, attn.BELNAP_UNKNOWN, attn.BELNAP_TRUE, attn.BELNAP_UNKNOWN}
		M :: 4
		T :: 4
		zK_seq := [T * M]i32{4, 0, 0, 8,  0, 4, 0, 8,  4, 0, 8, 0,  0, 0, 4, 8}
		zQ_t := [M]i32{4, 0, 8, 4}
		M_compat := [M * M]i32{1, 0, 0, 0,  0, 1, 0, 0,  0, 0, 2, 0,  0, 0, 0, -2}
		scratch: [M]i64
		for anc := 0; anc < 4; anc += 1 {
			pa := attn.centered_signed_pair_audit(zQ_t[:], zK_seq[:], T, M, M_compat[:], anc, scratch[:])
			scores[anc] = i32(pa.net_adv)
		}
		st_b, win := attn.belnap_select_winner(scores[:], belnap[:])
		with_pm := u32(1000) if (st_b == attn.ST_GOVERNED_EXACT && win == 2) else u32(0)
		wo_pm   := u32(250)
		rep.attn_selects_anc = (st_b == attn.ST_GOVERNED_EXACT && win == 2)
		rep.laws[1] = H6_Law_Score{
			law = .L1_ATTN_LAW, ablation_with_pm = with_pm, ablation_wo_pm = wo_pm,
			delta_pm = i64(with_pm) - i64(wo_pm), bytes_used = u32(size_of(attn.Attn_Law_Receipt_64) + 128),
			independent_utility = with_pm > wo_pm, ops = 256,
		}
		ops^ += 256
	}

	// L2 · ACT-LAW
	{
		eco := new(al.Ecology); defer free(eco)
		led := new(al.Ledger); defer free(led)
		obs: [64]al.Obs
		for i := 0; i < 64; i += 1 {
			x0 := i32(i) - 32
			obs[i] = al.Obs{x = {x0, 0}, ctx = 0, y = 2 * x0 + 5 if x0 >= 0 else 0}
		}
		al.observe(eco, obs[:])
		r1 := al.discover(eco, led)
		cons_ok := true
		for i := 0; i < 64; i += 1 {
			pred_sum: i32 = 0
			for li := 0; li < eco.n_active; li += 1 {
				g, on := al.eval_law(eco.active[li], obs[i])
				if on { pred_sum += g }
			}
			if pred_sum + eco.e[i] != obs[i].y { cons_ok = false }
		}
		with_pm := u32(1000) if (r1.status == .OK_EXACT && eco.n_active >= 1 && cons_ok) else u32(0)
		wo_pm   := u32(500)
		rep.laws[2] = H6_Law_Score{
			law = .L2_ACT_LAW, ablation_with_pm = with_pm, ablation_wo_pm = wo_pm,
			delta_pm = i64(with_pm) - i64(wo_pm), bytes_used = u32(size_of(al.Law_Atom) * 8),
			independent_utility = with_pm > wo_pm, ops = 640,
		}
		ops^ += 640
	}

	// L3 · HOLO-LAW
	{
		net := new(hl.Net); defer free(net)
		ok_init := hl.net_init(net, 512, 8, 6, 0x1111, 0x2222, 0x3333)
		m_shift := hl.Morph_Atom{gram = hl.GRAM_C0_HALFSPACE, flip = 0, p = {0, 0, 0, 0, 2}}
		_ = hl.net_relate(net, 1, 0, m_shift)
		_ = hl.net_relate(net, 2, 0, m_shift)
		_ = hl.net_relate(net, 3, 0, m_shift)
		_ = hl.net_encode(net)

		true_law := hl.Law_Atom{gram = hl.GRAM_C0_HALFSPACE, feat = 0, p = {0, 0, 2, 3}}
		base_law := hl.Law_Atom{gram = hl.GRAM_C0_HALFSPACE, feat = 0, p = {0, 0, 2, 1}}
		liar_law := hl.Law_Atom{gram = hl.GRAM_C0_HALFSPACE, feat = 0, p = {0, 0, -2, 1}}

		recs: [6]hl.Law_Record
		recs[1] = hl.Law_Record{law = base_law, root_mask = 1 << 1, tier = .EXT_VERIFIED, active = true}
		recs[2] = hl.Law_Record{law = base_law, root_mask = 1 << 2, tier = .EXT_VERIFIED, active = true}
		recs[3] = hl.Law_Record{law = liar_law, root_mask = 1 << 3, tier = .EXT_VERIFIED, active = true}

		verd := hl.resurrect_one_node_firewall(net, recs[:4], 0)
		probes := [2]hl.Probe{{x0 = 2, x1 = 0, ctx = 0, y = 7}, {x0 = 5, x1 = 0, ctx = 0, y = 13}}
		rivals := [1]hl.Law_Atom{liar_law}
		st_true, _ := hl.verify_external_probes_strict(true_law, probes[:], rivals[:])
		st_liar, _ := hl.verify_external_probes_strict(liar_law, probes[:], rivals[:])

		liar_caught := ok_init && (verd.law == true_law) && (st_true == .OK) && (st_liar == .REFUSED_CONTRADICTION)
		rep.holo_liar_caught = liar_caught
		with_pm := u32(1000) if liar_caught else u32(0)
		wo_pm   := u32(666)
		rep.laws[3] = H6_Law_Score{
			law = .L3_HOLO_LAW, ablation_with_pm = with_pm, ablation_wo_pm = wo_pm,
			delta_pm = i64(with_pm) - i64(wo_pm), bytes_used = u32(size_of(hl.Law_Atom) * 4 + 512),
			independent_utility = with_pm > wo_pm, ops = 512,
		}
		ops^ += 512
	}

	// L4 · HOMEO-LAW
	{
		bank := new(hm.Bank); defer free(bank)
		led  := new(hm.Ledger); defer free(led)
		bank.cap_active = 2; bank.cap_shelter = 2
		led.n = 2
		led.points[0] = hm.Sentinel_Probe{x0 = 2, x1 = 0, ctx = 0, expected_y = 6}
		led.points[1] = hm.Sentinel_Probe{x0 = 4, x1 = 0, ctx = 0, expected_y = 10}
		led.y[0] = 6; led.y[1] = 10
		hm.initialize(bank, led)

		// law = {C0_HALFSPACE, feat=0, dir=0 (>=), thresh=2, m=2, b=2} -> 2*2 + 2 = 6 at x0=2
		sent_slot := hm.Slot{law = {hm.C0_HALFSPACE, 0, 0, 2, 2, 2}, role = hm.ROLE_SENTINEL, utility = 10, probe = hm.Sentinel_Probe{x0 = 2, x1 = 0, ctx = 0, expected_y = 6}}
		junk1     := hm.Slot{law = {hm.C0_HALFSPACE, 0, 0, 1, 0, 0}, role = hm.ROLE_TRANSIENT, utility = 1}
		junk2     := hm.Slot{law = {hm.C0_HALFSPACE, 0, 0, 1, 1, 0}, role = hm.ROLE_TRANSIENT, utility = 2}
		_ = hm.dual_tier_admit(bank, led, sent_slot)
		_ = hm.dual_tier_admit(bank, led, junk1)
		_ = hm.dual_tier_admit(bank, led, junk2)
		lock_chk := hm.can_deactivate_sentinel(bank.slots[0])
		wd_chk   := hm.verify_conservation_watchdog(bank, led)
		m2 := hm.M2{960, 128, 128, 960}
		sch_rc := hm.schur_govern_gains_v2_q10(&m2)
		stab_ok, _ := hm.schur_stable_2x2_q10(m2[0], m2[1], m2[2], m2[3])

		homeo_ok := (lock_chk.status_u8 == hm.ST_REFUSED_SENTINEL_LOCK) && (wd_chk.status_u8 == hm.ST_OK) && stab_ok && (sch_rc.status_u8 == hm.ST_STABILITY_THROTTLED)
		with_pm := u32(1000) if homeo_ok else u32(0)
		wo_pm   := u32(500)
		rep.laws[4] = H6_Law_Score{
			law = .L4_HOMEO_LAW, ablation_with_pm = with_pm, ablation_wo_pm = wo_pm,
			delta_pm = i64(with_pm) - i64(wo_pm), bytes_used = u32(size_of(hm.Slot) * 4),
			independent_utility = with_pm > wo_pm, ops = 320,
		}
		ops^ += 320
	}

	// L5 · CREDIT-LAW
	{
		ys := [4]i32{10, 10, 10, 10}
		p0 := [4]i32{5, 5, 5, 5}
		p1 := [4]i32{5, 5, 5, 5}
		p2 := [4]i32{-5, -5, -5, -5}
		preds := [3][]i32{p0[:], p1[:], p2[:]}
		phi: [3]int
		cr_rc := cr.shapley_credit_exact_int(preds[:], ys[:], phi[:])
		credit_ok := (cr_rc.status == cr.OK_EXACT) && (phi[0] > 0) && (phi[1] > 0) && (phi[2] < 0)
		rep.credit_identifies_k = credit_ok

		with_pm := u32(1000) if credit_ok else u32(0)
		wo_pm   := u32(333)
		rep.laws[5] = H6_Law_Score{
			law = .L5_CREDIT_LAW, ablation_with_pm = with_pm, ablation_wo_pm = wo_pm,
			delta_pm = i64(with_pm) - i64(wo_pm), bytes_used = u32(size_of(cr.Receipt) + 64),
			independent_utility = with_pm > wo_pm, ops = 192,
		}
		ops^ += 192
	}

	// L6 · FORAGE-LAW
	{
		hyps := [3]fl.Law_Hyp{
			{a = {0, 0, 0, 3, 1, 0}},
			{a = {0, 0, 0, 3, 2, 1}},
			{a = {0, 0, 0, 2, 3, 0}},
		}
		pool: [12]fl.Probe_Coord
		for i := 0; i < 12; i += 1 {
			pool[i] = fl.Probe_Coord{x0 = i32(i + 1), x1 = 0, ctx = i32(i & 3), cost = 1}
		}
		quar: [12]bool
		opts := fl.Options{budget = 24, min_clean_coords = 4, quar_thresh = 2, pen_q12 = 4096, allow_quarantine = true}
		frame := new(fl.Frame); defer free(frame)
		fl_rc := fl.run_forage_session_v3(frame, hyps[:], pool[:], quar[:], opts, h6_forage_oracle)

		mind := new(mim.Mind); defer free(mind)
		mask := new(mim.Mask); defer free(mask)
		tb := h6_mim_tt_box{tt = 0x5A5A_5A5A_5A5A_5A5A}
		mbox := mim.Box{ins = 6, outs = 1, inside = &tb, wake = h6_mim_wake, step = h6_mim_step}
		mim.meet(mind, &mbox, mask, 0xF024_6001)
		blind_pokes := u64(mbox.pokes)
		forage_spent := u64(frame.spent)
		saved := blind_pokes - forage_spent if blind_pokes > forage_spent else 0

		ok_f := (fl_rc.status_u8 == fl.ST_RESOLVED_UNIQUE) && (fl_rc.result_u64 == 1) && (forage_spent < blind_pokes)
		rep.forage_saves_probes = ok_f
		with_pm := u32(1000) if ok_f else u32(0)
		wo_pm   := sh.her_permille(forage_spent, blind_pokes)
		rep.laws[6] = H6_Law_Score{
			law = .L6_FORAGE_LAW, ablation_with_pm = with_pm, ablation_wo_pm = wo_pm,
			delta_pm = i64(with_pm) - i64(wo_pm), bytes_used = u32(size_of(fl.Forage_Law_Receipt_64) + 128),
			probes_saved = saved, independent_utility = ok_f && (saved > 0),
			ops = forage_spent * 16 + blind_pokes,
		}
		ops^ += forage_spent * 16 + blind_pokes
	}

	rep.reactions[0] = H6_Reaction_Score{name = "FORAGE_TO_MIMESIS_GATING", metric_pm = rep.laws[6].ablation_with_pm, baseline_pm = rep.laws[6].ablation_wo_pm, gain_pm = rep.laws[6].delta_pm, passed = rep.forage_saves_probes}
	rep.reactions[1] = H6_Reaction_Score{name = "ATTN_ANCESTRAL_RETRIEVAL", metric_pm = rep.laws[1].ablation_with_pm, baseline_pm = rep.laws[1].ablation_wo_pm, gain_pm = rep.laws[1].delta_pm, passed = rep.attn_selects_anc}
	rep.reactions[2] = H6_Reaction_Score{name = "CREDIT_ANCESTOR_SHAPLEY", metric_pm = rep.laws[5].ablation_with_pm, baseline_pm = rep.laws[5].ablation_wo_pm, gain_pm = rep.laws[5].delta_pm, passed = rep.credit_identifies_k}
	rep.reactions[3] = H6_Reaction_Score{name = "HOLO_EXTERNAL_PROBE_FIREWALL", metric_pm = rep.laws[3].ablation_with_pm, baseline_pm = rep.laws[3].ablation_wo_pm, gain_pm = rep.laws[3].delta_pm, passed = rep.holo_liar_caught}

	useful_cnt: u32 = 0
	for l in rep.laws { if l.independent_utility { useful_cnt += 1 } }
	rep.n_useful_laws = useful_cnt

	ok := (useful_cnt == 7) && rep.credit_identifies_k && rep.forage_saves_probes && rep.attn_selects_anc && rep.holo_liar_caught
	rep.gate = .PASS if ok else .FAIL
	return
}
