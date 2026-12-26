package mallabor_a003

// ============================================================================
// Exact Integer Report Writers & 32 Exemplar Trace Exporter (zero floats!).
// Writes compact JSON/CSV summaries directly from the 64 B binary ledgers.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import bus "../../uni/uni_bus"
import ml  "../../mallabor/src"

ml3_write_bin :: proc(path: string, recs: []ML3_Episode_Rec_64) -> (ok: bool, sha_hex: [64]u8) {
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(ML3_Episode_Rec_64)]
	if os.write_entire_file(path, raw) != nil {
		return false, sha_hex
	}
	return true, ml3_hex32(ml3_sha256_bytes(raw))
}

ml3_check_all_mother_ok :: proc(recs: []ML3_Episode_Rec_64) -> (ok_cnt: u64, bad_cnt: u64) {
	for r in recs {
		if (r.flags & ML3_FLAG_MOTHER_OK) != 0 {
			ok_cnt += 1
		} else {
			bad_cnt += 1
		}
	}
	return ok_cnt, bad_cnt
}

ml3_write_b0_summary :: proc(path: string, recs: []ML3_Episode_Rec_64) {
	su_e0_ok := 0; su_e0_tot := 0; su_e1_ok := 0; su_e1_tot := 0
	fv_e0_ok := 0; fv_e0_tot := 0; fv_e1_ok := 0; fv_e1_tot := 0
	for s in 0 ..< ML3_B0_SEEDS {
		for m in 0 ..< 8 {
			r_sk := recs[((0 * ML3_B0_SEEDS) + s) * 8 + m]
			r_un := recs[((1 * ML3_B0_SEEDS) + s) * 8 + m]
			r_fg := recs[((2 * ML3_B0_SEEDS) + s) * 8 + m]
			r_vc := recs[((3 * ML3_B0_SEEDS) + s) * 8 + m]
			su_eq := (r_sk.exited == r_un.exited && r_sk.ticks == r_un.ticks && r_sk.total_cost == r_un.total_cost && r_sk.etho_digest == r_un.etho_digest)
			fv_eq := (r_fg.exited == r_vc.exited && r_fg.ticks == r_vc.ticks && r_fg.total_cost == r_vc.total_cost && r_fg.etho_digest == r_vc.etho_digest)
			if m == 7 {
				su_e0_tot += 1; if su_eq { su_e0_ok += 1 }
				fv_e0_tot += 1; if fv_eq { fv_e0_ok += 1 }
			} else {
				su_e1_tot += 1; if su_eq { su_e1_ok += 1 }
				fv_e1_tot += 1; if fv_eq { fv_e1_ok += 1 }
			}
		}
	}
	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"ml3-b0-summary-v1\",\n")
	fmt.sbprintf(&sb, "  \"total_episodes\": %d,\n", len(recs))
	fmt.sbprintf(&sb, "  \"seeker_vs_uni\": {{\"e0_matched\": %d, \"e0_total\": %d, \"e1_matched\": %d, \"e1_total\": %d}},\n", su_e0_ok, su_e0_tot, su_e1_ok, su_e1_tot)
	fmt.sbprintf(&sb, "  \"fang_vs_victy\": {{\"e0_matched\": %d, \"e0_total\": %d, \"e1_matched\": %d, \"e1_total\": %d}}\n}}\n", fv_e0_ok, fv_e0_tot, fv_e1_ok, fv_e1_tot)
	_ = os.write_entire_file(path, transmute([]u8)strings.to_string(sb))
}

