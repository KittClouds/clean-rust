package glasswing_tempest_a002

// Frontier 3: Residual-Gated SupportLut6 Skewed-LTF Escalation
// Includes dummy-bit auto-pruning and optional Residual-M1 Weak-Bit Booster
// (accumulates one pass of M1 strictly on ticks where unweighted Maj disagrees with y).
// Zero floats, zero heap allocation, zero `do` statements. Tag: Tempest.

GW_LUT6_POOL_CAP :: 12

// Compact per-slot tracker (keeps dictionary feature slots 8 B Maj until error >= 8/256).
GW_Lut6_Pool :: struct {
	slots: [GW_LUT6_POOL_CAP]GW_SupportLut6,
	owner: [GW_LUT6_POOL_CAP]i8, // dictionary slot index 0..23, or -1 if free
	used:  u8,
	pad0:  [3]u8,
}
#assert(size_of(GW_SupportLut6) == 202)

gw_lp_reset :: proc "contextless" (lp: ^GW_Lut6_Pool) {
	lp^ = {}
	for i in 0..<GW_LUT6_POOL_CAP {
		lp.owner[i] = -1
	}
}

gw_lp_find :: #force_inline proc "contextless" (lp: ^GW_Lut6_Pool, dict_idx: int) -> int {
	for i in 0..<GW_LUT6_POOL_CAP {
		if int(lp.owner[i]) == dict_idx && lp.slots[i].valid {
			return i
		}
	}
	return -1
}

gw_lp_alloc :: proc "contextless" (lp: ^GW_Lut6_Pool, dict_idx: int) -> int {
	if existing := gw_lp_find(lp, dict_idx); existing >= 0 {
		return existing
	}
	for i in 0..<GW_LUT6_POOL_CAP {
		if lp.owner[i] < 0 {
			lp.owner[i] = i8(dict_idx)
			if lp.used < GW_LUT6_POOL_CAP { lp.used += 1 }
			return i
		}
	}
	return -1
}

gw_lp_release :: proc "contextless" (lp: ^GW_Lut6_Pool, dict_idx: int) {
	for i in 0..<GW_LUT6_POOL_CAP {
		if int(lp.owner[i]) == dict_idx {
			lp.owner[i] = -1
			lp.slots[i] = {}
			if lp.used > 0 { lp.used -= 1 }
		}
	}
}

// Pick top-k coordinates by combined |M1[i]| + boost * |res_M1[i]| (sorted ascending for LUT6).
gw_select_top6_support :: proc "contextless" (
	m1:       ^[GW_D]i32,
	res_m1:   ^[GW_D]i32,
	res_gain: int,
	k_out:    int,
	out_vars: ^[6]u8,
) {
	sc: [GW_D]i64
	id: [GW_D]int
	for i in 0..<GW_D {
		id[i] = i
		a := gw_iabs64(i64(m1[i]))
		b := gw_iabs64(i64(res_m1[i])) if res_m1 != nil else 0
		sc[i] = a + i64(res_gain) * b
	}
	for i in 1..<GW_D {
		ki := id[i]
		kv := sc[ki]
		j := i - 1
		for j >= 0 && (sc[id[j]] < kv || (sc[id[j]] == kv && id[j] > ki)) {
			id[j + 1] = id[j]
			j -= 1
		}
		id[j + 1] = ki
	}
	lim := k_out if k_out <= 6 else 6
	for i in 0..<lim { out_vars[i] = u8(id[i]) }
	for i in 1..<lim {
		key := out_vars[i]
		j := i - 1
		for j >= 0 && out_vars[j] > key { out_vars[j + 1] = out_vars[j]; j -= 1 }
		out_vars[j + 1] = key
	}
}

// Standalone streaming LTF Escalator unit (tracks 1 target feature stream):
//   Phase 0 (ticks 0..511): accumulate M1 (zero raw buffer!).
//   At tick 512: propose unweighted top-5 Maj from M1; transition to Phase 1.
//   Phase 1 (ticks 512..767, 256 validation ticks):
//     - Predict with unweighted Maj.
//     - Count err_256 disagreements AND accumulate Residual-M1 ONLY on disagreement ticks!
//     - Update global M1.
//   At tick 768:
//     - If err_256 < 8 (< 3.1%): LOCK as compact 8 B Maj (ZERO false escalations on true_maj5!).
//     - If err_256 >= 8: ESCALATE to 202 B SupportLut6 over top-6 by |M1| + res_gain*|res_M1|!
//   Phase 2 (ticks 768..768+lut_train_ticks-1):
//     - Accumulate exact 64-entry integer votes into SupportLut6.
//     - Auto-prune dummy coordinates (lut[x] == lut[x ^ (1 << b)] for all x).
//   Phase 3: LOCKED (predict with 8 B Maj or pruned SupportLut6).
GW_Ltf_Escalator :: struct {
	m1:              [GW_D]i32,
	res_m1:          [GW_D]i32,
	maj:             GW_Maj,
	lut:             GW_SupportLut6,
	tick:            i32,
	err_256:         i32,
	phase:           u8, // 0=m1_warm, 1=val_256, 2=lut_train, 3=locked
	escalated:       bool,
	use_res_booster: bool,
	res_gain:        i8,
	lut_train_ticks: i32,
	maj_val_ticks:   i32,
	m1_warm_ticks:   i32,
}

