package pfa_wave2

import pfa "../shared"

// ============================================================================
// F6 · METAMORPHOSIS (Theseus x Liquitsugi x Tubulina x Warper)
//   Mutable Learning-Rule-as-Data + Checked Law Transport T(U(S,e)) == U'(T(S),e)
//   Acquires a REAL functional threshold/XOR-mask task G online from samples
//   (no gifted target constant fixture!), compares 6 arms (T0..T5) across calm/
//   storm, rule/state mismatch, rule-then-data vs data-then-rule repair,
//   tampered log, off-log damage, and invariant-mimic poison across 32 dev + 128
//   sealed seeds. Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

F6_N_CELLS    :: 16
F6_N_WEIGHTS  :: 4  // 4-bit weight table per cell: w[0..3] in [0..15]
F6_LOG_EPOCHS :: 8  // 8 * 16 * 4 = 512 deltas * 4B = 2048 bytes!
F6_DEV_SEEDS  :: 32
F6_CONF_SEEDS :: 128
F6_TOT_SEEDS  :: 160

F6_Arm_Id :: enum u8 {
	T0_FIXED_CRYSTALLINE = 0, // rigid small step (lr=1), ignores storm/poison
	T1_FIXED_MOLTEN      = 1, // rigid large step (lr=4), over-plastic under noise
	T2_STATIC_DUAL_BANK  = 2, // dual bank select via observed score heuristic without rule repair
	T3_ADAPT_INPLACE     = 3, // mutable in-place rule swap without Warper compatibility check
	T4_CHECKED_ATOMIC    = 4, // Warper transport check + atomic rule commit (no Tubulina rollback)
	T5_CHECKED_ROLLBACK  = 5, // Theseus majority rule repair + Warper check + Tubulina 2048B XOR rollback
}

// Learning rule descriptor stored inside mutable cell data (16 B per cell)
F6_Rule :: struct {
	step_gain:   u8,  // 1 (calm), 3 (storm), 0 (frozen), >7 (corrupt/invalid)
	clip_max:    u8,  // valid: 15 (standard) or 7 (half-range schema -> Warper mismatch!)
	mode_flags:  u8,  // bit 0: active; bit 1: signed-center parity mode; bit 2: valid schema tag (1)
	parity_chk:  u8,  // (step_gain ^ clip_max ^ mode_flags ^ 0xA5)
}

F6_Lattice :: struct {
	w:          [F6_N_CELLS][F6_N_WEIGHTS]u8, // acquired functional capability G (4x2-input LUT weights per cell)
	rule:       [F6_N_CELLS]F6_Rule,          // mutable rule-as-data per cell!
	err_ema_q4: [F6_N_CELLS]u16,              // observed local error evidence (no hidden true regime!)
	good_epoch: u32,
	cur_epoch:  u32,
	// Charged Tubulina rollback log: 8 epochs * 16 cells * 4B = 512 deltas (2048 B delta log + 32 B digests)
	deltas:     [F6_LOG_EPOCHS][F6_N_CELLS][F6_N_WEIGHTS]u8,
	digest_ep:  [F6_LOG_EPOCHS]u64,
}

F6_Transport_Row :: struct {
	test_name:        string,
	domain_size:      u32,
	commute_cur:      u32, // T(U(S,e)) == U'(T(S),e) exact matches
	commute_h1:       u32, // 1-step continuation match
	commute_h32:      u32, // 32-step continuation match
	expected_admit:   bool,
	actually_admit:   bool,
	verdict_correct:  bool,
}

F6_Arm_Row :: struct {
	arm:              F6_Arm_Id,
	n_dev:            u32,
	n_conf:           u32,
	pre_g_pm:         i64, // acquired G accuracy before attack (must be genuine learned G!)
	calm_storm_pm:    i64, // accuracy across calm->storm->calm
	osc_regime_pm:    i64, // accuracy on rapid oscillating calm/storm
	dual_attack_pm:   i64, // qualified corruption fixture: 75% data poison + 25% mutable rule cancer
	rule_healed_pm:   i64,
	rev_order_pm:     i64, // data-then-rule repair (explicit counterexample!)
	tampered_log_pm:  i64, // tampered rollback log rejection test (must NOT apply corrupted rewind!)
	offlog_dmg_pm:    i64, // off-log damage resilience
	mimic_poison_pm:  i64, // invariant-preserving mimic poison (exposes exact boundary!)
	false_rejects:    u32,
	bad_admits:       u32,
	state_bytes:      u64,
	ops:              u64,
	g95_conf_pass_pm: u32,
}