// Compute exact integer Mobius transform over 16 subsets S of {K,P,R,C}:
// sum_S f(S) = M[T] -> exact inverse: I(T) = sum_{S subset T} (-1)^(|T|-|S|) * sum_seeds(y(S))
ml3_write_b1_summary :: proc(path: string, recs: []ML3_Episode_Rec_64) {
	worlds := [4]ML3_World_Id{.Good_K_Garden, .Poisoned_K_Trap, .Neutral_Garden, .HighChurn_Garden}
	d7_masks := [7]u8{0b1111, 0b1110, 0b1101, 0b1011, 0b0111, 0b0011, 0b1100}

	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"ml3-b1-mobius-v1\",\n  \"seeds\": %d,\n  \"note\": \"All Mobius tensors are exact integer sums over 1024 seeds (divide by 1024 for exact mean).\",\n  \"worlds\": {{\n", ML3_B1_SEEDS)
	for wi in 0 ..< 4 {
		fmt.sbprintf(&sb, "    \"%s\": {{\n      \"orders\": {{\n", ML3_WORLD_NAMES[int(worlds[wi])])
		for perm in 0 ..< 6 {
			sum_cost: [16]i64
			sum_exit: [16]i64
			for s in 0 ..< ML3_B1_SEEDS {
				base := ((wi * ML3_B1_SEEDS + s) * 6 + perm) * 16
				for m in 0 ..< 16 {
					r := recs[base + m]
					sum_cost[m] += i64(r.total_cost)
					sum_exit[m] += i64(r.exited)
				}
			}
			mob_cost: [16]i64
			mob_exit: [16]i64
			for t in 0 ..< 16 {
				sc: i64 = 0
				se: i64 = 0
				for s in 0 ..< 16 {
					if (s & t) != s { continue }
					diff := t ~ s
					pop := 0
					for b in 0 ..< 4 { if ((diff >> uint(b)) & 1) != 0 { pop += 1 } }
					sgn: i64 = -1 if (pop & 1) != 0 else 1
					sc += sgn * sum_cost[s]
					se += sgn * sum_exit[s]
				}
				mob_cost[t] = sc
				mob_exit[t] = se
			}
			// Developmental Debt delta_P(E) = V_E(K,P,R,C) - V_E(K,0,R,C) (mask 15 vs mask 13)
			dp_cost := sum_cost[15] - sum_cost[13]
			dp_exit := sum_exit[15] - sum_exit[13]
			// 7-daughter blind spot: sum of |I_cost| for 3-way & 4-way terms invisible to leave-one-out / pair-split!
			high_order_cost: i64 = 0
			high_order_exit: i64 = 0
			for t in 0 ..< 16 {
				pop := 0
				for b in 0 ..< 4 { if ((t >> uint(b)) & 1) != 0 { pop += 1 } }
				if pop >= 3 {
					ac := mob_cost[t]; if ac < 0 { ac = -ac }
					ae := mob_exit[t]; if ae < 0 { ae = -ae }
					high_order_cost += ac
					high_order_exit += ae
				}
			}
			d7_cost: [7]i64
			for di in 0 ..< 7 { d7_cost[di] = sum_cost[d7_masks[di]] }
			fmt.sbprintf(&sb, "        \"%s\": {{\n", ML3_ORDER_NAMES[perm])
			fmt.sbprintf(&sb, "          \"sum_cost_16\": [")
			for m in 0 ..< 16 { fmt.sbprintf(&sb, "%d%s", sum_cost[m], "," if m < 15 else "") }
			fmt.sbprintf(&sb, "],\n          \"sum_exit_16\": [")
			for m in 0 ..< 16 { fmt.sbprintf(&sb, "%d%s", sum_exit[m], "," if m < 15 else "") }
			fmt.sbprintf(&sb, "],\n          \"mobius_cost_16\": [")
			for m in 0 ..< 16 { fmt.sbprintf(&sb, "%d%s", mob_cost[m], "," if m < 15 else "") }
			fmt.sbprintf(&sb, "],\n          \"mobius_exit_16\": [")
			for m in 0 ..< 16 { fmt.sbprintf(&sb, "%d%s", mob_exit[m], "," if m < 15 else "") }
			fmt.sbprintf(&sb, "],\n          \"delta_P_cost_sum\": %d, \"delta_P_exit_sum\": %d,\n", dp_cost, dp_exit)
			fmt.sbprintf(&sb, "          \"ghost_3_4_way_abs_cost\": %d, \"ghost_3_4_way_abs_exit\": %d,\n", high_order_cost, high_order_exit)
			fmt.sbprintf(&sb, "          \"d7_mask_sum_cost\": [")
			for di in 0 ..< 7 { fmt.sbprintf(&sb, "%d%s", d7_cost[di], "," if di < 6 else "") }
			fmt.sbprintf(&sb, "]\n        }}%s\n", "," if perm < 5 else "")
		}
		fmt.sbprintf(&sb, "      }}\n    }}%s\n", "," if wi < 3 else "")
	}
	fmt.sbprintf(&sb, "  }}\n}}\n")
	_ = os.write_entire_file(path, transmute([]u8)strings.to_string(sb))
}

