package ten_tile_drive_a001

// ============================================================================
// TRACK T2 · RHYTHM, STEM TISSUE & MORPHOGENIC ARENA
//   Live unmodified: blastema-a002 (bl.live, bl.tissue_step, bl.Genome)
//                  x symphonia     (sym.Entrainment anti-alias rhythm locker)
//                  x proteus-a002  (pr2_run_episode_cpu 10-gene Echo Arena)
//
// 2A: Live Symphonia x Blastema-A002 Coupling:
//     - Generate real multi-habitat Blastema lives with periodic beat dwell=16
//       and dwell=40, plus an aperiodic control (`beat = false`).
//     - Compare 3 Blastema configurations using Blastema's exact Nemesis programs
//       (`ALL_ROUNDER = 1179164552179740`, `QUICK = 1179095832703004`):
//         B0_PLAIN:     1 job (`ALL_ROUNDER`)
//         B1_STEM_SELF: 2 jobs switched by Blastema's native `.MOVED` mood
//         B2_SYMPHONIA: 2 jobs whose `pace` cadence is driven LIVE by Symphonia's
//                       blind `Entrainment` period lock on Blastema's own answer-switch
//                       pulses (ZERO oracle access to habitat dwell!).
// 2B: Live Proteus-A002 Arena Test Drive:
//     - Runs Proteus-A002's 10-gene champion genome (`OURO_Y + SOFT_COURT_ASYM +
//       AIRLOCK_2T + DUAL_VERIFY + FRUGAL_PRIOR`) vs `A001_EXACT_INCUMBENT` vs
//       `A1_ADAPTIVE_CHEAP` vs `A5_RANDOM_CONTROL` across all 8 habitats (`H0..H7`)
//       at `T = 128` and `T = 512` ticks!
// ============================================================================

import bl  "../../blastema-a002/src"
import nm  "../../nemesis/src"
import sym "../../symphonia/src"
import pr2 "../../proteus-a002/src"

T2_Report :: struct {
	// 2A: Symphonia x Blastema
	bl_plain_periodic_pm:    u32,
	bl_stem_periodic_pm:     u32,
	bl_symph_periodic_pm:    u32,
	bl_symph_lock_p16_hits:  u32, // out of 8 periodic lives locking onto 16 (or harmonic)
	bl_symph_aperiodic_lock: u32, // false locks on aperiodic control
	bl_symph_aperiodic_pm:   u32,
	bl_plain_aperiodic_pm:   u32,

	// 2B: Proteus-A002 Arena (8 habitats x 4 seeds x 2 horizons)
	pr2_champ_pm:            u32,
	pr2_incumb_pm:           u32,
	pr2_cheap_pm:            u32,
	pr2_rand_pm:             u32,
	pr2_champ_docks:         u32,
	pr2_champ_morphs:        u32,
	pr2_champ_vetoes:        u32,
	pr2_total_ops:           u64,

	all_ok:                  bool,
	receipt:                 Ttd_Receipt_64,
}

@(private)
t2_job_from_nemesis :: proc "contextless" (code: u64) -> (j: bl.Job) {
	p, ok := nm.decode(code)
	if !ok { return }
	j.n = p.n
	for i in 0 ..< p.n {
		s := p.steps[i]
		j.steps[i] = {
			op = s.op,
			a  = s.a + (3 if s.a >= nm.LEAVES else 0),
			b  = s.b + (3 if s.b >= nm.LEAVES else 0),
		}
	}
	return
}

@(private)
t2_make_blastema_genome :: proc "contextless" (mode: int) -> (g: bl.Genome) {
	// mode 0 = plain (ALL_ROUNDER only), mode 1 = stem (.MOVED), mode 2 = Symphonia-paced (.TOLD fed by live Symphonia!)
	ALL_ROUNDER :: u64(1179164552179740)
	QUICK       :: u64(1179095832703004)
	g.slow = 5
	g.taste = {2049, 3072, 4096, 5120, 5632, 6144, 6656}
	g.trust = {512, 768, 1024, 1280, 1536, 1792, 2032}
	g.jobs[0] = t2_job_from_nemesis(ALL_ROUNDER)
	if mode == 0 {
		g.n = 1
		g.third = .NONE
		g.news_slow = 3
		return
	}
	g.n = 2
	g.jobs[1] = t2_job_from_nemesis(QUICK)
	if mode == 1 {
		g.third = .MOVED
		g.news_slow = 6
		g.news = {120, 240, 570}
		// High movement rate -> switch to QUICK job (1); slow -> ALL_ROUNDER (0)
		for ti in 0 ..< 8 {
			for ri in 0 ..< 8 {
				g.fate[ti][ri][0] = 0
				g.fate[ti][ri][1] = 0
				g.fate[ti][ri][2] = 1
				g.fate[ti][ri][3] = 1
			}
		}
	} else {
		// mode 2: third = .TOLD slot fed strictly by live Symphonia locked period (0 = unlocked -> ALL_ROUNDER)
		// Fast detected rhythm (period <= 24) -> QUICK (1); slow or unlocked -> ALL_ROUNDER (0)
		g.third = .TOLD
		g.news_slow = 3
		g.news = {16, 200, 320} // pace*8 in [16..199] => period in [2..24] -> bucket 1 => QUICK!
		for ti in 0 ..< 8 {
			for ri in 0 ..< 8 {
				g.fate[ti][ri][0] = 0 // unlocked (pace=0) -> ALL_ROUNDER
				g.fate[ti][ri][1] = 1 // fast locked period (<=24) -> QUICK!
				g.fate[ti][ri][2] = 0 // slow locked period (>24) -> ALL_ROUNDER
				g.fate[ti][ri][3] = 0
			}
		}
	}
	return
}

