package quantsugi_a002

import "core:testing"
import qk1 "../../quantsugi-a001/src"
import kint "../../kintsugi/src"

@(test)
test_walshveil_chromatic_motif_compiler_and_hole_heal :: proc(t: ^testing.T) {
	// Raw 3-colour BOWL_FRAMED (18x12 = 216 cells <= wv.MAX_BLOCKS 256) and CUP_FRAMED (8x7 = 56 cells).
	// Raw uncompiled BOWL_FRAMED stalled on a 4x4 hole in a001; walshveil CHROMATIC compiles it
	// directly into <=15 states fitting Q-KINTSUGI's 16 Z[i] lanes with 0 clashes!
	cup_pic := new(qk1.Q_Morph_Picture)
	defer free(cup_pic)
	cup_rep: Chromatic_Compile_Report
	ok_cup := qk2_compile_motif_chromatic(kint.CUP_FRAMED, 12, 12, 1, cup_pic, &cup_rep)
	testing.expect(t, ok_cup, "CUP_FRAMED must compile into <=15 Z[i] states")
	testing.expect_value(t, cup_rep.clashes, 0)
	testing.expect(t, cup_rep.walsh_status == .CERTIFIED_EXACT)
	testing.expect(t, cup_rep.total_states <= 15)

	bowl_pic := new(qk1.Q_Morph_Picture)
	defer free(bowl_pic)
	bowl_rep: Chromatic_Compile_Report
	ok_bowl := qk2_compile_motif_chromatic(kint.BOWL_FRAMED, 7, 10, 1, bowl_pic, &bowl_rep)
	testing.expect(t, ok_bowl, "BOWL_FRAMED must compile into <=15 Z[i] states")
	testing.expect_value(t, bowl_rep.clashes, 0)
	testing.expect(t, bowl_rep.walsh_status == .CERTIFIED_EXACT)
	testing.expect(t, bowl_rep.total_states <= 15)

	// Verify 4x4 hole in chromatic-compiled BOWL_FRAMED heals 1024/1024 exact via live qk1 Engine A!
	atlas := new(qk1.Q_Morph_Atlas)
	defer free(atlas)
	sheet := new(qk1.Q_Morph_Sheet)
	defer free(sheet)
	qk1.qk_morph_atlas_init(atlas, false)
	qk1.qk_morph_atlas_add_world(atlas, bowl_pic)
	qk1.qk_morph_sheet_from_picture(sheet, bowl_pic)
	qk1.qk_morph_erase_rect(sheet, atlas, 12, 13, 4, 4)
	m: qk1.Q_Metrics
	end := qk1.qk_morph_heal(sheet, atlas, qk1.MORPH_DEFAULT, &m)
	exact, matched := qk1.qk_morph_matches(sheet, bowl_pic)
	testing.expect_value(t, end, qk1.Q_Morph_End.WHOLE_CRYSTAL)
	testing.expect(t, exact, "chromatic-compiled BOWL_FRAMED 4x4 hole must heal 1024/1024")
	testing.expect_value(t, matched, qk1.CELLS)
}

@(test)
test_walshveil_fano_chromatic_schedule_zero_collisions :: proc(t: ^testing.T) {
	sched := new(Fano_Chromatic_Schedule)
	defer free(sched)
	ok := qk2_build_fano_chromatic_schedule(sched)
	testing.expect(t, ok, "walshveil chromatic Fano schedule must succeed")
	testing.expect_value(t, sched.coset_clashes, 0)
	testing.expect_value(t, sched.intra_collisions, 0)
	testing.expect(t, sched.walsh_status == .CERTIFIED_EXACT)
	testing.expect(t, sched.total_classes > 0)
	testing.expect_value(t, int(sched.class_start[sched.total_classes]), qk1.CELLS)
}