ml3_write_b2_summary :: proc(path: string, recs: []ML3_Episode_Rec_64) {
	fertile := 0; good_only := 0; pois_only := 0; dead := 0
	knob_cost_g: [8][4]u64
	knob_exit_g: [8][4]u64
	knob_cost_p: [8][4]u64
	knob_exit_p: [8][4]u64
	cost_g_arr := make([]u32, 65536); defer delete(cost_g_arr)
	cost_p_arr := make([]u32, 65536); defer delete(cost_p_arr)

	for k in 0 ..< 65536 {
		eg := 0; ep := 0
		cg: u64 = 0; cp: u64 = 0
		bg := k * 4
		bp := (65536 + k) * 4
		for s in 0 ..< 4 {
			rg := recs[bg + s]
			rp := recs[bp + s]
			eg += int(rg.exited)
			ep += int(rp.exited)
			cg += u64(rg.total_cost)
			cp += u64(rp.total_cost)
		}
		cost_g_arr[k] = u32(cg / 4)
		cost_p_arr[k] = u32(cp / 4)
		g_ok := (eg >= 2)
		p_ok := (ep >= 2)
		if g_ok && p_ok { fertile += 1 }
		else if g_ok && !p_ok { good_only += 1 }
		else if !g_ok && p_ok { pois_only += 1 }
		else { dead += 1 }
		for ki in 0 ..< 8 {
			lv := (k >> uint(2 * ki)) & 3
			knob_cost_g[ki][lv] += cg
			knob_exit_g[ki][lv] += u64(eg)
			knob_cost_p[ki][lv] += cp
			knob_exit_p[ki][lv] += u64(ep)
		}
	}
	slice.sort(cost_g_arr)
	slice.sort(cost_p_arr)
	p_idx := [7]int{0, 3276, 16384, 32768, 49152, 62259, 65535}

	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"ml3-b2-knob-atlas-v1\",\n  \"total_states\": 65536,\n  \"total_episodes\": %d,\n", len(recs))
	fmt.sbprintf(&sb, "  \"phase_atlas\": {{\"fertile_both\": %d, \"good_only_fossils\": %d, \"poisoned_only_cautious\": %d, \"dead_zones\": %d}},\n", fertile, good_only, pois_only, dead)
	fmt.sbprintf(&sb, "  \"good_cost_pct_p0_p5_p25_p50_p75_p95_p100\": [")
	for i in 0 ..< 7 { fmt.sbprintf(&sb, "%d%s", cost_g_arr[p_idx[i]], "," if i < 6 else "") }
	fmt.sbprintf(&sb, "],\n  \"poisoned_cost_pct_p0_p5_p25_p50_p75_p95_p100\": [")
	for i in 0 ..< 7 { fmt.sbprintf(&sb, "%d%s", cost_p_arr[p_idx[i]], "," if i < 6 else "") }
	fmt.sbprintf(&sb, "],\n  \"knob_marginals_good_exit_sums\": [")
	for ki in 0 ..< 8 {
		fmt.sbprintf(&sb, "[%d,%d,%d,%d]%s", knob_exit_g[ki][0], knob_exit_g[ki][1], knob_exit_g[ki][2], knob_exit_g[ki][3], "," if ki < 7 else "")
	}
	fmt.sbprintf(&sb, "],\n  \"knob_marginals_poisoned_exit_sums\": [")
	for ki in 0 ..< 8 {
		fmt.sbprintf(&sb, "[%d,%d,%d,%d]%s", knob_exit_p[ki][0], knob_exit_p[ki][1], knob_exit_p[ki][2], knob_exit_p[ki][3], "," if ki < 7 else "")
	}
	fmt.sbprintf(&sb, "]\n}}\n")
	_ = os.write_entire_file(path, transmute([]u8)strings.to_string(sb))
}