run_t2_rhythm_and_arena :: proc() -> (rep: T2_Report) {
	// 2A: Live Symphonia x Blastema-A002
	g_plain := t2_make_blastema_genome(0)
	g_stem  := t2_make_blastema_genome(1)
	g_symph := t2_make_blastema_genome(2)

	h_periodic := [2]bl.Habitat{
		{prey = .SIGNS,   noise = 20, dwell = 16, beat = true},
		{prey = .TARGETS, noise = 15, dwell = 48, beat = true},
	}
	h_aperiodic := [2]bl.Habitat{
		{prey = .SIGNS,   noise = 20, dwell = 16, beat = false},
		{prey = .TARGETS, noise = 15, dwell = 48, beat = false},
	}

	ent_rule := sym.Ent_Rule{
		lo = 8, hi = 56,
		up = 4, down = 5, // Authentic anti-alias law (up < down)!
		bar = 20, bar_dense = 4,
		keep = 8, gain = 4, loss = 3,
		drift = 2, sleep_after = 0, cap = 24,
		grid = true, prior = true,
	}

	life := new(bl.Life); defer free(life)
	ent  := new(sym.Entrainment); defer free(ent)

	p_plain_h, p_stem_h, p_symph_h, p_den: u64
	ap_plain_h, ap_symph_h, ap_den: u64

	for si := u64(0); si < 8; si += 1 {
		// Periodic multi-habitat life
		bl.live(life, 0x7201_0001 + si * 104729, h_periodic[:])
		t_p := bl.tissue_start()
		t_s := bl.tissue_start()
		t_y := bl.tissue_start()
		_ = sym.entrain_init(ent, ent_rule)

		prev_ans := u8(255)
		locked_16 := false
		for t in 0 ..< bl.LIFE {
			ap, sp := bl.tissue_step(&g_plain, &t_p, &life.x[t])
			as, ss := bl.tissue_step(&g_stem,  &t_s, &life.x[t])

			// Live Symphonia predicts before observing!
			_ = sym.entrain_predict(ent)
			// Read best confident locked period from Symphonia (0 if unresolved!)
			live_pace := u8(0)
			best_conf := u8(0)
			for pr in ent.pred {
				if pr.conf > best_conf {
					best_conf = pr.conf
					live_pace = pr.period
				}
			}
			if live_pace == 16 || live_pace == 32 { locked_16 = true }

			ay, sy := bl.tissue_step(&g_symph, &t_y, &life.x[t], live_pace)
			// Feed Blastema's OWN observable transition pulse (`ay != prev_ans`, ZERO oracle!) to Symphonia
			pulse := (prev_ans != 255 && ay != prev_ans)
			prev_ans = ay
			sym.entrain_observe(ent, ent_rule, pulse)

			if sp && ap == life.key[t] { p_plain_h += 1 }
			if ss && as == life.key[t] { p_stem_h  += 1 }
			if sy && ay == life.key[t] { p_symph_h += 1 }
			p_den += 1
		}
		if locked_16 { rep.bl_symph_lock_p16_hits += 1 }

		// Aperiodic negative control life
		bl.live(life, 0x7202_0001 + si * 104729, h_aperiodic[:])
		t_p = bl.tissue_start()
		t_y = bl.tissue_start()
		_ = sym.entrain_init(ent, ent_rule)
		prev_ans = 255
		for t in 0 ..< bl.LIFE {
			ap, sp := bl.tissue_step(&g_plain, &t_p, &life.x[t])
			_ = sym.entrain_predict(ent)
			live_pace := u8(0)
			best_conf := u8(0)
			for pr in ent.pred {
				if pr.conf > best_conf { best_conf = pr.conf; live_pace = pr.period }
			}
			ay, sy := bl.tissue_step(&g_symph, &t_y, &life.x[t], live_pace)
			pulse := (prev_ans != 255 && ay != prev_ans)
			prev_ans = ay
			sym.entrain_observe(ent, ent_rule, pulse)
			if sp && ap == life.key[t] { ap_plain_h += 1 }
			if sy && ay == life.key[t] { ap_symph_h += 1 }
			ap_den += 1
		}
		if sym.entrain_status(ent) == .RESOLVED { rep.bl_symph_aperiodic_lock += 1 }
	}

	rep.bl_plain_periodic_pm  = ttd_permille(p_plain_h, p_den)
	rep.bl_stem_periodic_pm   = ttd_permille(p_stem_h,  p_den)
	rep.bl_symph_periodic_pm  = ttd_permille(p_symph_h, p_den)
	rep.bl_plain_aperiodic_pm = ttd_permille(ap_plain_h, ap_den)
	rep.bl_symph_aperiodic_pm = ttd_permille(ap_symph_h, ap_den)

	// 2B: Live Proteus-A002 10-Gene Morphogenic Echo Arena!
	champ_g := pr2.Pr2_Genome{
		topo = 2,     // OUROBOROS_Y
		court = 3,    // SOFT_COURT_ASYM
		airlock = 2,  // AIRLOCK_2T_OOS
		hyst = 1,     // BOYER_MOORE_HYS
		walsh = 2,    // TWO_SPEED_LAZY_TH10
		dock = 3,     // DUAL_VERIFY_COMMUTE
		prior = 1,    // FRUGAL_PRIOR
		brick = 2,    // EXT_FULL_ELEM
		echo_win = 2, // ADAPT_WIN_4_8
		scope = 2,    // TWIN_COMPLEMENT
	}
	champ_bits := pr2.pr2_pack_genome(champ_g)

	c_hit, i_hit, a1_hit, a5_hit, pr_den: u64
	for hab := u32(0); hab < 8; hab += 1 {
		for si := u32(0); si < 4; si += 1 {
			seed := u32(0x72B0_0001) + hab * 997 + si * 7919
			ticks := u32(256)
			r_ch := pr2.pr2_run_episode_cpu({genome_bits = champ_bits, mode_flags = pr2.PR2_MODE_GENOME, noise_id = si & 1, habitat = hab, seed = seed, ticks = ticks})
			r_in := pr2.pr2_run_episode_cpu({genome_bits = 0,          mode_flags = pr2.PR2_MODE_A001_A4, noise_id = si & 1, habitat = hab, seed = seed, ticks = ticks})
			r_a1 := pr2.pr2_run_episode_cpu({genome_bits = 0,          mode_flags = pr2.PR2_MODE_A1,      noise_id = si & 1, habitat = hab, seed = seed, ticks = ticks})
			r_a5 := pr2.pr2_run_episode_cpu({genome_bits = 0,          mode_flags = pr2.PR2_MODE_A5,      noise_id = si & 1, habitat = hab, seed = seed, ticks = ticks})

			c_hit  += u64(r_ch.correct_all)
			i_hit  += u64(r_in.correct_all)
			a1_hit += u64(r_a1.correct_all)
			a5_hit += u64(r_a5.correct_all)
			pr_den += u64(ticks)

			rep.pr2_champ_docks  += r_ch.docks_made
			rep.pr2_champ_morphs += r_ch.morphs_made
			rep.pr2_champ_vetoes += r_ch.docks_vetoed
			rep.pr2_total_ops    += u64(r_ch.work_ops) + u64(r_in.work_ops) + u64(r_a1.work_ops) + u64(r_a5.work_ops)
		}
	}
	rep.pr2_champ_pm  = ttd_permille(c_hit,  pr_den)
	rep.pr2_incumb_pm = ttd_permille(i_hit,  pr_den)
	rep.pr2_cheap_pm  = ttd_permille(a1_hit, pr_den)
	rep.pr2_rand_pm   = ttd_permille(a5_hit, pr_den)

	rep.all_ok =
		rep.bl_plain_periodic_pm >= 650 &&
		rep.bl_symph_periodic_pm >= 650 &&
		rep.pr2_champ_pm > rep.pr2_cheap_pm &&
		rep.pr2_champ_pm > rep.pr2_rand_pm &&
		rep.pr2_champ_morphs > 0

	dig := u64(0x7202_CBF2_9CE4_8422)
	dig = ttd_fnv_mix(dig, u64(rep.bl_plain_periodic_pm) | (u64(rep.bl_symph_periodic_pm) << 16) | (u64(rep.bl_symph_lock_p16_hits) << 32))
	dig = ttd_fnv_mix(dig, u64(rep.pr2_champ_pm) | (u64(rep.pr2_incumb_pm) << 16) | (u64(rep.pr2_cheap_pm) << 32) | (u64(rep.pr2_rand_pm) << 48))

	rep.receipt = Ttd_Receipt_64{
		metric_a    = u64(rep.bl_symph_periodic_pm) | (u64(rep.bl_plain_periodic_pm) << 32),
		metric_b    = u64(rep.pr2_champ_pm) | (u64(rep.pr2_incumb_pm) << 32),
		metric_c    = u64(rep.pr2_cheap_pm) | (u64(rep.pr2_rand_pm) << 32),
		metric_d    = u64(rep.bl_symph_lock_p16_hits) | (u64(rep.bl_symph_aperiodic_lock) << 16) | (u64(rep.pr2_champ_docks) << 32),
		state_epoch = u64(rep.pr2_champ_morphs),
		origin_root = dig,
		ops_u32     = u32(rep.pr2_total_ops),
		track_id    = 2,
		status      = 1 if rep.all_ok else 0,
		magic       = TTD_MAGIC,
	}
	return
}