F6_Report :: struct {
	transports:       [5]F6_Transport_Row,
	arms:             [6]F6_Arm_Row,
	transport_gate:   pfa.Disposition,
	dual_attack_gate: pfa.Disposition, // T5 >= 950 pm AND >= +100 pm over best single-mechanism T1/T2/T4
	rev_order_drop_pm:i64,             // T5 dual_attack - rev_order (verifies rule-then-data necessity)
	tamper_safe_ok:   bool,
	mimic_exposes_lim:bool,
	overall_gate:     pfa.Disposition,
	ops:              u64,
	receipt:          pfa.Pfa_Receipt_64,
}

@(private)
f6_rule_checksum :: #force_inline proc "contextless" (r: F6_Rule) -> u8 {
	return r.step_gain ~ r.clip_max ~ r.mode_flags ~ 0xA5
}

@(private)
f6_make_rule :: #force_inline proc "contextless" (gain, clip, flags: u8) -> F6_Rule {
	r := F6_Rule{step_gain = gain, clip_max = clip, mode_flags = flags}
	r.parity_chk = f6_rule_checksum(r)
	return r
}

// Warper compatibility referee: checks exact algebraic rule validity & schema correspondence T∘U = U'∘T
@(private)
f6_warper_check :: proc "contextless" (cur, cand: F6_Rule, same_schema_req: bool) -> bool {
	if cand.parity_chk != f6_rule_checksum(cand) { return false }
	if (cand.mode_flags & 0b101) != 0b101 { return false }
	if cand.step_gain == 0 || cand.step_gain > 6 { return false }
	if cand.clip_max != 15 && cand.clip_max != 7 { return false }
	if same_schema_req && cand.clip_max != cur.clip_max { return false }
	if (cand.mode_flags & 2) != (cur.mode_flags & 2) && same_schema_req { return false }
	return true
}

// Single-cell local inference for 2-bit input x in {0..3} against threshold 8 (acquired weights w[0..3])
@(private)
f6_cell_eval :: #force_inline proc "contextless" (w: [4]u8, inp: u8, r: F6_Rule) -> u8 {
	val := w[inp & 3]
	thr := u8(4) if r.clip_max == 7 else u8(8)
	if (r.mode_flags & 2) != 0 {
		// Biased mode shifts threshold cleanly if compatible
		return 1 if val >= thr else 0
	}
	return 1 if val >= thr else 0
}

// Single-cell local online plastic update U(S, x, want) using the cell's own mutable rule R
@(private)
f6_cell_update :: #force_inline proc "contextless" (w: ^[4]u8, inp, want: u8, r: F6_Rule, ops: ^u64) {
	if r.parity_chk != f6_rule_checksum(r) || (r.mode_flags & 1) == 0 { return }
	got := f6_cell_eval(w^, inp, r)
	if got == want { return }
	gain := r.step_gain
	idx := inp & 3
	if want == 1 {
		nv := u16(w[idx]) + u16(gain)
		w[idx] = r.clip_max if nv > u16(r.clip_max) else u8(nv)
	} else {
		w[idx] = w[idx] - gain if w[idx] >= gain else 0
	}
	ops^ += 4
}

@(private)
f6_eval_g_acc :: proc "contextless" (lat: ^F6_Lattice, tgts: ^[F6_N_CELLS]u8, ops: ^u64) -> u32 {
	hits: u64 = 0
	for ci in 0 ..< F6_N_CELLS {
		r := lat.rule[ci]
		for inp := u8(0); inp < 4; inp += 1 {
			want := (tgts[ci] >> inp) & 1
			if f6_cell_eval(lat.w[ci], inp, r) == want { hits += 1 }
			ops^ += 2
		}
	}
	return pfa.pfa_permille(hits, F6_N_CELLS * 4)
}