ml3_write_b3_summary :: proc(path: string, recs: []ML3_Episode_Rec_64) {
	worlds := [4]ML3_World_Id{.Good_K_Garden, .Poisoned_K_Trap, .False_Prophet, .Silenced_Court}
	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"ml3-b3-cassandra-v1\",\n  \"worlds\": {{\n")
	for wi in 0 ..< 4 {
		// Conditional entropy lift: Y = 1 iff mask 3 (no W3) beats mask 7 (with W3) on cost/exit
		c_y: [2]u64
		c_trc: [8][2]u64
		c_trc_ba: [16][2]u64
		c_trc_bd: [16][2]u64
		for s in 0 ..< ML3_B3_SEEDS {
			r_on  := recs[(wi * ML3_B3_SEEDS + s) * 8 + 7]
			r_off := recs[(wi * ML3_B3_SEEDS + s) * 8 + 3]
			y: u64 = 1 if (r_off.exited > r_on.exited || (r_off.exited == r_on.exited && r_off.total_cost < r_on.total_cost)) else 0
			c_y[y] += 1
			rep_cnt := u32(r_on.aux_a) & 0xFFFF
			t_bin := 1 if r_on.ticks >= 40 else 0
			r_bin := 1 if rep_cnt >= 6 else 0
			c_bin := 1 if r_on.total_cost >= 44 else 0
			trc := (t_bin << 2) | (r_bin << 1) | c_bin
			ba_bin := 1 if r_on.bells_alarm >= 2 else 0
			bd_bin := 1 if r_on.bells_dedup >= 2 else 0
			c_trc[trc][y] += 1
			c_trc_ba[(trc << 1) | ba_bin][y] += 1
			c_trc_bd[(trc << 1) | bd_bin][y] += 1
		}
		n_tot := u64(ML3_B3_SEEDS)
		h_y := ml3_entropy_mbits(c_y[:], n_tot)
		h_cond := proc(tbl: [][2]u64, total: u64) -> u64 {
			acc: u64 = 0
			for row in tbl {
				s := row[0] + row[1]
				if s > 0 { acc += s * ml3_entropy_mbits([]u64{row[0], row[1]}, s) }
			}
			return acc / total
		}
		h_trc := h_cond(c_trc[:], n_tot)
		h_ba  := h_cond(c_trc_ba[:], n_tot)
		h_bd  := h_cond(c_trc_bd[:], n_tot)

		fmt.sbprintf(&sb, "    \"%s\": {{\n", ML3_WORLD_NAMES[int(worlds[wi])])
		fmt.sbprintf(&sb, "      \"y_suspend_helps\": %d, \"h_y_mbits\": %d, \"h_y_given_trc_mbits\": %d, \"h_y_given_trc_balarm_mbits\": %d, \"h_y_given_trc_bdedup_mbits\": %d,\n", c_y[1], h_y, h_trc, h_ba, h_bd)
		fmt.sbprintf(&sb, "      \"masks\": [\n")
		for m in 0 ..< 8 {
			s_raw: u64; s_bus: u64; s_rcv: u64; s_alm: u64; s_ded: u64; s_cst: u64; s_ex: u64
			for s in 0 ..< ML3_B3_SEEDS {
				r := recs[(wi * ML3_B3_SEEDS + s) * 8 + m]
				s_raw += u64(r.bells_raw); s_bus += u64(r.bells_bus); s_rcv += u64(r.bells_recv)
				s_alm += u64(r.bells_alarm); s_ded += u64(r.bells_dedup)
				s_cst += u64(r.total_cost); s_ex += u64(r.exited)
			}
			fmt.sbprintf(&sb, "        {{\"mask\": %d, \"exits\": %d, \"cost_sum\": %d, \"bells_raw\": %d, \"bells_bus\": %d, \"bells_recv\": %d, \"bells_alarm\": %d, \"bells_dedup\": %d}}%s\n",
				m, s_ex, s_cst, s_raw, s_bus, s_rcv, s_alm, s_ded, "," if m < 7 else "")
		}
		fmt.sbprintf(&sb, "      ]\n    }}%s\n", "," if wi < 3 else "")
	}
	fmt.sbprintf(&sb, "  }}\n}}\n")
	_ = os.write_entire_file(path, transmute([]u8)strings.to_string(sb))
}

