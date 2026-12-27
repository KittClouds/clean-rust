package ten_tile_drive_a001

// ============================================================================
// TRACK T1 · THE THREE MINDS MEET
//   Live unmodified: glasswing-phoenix-a001 (PHX_WingV3)
//                  x phantomwing-a003       (pw4_compile_6wire + phase stream)
//                  x mimesis                (black-box Mind reverse-engineering!)
//
// 1A: Glasswing Phoenix V3 A -> B -> A continual world swap & resurrection
//     (Vault ON vs Vault OFF across 8 seeds: 1536t A -> 1536t B -> 512t A).
// 1B: Phantomwing-a003 compiles 6-wire bent function `((a|b)^(c&d))^(e&f)`
//     (clean AND 1-bit poisoned!) plus phase-flip stream, then hands its
//     compiled circuit inside a `mimesis.Box` to live Mimesis (zero internal
//     access!) to test exact black-box reverse-engineering (`mistakes == 0`).
// 1C: Glasswing-V3 -> Mimesis cross-mind audit: freeze a converged PHX_WingV3
//     feature bank (6 input wires -> 2 output bits) inside a `mimesis.Box` and
//     let Mimesis reverse-engineer what Glasswing-V3 actually learned!
// ============================================================================

import gw  "../../glasswing-tempest-a002/src"
import phx "../../glasswing-phoenix-a001/src"
import pw4 "../../phantomwing-a003/src"
import mim "../../mimesis/src"

T1_Report :: struct {
	// 1A: Glasswing Phoenix V3 Vault ON vs OFF (A -> B -> A)
	gw_seeds:              u32,
	gw_v3_on_acc_a1_pm:    u32, // last 256t of World A1
	gw_v3_on_acc_b_pm:     u32, // last 256t of World B
	gw_v3_on_resurr_pm:    u32, // first 256t upon returning to World A (Vault resurrection!)
	gw_v3_off_resurr_pm:   u32, // same with Vault OFF
	gw_v3_on_alarms:       u32,
	gw_v3_on_vault_hits:   u32,
	gw_v3_bytes:           u32,

	// 1B: Phantomwing-a003 6-wire bent + 1-bit poison + phase stream -> Mimesis
	pw_bent_truth:         u64,
	pw_bent_clean_tt:      u64,
	pw_bent_clean_err:     u32,
	pw_bent_clean_bill:    u64,
	pw_bent_poison_tt:     u64,
	pw_bent_poison_err:    u32, // error vs true unpoisoned bent!
	pw_bent_poison_bill:   u64,
	pw_phase_v4_pm:        u32,
	pw_phase_cum_pm:       u32,
	mim_on_pw_sure:        bool,
	mim_on_pw_mistakes:    u32,
	mim_on_pw_pokes:       u32,
	mim_on_pw_kind:        u8,
	mim_on_pw_face:        u64,

	// 1C: Mimesis reverse-engineers a live converged Glasswing-V3 readout!
	mim_on_gw_sure_wires:  u32, // out of 2 output bits
	mim_on_gw_mistakes:    u32,
	mim_on_gw_pokes:       u32,
	mim_on_gw_kind:        u8,
	mim_on_gw_face:        u64,
	mim_on_gw_bank_n:      u32,

	all_ok:                bool,
	receipt:               Ttd_Receipt_64,
}

@(private)
t1_rand_x24 :: #force_inline proc "contextless" (r: ^gw.GW_Rng) -> u32 {
	return gw.gw_rng_next(r) & 0xFF_FFFF
}

// Mimesis Box wrapper #1: executes Phantomwing-a003's compiled 6-wire u64 truth table!
@(private)
Pw_Box_Ctx :: struct {
	tt: u64,
}

@(private)
pw_box_wake :: proc "contextless" (inside: rawptr) {
	_ = inside
}

@(private)
pw_box_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
	ctx := cast(^Pw_Box_Ctx)inside
	return (ctx.tt >> (x & 63)) & 1
}

// Mimesis Box wrapper #2: executes a FROZEN snapshot of Glasswing-V3's converged
// learned bank + winning triple model on 6 active input bits (6 in -> 2 out)!
@(private)
Gw_Box_Ctx :: struct {
	bank:   [gw.GW_S]gw.GW_Maj,
	bank_n: u8,
	winner: gw.GW_Winner,
}

@(private)
gw_box_wake :: proc "contextless" (inside: rawptr) {
	_ = inside
}

@(private)
gw_box_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
	ctx := cast(^Gw_Box_Ctx)inside
	// Map 6 input bits into Glasswing's 24-bit input space (replicated cleanly across nibbles)
	x24 := u32(x & 63) | (u32(x & 63) << 6) | (u32(x & 63) << 12) | (u32(x & 63) << 18)
	u: u32 = 0
	for i in 0 ..< int(ctx.bank_n) {
		u |= u32(gw.gw_maj_eval_bit(ctx.bank[i], x24)) << uint(i)
	}
	rk := gw.gw_triple_key(&ctx.winner.q, u)
	yv := ctx.winner.y[rk]
	return u64(yv & 3) if yv < 4 else 0
}