gw_ltfe_reset :: proc "contextless" (
	e:               ^GW_Ltf_Escalator,
	use_res_booster: bool = true,
	res_gain:        int  = 3,
	m1_warm:         int  = 512,
	lut_train:       int  = 512,
) {
	e^ = {}
	e.use_res_booster = use_res_booster
	e.res_gain = i8(res_gain)
	e.m1_warm_ticks = i32(m1_warm)
	e.maj_val_ticks = 256
	e.lut_train_ticks = i32(lut_train)
}

gw_ltfe_predict_pm1 :: #force_inline proc "contextless" (e: ^GW_Ltf_Escalator, x: u32) -> int {
	if e.phase == 0 { return 1 }
	if e.escalated && e.phase == 3 {
		return gw_lut6_eval_pm1(&e.lut, x)
	}
	if e.escalated && e.phase == 2 && e.lut.valid {
		a := gw_lut6_key(&e.lut, x)
		if e.lut.bal[a] != 0 { return 1 if e.lut.bal[a] > 0 else -1 }
	}
	return gw_maj_eval_pm1(e.maj, x)
}

// Predict BEFORE update (zero current-label leakage!).
gw_ltfe_step :: proc "contextless" (e: ^GW_Ltf_Escalator, x: u32, y_pm1: int) -> int {
	pred := gw_ltfe_predict_pm1(e, x)
	if e.phase == 3 { return pred }

	if e.phase == 0 {
		for i in 0..<GW_D {
			xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
			e.m1[i] += i32(xi * y_pm1)
		}
		e.tick += 1
		if e.tick >= e.m1_warm_ticks {
			m1_64: [GW_D]i64
			for i in 0..<GW_D { m1_64[i] = i64(e.m1[i]) }
			k_all := [5]int{1, 3, 5, 7, 9}
			kh, _ := gw_infer_width_mf(&m1_64, k_all[:], 0)
			vv: [GW_D]i8
			e.maj = gw_top_k_maj(&m1_64, kh, &vv)
			// Align sign so maj agrees with M1 on positive polarity.
			dot: i64 = 0
			for i in 0..<GW_D { dot += i64(vv[i]) * m1_64[i] }
			if dot < 0 {
				e.maj.sgn = (~e.maj.sgn) & e.maj.mask
			}
			e.phase = 1
			e.err_256 = 0
			e.res_m1 = {}
		}
		return pred
	}

	if e.phase == 1 {
		mp := gw_maj_eval_pm1(e.maj, x)
		disagree := (mp != y_pm1)
		if disagree { e.err_256 += 1 }
		for i in 0..<GW_D {
			xi := 1 if ((x >> uint(i)) & 1) != 0 else -1
			d := i32(xi * y_pm1)
			e.m1[i] += d
			if e.use_res_booster && disagree {
				e.res_m1[i] += d
			}
		}
		e.tick += 1
		if e.tick >= e.m1_warm_ticks + e.maj_val_ticks {
			if e.err_256 < 8 {
				e.escalated = false
				e.phase = 3
			} else {
				vars: [6]u8
				rb: ^[GW_D]i32 = &e.res_m1 if e.use_res_booster else nil
				gain := int(e.res_gain) if e.use_res_booster else 0
				gw_select_top6_support(&e.m1, rb, gain, 6, &vars)
				gw_lut6_init_support(&e.lut, vars[:], 6)
				e.escalated = true
				e.phase = 2
			}
		}
		return pred
	}

	if e.phase == 2 {
		gw_lut6_observe(&e.lut, x, y_pm1)
		e.tick += 1
		if e.tick >= e.m1_warm_ticks + e.maj_val_ticks + e.lut_train_ticks {
			gw_lut6_prune_irrelevant(&e.lut)
			e.phase = 3
		}
	}
	return pred
}

// Check if a pruned SupportLut6 matches a sorted target variable mask exactly.
gw_lut6_support_mask :: proc "contextless" (l: ^GW_SupportLut6) -> u32 {
	m: u32 = 0
	for i in 0..<int(l.k) { m |= u32(1) << uint(l.idx[i]) }
	return m
}