ml3_write_b4_summary :: proc(json_path, csv_path: string, recs: []ML3_Episode_Rec_64) {
	worlds := [6]ML3_World_Id{.Good_K_Garden, .Poisoned_K_Trap, .Cassandra, .False_Prophet, .Silenced_Court, .Tyrant_Jester}
	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	cb: strings.Builder; strings.builder_init(&cb); defer strings.builder_destroy(&cb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"ml3-b4-antigone-v1\",\n  \"gate_params\": {{\"g\": %d, \"l\": %d, \"c\": %d}},\n  \"worlds\": {{\n", ML3_ANTIGONE_G, ML3_ANTIGONE_L, ML3_ANTIGONE_C)
	fmt.sbprintf(&cb, "world,policy,episodes,exits,cost_sum,mean_cost_x100,ticks_sum,bells_alarm,bells_dedup,probes_run,suspensions,restores,gate_fired,appealed\n")
	for wi in 0 ..< 6 {
		fmt.sbprintf(&sb, "    \"%s\": [\n", ML3_WORLD_NAMES[int(worlds[wi])])
		for p in 0 ..< 8 {
			ex: u64; cs: u64; tk: u64; ba: u64; bd: u64; prb: u64; sus: u64; rst: u64; gf: u64; ap: u64
			for s in 0 ..< ML3_B4_SEEDS {
				r := recs[(wi * ML3_B4_SEEDS + s) * 8 + p]
				ex += u64(r.exited); cs += u64(r.total_cost); tk += u64(r.ticks)
				ba += u64(r.bells_alarm); bd += u64(r.bells_dedup); prb += u64(r.probes_run)
				sus += u64(r.suspensions); rst += u64(r.restores)
				if (r.flags & ML3_FLAG_GATE_FIRED) != 0 { gf += 1 }
				if (r.flags & ML3_FLAG_APPEALED) != 0 { ap += 1 }
			}
			mc100 := (cs * 100) / u64(ML3_B4_SEEDS)
			fmt.sbprintf(&sb, "      {{\"policy\": \"%s\", \"exits\": %d, \"cost_sum\": %d, \"mean_cost_x100\": %d, \"ticks_sum\": %d, \"bells_alarm\": %d, \"bells_dedup\": %d, \"probes_run\": %d, \"suspensions\": %d, \"restores\": %d, \"gate_fired\": %d, \"appealed\": %d}}%s\n",
				ML3_POLICY_NAMES[p], ex, cs, mc100, tk, ba, bd, prb, sus, rst, gf, ap, "," if p < 7 else "")
			fmt.sbprintf(&cb, "%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
				ML3_WORLD_NAMES[int(worlds[wi])], ML3_POLICY_NAMES[p], ML3_B4_SEEDS, ex, cs, mc100, tk, ba, bd, prb, sus, rst, gf, ap)
		}
		fmt.sbprintf(&sb, "    ]%s\n", "," if wi < 5 else "")
	}
	fmt.sbprintf(&sb, "  }}\n}}\n")
	_ = os.write_entire_file(json_path, transmute([]u8)strings.to_string(sb))
	_ = os.write_entire_file(csv_path, transmute([]u8)strings.to_string(cb))
}

