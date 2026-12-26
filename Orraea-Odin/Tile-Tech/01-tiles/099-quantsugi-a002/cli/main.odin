package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import qk2 "../src"
import qk1 "../../quantsugi-a001/src"
import qst "../../qst/src"
import kint "../../kintsugi/src"
import kf "../../kintsugi-fano/src"

// Head-to-head scientific harness for QUANTSUGI-A002:
//   Live walshveil CHROMATIC + Member-Level Surgical Doubt + Chromatic Gauss-Seidel Cascade.
// Compares live quantsugi-a002 vs. frozen quantsugi-a001 vs. frozen kintsugi & kintsugi-fano.

make_raw_bowl_picture :: proc(out: ^qk1.Q_Morph_Picture) {
	out^ = {}
	for row, y in kint.BOWL_FRAMED {
		for ch, x in row {
			s: u8 = 0
			switch ch {
			case '=': s = 1
			case '#': s = 2
			case '*': s = 3
			}
			out.cells[qk1.cell_index(7 + x, 10 + y)] = s
		}
	}
}

main :: proc() {
	out_path := "C:\\orraea-odin-target\\quantsugi-a002\\quantsugi-a002-results.json"
	if len(os.args) > 1 {
		out_path = os.args[1]
	}

	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "quantsugi-a002",`)
	fmt.sbprintln(&b, `  "predecessor": "quantsugi-a001",`)
	fmt.sbprintln(&b, `  "grid": "32x32",`)
	fmt.sbprintln(&b, `  "lanes": 16,`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)

	// =========================================================================
	// A2-1: Live walshveil CHROMATIC Blueprint Compiler (Engine A)
	// =========================================================================
	raw_bowl := new(qk1.Q_Morph_Picture)
	defer free(raw_bowl)
	make_raw_bowl_picture(raw_bowl)

	chr_bowl := new(qk1.Q_Morph_Picture)
	defer free(chr_bowl)
	bowl_rep: qk2.Chromatic_Compile_Report
	t_comp := time.now()
	bowl_compiled := qk2.qk2_compile_motif_chromatic(kint.BOWL_FRAMED, 7, 10, 1, chr_bowl, &bowl_rep)
	bowl_compile_us := time.duration_microseconds(time.since(t_comp))

	chr_cup := new(qk1.Q_Morph_Picture)
	defer free(chr_cup)
	cup_rep: qk2.Chromatic_Compile_Report
	cup_compiled := qk2.qk2_compile_motif_chromatic(kint.CUP_FRAMED, 12, 12, 1, chr_cup, &cup_rep)

	atlas := new(qk1.Q_Morph_Atlas)
	defer free(atlas)
	sheet := new(qk1.Q_Morph_Sheet)
	defer free(sheet)

	// Raw uncompiled BOWL_FRAMED on 4x4, 6x6, 8x8 holes
	qk1.qk_morph_atlas_init(atlas, false)
	qk1.qk_morph_atlas_add_world(atlas, raw_bowl)
	raw_matches: [3]int
	hole_sides := [3]int{4, 6, 8}
	for hs, i in hole_sides {
		qk1.qk_morph_sheet_from_picture(sheet, raw_bowl)
		qk1.qk_morph_erase_rect(sheet, atlas, 12, 13, hs, hs)
		m: qk1.Q_Metrics
		qk1.qk_morph_heal(sheet, atlas, qk1.MORPH_DEFAULT, &m)
		_, matched := qk1.qk_morph_matches(sheet, raw_bowl)
		raw_matches[i] = matched
	}

	// walshveil CHROMATIC-compiled BOWL_FRAMED on the exact same 4x4, 6x6, 8x8 holes!
	qk1.qk_morph_atlas_init(atlas, false)
	qk1.qk_morph_atlas_add_world(atlas, chr_bowl)
	chr_matches: [3]int
	chr_beats: [3]u32
	for hs, i in hole_sides {
		qk1.qk_morph_sheet_from_picture(sheet, chr_bowl)
		qk1.qk_morph_erase_rect(sheet, atlas, 12, 13, hs, hs)
		m: qk1.Q_Metrics
		qk1.qk_morph_heal(sheet, atlas, qk1.MORPH_DEFAULT, &m)
		_, matched := qk1.qk_morph_matches(sheet, chr_bowl)
		chr_matches[i] = matched
		chr_beats[i] = m.beats
	}

	// Also verify CUP_FRAMED chromatic-compiled heals a 4x4 hole 1024/1024!
	qk1.qk_morph_atlas_init(atlas, false)
	qk1.qk_morph_atlas_add_world(atlas, chr_cup)
	qk1.qk_morph_sheet_from_picture(sheet, chr_cup)
	qk1.qk_morph_erase_rect(sheet, atlas, 14, 14, 4, 4)
	m_cup: qk1.Q_Metrics
	qk1.qk_morph_heal(sheet, atlas, qk1.MORPH_DEFAULT, &m_cup)
	cup_exact, cup_matched := qk1.qk_morph_matches(sheet, chr_cup)

	fmt.sbprintln(&b, `  "a2_1_walshveil_chromatic_compiler": {`)
	fmt.sbprintf(&b, "    \"bowl_compiled\": %v,\n", bowl_compiled)
	fmt.sbprintf(&b, "    \"bowl_motif_cells\": %d,\n", bowl_rep.motif_cells)
	fmt.sbprintf(&b, "    \"bowl_clique_lower\": %d,\n", bowl_rep.clique_lower)
	fmt.sbprintf(&b, "    \"bowl_states\": %d,\n", bowl_rep.total_states)
	fmt.sbprintf(&b, "    \"bowl_clashes\": %d,\n", bowl_rep.clashes)
	fmt.sbprintf(&b, "    \"bowl_walsh_status\": \"%v\",\n", bowl_rep.walsh_status)
	fmt.sbprintf(&b, "    \"bowl_walsh_rank\": %d,\n", bowl_rep.walsh_rank)
	fmt.sbprintf(&b, "    \"bowl_compile_us\": %d,\n", i64(bowl_compile_us))
	fmt.sbprintf(&b, "    \"raw_bowl_4x4_6x6_8x8_matched\": [%d, %d, %d],\n", raw_matches[0], raw_matches[1], raw_matches[2])
	fmt.sbprintf(&b, "    \"chromatic_bowl_4x4_6x6_8x8_matched\": [%d, %d, %d],\n", chr_matches[0], chr_matches[1], chr_matches[2])
	fmt.sbprintf(&b, "    \"chromatic_bowl_4x4_6x6_8x8_beats\": [%d, %d, %d],\n", chr_beats[0], chr_beats[1], chr_beats[2])
	fmt.sbprintf(&b, "    \"cup_compiled\": %v,\n", cup_compiled)
	fmt.sbprintf(&b, "    \"cup_states\": %d,\n", cup_rep.total_states)
	fmt.sbprintf(&b, "    \"cup_4x4_exact\": %v,\n", cup_exact)
	fmt.sbprintf(&b, "    \"cup_4x4_matched\": %d\n", cup_matched)
	fmt.sbprintln(&b, "  },")

	// =========================================================================
	// Build Engine B Chromatic Schedule & Shared Pictures
	// =========================================================================
	code := new(qk1.Gf16_Code)
	defer free(code)
	qk1.gf16_code_init(code)

	sched := new(qk2.Fano_Chromatic_Schedule)
	defer free(sched)
	sched_ok := qk2.qk2_build_fano_chromatic_schedule(sched)

	rng := u64(0xCAFE_BABE_1337_0001)
	qpic: qk1.Qk_Fano_Picture
	kpic: kf.Picture
	qpic_other: qk1.Qk_Fano_Picture
	kpic_other: kf.Picture
	for i in 0 ..< qk1.CELLS {
		z1 := qk1.qk_rand(&rng)
		z2 := qk1.qk_rand(&rng)
		qpic[i] = {u8(z1), u8(z1 >> 8), u8(z1 >> 16)}
		kpic[i] = qpic[i]
		qpic_other[i] = {u8(z2), u8(z2 >> 8), u8(z2 >> 16)}
		kpic_other[i] = qpic_other[i]
	}

	qbase: qk1.Qk_Fano_Sheet
	kbase: kf.Sheet
	qother: qk1.Qk_Fano_Sheet
	kother: kf.Sheet
	qk1.qk_fano_draw(code, &qpic, &qbase)
	kf.draw(&kpic, &kbase)
	qk1.qk_fano_draw(code, &qpic_other, &qother)
	kf.draw(&kpic_other, &kother)

	fmt.sbprintln(&b, `  "a2_2_walshveil_fano_schedule": {`)
	fmt.sbprintf(&b, "    \"schedule_ok\": %v,\n", sched_ok)
	fmt.sbprintf(&b, "    \"coset_colors\": %d,\n", sched.coset_colors)
	fmt.sbprintf(&b, "    \"coset_clique_lower\": %d,\n", sched.coset_lower)
	fmt.sbprintf(&b, "    \"coset_clashes\": %d,\n", sched.coset_clashes)
	fmt.sbprintf(&b, "    \"total_color_classes\": %d,\n", sched.total_classes)
	fmt.sbprintf(&b, "    \"intra_class_cell_collisions\": %d,\n", sched.intra_collisions)
	fmt.sbprintf(&b, "    \"walsh_status\": \"%v\",\n", sched.walsh_status)
	fmt.sbprintf(&b, "    \"walsh_log_m\": %d,\n", sched.walsh_log_m)
	fmt.sbprintf(&b, "    \"walsh_rank\": %d\n", sched.walsh_rank)
	fmt.sbprintln(&b, "  },")

	// =========================================================================
	// A2-3: COLOURS_ONLY Sweep (8x8 .. 32x32 FULL CANVAS!) — a002 vs a001 vs Classic
	// =========================================================================
	co_sides := [9]int{8, 12, 16, 17, 18, 20, 24, 28, 32}
	fmt.sbprintln(&b, `  "a2_3_colours_only_sweep": [`)
	for side, si in co_sides {
		c_pass, a1_pass, a2_pass := 0, 0, 0
		a2_member_erases := u32(0)
		a2_whole_erases := u32(0)
		for trial in 0 ..< 8 {
			px := (trial * 7 + side * 3) & qk1.SIDE_MASK
			py := (trial * 11 + side * 5) & qk1.SIDE_MASK
			seed := u64(0xC000_0000) + u64(side * 100 + trial)
			rk, r1, r2 := seed, seed, seed

			ks := kbase
			kf.hurt(&ks, .COLOURS_ONLY, px, py, side, side, &rk)
			ke, _ := kf.heal(&ks)
			if ke == .WHOLE && ks == kbase { c_pass += 1 }

			q1 := qbase
			qk1.qk_fano_hurt_rect(&q1, .COLOURS_ONLY, px, py, side, side, &r1)
			m1: qk1.Q_Metrics
			e1, _ := qk1.qk_fano_heal(code, &q1, qk1.FANO_DEFAULT, &m1)
			if e1 == .WHOLE && q1 == qbase { a1_pass += 1 }

			q2 := qbase
			qk1.qk_fano_hurt_rect(&q2, .COLOURS_ONLY, px, py, side, side, &r2)
			m2: qk2.Qk2_Metrics
			e2, _ := qk2.qk2_fano_heal(code, sched, &q2, qk2.QK2_FANO_DEFAULT, &m2)
			if e2 == .WHOLE && q2 == qbase { a2_pass += 1 }
			a2_member_erases += m2.member_erases
			a2_whole_erases += m2.whole_cell_erases
		}
		comma := "," if si < len(co_sides) - 1 else ""
		fmt.sbprintf(
			&b,
			"    {{\"side\": %d, \"trials\": 8, \"classic\": %d, \"a001\": %d, \"a002\": %d, \"a002_member_erases\": %d, \"a002_whole_erases\": %d}}%s\n",
			side, c_pass, a1_pass, a2_pass, a2_member_erases, a2_whole_erases, comma,
		)
	}
	fmt.sbprintln(&b, "  ],")

	// =========================================================================
	// A2-4: Full 6-Harm Wrong-Patch Sweep (8x8 .. 22x22) — a002 vs a001 vs Classic
	// =========================================================================
	patch_sizes := [11]int{8, 10, 12, 14, 16, 17, 18, 19, 20, 21, 22}
	harm_names := [6]string{"SCRIBBLE", "BLANK", "STAMP", "FOREIGN", "SHIFTED", "COLOURS_ONLY"}
	k_harms := [6]kf.Harm{.SCRIBBLE, .BLANK, .STAMP, .FOREIGN, .SHIFTED, .COLOURS_ONLY}
	q_harms := [6]qk1.Qk_Harm{.SCRIBBLE, .BLANK, .STAMP, .FOREIGN, .SHIFTED, .COLOURS_ONLY}

	fmt.sbprintln(&b, `  "a2_4_wrong_patch_sweep": [`)
	for ps, pi in patch_sizes {
		k_tot, a1_tot, a2_tot := 0, 0, 0
		a2_by := [6]int{}
		for hi in 0 ..< 6 {
			for trial in 0 ..< 8 {
				px := (trial * 7 + ps * 3) & qk1.SIDE_MASK
				py := (trial * 11 + hi * 5) & qk1.SIDE_MASK
				seed := u64(0xABCD_0000) + u64(ps * 1000 + hi * 100 + trial)
				rk, r1, r2 := seed, seed, seed

				ks := kbase
				kf.hurt(&ks, k_harms[hi], px, py, ps, ps, &rk, &kother)
				ke, _ := kf.heal(&ks)
				if ke == .WHOLE && ks == kbase { k_tot += 1 }

				q1 := qbase
				qk1.qk_fano_hurt_rect(&q1, q_harms[hi], px, py, ps, ps, &r1, &qother)
				m1: qk1.Q_Metrics
				e1, _ := qk1.qk_fano_heal(code, &q1, qk1.FANO_DEFAULT, &m1)
				if e1 == .WHOLE && q1 == qbase { a1_tot += 1 }

				q2 := qbase
				qk1.qk_fano_hurt_rect(&q2, q_harms[hi], px, py, ps, ps, &r2, &qother)
				m2: qk2.Qk2_Metrics
				e2, _ := qk2.qk2_fano_heal(code, sched, &q2, qk2.QK2_FANO_DEFAULT, &m2)
				if e2 == .WHOLE && q2 == qbase {
					a2_tot += 1
					a2_by[hi] += 1
				}
			}
		}
		comma := "," if pi < len(patch_sizes) - 1 else ""
		fmt.sbprintf(
			&b,
			"    {{\"side\": %d, \"trials\": 48, \"classic\": %d, \"a001\": %d, \"a002\": %d, \"a002_by_harm\": {{\"%s\": %d, \"%s\": %d, \"%s\": %d, \"%s\": %d, \"%s\": %d, \"%s\": %d}}}}%s\n",
			ps, k_tot, a1_tot, a2_tot,
			harm_names[0], a2_by[0], harm_names[1], a2_by[1], harm_names[2], a2_by[2],
			harm_names[3], a2_by[3], harm_names[4], a2_by[4], harm_names[5], a2_by[5],
			comma,
		)
	}
	fmt.sbprintln(&b, "  ],")

	// =========================================================================
	// A2-5: 4,200 Identical-Delta Pairs, Cryostasis Parity, Ablation & Cliffs
	// =========================================================================
	id_total, id_a2_healed, id_max_rounds := 0, 0, 0
	for fi in 0 ..< 200 {
		fam := (fi * 5 + 3) & (qk1.CELLS - 1)
		for m0 in 0 ..< qk1.MEMBERS {
			for m1 in m0 + 1 ..< qk1.MEMBERS {
				delta := u8((qk1.qk_rand(&rng) & 0xFE) | 1)
				id_total += 1
				q2 := qbase
				qk1.qk_fano_hurt_identical_delta(&q2, fam, m0, m1, delta)
				m2: qk2.Qk2_Metrics
				e2, r2 := qk2.qk2_fano_heal(code, sched, &q2, qk2.QK2_FANO_DEFAULT, &m2)
				if e2 == .WHOLE && q2 == qbase { id_a2_healed += 1 }
				if r2 > id_max_rounds { id_max_rounds = r2 }
			}
		}
	}

	// Cryostasis parity + Chromatic vs Linear round-count ablation on 18x18 SCRIBBLE & 18x18 COLOURS_ONLY
	cfg_cryo := qk2.QK2_FANO_DEFAULT
	cfg_eager := qk2.QK2_FANO_DEFAULT
	cfg_eager.cryo_skip = false
	cfg_linear := qk2.QK2_FANO_DEFAULT
	cfg_linear.chromatic_cascade = false

	sc1, se1, sl1 := qbase, qbase, qbase
	r_ab := u64(0x1818_1818)
	r_ab2, r_ab3 := r_ab, r_ab
	qk1.qk_fano_hurt_rect(&sc1, .SCRIBBLE, 4, 6, 18, 18, &r_ab)
	qk1.qk_fano_hurt_rect(&se1, .SCRIBBLE, 4, 6, 18, 18, &r_ab2)
	qk1.qk_fano_hurt_rect(&sl1, .SCRIBBLE, 4, 6, 18, 18, &r_ab3)
	mc1, me1, ml1: qk2.Qk2_Metrics
	t_c1 := time.now()
	ec1, rc1 := qk2.qk2_fano_heal(code, sched, &sc1, cfg_cryo, &mc1)
	us_c1 := time.duration_microseconds(time.since(t_c1))
	t_e1 := time.now()
	ee1, _ := qk2.qk2_fano_heal(code, sched, &se1, cfg_eager, &me1)
	us_e1 := time.duration_microseconds(time.since(t_e1))
	el1, rl1 := qk2.qk2_fano_heal(code, sched, &sl1, cfg_linear, &ml1)
	cryo_parity_ok := (ec1 == ee1) && (sc1 == se1) && (sc1 == qbase)

	// Identical-delta Cryo vs Eager timing
	sid_c, sid_e := qbase, qbase
	qk1.qk_fano_hurt_identical_delta(&sid_c, 42, 1, 5, 0xA7)
	qk1.qk_fano_hurt_identical_delta(&sid_e, 42, 1, 5, 0xA7)
	mid_c, mid_e: qk2.Qk2_Metrics
	t_idc := time.now()
	eid_c, _ := qk2.qk2_fano_heal(code, sched, &sid_c, cfg_cryo, &mid_c)
	us_idc := time.duration_microseconds(time.since(t_idc))
	t_ide := time.now()
	eid_e, _ := qk2.qk2_fano_heal(code, sched, &sid_e, cfg_eager, &mid_e)
	us_ide := time.duration_microseconds(time.since(t_ide))
	cryo_parity_ok = cryo_parity_ok && (eid_c == eid_e) && (sid_c == sid_e) && (sid_c == qbase)

	// 50x 10x10 SCRIBBLE economics vs classic vs a001
	t_kf10 := time.now()
	for rep in 0 ..< 50 {
		ks := kbase; rk := u64(0x1010 + u64(rep))
		kf.hurt(&ks, .SCRIBBLE, 4, 4, 10, 10, &rk)
		kf.heal(&ks)
	}
	us_kf10 := time.duration_microseconds(time.since(t_kf10))

	t_a1_10 := time.now()
	for rep in 0 ..< 50 {
		q1 := qbase; r1 := u64(0x1010 + u64(rep))
		qk1.qk_fano_hurt_rect(&q1, .SCRIBBLE, 4, 4, 10, 10, &r1)
		m1: qk1.Q_Metrics
		qk1.qk_fano_heal(code, &q1, qk1.FANO_DEFAULT, &m1)
	}
	us_a1_10 := time.duration_microseconds(time.since(t_a1_10))

	t_a2_10 := time.now()
	for rep in 0 ..< 50 {
		q2 := qbase; r2 := u64(0x1010 + u64(rep))
		qk1.qk_fano_hurt_rect(&q2, .SCRIBBLE, 4, 4, 10, 10, &r2)
		m2: qk2.Qk2_Metrics
		qk2.qk2_fano_heal(code, sched, &q2, cfg_cryo, &m2)
	}
	us_a2_10 := time.duration_microseconds(time.since(t_a2_10))

	// Honest d=5 codeword forgery & 25x25 hole cliff
	s_forge := qbase
	forged := qk1.gf16_encode_bytes(code, qpic[qk1.fano_cell_of(0, 0)][0] ~ 0xFF, qpic[qk1.fano_cell_of(0, 1)][1], qpic[qk1.fano_cell_of(0, 2)][2])
	for m in 0 ..< qk1.MEMBERS { s_forge[qk1.fano_cell_of(0, m)].v[m] = forged[m] }
	m_forge: qk2.Qk2_Metrics
	e_forge, _ := qk2.qk2_fano_heal(code, sched, &s_forge, cfg_cryo, &m_forge)

	s_25 := qbase; r25 := u64(0x5555)
	qk1.qk_fano_hurt_rect(&s_25, .HOLE, 0, 0, 25, 25, &r25)
	m_25: qk2.Qk2_Metrics
	e_25, _ := qk2.qk2_fano_heal(code, sched, &s_25, cfg_cryo, &m_25)

	// Sealed live qst chain check
	chain: qst.Qst_Chain
	s_ch := qbase
	qk1.qk_fano_hurt_identical_delta(&s_ch, 7, 0, 4, 0x3C)
	m_ch: qk2.Qk2_Metrics
	qk2.qk2_fano_heal(code, sched, &s_ch, cfg_cryo, &m_ch, &chain)

	fmt.sbprintln(&b, `  "a2_5_id_delta_cryo_and_cliffs": {`)
	fmt.sbprintf(&b, "    \"identical_delta_cases\": %d,\n", id_total)
	fmt.sbprintf(&b, "    \"identical_delta_a002_healed\": %d,\n", id_a2_healed)
	fmt.sbprintf(&b, "    \"identical_delta_a002_max_rounds\": %d,\n", id_max_rounds)
	fmt.sbprintf(&b, "    \"cryo_bit_exact_parity\": %v,\n", cryo_parity_ok)
	fmt.sbprintf(&b, "    \"scribble_18x18_chromatic_rounds\": %d,\n", rc1)
	fmt.sbprintf(&b, "    \"scribble_18x18_linear_rounds\": %d,\n", rl1)
	fmt.sbprintf(&b, "    \"scribble_18x18_linear_exact\": %v,\n", el1 == .WHOLE && sl1 == qbase)
	fmt.sbprintf(&b, "    \"scribble_18x18_cryo_us\": %d,\n", i64(us_c1))
	fmt.sbprintf(&b, "    \"scribble_18x18_eager_us\": %d,\n", i64(us_e1))
	fmt.sbprintf(&b, "    \"id_pair_cryo_us\": %d,\n", i64(us_idc))
	fmt.sbprintf(&b, "    \"id_pair_eager_us\": %d,\n", i64(us_ide))
	fmt.sbprintf(&b, "    \"id_pair_cryo_skips\": %d,\n", mid_c.base.cryo_skips)
	fmt.sbprintf(&b, "    \"bench_50x_10x10_classic_us\": %d,\n", i64(us_kf10))
	fmt.sbprintf(&b, "    \"bench_50x_10x10_a001_us\": %d,\n", i64(us_a1_10))
	fmt.sbprintf(&b, "    \"bench_50x_10x10_a002_us\": %d,\n", i64(us_a2_10))
	fmt.sbprintf(&b, "    \"d5_codeword_forgery_end\": \"%v\",\n", e_forge)
	fmt.sbprintf(&b, "    \"d5_codeword_forgery_matches_original\": %v,\n", s_forge == qbase)
	fmt.sbprintf(&b, "    \"hole_25x25_end\": \"%v\",\n", e_25)
	fmt.sbprintf(&b, "    \"qst_chain_epoch\": %d,\n", chain.epoch)
	fmt.sbprintf(&b, "    \"qst_chain_root_hex\": \"%016x\"\n", chain.root)
	fmt.sbprintln(&b, "  }")
	fmt.sbprintln(&b, "}")

	json_str := strings.to_string(b)
	if err := os.write_entire_file(out_path, transmute([]u8)json_str); err != nil {
		fmt.eprintln("FAILED to write results JSON:", out_path, err)
		os.exit(1)
	}
	fmt.println("QUANTSUGI-A002 COMPLETE ->", out_path)
	fmt.printf("A2-1 Chromatic BOWL: states=%d (clique>=%d, clashes=%d, walsh=%v) | raw 4x4/6x6/8x8=%v -> chromatic=%v\n",
		bowl_rep.total_states, bowl_rep.clique_lower, bowl_rep.clashes, bowl_rep.walsh_status, raw_matches, chr_matches)
	fmt.printf("A2-2 Fano Chromatic Schedule: coset_colors=%d -> total_classes=%d, intra_collisions=%d, walsh=%v\n",
		sched.coset_colors, sched.total_classes, sched.intra_collisions, sched.walsh_status)
	fmt.printf("A2-5 Identical-Delta=%d/%d | CryoParity=%v | 18x18 rounds chrom=%d vs lin=%d\n",
		id_a2_healed, id_total, cryo_parity_ok, rc1, rl1)
}