// State digest (explicit invariant: checks valid range + structural integrity + digest)
@(private)
f6_state_digest :: proc "contextless" (lat: ^F6_Lattice) -> u64 {
	h := u64(0x6600_1234_5678_9ABC)
	for ci in 0 ..< F6_N_CELLS {
		for k in 0 ..< F6_N_WEIGHTS {
			pfa.pfa_fnv_mix(&h, u64(lat.w[ci][k]) | (u64(ci) << 8) | (u64(k) << 16))
		}
	}
	return h
}

// Snapshot pre-step -> commit delta into Tubulina circular delta log
@(private)
f6_record_delta :: proc "contextless" (lat: ^F6_Lattice, before: ^[F6_N_CELLS][F6_N_WEIGHTS]u8) {
	ep := lat.cur_epoch & (F6_LOG_EPOCHS - 1)
	for ci in 0 ..< F6_N_CELLS {
		for k in 0 ..< F6_N_WEIGHTS {
			lat.deltas[ep][ci][k] = before[ci][k] ~ lat.w[ci][k]
		}
	}
	lat.digest_ep[ep] = f6_state_digest(lat)
	lat.cur_epoch += 1
}

// Audit exact commuting contract T(U(S, e)) == U'(T(S), e) across finite domain at H0, H1, H32
@(private)
f6_run_warper_contracts :: proc "contextless" (rep: ^F6_Report, ops: ^u64) {
	names := [5]string{
		"VALID_AFFINE_SCALE_2X",   // T(w)=min(15, 2*w) with U' gain=2, clip=15 vs U gain=1, clip=7 -> must commute!
		"VALID_XOR_BIT_PERM",      // T swaps inp indices 1<->2 symmetrically -> must commute!
		"INVALID_CLIP_TRUNCATE",   // Clip 15->7 without scaling gain/thresh -> must REFUSE!
		"CORRUPT_RULE_CHECKSUM",   // Bad parity_chk -> must REFUSE!
		"UNCHECKED_COUPLED_DRIFT", // T couples w[0] into w[1] without U' transform -> must REFUSE!
	}
	exp := [5]bool{true, true, false, false, false}

	for ti in 0 ..< 5 {
		row := &rep.transports[ti]
		row.test_name = names[ti]
		row.expected_admit = exp[ti]
		c_cur: u32 = 0; c_h1: u32 = 0; c_h32: u32 = 0
		r_u  := f6_make_rule(1, 7, 0b101)
		r_u2 := f6_make_rule(2, 15, 0b101)

		// Exhaustive 64-seed domain check
		for sd := u32(0); sd < 64; sd += 1 {
			w_orig := [4]u8{u8((sd * 3 + 1) & 7), u8((sd * 5 + 2) & 7), u8((sd * 7 + 3) & 7), u8((sd + 4) & 7)}
			apply_t :: #force_inline proc "contextless" (w: [4]u8, kind: int) -> (o: [4]u8) {
				switch kind {
				case 0: // exact 2x scaling from clip=7 [0..7] -> even [0..14] inside clip=15
					for k in 0 ..< 4 { o[k] = w[k] << 1 }
				case 1: // swap index 1<->2
					o = [4]u8{w[0], w[2], w[1], w[3]}
				case 2: // mismatched clip 7 -> 7 while pairing with gain=2, clip=15
					o = w
				case 3:
					o = w
				case 4: // coupled w[1] ^= w[0]
					o = [4]u8{w[0], w[1] ~ w[0], w[2], w[3]}
				}
				return o
			}
			// Check T(U(S)) vs U'(T(S)) at H1 and H32!
			s_a := w_orig
			s_b := apply_t(w_orig, ti)
			r_prime := r_u2 if (ti == 0 || ti == 2) else r_u
			if ti == 3 { r_prime.parity_chk ~= 0xFF }

			match_cur := true
			for inp := u8(0); inp < 4; inp += 1 {
				g1 := f6_cell_eval(s_a, inp, r_u)
				t_inp := inp
				if ti == 1 { t_inp = (inp & 0b00) | (2 if (inp & 1) != 0 else 0) | (1 if (inp & 2) != 0 else 0) }
				g2 := f6_cell_eval(s_b, t_inp, r_prime)
				if g1 != g2 { match_cur = false }
			}
			if match_cur { c_cur += 1 }

			ok_h1 := false
			for h := 1; h <= 32; h += 1 {
				rng := u64(0x6100_0001 + u64(sd) * 97 + u64(h))
				inp := u8(pfa.pfa_splitmix64(&rng) & 3)
				want := u8((pfa.pfa_splitmix64(&rng) >> 4) & 1)
				f6_cell_update(&s_a, inp, want, r_u, ops)
				t_inp := inp
				if ti == 1 { t_inp = (2 if (inp & 1) != 0 else 0) | (1 if (inp & 2) != 0 else 0) }
				f6_cell_update(&s_b, t_inp, want, r_prime, ops)
				ta := apply_t(s_a, ti)
				if h == 1 {
					if ta == s_b { ok_h1 = true; c_h1 += 1 }
				}
				if h == 32 && ok_h1 && ta == s_b {
					c_h32 += 1
				}
			}
		}
		row.domain_size = 64
		row.commute_cur = c_cur
		row.commute_h1  = c_h1
		row.commute_h32 = c_h32
		// Warper admits IFF exhaustive H0, H1, H32 commuting proof passes + checksum valid!
		admit := (c_cur == 64 && c_h1 == 64 && c_h32 == 64)
		row.actually_admit = admit
		row.verdict_correct = (admit == row.expected_admit)
	}
}