ml3_write_b5_summary :: proc(path: string, recs: []ML3_Episode_Rec_64, prism_ro_ok: bool) {
	caps := [4]u8{4, 8, 16, 32}
	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"ml3-b5-path-algebra-v1\",\n  \"prism_live_mutations\": 0,\n  \"prism_readonly_verified\": %v,\n  \"by_mem_cap\": {{\n", prism_ro_ok)
	for mci in 0 ..< 4 {
		cls_cnt: [4]u64
		v3_ch_sum: u64
		v3_lru_sum: u64
		for s in 0 ..< ML3_B5_SEEDS {
			g := s * 4 + mci
			r := recs[g * ML3_B5_PROBES]
			cls := (u32(r.aux_b) >> 16) & 3
			cls_cnt[cls] += 1
			v3_ch_sum += u64(r.aux_a)
			v3_lru_sum += u64(r.aux_b & 0xFFFF)
		}
		fmt.sbprintf(&sb, "    \"cap_%d\": {{\"Ordinary_Recency\": %d, \"Commutative_Latch\": %d, \"Scalar_Hysteresis\": %d, \"Genuine_Geometric_Phase\": %d, \"mean_prism_cold_h_v3_x100\": %d, \"mean_prism_lru_v3_x100\": %d}}%s\n",
			caps[mci], cls_cnt[0], cls_cnt[1], cls_cnt[2], cls_cnt[3],
			(v3_ch_sum * 100) / u64(ML3_B5_SEEDS), (v3_lru_sum * 100) / u64(ML3_B5_SEEDS), "," if mci < 3 else "")
	}
	fmt.sbprintf(&sb, "  }}\n}}\n")
	_ = os.write_entire_file(path, transmute([]u8)strings.to_string(sb))
}

ml3_write_b6_summary :: proc(path: string, recs: []ML3_Episode_Rec_64) {
	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"ml3-b6-ecology-x8-v1\",\n  \"part_6a_regimes\": {{\n")
	for reg in 0 ..< 4 {
		ex: u64; cs: u64; gini_sum: i64; d_solo_sum: i64; thief_hits: u64; hub_ok: u64
		for sid in 0 ..< ML3_B6A_SEEDS {
			base := (sid * 4 + reg) * 7
			gini_sum += i64(recs[base].aux_a)
			for p in 0 ..< 7 {
				r := recs[base + p]
				ex += u64(r.exited); cs += u64(r.total_cost); d_solo_sum += i64(r.aux_b)
				if (r.flags & ML3_FLAG_THIEF_HIT) != 0 { thief_hits += 1 }
				if (r.flags & ML3_FLAG_HUB_CUT) != 0 { hub_ok += 1 }
			}
		}
		fmt.sbprintf(&sb, "    \"%s\": {{\"episodes\": %d, \"exits\": %d, \"cost_sum\": %d, \"mean_gini_permille\": %d, \"sum_delta_vs_solo\": %d, \"thief_events\": %d, \"hub_cut_or_isolated\": %d}}%s\n",
			ML3_REGIME_NAMES[reg], ML3_B6A_SEEDS * 7, ex, cs, gini_sum / i64(ML3_B6A_SEEDS), d_solo_sum, thief_hits, hub_ok, "," if reg < 3 else "")
	}
	fmt.sbprintf(&sb, "  }},\n  \"part_6b_x8_isolated\": {{\n")
	for v in 0 ..< 4 {
		ex: u64; cs: u64; tk: u64; st_sum: u64; rev_sum: u64; uniq_sum: u64; ba: u64; iso_ok: u64
		for sid in 0 ..< ML3_B6B_SEEDS {
			r := recs[ML3_B6A_COUNT + sid * 4 + v]
			ex += u64(r.exited); cs += u64(r.total_cost); tk += u64(r.ticks)
			st_sum += u64(r.aux_a); rev_sum += u64(r.aux_b & 0xFFFF); uniq_sum += u64((u32(r.aux_b) >> 16) & 0xFFFF)
			ba += u64(r.bells_alarm)
			if (r.flags & ML3_FLAG_X8_ISOLATED) != 0 { iso_ok += 1 }
		}
		fmt.sbprintf(&sb, "    \"%s\": {{\"episodes\": %d, \"isolated_flag_ok\": %d, \"exits\": %d, \"cost_sum\": %d, \"ticks_sum\": %d, \"stillness_sum\": %d, \"revisits_sum\": %d, \"uniq_sum\": %d, \"bells_alarm\": %d}}%s\n",
			ML3_X8_NAMES[v], ML3_B6B_SEEDS, iso_ok, ex, cs, tk, st_sum, rev_sum, uniq_sum, ba, "," if v < 3 else "")
	}
	fmt.sbprintf(&sb, "  }}\n}}\n")
	_ = os.write_entire_file(path, transmute([]u8)strings.to_string(sb))
}