run_t1_three_minds :: proc() -> (rep: T1_Report) {
	rep.gw_seeds = 8
	rep.gw_v3_bytes = u32(size_of(phx.PHX_WingV3))

	w_on  := new(phx.PHX_WingV3); defer free(w_on)
	w_off := new(phx.PHX_WingV3); defer free(w_off)

	a1_ok, b_ok, res_on_ok, res_off_ok, den_256: u64
	gw_ctx: Gw_Box_Ctx
	captured_gw := false

	for si := u32(0); si < rep.gw_seeds; si += 1 {
		seed := u32(801) + si
		r_a := gw.GW_Rng{x = seed * 775729 + 17}
		pa, pb: gw.GW_Pool
		gw.gw_pool_init(&pa, &r_a); gw.gw_pool_init(&pb, &r_a)
		pp: [2][2]gw.GW_Program
		for i in 0 ..< 2 {
			for j in 0 ..< 2 {
				gw.gw_program_init(&pp[i][j], &r_a, false, 0)
			}
		}
		mix := gw.gw_rng_next(&r_a) & 4095
		for gw.gw_pop32(mix) != 6 { mix = gw.gw_rng_next(&r_a) & 4095 }

		phx.phx_w3_reset(w_on,  true, true, true, true, true, true,  false)
		phx.phx_w3_reset(w_off, true, true, true, true, true, false, false)

		// Phase 1: World A (1,536 ticks)
		for t := 0; t < 1536; t += 1 {
			x := t1_rand_x24(&r_a)
			c := gw.gw_rng_pick(&r_a, 2)
			y := gw.gw_program_label(&pp[0][c], x, &pa, &pb, 0)
			p_on := phx.phx_w3_step(w_on, x, c, y)
			_ = phx.phx_w3_step(w_off, x, c, y)
			if t >= 1280 {
				a1_ok += u64(20 - gw.gw_pop32(p_on.word ~ y))
				den_256 += 20
			}
		}
		if !captured_gw && w_on.bank_n >= 3 {
			gw_ctx.bank = w_on.bank
			gw_ctx.bank_n = w_on.bank_n
			gw_ctx.winner = w_on.model[0][0]
			rep.mim_on_gw_bank_n = u32(w_on.bank_n)
			captured_gw = true
		}

		// Phase 2: Abrupt Swap to World B (1,536 ticks)
		for t := 0; t < 1536; t += 1 {
			x := t1_rand_x24(&r_a)
			c := gw.gw_rng_pick(&r_a, 2)
			y := gw.gw_program_label(&pp[1][c], x, &pa, &pb, mix)
			p_on := phx.phx_w3_step(w_on, x, c, y)
			_ = phx.phx_w3_step(w_off, x, c, y)
			if t >= 1280 {
				b_ok += u64(20 - gw.gw_pop32(p_on.word ~ y))
			}
		}

		// Phase 3: Return to World A (first 256 ticks measure Vault resurrection!)
		for t := 0; t < 256; t += 1 {
			x := t1_rand_x24(&r_a)
			c := gw.gw_rng_pick(&r_a, 2)
			y := gw.gw_program_label(&pp[0][c], x, &pa, &pb, 0)
			p_on  := phx.phx_w3_step(w_on,  x, c, y)
			p_off := phx.phx_w3_step(w_off, x, c, y)
			res_on_ok  += u64(20 - gw.gw_pop32(p_on.word ~ y))
			res_off_ok += u64(20 - gw.gw_pop32(p_off.word ~ y))
		}
		rep.gw_v3_on_alarms += u32(w_on.cusum_alarms)
		rep.gw_v3_on_vault_hits += u32(w_on.vault.full_hits)
	}

	rep.gw_v3_on_acc_a1_pm  = ttd_permille(a1_ok, den_256)
	rep.gw_v3_on_acc_b_pm   = ttd_permille(b_ok, den_256)
	rep.gw_v3_on_resurr_pm  = ttd_permille(res_on_ok, den_256)
	rep.gw_v3_off_resurr_pm = ttd_permille(res_off_ok, den_256)

	// 1B: Phantomwing-a003 6-wire bent function `((a|b)^(c&d))^(e&f)` (clean & 1-bit poisoned!)
	p6 := pw4.PW4_PINS6
	bent_true := ((p6[0] | p6[1]) ~ (p6[2] & p6[3])) ~ (p6[4] & p6[5])
	rep.pw_bent_truth = bent_true

	tbl := new(pw4.PW4_Table64); defer free(tbl)
	// Clean 48-of-64 sparse mask (deterministic 75% observed)
	obs_mask := u64(0xFFFF_FFFF_FFFF_FFFF) ~ u64(0x0001_0100_1004_0201)
	out_clean := pw4.pw4_compile_6wire(bent_true, obs_mask, tbl)
	rep.pw_bent_clean_tt   = out_clean.tt
	rep.pw_bent_clean_err  = u32(pw4.pw4_err64(out_clean.tt, bent_true, ~u64(0)))
	rep.pw_bent_clean_bill = out_clean.bill

	// 1-bit poisoned observation on FULL 64-bit bent table (zero-half-pin / noisy RM(2,6) recovery!)
	bent_poisoned := bent_true ~ (u64(1) << 27)
	out_pois := pw4.pw4_compile_6wire(bent_poisoned, ~u64(0), tbl)
	rep.pw_bent_poison_tt   = out_pois.tt
	rep.pw_bent_poison_err  = u32(pw4.pw4_err64(out_pois.tt, bent_true, ~u64(0)))
	rep.pw_bent_poison_bill = out_pois.bill

	// Live Phantomwing-a003 Phase-Invariant Stream across 16 worlds
	pst: pw4.PW4_Stream_Stats
	for wi := u64(0); wi < 16; wi += 1 {
		pw4.pw4_run_phase_and_lag_world(0x7100_0001 + wi * 7919, &pst)
	}
	rep.pw_phase_v4_pm  = ttd_permille(pst.v4_phase_hits, pst.stream_denom)
	rep.pw_phase_cum_pm = ttd_permille(pst.cum_phase_hits, pst.stream_denom)

	// Hand Phantomwing's compiled circuit inside a live Mimesis Box -> blind reverse-engineering!
	mind := new(mim.Mind); defer free(mind)
	mask_pw := new(mim.Mask); defer free(mask_pw)
	pw_ctx := Pw_Box_Ctx{tt = out_clean.tt}
	box_pw := mim.Box{
		ins    = 6,
		outs   = 1,
		inside = &pw_ctx,
		wake   = pw_box_wake,
		step   = pw_box_step,
	}
	mim.meet(mind, &box_pw, mask_pw, 0x1001_2026)
	rep.mim_on_pw_sure     = (mask_pw.verdict[0] == .SURE)
	rep.mim_on_pw_mistakes = u32(mask_pw.mistakes[0])
	rep.mim_on_pw_pokes    = u32(box_pw.pokes)
	rep.mim_on_pw_kind     = u8(mask_pw.kind)
	rep.mim_on_pw_face     = mim.face(mask_pw)

	// 1C: Hand Glasswing-V3's converged learned readout inside a live Mimesis Box!
	mask_gw := new(mim.Mask); defer free(mask_gw)
	box_gw := mim.Box{
		ins    = 6,
		outs   = 2,
		inside = &gw_ctx,
		wake   = gw_box_wake,
		step   = gw_box_step,
	}
	mim.meet(mind, &box_gw, mask_gw, 0x1002_2026)
	sure_cnt: u32 = 0
	for w in 0 ..< 2 {
		if mask_gw.verdict[w] == .SURE { sure_cnt += 1 }
		rep.mim_on_gw_mistakes += u32(mask_gw.mistakes[w])
	}
	rep.mim_on_gw_sure_wires = sure_cnt
	rep.mim_on_gw_pokes      = u32(box_gw.pokes)
	rep.mim_on_gw_kind       = u8(mask_gw.kind)
	rep.mim_on_gw_face       = mim.face(mask_gw)

	rep.all_ok =
		rep.gw_v3_on_acc_a1_pm >= 900 &&
		rep.gw_v3_on_resurr_pm > rep.gw_v3_off_resurr_pm &&
		rep.pw_bent_clean_err == 0 &&
		rep.pw_bent_poison_err == 0 &&
		rep.pw_phase_v4_pm > rep.pw_phase_cum_pm + 200 &&
		rep.mim_on_pw_sure && rep.mim_on_pw_mistakes == 0 &&
		rep.mim_on_gw_sure_wires == 2 && rep.mim_on_gw_mistakes == 0

	dig := u64(0x7101_CBF2_9CE4_8422)
	dig = ttd_fnv_mix(dig, u64(rep.gw_v3_on_resurr_pm) | (u64(rep.gw_v3_off_resurr_pm) << 32))
	dig = ttd_fnv_mix(dig, rep.pw_bent_clean_tt ~ rep.pw_bent_poison_tt)
	dig = ttd_fnv_mix(dig, rep.mim_on_pw_face ~ rep.mim_on_gw_face)

	rep.receipt = Ttd_Receipt_64{
		metric_a    = u64(rep.gw_v3_on_resurr_pm) | (u64(rep.gw_v3_off_resurr_pm) << 32),
		metric_b    = u64(rep.pw_phase_v4_pm) | (u64(rep.pw_phase_cum_pm) << 32),
		metric_c    = u64(rep.mim_on_pw_pokes) | (u64(rep.mim_on_gw_pokes) << 32),
		metric_d    = u64(rep.pw_bent_clean_err) | (u64(rep.pw_bent_poison_err) << 16) | (u64(rep.mim_on_gw_sure_wires) << 32),
		state_epoch = u64(rep.gw_v3_on_vault_hits),
		origin_root = dig,
		ops_u32     = u32(rep.pw_bent_clean_bill + rep.pw_bent_poison_bill),
		track_id    = 1,
		status      = 1 if rep.all_ok else 0,
		magic       = TTD_MAGIC,
	}
	return
}