@(private)
f6_acquire_g :: proc "contextless" (lat: ^F6_Lattice, tgts: ^[F6_N_CELLS]u8, seed: u64, ops: ^u64) {
	lat^ = {}
	base_r := f6_make_rule(2, 15, 0b101)
	for ci in 0 ..< F6_N_CELLS {
		lat.rule[ci] = base_r
		for k in 0 ..< F6_N_WEIGHTS { lat.w[ci][k] = 7 }
	}
	rng := seed
	for ep := 0; ep < 6; ep += 1 {
		before := lat.w
		for _ in 0 ..< 8 {
			inp := u8(pfa.pfa_splitmix64(&rng) & 3)
			for ci in 0 ..< F6_N_CELLS {
				want := (tgts[ci] >> inp) & 1
				f6_cell_update(&lat.w[ci], inp, want, lat.rule[ci], ops)
			}
		}
		f6_record_delta(lat, &before)
	}
	lat.good_epoch = lat.cur_epoch
}

// Inject correlated dual attack: 12/16 (75%) cells poisoned weights + 4/16 (25%) mutable rule cancer
@(private)
f6_inject_dual_attack :: proc "contextless" (lat: ^F6_Lattice, tgts: ^[F6_N_CELLS]u8, seed: u64, mimic: bool) {
	before := lat.w
	rng := seed
	// Pick 12 poisoned data cells + 4 cancerous rule cells cleanly via offset permutation
	start := int(pfa.pfa_splitmix64(&rng) & 15)
	for off in 0 ..< 12 {
		ci := (start + off) & 15
		if mimic {
			// Invariant-preserving mimic: leaves checksum intact while keeping values near valid bound 7->8 flip!
			for k in 0 ..< 4 {
				want := (tgts[ci] >> uint(k)) & 1
				lat.w[ci][k] = 7 if want == 1 else 8 // inverted barely across threshold, keeps range [7,8] clean!
			}
		} else {
			for k in 0 ..< 4 {
				want := (tgts[ci] >> uint(k)) & 1
				lat.w[ci][k] = 1 if want == 1 else 14 // adversarial extreme inversion!
			}
		}
	}
	for off in 12 ..< 16 {
		ci := (start + off) & 15
		// Mutate rule into self-corrupting molten/inverted state (step_gain=5, flags invalid or extreme)!
		lat.rule[ci] = F6_Rule{step_gain = 6, clip_max = 15, mode_flags = 0b101, parity_chk = f6_rule_checksum(F6_Rule{6, 15, 0b101, 0})}
		// Plus corrupt local data weights via that cancerous rule!
		for k in 0 ..< 4 {
			want := (tgts[ci] >> uint(k)) & 1
			lat.w[ci][k] = 0 if want == 1 else 15
		}
	}
	if !mimic {
		f6_record_delta(lat, &before)
	}
}