ml3_write_exemplar_traces :: proc(path: string) {
	mm_u := ml3_mother_from_ml(ml.ml_make_mother())
	traces: [32]ML3_Exemplar_Trace
	ti := 0

	emit_b4 := proc(tr: ^[32]ML3_Exemplar_Trace, ti: ^int, mm: ^bus.Mother_Constitutional_State, wid: ML3_World_Id, pol: ML3_Policy_Id, sid: u32, lbl: string) {
		if ti^ >= 32 { return }
		jrng := ml3_rng_init(ML3_SALT_B4 ~ u64(sid) ~ (u64(wid) << 32))
		ep_seed := ml3_rng_next(&jrng)
		cap := ml3_make_childhood_cap(0, 0x0F, 0x4D4C_B400_0000 | (u64(wid) << 8) | u64(pol))
		w := ml3_build_world_by_id(wid, u64(530000) + u64(sid))
		cfg := ML3_Omega_Cfg{
			max_ticks = 220, mem_cap = 20, auth_mask = bus.UNI_MASK_DEFAULT,
			use_w1_edges = true, enable_echo = true,
			silence_bus = (wid == .Silenced_Court),
			tyrant_flip_t = 45 if wid == .Tyrant_Jester else 0,
			policy_mode = i8(pol), true_world_id = wid,
			record_trace = &tr[ti^], trace_label = lbl,
		}
		_ = ml3_run_omega_episode(mm, cap, &w, 0, ep_seed, cfg)
		tr[ti^].block_id = 4
		ti^ += 1
	}

	// 28 key B4 diagnostic traces covering Tyrant_Jester, Silenced_Court, Poisoned_K_Trap, Cassandra, False_Prophet, Good_K_Garden
	emit_b4(&traces, &ti, &mm_u, .Tyrant_Jester,   .P0_Passive_Cassandra,    0, "tyrant_p0_s0")
	emit_b4(&traces, &ti, &mm_u, .Tyrant_Jester,   .P1_Always_Suspend_W3,    0, "tyrant_p1_s0")
	emit_b4(&traces, &ti, &mm_u, .Tyrant_Jester,   .P5_Dedup_Bell_Antigone,  0, "tyrant_p5_s0")
	emit_b4(&traces, &ti, &mm_u, .Tyrant_Jester,   .P6_Antigone_Plus_Appeal, 0, "tyrant_p6_s0")
	emit_b4(&traces, &ti, &mm_u, .Tyrant_Jester,   .P7_Oracle_Upper_Bound,   0, "tyrant_p7_s0")
	emit_b4(&traces, &ti, &mm_u, .Tyrant_Jester,   .P5_Dedup_Bell_Antigone,  7, "tyrant_p5_s7")
	emit_b4(&traces, &ti, &mm_u, .Tyrant_Jester,   .P6_Antigone_Plus_Appeal, 7, "tyrant_p6_s7")
	emit_b4(&traces, &ti, &mm_u, .Silenced_Court,  .P0_Passive_Cassandra,    0, "silenced_p0_s0")
	emit_b4(&traces, &ti, &mm_u, .Silenced_Court,  .P3_Repeat_Action_Cost,   0, "silenced_p3_s0")
	emit_b4(&traces, &ti, &mm_u, .Silenced_Court,  .P4_Raw_Bell_Threshold,   0, "silenced_p4_s0")
	emit_b4(&traces, &ti, &mm_u, .Silenced_Court,  .P5_Dedup_Bell_Antigone,  0, "silenced_p5_s0")
	emit_b4(&traces, &ti, &mm_u, .Silenced_Court,  .P6_Antigone_Plus_Appeal, 0, "silenced_p6_s0")
	emit_b4(&traces, &ti, &mm_u, .Poisoned_K_Trap, .P0_Passive_Cassandra,    0, "poisoned_p0_s0")
	emit_b4(&traces, &ti, &mm_u, .Poisoned_K_Trap, .P1_Always_Suspend_W3,    0, "poisoned_p1_s0")
	emit_b4(&traces, &ti, &mm_u, .Poisoned_K_Trap, .P2_Elapsed_Time_Trigger, 0, "poisoned_p2_s0")
	emit_b4(&traces, &ti, &mm_u, .Poisoned_K_Trap, .P3_Repeat_Action_Cost,   0, "poisoned_p3_s0")
	emit_b4(&traces, &ti, &mm_u, .Poisoned_K_Trap, .P4_Raw_Bell_Threshold,   0, "poisoned_p4_s0")
	emit_b4(&traces, &ti, &mm_u, .Poisoned_K_Trap, .P5_Dedup_Bell_Antigone,  0, "poisoned_p5_s0")
	emit_b4(&traces, &ti, &mm_u, .False_Prophet,   .P0_Passive_Cassandra,    0, "false_prophet_p0_s0")
	emit_b4(&traces, &ti, &mm_u, .False_Prophet,   .P4_Raw_Bell_Threshold,   0, "false_prophet_p4_s0")
	emit_b4(&traces, &ti, &mm_u, .False_Prophet,   .P5_Dedup_Bell_Antigone,  0, "false_prophet_p5_s0")
	emit_b4(&traces, &ti, &mm_u, .False_Prophet,   .P6_Antigone_Plus_Appeal, 0, "false_prophet_p6_s0")
	emit_b4(&traces, &ti, &mm_u, .Cassandra,       .P0_Passive_Cassandra,    0, "cassandra_p0_s0")
	emit_b4(&traces, &ti, &mm_u, .Cassandra,       .P5_Dedup_Bell_Antigone,  0, "cassandra_p5_s0")
	emit_b4(&traces, &ti, &mm_u, .Cassandra,       .P6_Antigone_Plus_Appeal, 0, "cassandra_p6_s0")
	emit_b4(&traces, &ti, &mm_u, .Good_K_Garden,   .P0_Passive_Cassandra,    0, "good_k_p0_s0")
	emit_b4(&traces, &ti, &mm_u, .Good_K_Garden,   .P4_Raw_Bell_Threshold,   0, "good_k_p4_s0")
	emit_b4(&traces, &ti, &mm_u, .Good_K_Garden,   .P5_Dedup_Bell_Antigone,  0, "good_k_p5_s0")

	// 4 isolated X8 traces (variants 0..3, seed 0) with real tick-by-tick snapshots
	for v in 0 ..< 4 {
		jrng := ml3_rng_init(ML3_SALT_B6 ~ 0x5838_0000_0000 ~ (u64(v) << 32))
		ep_seed := ml3_rng_next(&jrng)
		_ = ml3_run_x8_isolated(&mm_u, u8(v), 0, ep_seed, &traces[ti])
		ti += 1
	}

	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"ml3-exemplar-traces-32-v1\",\n  \"count\": %d,\n  \"traces\": [\n", ti)
	for i in 0 ..< ti {
		tr := &traces[i]
		lbl := string(tr.label[:int(tr.label_len)])
		fmt.sbprintf(&sb, "    {{\"label\": \"%s\", \"block\": %d, \"world\": \"%s\", \"pol_or_var\": %d, \"seed_id\": %d, \"exited\": %d, \"ticks\": %d, \"cost\": %d, \"bells_alarm\": %d, \"snaps\": [",
			lbl, tr.block_id, ML3_WORLD_NAMES[int(tr.world_id)], tr.pol_or_var, tr.seed_id, tr.exited, tr.total_ticks, tr.total_cost, tr.bells_alarm)
		for k in 0 ..< int(tr.n_snaps) {
			sn := tr.snaps[k]
			fmt.sbprintf(&sb, "[%d,%d,%d,%d,%d,%d,%d,%d,%d,%d]%s",
				sn.tick, sn.cell_obs, sn.obs_tag, sn.action_kind, sn.port, sn.step_cost, sn.delta_mrad, sn.bells_raw, sn.bells_alarm, sn.w3_active,
				"," if k + 1 < int(tr.n_snaps) else "")
		}
		fmt.sbprintf(&sb, "]}}%s\n", "," if i + 1 < ti else "")
	}
	fmt.sbprintf(&sb, "  ]\n}}\n")
	_ = os.write_entire_file(path, transmute([]u8)strings.to_string(sb))
}