@(test)
test_member_level_doubt_full_canvas_colours_only_and_cryo_parity :: proc(t: ^testing.T) {
	code := new(qk1.Gf16_Code)
	defer free(code)
	qk1.gf16_code_init(code)

	sched := new(Fano_Chromatic_Schedule)
	defer free(sched)
	testing.expect(t, qk2_build_fano_chromatic_schedule(sched))

	rng := u64(0xA002_CAFE_BEEF_1234)
	pic: qk1.Qk_Fano_Picture
	for i in 0 ..< qk1.CELLS {
		z := qk1.qk_rand(&rng)
		pic[i] = {u8(z), u8(z >> 8), u8(z >> 16)}
	}
	base: qk1.Qk_Fano_Sheet
	qk1.qk_fano_draw(code, &pic, &base)

	// 1. 20x20 COLOURS_ONLY overwrite (where a001 got 1/8 and classic got 7/8)!
	//    Must heal 100% byte-identically via member-level surgical doubt (0 whole-cell erases!).
	s_cryo := base
	s_eager := base
	r1 := u64(0x5555_AAAA)
	r2 := r1
	qk1.qk_fano_hurt_rect(&s_cryo, .COLOURS_ONLY, 4, 6, 20, 20, &r1)
	qk1.qk_fano_hurt_rect(&s_eager, .COLOURS_ONLY, 4, 6, 20, 20, &r2)

	cfg_c := QK2_FANO_DEFAULT
	cfg_e := QK2_FANO_DEFAULT
	cfg_e.cryo_skip = false
	mc, me: Qk2_Metrics
	ec, _ := qk2_fano_heal(code, sched, &s_cryo, cfg_c, &mc)
	ee, _ := qk2_fano_heal(code, sched, &s_eager, cfg_e, &me)
	testing.expect_value(t, ec, qk1.Q_Fano_End.WHOLE)
	testing.expect_value(t, ee, qk1.Q_Fano_End.WHOLE)
	testing.expect(t, s_cryo == base, "20x20 COLOURS_ONLY must heal byte-identically")
	testing.expect(t, s_cryo == s_eager, "a002 cryo parity on 20x20 COLOURS_ONLY")
	testing.expect(t, mc.member_erases >= 1000, "member-level surgical doubt must target colour slots")
	testing.expect_value(t, mc.whole_cell_erases, u32(0))

	// 2. Identical-delta pair + Cryostasis parity (all 21 pairs on 5 families = 105 cases)
	for fi in 0 ..< 5 {
		fam := (fi * 173) & (qk1.CELLS - 1)
		for m0 in 0 ..< qk1.MEMBERS {
			for m1 in m0 + 1 ..< qk1.MEMBERS {
				d := u8((qk1.qk_rand(&rng) & 0xFE) | 1)
				a := base
				b := base
				qk1.qk_fano_hurt_identical_delta(&a, fam, m0, m1, d)
				qk1.qk_fano_hurt_identical_delta(&b, fam, m0, m1, d)
				ma, mb: Qk2_Metrics
				ea, _ := qk2_fano_heal(code, sched, &a, cfg_c, &ma)
				eb, _ := qk2_fano_heal(code, sched, &b, cfg_e, &mb)
				testing.expect_value(t, ea, qk1.Q_Fano_End.WHOLE)
				testing.expect_value(t, eb, qk1.Q_Fano_End.WHOLE)
				testing.expect(t, a == base)
				testing.expect(t, a == b)
				testing.expect(t, ma.base.cryo_skips > 0)
			}
		}
	}

	// 3. 20x20 SCRIBBLE full-cell patch heals cleanly byte-for-byte
	s20 := base
	r20 := u64(0x2020_2020)
	qk1.qk_fano_hurt_rect(&s20, .SCRIBBLE, 3, 5, 20, 20, &r20)
	m20: Qk2_Metrics
	e20, _ := qk2_fano_heal(code, sched, &s20, cfg_c, &m20)
	testing.expect_value(t, e20, qk1.Q_Fano_End.WHOLE)
	testing.expect(t, s20 == base, "20x20 SCRIBBLE must heal byte-identically")
}