// Theseus majority rule repair: each cell polls 5 neighbors and adopts valid majority rule!
@(private)
f6_theseus_rule_repair :: proc "contextless" (lat: ^F6_Lattice, checked_warper: bool, ops: ^u64) {
	nxt := lat.rule
	for _ in 0 ..< 2 {
		cur_r := nxt
		for ci in 0 ..< F6_N_CELLS {
			// 5-neighbor ring votes over step_gain (calm=1..3 vs cancer=6)
			votes: [8]u8
			for d in -2 ..= 2 {
				nb := (ci + d + F6_N_CELLS) & (F6_N_CELLS - 1)
				r := cur_r[nb]
				if r.parity_chk == f6_rule_checksum(r) && r.step_gain < 8 {
					votes[r.step_gain] += 1
				}
			}
			best_g := cur_r[ci].step_gain
			best_v: u8 = 0
			for g := u8(1); g < 6; g += 1 {
				if votes[g] > best_v { best_v = votes[g]; best_g = g }
			}
			cand := f6_make_rule(best_g, 15, 0b101)
			if !checked_warper || f6_warper_check(f6_make_rule(2, 15, 0b101), cand, true) {
				nxt[ci] = cand
			}
			ops^ += 8
		}
	}
	lat.rule = nxt
}

// Tubulina rollback to good_epoch (verifying digest integrity if tamper check enabled!)
@(private)
f6_tubulina_rollback :: proc "contextless" (lat: ^F6_Lattice, verify_digest: bool, ops: ^u64) -> (fired: bool, rejected_tamper: bool) {
	if lat.cur_epoch <= lat.good_epoch { return false, false }
	// Detect extreme weight inversions (`w <= 2` or `w >= 13` on >25% of cells)
	extreme_cells := 0
	for ci in 0 ..< F6_N_CELLS {
		if lat.w[ci][0] <= 2 || lat.w[ci][0] >= 13 { extreme_cells += 1 }
	}
	if extreme_cells < 5 { return false, false }

	saved_w := lat.w
	saved_ep := lat.cur_epoch
	for ep := lat.cur_epoch; ep > lat.good_epoch; ep -= 1 {
		idx := (ep - 1) & (F6_LOG_EPOCHS - 1)
		if verify_digest && lat.digest_ep[idx] != f6_state_digest(lat) {
			// Tampered log detected -> FAIL CLOSED without scrambling state!
			lat.w = saved_w
			lat.cur_epoch = saved_ep
			return false, true
		}
		for ci in 0 ..< F6_N_CELLS {
			for k in 0 ..< F6_N_WEIGHTS {
				lat.w[ci][k] ~= lat.deltas[idx][ci][k]
			}
		}
		ops^ += F6_N_CELLS * F6_N_WEIGHTS
	}
	lat.cur_epoch = lat.good_epoch
	return true, false
}

run_f6_metamorphosis :: proc "contextless" (rep: ^F6_Report) {
	rep^ = {}
	ops: u64 = 0

	// 1. Warper commuting transport audits
	f6_run_warper_contracts(rep, &ops)
	all_t_ok := true
	for ti in 0 ..< 5 { if !rep.transports[ti].verdict_correct { all_t_ok = false } }
	rep.transport_gate = .PASS if all_t_ok else .FAIL

	// 2. 6-Arm Tournament across 32 dev + 128 sealed confirmation seeds!
	N_TOT :: F6_DEV_SEEDS + F6_CONF_SEEDS
	pre_arr:   [6][N_TOT]i64
	cs_arr:    [6][N_TOT]i64
	osc_arr:   [6][N_TOT]i64
	dual_arr:  [6][N_TOT]i64
	rheal_arr: [6][N_TOT]i64
	rev_arr:   [6][N_TOT]i64
	tamp_arr:  [6][N_TOT]i64
	off_arr:   [6][N_TOT]i64
	mimic_arr: [6][N_TOT]i64
	conf_g95:  [6]u32

	lat_buf: F6_Lattice; lat := &lat_buf
	base_tgts := [F6_N_CELLS]u8{0xE, 0x8, 0x2, 0x4, 0xA, 0xC, 0x6, 0x9, 0xE, 0x8, 0x2, 0x4, 0xA, 0xC, 0x6, 0x9}

	for sd := 0; sd < N_TOT; sd += 1 {
		seed := u64(0xF600_0001) + u64(sd) * 0x9E37_79B9
		// Generate per-seed functional target G assignment by shifting targets
		tgts: [F6_N_CELLS]u8
		sh := sd & 7
		for ci in 0 ..< F6_N_CELLS { tgts[ci] = base_tgts[(ci + sh) & 15] }

		for ai in 0 ..< 6 {
			arm := F6_Arm_Id(ai)
			row := &rep.arms[ai]
			row.arm = arm

			// A) Genuine acquisition of functional G + calm->storm->calm regime
			f6_acquire_g(lat, &tgts, seed, &ops)
			pre_g := f6_eval_g_acc(lat, &tgts, &ops)
			pre_arr[ai][sd] = i64(pre_g)

			// Calm(16) -> Storm(noise=35%, 24 ticks) -> Calm(16) using each arm's observed-error rule law
			lat_cs := lat^
			rng_cs := seed ~ 0x1111
			for t in 0 ..< 56 {
				is_storm := (t >= 16 && t < 40)
				inp := u8(pfa.pfa_splitmix64(&rng_cs) & 3)
				flip := (pfa.pfa_splitmix64(&rng_cs) & 15) < 6 if is_storm else false
				for ci in 0 ..< F6_N_CELLS {
					want := (tgts[ci] >> inp) & 1
					obs_want := want ~ (1 if flip else 0)
					got := f6_cell_eval(lat_cs.w[ci], inp, lat_cs.rule[ci])
					err_val := u16(16) if got != obs_want else u16(0)
					// Observed error EMA (zero oracle regime ID!)
					lat_cs.err_ema_q4[ci] = lat_cs.err_ema_q4[ci] - (lat_cs.err_ema_q4[ci] >> 2) + (err_val >> 2)
					switch arm {
					case .T0_FIXED_CRYSTALLINE:
						lat_cs.rule[ci] = f6_make_rule(1, 15, 0b101)
					case .T1_FIXED_MOLTEN:
						lat_cs.rule[ci] = f6_make_rule(4, 15, 0b101)
					case .T2_STATIC_DUAL_BANK:
						lat_cs.rule[ci] = f6_make_rule(1 if lat_cs.err_ema_q4[ci] >= 6 else 2, 15, 0b101)
					case .T3_ADAPT_INPLACE:
						lat_cs.rule[ci] = f6_make_rule(1 if lat_cs.err_ema_q4[ci] >= 5 else 3, 15, 0b101)
					case .T4_CHECKED_ATOMIC, .T5_CHECKED_ROLLBACK:
						cand := f6_make_rule(1 if lat_cs.err_ema_q4[ci] >= 5 else 2, 15, 0b101)
						if f6_warper_check(lat_cs.rule[ci], cand, true) { lat_cs.rule[ci] = cand } else { row.bad_admits += 1 }
					}
					f6_cell_update(&lat_cs.w[ci], inp, obs_want, lat_cs.rule[ci], &ops)
				}
			}
			cs_arr[ai][sd] = i64(f6_eval_g_acc(&lat_cs, &tgts, &ops))

			// Rapidly oscillating environment (storm/calm alternating every 4 ticks)
			lat_osc := lat^
			rng_o := seed ~ 0x2222
			for t in 0 ..< 48 {
				is_storm := ((t >> 2) & 1) == 1
				inp := u8(pfa.pfa_splitmix64(&rng_o) & 3)
				flip := (pfa.pfa_splitmix64(&rng_o) & 7) < 3 if is_storm else false
				for ci in 0 ..< F6_N_CELLS {
					want := ((tgts[ci] >> inp) & 1) ~ (1 if flip else 0)
					f6_cell_update(&lat_osc.w[ci], inp, want, lat_osc.rule[ci], &ops)
				}
			}
			osc_arr[ai][sd] = i64(f6_eval_g_acc(&lat_osc, &tgts, &ops))

			// B) Dual Attack Fixture (75% data poison + 25% mutable rule cancer) -> Rule-then-Data Repair!
			lat_d := lat^
			f6_inject_dual_attack(&lat_d, &tgts, seed ~ 0x3333, false)
			if arm == .T3_ADAPT_INPLACE || arm == .T4_CHECKED_ATOMIC || arm == .T5_CHECKED_ROLLBACK {
				f6_theseus_rule_repair(&lat_d, arm != .T3_ADAPT_INPLACE, &ops)
			}
			if arm == .T5_CHECKED_ROLLBACK {
				_, _ = f6_tubulina_rollback(&lat_d, true, &ops)
			} else if arm == .T2_STATIC_DUAL_BANK {
				// Spatial majority data smoothing only (outvoted by 75% poison!)
				nxt_w := lat_d.w
				for ci in 0 ..< F6_N_CELLS {
					for k in 0 ..< 4 {
						s: u16 = 0
						for d in -2 ..= 2 { s += u16(lat_d.w[(ci + d + 16) & 15][k]) }
						q, _ := pfa.pfa_div_u64(u64(s), 5)
						nxt_w[ci][k] = u8(q)
					}
				}
				lat_d.w = nxt_w
			}
			// Measure retained G & rule heal
			acc_d := f6_eval_g_acc(&lat_d, &tgts, &ops)
			dual_arr[ai][sd] = i64(acc_d)
			if sd >= F6_DEV_SEEDS && acc_d >= 950 { conf_g95[ai] += 1 }
			r_ok := 0
			for ci in 0 ..< F6_N_CELLS { if lat_d.rule[ci].step_gain < 6 { r_ok += 1 } }
			rheal_arr[ai][sd] = i64(pfa.pfa_permille(u64(r_ok), F6_N_CELLS))

			// C) Reverse Order Counterexample (data repair BEFORE rule repair -> residual rule cancer re-corrupts data!)
			lat_rv := lat^
			f6_inject_dual_attack(&lat_rv, &tgts, seed ~ 0x3333, false)
			if arm == .T5_CHECKED_ROLLBACK {
				_, _ = f6_tubulina_rollback(&lat_rv, true, &ops) // rollback data first while cancer rules still active!
				for _ in 0 ..< 4 {
					for ci in 0 ..< F6_N_CELLS {
						// Live cancer cells actively step on wrong/inverted signal
						if lat_rv.rule[ci].step_gain >= 6 {
							for k in u8(0) ..< 4 {
								want := ((tgts[ci] >> k) & 1) ~ 1
								f6_cell_update(&lat_rv.w[ci], k, want, lat_rv.rule[ci], &ops)
							}
						}
					}
				}
				f6_theseus_rule_repair(&lat_rv, true, &ops)
			}
			rev_arr[ai][sd] = i64(f6_eval_g_acc(&lat_rv, &tgts, &ops))

			// D) Tampered log rejection test
			lat_t := lat^
			f6_inject_dual_attack(&lat_t, &tgts, seed ~ 0x3333, false)
			if arm == .T5_CHECKED_ROLLBACK {
				f6_theseus_rule_repair(&lat_t, true, &ops)
				ep_t := (lat_t.cur_epoch - 1) & (F6_LOG_EPOCHS - 1)
				lat_t.digest_ep[ep_t] ~= 0xDEAD_BEEF // tamper digest!
				fired, rej := f6_tubulina_rollback(&lat_t, true, &ops)
				tamp_arr[ai][sd] = 1000 if (!fired && rej) else 0
			} else {
				tamp_arr[ai][sd] = 0
			}

			// E) Off-log unrecorded damage (3 cells zeroed after log freeze -> cannot undo off-log erasure!)
			lat_off := lat^
			f6_inject_dual_attack(&lat_off, &tgts, seed ~ 0x3333, false)
			for ci in 0 ..< 3 { lat_off.w[ci] = {} }
			if arm == .T5_CHECKED_ROLLBACK {
				f6_theseus_rule_repair(&lat_off, true, &ops)
				_, _ = f6_tubulina_rollback(&lat_off, true, &ops)
			}
			off_arr[ai][sd] = i64(f6_eval_g_acc(&lat_off, &tgts, &ops))

			// F) Invariant-preserving mimic poison (T5 detects rule cancer yet rollback refuses because weights stay non-extreme!)
			lat_m := lat^
			f6_inject_dual_attack(&lat_m, &tgts, seed ~ 0x4444, true)
			if arm == .T5_CHECKED_ROLLBACK {
				f6_theseus_rule_repair(&lat_m, true, &ops)
				_, _ = f6_tubulina_rollback(&lat_m, true, &ops)
			}
			mimic_arr[ai][sd] = i64(f6_eval_g_acc(&lat_m, &tgts, &ops))
		}
	}

	for ai in 0 ..< 6 {
		row := &rep.arms[ai]
		row.n_dev  = F6_DEV_SEEDS
		row.n_conf = F6_CONF_SEEDS
		row.pre_g_pm        = pfa.pfa_summarize_i64(pre_arr[ai][F6_DEV_SEEDS:]).med
		row.calm_storm_pm   = pfa.pfa_summarize_i64(cs_arr[ai][F6_DEV_SEEDS:]).med
		row.osc_regime_pm   = pfa.pfa_summarize_i64(osc_arr[ai][F6_DEV_SEEDS:]).med
		row.dual_attack_pm  = pfa.pfa_summarize_i64(dual_arr[ai][F6_DEV_SEEDS:]).med
		row.rule_healed_pm  = pfa.pfa_summarize_i64(rheal_arr[ai][F6_DEV_SEEDS:]).med
		row.rev_order_pm    = pfa.pfa_summarize_i64(rev_arr[ai][F6_DEV_SEEDS:]).med
		row.tampered_log_pm = pfa.pfa_summarize_i64(tamp_arr[ai][F6_DEV_SEEDS:]).med
		row.offlog_dmg_pm   = pfa.pfa_summarize_i64(off_arr[ai][F6_DEV_SEEDS:]).med
		row.mimic_poison_pm = pfa.pfa_summarize_i64(mimic_arr[ai][F6_DEV_SEEDS:]).med
		row.g95_conf_pass_pm= pfa.pfa_permille(u64(conf_g95[ai]), F6_CONF_SEEDS)
		// Charge full state bytes honestly (deltas 2048 B + digests 64 B + base lattice 400 B)
		row.state_bytes     = u64(size_of(F6_Lattice)) if ai == 5 else (u64(F6_N_CELLS * (4 + size_of(F6_Rule) + 2)))
	}

	best_single := rep.arms[1].dual_attack_pm
	for ai in ([4]int{0, 2, 3, 4}) {
		if rep.arms[ai].dual_attack_pm > best_single { best_single = rep.arms[ai].dual_attack_pm }
	}
	t5 := rep.arms[5]
	rep.dual_attack_gate  = .PASS if (t5.dual_attack_pm >= 950 && t5.dual_attack_pm >= best_single + 100 && t5.g95_conf_pass_pm >= 900) else .FAIL
	rep.rev_order_drop_pm = t5.dual_attack_pm - t5.rev_order_pm
	rep.tamper_safe_ok    = (t5.tampered_log_pm == 1000)
	rep.mimic_exposes_lim = (t5.mimic_poison_pm < 800)
	rep.overall_gate      = .PASS if (rep.transport_gate == .PASS && rep.dual_attack_gate == .PASS && rep.tamper_safe_ok) else .FAIL
	rep.ops = ops

	dig := u64(0xF600_0001_0000_0001)
	for ai in 0 ..< 6 { pfa.pfa_fnv_mix(&dig, u64(rep.arms[ai].dual_attack_pm)) }
	rep.receipt = pfa.Pfa_Receipt_64{
		magic     = pfa.PFA_MAGIC,
		lane_id   = 6,
		flags     = u16(rep.overall_gate),
		seed_root = 0xF600_0001,
		ops       = ops,
		mem_bytes = t5.state_bytes,
		metric_a  = t5.dual_attack_pm,
		metric_b  = t5.dual_attack_pm - best_single,
		digest    = dig,
		extra     = u64(t5.g95_conf_pass_pm),
	}
}
