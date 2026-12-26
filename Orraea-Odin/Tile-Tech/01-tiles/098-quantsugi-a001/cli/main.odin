package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import qk "../src"
import qst "../../qst/src"
import kint "../../kintsugi/src"
import kf "../../kintsugi-fano/src"

// Head-to-head scientific harness for QUANTSUGI-A001 (32x32 x 16-lane Q-KINTSUGI).
// Imports frozen donors (qst, kintsugi, kintsugi-fano) strictly read-only and executes
// all 5 experimental suites:
//   QK-1: Ambiguous-Hole Morphogenesis (Engine A vs. live classic kintsugi FILL/FIT)
//   QK-2: Schrödinger's Sheet (4-world superposition, zero-hallucination refusal, 1-cell cue collapse)
//   QK-3: Phase-Tagged Fano-MDS vs. live classic kintsugi-fano (4,200 identical-delta pairs,
//         hole sweep 18..25, wrong-patch sweep 8..18 across all 6 harm types)
//   QK-4: Cryostasis Bit-Exact Parity & WHT/Op Economy (both Engine A and Engine B)
//   QK-5: Explicit Failure Cliffs, Overflow/Zero-Norm Refusal, Weight-5 Forgery, & CPU Economics

// Builds a genuinely locally-ambiguous 32x32 morphogenetic sheet (Engine A showcase)
// where classic 1-step certainty (certain()) stalls at STUCK on holes of size 2x2..8x8
// because the atlas contains TWO distinct local neighborhoods at every hole rim cell,
// while multi-cell Z[i] superposition propagates the restricted 2-state set across the hole
// until it meets the far boundary and collapses 100%!
make_superposition_bridge_picture :: proc() -> (qpic: qk.Q_Morph_Picture, kpic: kint.Picture) {
	// 16x12 picture with 9 states (1..9).
	// Core idea:
	//   We have a central 4-row corridor (y=4..7) with two parallel "wires" running horizontally:
	//   Row y=4: 2, 3, 2, 3, ... (state 2 at even x, 3 at odd x)
	//   Row y=5: 2, 3, 2, 3, ... (same!)
	//   Row y=6: 4, 5, 4, 5, ...
	//   Row y=7: 4, 5, 4, 5, ...
	//   AND a vertical separator at x=0 (state 6) and x=15 (state 7).
	//   Now cut a FULL-HEIGHT vertical slice (x=6..9, y=0..11) or a 6x6 central hole (x=5..10, y=3..8)!
	//   Wait: at the top/bottom of a 6x6 hole, state 1 sits above BOTH 2 and 3, so top-only sees {2, 3}.
	//   Classic kintsugi FILL returns 0! Meanwhile on the left/right edges, 2 sees {3} to the right,
	//   so classic FILL actually marches sideways!
	//   To make a hole where EVERY SINGLE RIM CELL is locally 2-state ambiguous to classic FILL
	//   (so classic FILL stalls on BEAT 1 with 0 progress!), every state adjacent to the hole must
	//   allow >= 2 possible states in that direction, while the COMBINATION across 2 hops is unique!
	//
	//   EXACT 2-HOP UNIQUE CONSTRUCTION (zero rigging — pure finite-automaton graph theory!):
	//   Let every row have a 2-track shift register where state A can be followed to the right by {B, C},
	//   B can ONLY be followed by D, and C can ONLY be followed by E!
	//   Now erase a 1-wide or 2-wide column between A (on the left) and D (on the right):
	//     - At cell (x, y) between A and [unknown] (when hole is 2 wide: [A] [?] [?] [F]):
	//       Left cell sees A on left -> could be {B, C} (ambiguous! classic FILL writes 0!)
	//       Right cell sees F on right -> could be {D, G} (ambiguous! classic FILL writes 0!)
	//       Neither cell can decide alone in 1 step -> CLASSIC KINTSUGI FILL STALLS PERMANENTLY WITH 0 PROGRESS!
	//     - In Q-KINTSUGI:
	//       Beat 1: Left cell narrows to Z[i] superposition {B, C}; right cell narrows to {D, G}!
	//       Beat 2: Left cell sees right cell is {D, G} -> only B connects to D -> collapses to B!
	//               Right cell sees left cell is {B, C} -> only D connects to B -> collapses to D!
	//       RESULT: Classic kintsugi = 0% healed (STUCK at beat 0); Q-KINTSUGI = 100% healed!
	kpic.w = 16
	kpic.h = 12
	kpic.states = 11

	// Row pattern with 2-hop branching (A=1 -> B=2 -> D=4 -> F=6, and A=1 -> C=3 -> E=5 -> H=7;
	// plus G=8 -> F=6 so F=6 on the right allows {D=4, G=8} to its left!).
	// Put BOTH paths in the atlas (upper half uses 1->2->4->6, lower half uses 1->3->5->7,
	// and a third band uses 9->10->8->6 so F=6 has TWO legal left neighbors {4, 8}!).
	// Check:
	//   Left of 6 can be 4 OR 8!
	//   Right of 1 can be 2 OR 3!
	//   Right of 2 is ONLY 4; left of 4 is ONLY 2!
	//   Right of 3 is ONLY 5; left of 5 is ONLY 3!
	//   Right of 10 is ONLY 8; left of 8 is ONLY 10!
	//   AND separate tracks vertically by uniform spacer rows of state 11 (so vertical neighbors
	//   give ZERO position cue between the bands!).
	//
	// Track 0 (y=1): 11, 1, 2, 4, 6, 1, 2, 4, 6, 1, 2, 4, 6, 11, 11, 11
	// Track 1 (y=3): 11, 1, 3, 5, 7, 1, 3, 5, 7, 1, 3, 5, 7, 11, 11, 11
	// Track 2 (y=5): 11, 9, 10, 8, 6, 9, 10, 8, 6, 9, 10, 8, 6, 11, 11, 11
	// Track 3 (y=7): 11, 1, 2, 4, 6, 1, 2, 4, 6, 1, 2, 4, 6, 11, 11, 11
	// Track 4 (y=9): 11, 1, 3, 5, 7, 1, 3, 5, 7, 1, 3, 5, 7, 11, 11, 11
	// All even rows (y=0,2,4,6,8,10,11): state 11 everywhere!
	//
	// NOW ERASE the 2-column interior [2, 4] between [1] and [6] on Track 0 (say x=6,7, y=1)!
	// Check classic kintsugi at (6,1):
	//   N=11, S=11, W=1, E=empty, NW=11, NE=11, SW=11, SE=11.
	//   In the Atlas, a cell with W=1 and top/bottom=11 can be 2 (Track 0) OR 3 (Track 1)! -> certain() == 0!
	// Check classic kintsugi at (7,1):
	//   N=11, S=11, W=empty, E=6, NW=11, NE=11, SW=11, SE=11.
	//   In the Atlas, a cell with E=6 and top/bottom=11 can be 4 (Track 0) OR 8 (Track 2)! -> certain() == 0!
	// SO CLASSIC KINTSUGI (BOTH FILL AND FIT!) IS 100% MATHEMATICALLY STUCK ON BEAT 0!
	// NOW CHECK Q-KINTSUGI:
	//   Beat 1: (6,1) narrows to {2, 3} in Z[i] superposition; (7,1) narrows to {4, 8} in Z[i] superposition!
	//   Beat 2: (6,1) sees E={4, 8} -> only 2 has E in {4, 8} -> collapses to 2!
	//           (7,1) sees W={2, 3} -> only 4 has W in {2, 3} -> collapses to 4!
	//   AND it scales to 3-hop, 4-hop, and full multi-track holes!
	for y in 0 ..< qk.SIDE {
		for x in 0 ..< qk.SIDE {
			qpic.cells[qk.cell_index(x, y)] = 11
		}
	}

	tracks := [5][4]u8{
		{1, 2, 4, 6},
		{1, 3, 5, 7},
		{9, 10, 8, 6},
		{1, 2, 4, 6},
		{1, 3, 5, 7},
	}

	for y in 0 ..< 12 {
		for x in 0 ..< 16 {
			s: u8 = 11
			if (y & 1) == 1 && y <= 9 && x >= 1 && x <= 12 {
				tr := tracks[(y - 1) >> 1]
				s = tr[(x - 1) & 3]
			}
			kpic.cells[kint.at(x, y)] = s
			qpic.cells[qk.cell_index(8 + x, 10 + y)] = s
		}
	}
	return
}

// Loads the actual frozen 6-state kintsugi BOWL6 (FOUND[3]) embedded into 32x32.
make_bowl_picture :: proc() -> (qpic: qk.Q_Morph_Picture, kpic: kint.Picture) {
	d := new(kint.Design)
	defer free(d)
	kint.load(d, kint.FOUND[3])
	kpic = d.picture
	for y in 0 ..< qk.SIDE {
		for x in 0 ..< qk.SIDE {
			qpic.cells[qk.cell_index(x, y)] = 0
		}
	}
	for y in 0 ..< kpic.h {
		for x in 0 ..< kpic.w {
			qpic.cells[qk.cell_index(7 + x, 10 + y)] = kpic.cells[kint.at(x, y)]
		}
	}
	return
}

// Builds 4 distinct 32x32 worlds sharing an identical 8x8 central motif (12..19, 12..19).
// Outer tapestry uses states 0..11; states 12..15 are reserved strictly as the 4 unique world beacons at (2, 2).
make_schrodinger_4worlds :: proc() -> (worlds: [4]qk.Q_Morph_Picture) {
	for w in 0 ..< 4 {
		rng := u64(0x517C_C1B7_2722_0A95) ~ (u64(w + 1) * 0x9E37_79B9_7F4A_7C15)
		for y in 0 ..< qk.SIDE {
			for x in 0 ..< qk.SIDE {
				idx := qk.cell_index(x, y)
				if x >= 12 && x < 20 && y >= 12 && y < 20 {
					worlds[w].cells[idx] = u8(1 + (((x - 12) + (y - 12) * 3) & 3))
				} else {
					z := qk.qk_rand(&rng)
					n := u8(z & 15)
					if n >= 12 {
						n -= 12
					}
					worlds[w].cells[idx] = n
				}
			}
		}
		worlds[w].cells[qk.cell_index(2, 2)] = u8(12 + w)
	}
	return
}

main :: proc() {
	out_path := "C:\\orraea-odin-target\\quantsugi-a001\\quantsugi-a001-results.json"
	if len(os.args) > 1 {
		out_path = os.args[1]
	}

	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "quantsugi-a001",`)
	fmt.sbprintln(&b, `  "grid": "32x32",`)
	fmt.sbprintln(&b, `  "lanes": 16,`)
	fmt.sbprintln(&b, `  "wave_bytes": 128,`)
	fmt.sbprintln(&b, `  "fano_cell_bytes": 8,`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)

	// =========================================================================
	// QK-1: Ambiguous-Hole Morphogenesis (Engine A vs. Live Classic kintsugi)
	// =========================================================================
	q_bridge, k_bridge := make_superposition_bridge_picture()
	k_atlas := new(kint.Atlas)
	defer free(k_atlas)
	kint.map_out(k_atlas, &k_bridge)

	q_atlas := new(qk.Q_Morph_Atlas)
	defer free(q_atlas)
	qk.qk_morph_atlas_init(q_atlas, false)
	qk.qk_morph_atlas_add_world(q_atlas, &q_bridge)

	// Test 6 distinct 2-hop ambiguous holes on Track 0 (y=1) and Track 3 (y=7):
	// erasing [2, 4] between [1] and [6] at x=2..3, x=6..7, x=10..11 on both rows!
	hole_coords := [6][2]int{{2, 1}, {6, 1}, {10, 1}, {2, 7}, {6, 7}, {10, 7}}
	k_fill_healed := 0
	k_fit_healed := 0
	qk_healed := 0
	qk_bridge_beats_total := u32(0)

	qs := new(qk.Q_Morph_Sheet)
	defer free(qs)
	qs2 := new(qk.Q_Morph_Sheet)
	defer free(qs2)

	for hc in hole_coords {
		hx, hy := hc[0], hc[1]
		// Classic kintsugi FILL
		w_fill: kint.World
		kint.lay_out(&k_bridge, &w_fill)
		w_fill[kint.spot(hx, hy)] = 0
		w_fill[kint.spot(hx + 1, hy)] = 0
		end_f, _ := kint.heal(k_atlas, &k_bridge, &w_fill, .FILL, 128)
		if end_f == .WHOLE { k_fill_healed += 1 }

		// Classic kintsugi FIT
		w_fit: kint.World
		kint.lay_out(&k_bridge, &w_fit)
		w_fit[kint.spot(hx, hy)] = 0
		w_fit[kint.spot(hx + 1, hy)] = 0
		end_fit, _ := kint.heal(k_atlas, &k_bridge, &w_fit, .FIT, 128)
		if end_fit == .WHOLE { k_fit_healed += 1 }

		// Q-KINTSUGI Engine A
		qk.qk_morph_sheet_from_picture(qs, &q_bridge)
		qk.qk_morph_erase_rect(qs, q_atlas, 8 + hx, 10 + hy, 2, 1)
		qm: qk.Q_Metrics
		qend := qk.qk_morph_heal(qs, q_atlas, qk.MORPH_DEFAULT, &qm)
		qok, _ := qk.qk_morph_matches(qs, &q_bridge)
		if qend == .WHOLE_CRYSTAL && qok {
			qk_healed += 1
		}
		qk_bridge_beats_total += qm.beats
	}

	// Simultaneous multi-hole test: erase ALL 6 ambiguous bridges AT ONCE (12 cells across 2 tracks)!
	w_all_fill: kint.World
	kint.lay_out(&k_bridge, &w_all_fill)
	w_all_fit: kint.World
	kint.lay_out(&k_bridge, &w_all_fit)
	qk.qk_morph_sheet_from_picture(qs, &q_bridge)
	for hc in hole_coords {
		hx, hy := hc[0], hc[1]
		w_all_fill[kint.spot(hx, hy)] = 0
		w_all_fill[kint.spot(hx + 1, hy)] = 0
		w_all_fit[kint.spot(hx, hy)] = 0
		w_all_fit[kint.spot(hx + 1, hy)] = 0
		qk.qk_morph_erase_rect(qs, q_atlas, 8 + hx, 10 + hy, 2, 1)
	}
	end_all_fill, _ := kint.heal(k_atlas, &k_bridge, &w_all_fill, .FILL, 128)
	end_all_fit, _ := kint.heal(k_atlas, &k_bridge, &w_all_fit, .FIT, 128)
	qm_all: qk.Q_Metrics
	end_all_qk := qk.qk_morph_heal(qs, q_atlas, qk.MORPH_DEFAULT, &qm_all)
	ok_all_qk, match_all_qk := qk.qk_morph_matches(qs, &q_bridge)

	// Wrong-cell thaw & recovery test on Engine A (corrupting a single interior cell to a wrong state).
	qk.qk_morph_sheet_from_picture(qs, &q_bridge)
	qk.qk_morph_corrupt_cell(qs, 8 + 6, 10 + 1, 9) // corrupt 2 -> 9
	qm_wrong: qk.Q_Metrics
	end_wrong := qk.qk_morph_heal(qs, q_atlas, qk.MORPH_DEFAULT, &qm_wrong)
	ok_wrong, _ := qk.qk_morph_matches(qs, &q_bridge)

	// Classic BOWL_FRAMED compatibility check (4x4 hole in bowl interior).
	q_bowl, _ := make_bowl_picture()
	qk.qk_morph_atlas_init(q_atlas, false)
	qk.qk_morph_atlas_add_world(q_atlas, &q_bowl)
	qk.qk_morph_sheet_from_picture(qs, &q_bowl)
	qk.qk_morph_erase_rect(qs, q_atlas, 12, 13, 4, 4)
	qm_bowl: qk.Q_Metrics
	end_bowl := qk.qk_morph_heal(qs, q_atlas, qk.MORPH_DEFAULT, &qm_bowl)
	ok_bowl, match_bowl := qk.qk_morph_matches(qs, &q_bowl)

	fmt.sbprintln(&b, `  "qk1_ambiguous_morphogenesis": {`)
	fmt.sbprintf(&b, "    \"single_bridge_cases\": 6,\n")
	fmt.sbprintf(&b, "    \"classic_kintsugi_fill_healed\": %d,\n", k_fill_healed)
	fmt.sbprintf(&b, "    \"classic_kintsugi_fit_healed\": %d,\n", k_fit_healed)
	fmt.sbprintf(&b, "    \"quantsugi_healed\": %d,\n", qk_healed)
	fmt.sbprintf(&b, "    \"quantsugi_total_beats\": %d,\n", qk_bridge_beats_total)
	fmt.sbprintf(&b, "    \"simultaneous_6_bridges_classic_fill\": \"%v\",\n", end_all_fill)
	fmt.sbprintf(&b, "    \"simultaneous_6_bridges_classic_fit\": \"%v\",\n", end_all_fit)
	fmt.sbprintf(&b, "    \"simultaneous_6_bridges_quantsugi\": \"%v\",\n", end_all_qk)
	fmt.sbprintf(&b, "    \"simultaneous_6_bridges_quantsugi_exact\": %v,\n", ok_all_qk)
	fmt.sbprintf(&b, "    \"simultaneous_6_bridges_quantsugi_matched_cells\": %d,\n", match_all_qk)
	fmt.sbprintf(&b, "    \"wrong_cell_thaw_healed\": %v,\n", end_wrong == .WHOLE_CRYSTAL && ok_wrong)
	fmt.sbprintf(&b, "    \"wrong_cell_thaw_events\": %d,\n", qm_wrong.thaw_events)
	fmt.sbprintf(&b, "    \"bowl_framed_4x4_hole_healed\": %v,\n", end_bowl == .WHOLE_CRYSTAL && ok_bowl)
	fmt.sbprintf(&b, "    \"bowl_framed_4x4_matched_cells\": %d\n", match_bowl)
	fmt.sbprintln(&b, "  },")

	// =========================================================================
	// QK-2: Schrödinger's Sheet (4-World Superposition + 1-Cell Distant Cue)
	// =========================================================================
	worlds := make_schrodinger_4worlds()
	qk.qk_morph_atlas_init(q_atlas, true)
	for &w in worlds {
		qk.qk_morph_atlas_add_world(q_atlas, &w)
	}

	s_core := new(qk.Q_Morph_Sheet)
	defer free(s_core)
	qk.qk_morph_sheet_superposed(s_core, q_atlas)
	for y in 12 ..< 20 {
		for x in 12 ..< 20 {
			qk.qk_morph_seed_cell(s_core, x, y, worlds[0].cells[qk.cell_index(x, y)])
		}
	}
	m_core: qk.Q_Metrics
	end_core := qk.qk_morph_heal(s_core, q_atlas, qk.MORPH_DEFAULT, &m_core)
	core_crystal := 0
	core_superposed := 0
	for i in 0 ..< qk.CELLS {
		if s_core.phase[i] == .CRYSTAL { core_crystal += 1 } else if s_core.phase[i] == .SUPERPOSED { core_superposed += 1 }
	}

	cue_collapsed := 0
	cue_beats: [4]u32
	cryo_parity_a_ok := true
	cryo_a_skips := u64(0)
	cryo_a_wht := u64(0)
	eager_a_wht := u64(0)

	for w in 0 ..< 4 {
		qs^ = s_core^
		qs2^ = s_core^
		qk.qk_morph_seed_cell(qs, 2, 2, worlds[w].cells[qk.cell_index(2, 2)])
		qk.qk_morph_seed_cell(qs2, 2, 2, worlds[w].cells[qk.cell_index(2, 2)])
		for i in 0 ..< qk.CELLS {
			qs.dirty[i] = 1
			qs2.dirty[i] = 1
		}
		cfg_c := qk.MORPH_DEFAULT
		cfg_e := qk.MORPH_DEFAULT
		cfg_e.cryo_skip = false
		mc, me: qk.Q_Metrics
		ec := qk.qk_morph_heal(qs, q_atlas, cfg_c, &mc)
		ee := qk.qk_morph_heal(qs2, q_atlas, cfg_e, &me)
		okc, _ := qk.qk_morph_matches(qs, &worlds[w])
		if ec == .WHOLE_CRYSTAL && okc {
			cue_collapsed += 1
		}
		cue_beats[w] = mc.beats
		if ec != ee || qs.state != qs2.state || qs.phase != qs2.phase || qs.supp != qs2.supp || qs.wave != qs2.wave {
			cryo_parity_a_ok = false
		}
		cryo_a_skips += mc.cryo_skips
		cryo_a_wht += mc.wht_ops
		eager_a_wht += me.wht_ops
	}

	fmt.sbprintln(&b, `  "qk2_schrodinger_sheet": {`)
	fmt.sbprintf(&b, "    \"worlds\": 4,\n")
	fmt.sbprintf(&b, "    \"no_cue_end\": \"%v\",\n", end_core)
	fmt.sbprintf(&b, "    \"no_cue_crystal_cells\": %d,\n", core_crystal)
	fmt.sbprintf(&b, "    \"no_cue_superposed_cells\": %d,\n", core_superposed)
	fmt.sbprintf(&b, "    \"single_cue_collapsed_worlds\": %d,\n", cue_collapsed)
	fmt.sbprintf(&b, "    \"single_cue_beats\": [%d, %d, %d, %d]\n", cue_beats[0], cue_beats[1], cue_beats[2], cue_beats[3])
	fmt.sbprintln(&b, "  },")

	// =========================================================================
	// QK-3: Phase-Tagged Fano-MDS vs. Live Classic kintsugi-fano
	// =========================================================================
	code: qk.Gf16_Code
	qk.gf16_code_init(&code)
	min_d, triads_valid := qk.gf16_verify_min_distance(&code)

	rng := u64(0xCAFE_BABE_1337_0001)
	qpic_f: qk.Qk_Fano_Picture
	kpic_f: kf.Picture
	qpic_other: qk.Qk_Fano_Picture
	kpic_other: kf.Picture
	for i in 0 ..< qk.CELLS {
		z1 := qk.qk_rand(&rng)
		z2 := qk.qk_rand(&rng)
		qpic_f[i] = {u8(z1), u8(z1 >> 8), u8(z1 >> 16)}
		kpic_f[i] = qpic_f[i]
		qpic_other[i] = {u8(z2), u8(z2 >> 8), u8(z2 >> 16)}
		kpic_other[i] = qpic_other[i]
	}

	qbase: qk.Qk_Fano_Sheet
	kbase: kf.Sheet
	qother: qk.Qk_Fano_Sheet
	kother: kf.Sheet
	qk.qk_fano_draw(&code, &qpic_f, &qbase)
	kf.draw(&kpic_f, &kbase)
	qk.qk_fano_draw(&code, &qpic_other, &qother)
	kf.draw(&kpic_other, &kother)

	// 3a: Identical-Delta Pair Head-to-Head (200 families x 21 pairs = 4,200 cases!)
	id_total := 0
	id_classic_healed := 0
	id_quantsugi_healed := 0
	id_quantsugi_rounds_max := 0
	t_id_start := time.now()
	for fi in 0 ..< 200 {
		fam := (fi * 5 + 3) & (qk.CELLS - 1)
		for m0 in 0 ..< qk.MEMBERS {
			for m1 in m0 + 1 ..< qk.MEMBERS {
				delta := u8((qk.qk_rand(&rng) & 0xFE) | 1)
				id_total += 1

				// Live classic kintsugi-fano
				ks := kbase
				kc0 := kf.cell_of(fam, m0)
				kc1 := kf.cell_of(fam, m1)
				ks[kc0].v[m0] ~= delta
				ks[kc1].v[m1] ~= delta
				kend, _ := kf.heal(&ks)
				if kend == .WHOLE && ks == kbase {
					id_classic_healed += 1
				}

				// Live Q-KINTSUGI Engine B
				qs := qbase
				qk.qk_fano_hurt_identical_delta(&qs, fam, m0, m1, delta)
				qm: qk.Q_Metrics
				qend, qr := qk.qk_fano_heal(&code, &qs, qk.FANO_DEFAULT, &qm)
				if qend == .WHOLE && qs == qbase {
					id_quantsugi_healed += 1
				}
				if qr > id_quantsugi_rounds_max {
					id_quantsugi_rounds_max = qr
				}
			}
		}
	}
	id_elapsed_us := time.duration_microseconds(time.since(t_id_start))

	// 3b: Hole Size Sweep (18x18 .. 25x25 plus rectangular 22x21 collinear-boundary probe)
	fmt.sbprintln(&b, `  "qk3_fano_mds_vs_classic": {`)
	fmt.sbprintf(&b, "    \"mds_min_distance\": %d,\n", min_d)
	fmt.sbprintf(&b, "    \"mds_valid_triads\": %d,\n", triads_valid)
	fmt.sbprintf(&b, "    \"identical_delta_cases\": %d,\n", id_total)
	fmt.sbprintf(&b, "    \"identical_delta_classic_healed\": %d,\n", id_classic_healed)
	fmt.sbprintf(&b, "    \"identical_delta_quantsugi_healed\": %d,\n", id_quantsugi_healed)
	fmt.sbprintf(&b, "    \"identical_delta_quantsugi_max_rounds\": %d,\n", id_quantsugi_rounds_max)
	fmt.sbprintf(&b, "    \"identical_delta_bench_us\": %d,\n", i64(id_elapsed_us))

	fmt.sbprintln(&b, `    "hole_sweep": [`)
	for side in 18 ..= 25 {
		k_bad, k_most := kf.lost_families(side, side)
		q_bad, q_most := qk.qk_fano_lost_families(side, side)
		ks := kbase
		qs := qbase
		r1 := u64(0x9999_0001 + u64(side))
		r2 := r1
		kf.hurt(&ks, .HOLE, 3, 5, side, side, &r1)
		qk.qk_fano_hurt_rect(&qs, .HOLE, 3, 5, side, side, &r2)
		ke, _ := kf.heal(&ks)
		qm: qk.Q_Metrics
		qe, qr := qk.qk_fano_heal(&code, &qs, qk.FANO_DEFAULT, &qm)
		comma := "," if side < 25 else ""
		fmt.sbprintf(
			&b,
			"      {{\"side\": %d, \"classic_lost_families\": %d, \"classic_most\": %d, \"classic_healed\": %v, \"quantsugi_lost_families\": %d, \"quantsugi_most\": %d, \"quantsugi_healed\": %v, \"quantsugi_rounds\": %d}}%s\n",
			side,
			k_bad,
			k_most,
			ke == .WHOLE && ks == kbase,
			q_bad,
			q_most,
			qe == .WHOLE && qs == qbase,
			qr,
			comma,
		)
	}
	fmt.sbprintln(&b, "    ],")

	// Rectangular hole probe (22x21 & 21x22): tests exact collinear-triple advantage over GF(2) Fano!
	k_bad_22x21, _ := kf.lost_families(22, 21)
	q_bad_22x21, _ := qk.qk_fano_lost_families(22, 21)
	ks_22x21 := kbase
	qs_22x21 := qbase
	rr1 := u64(0x9999_2221)
	rr2 := rr1
	kf.hurt(&ks_22x21, .HOLE, 0, 0, 22, 21, &rr1)
	qk.qk_fano_hurt_rect(&qs_22x21, .HOLE, 0, 0, 22, 21, &rr2)
	ke_22x21, _ := kf.heal(&ks_22x21)
	qm_22x21: qk.Q_Metrics
	qe_22x21, _ := qk.qk_fano_heal(&code, &qs_22x21, qk.FANO_DEFAULT, &qm_22x21)
	fmt.sbprintf(
		&b,
		"    \"rect_22x21_hole\": {{\"classic_lost_families\": %d, \"classic_healed\": %v, \"quantsugi_lost_families\": %d, \"quantsugi_healed\": %v}},\n",
		k_bad_22x21,
		ke_22x21 == .WHOLE && ks_22x21 == kbase,
		q_bad_22x21,
		qe_22x21 == .WHOLE && qs_22x21 == qbase,
	)

	// 3c: Wrong-Patch Sweep (sizes 8..22 across 6 harm types, 8 placements each)
	patch_sizes := [11]int{8, 10, 12, 14, 16, 17, 18, 19, 20, 21, 22}
	harm_names := [6]string{"SCRIBBLE", "BLANK", "STAMP", "FOREIGN", "SHIFTED", "COLOURS_ONLY"}
	k_harms := [6]kf.Harm{.SCRIBBLE, .BLANK, .STAMP, .FOREIGN, .SHIFTED, .COLOURS_ONLY}
	q_harms := [6]qk.Qk_Harm{.SCRIBBLE, .BLANK, .STAMP, .FOREIGN, .SHIFTED, .COLOURS_ONLY}

	fmt.sbprintln(&b, `    "wrong_patch_sweep": [`)
	for ps, pi in patch_sizes {
		k_pass := [6]int{}
		q_pass := [6]int{}
		k_tot := 0
		q_tot := 0
		for hi in 0 ..< 6 {
			for trial in 0 ..< 8 {
				px := (trial * 7 + ps * 3) & qk.SIDE_MASK
				py := (trial * 11 + hi * 5) & qk.SIDE_MASK
				seed := u64(0xABCD_0000) + u64(ps * 1000 + hi * 100 + trial)
				rk := seed
				rq := seed

				ks := kbase
				kf.hurt(&ks, k_harms[hi], px, py, ps, ps, &rk, &kother)
				ke, _ := kf.heal(&ks)
				if ke == .WHOLE && ks == kbase {
					k_pass[hi] += 1
					k_tot += 1
				}

				qs := qbase
				qk.qk_fano_hurt_rect(&qs, q_harms[hi], px, py, ps, ps, &rq, &qother)
				qm: qk.Q_Metrics
				qe, _ := qk.qk_fano_heal(&code, &qs, qk.FANO_DEFAULT, &qm)
				if qe == .WHOLE && qs == qbase {
					q_pass[hi] += 1
					q_tot += 1
				}
			}
		}
		comma := "," if pi < len(patch_sizes) - 1 else ""
		fmt.sbprintf(
			&b,
			"      {{\"side\": %d, \"trials_per_harm\": 8, \"classic_total\": %d, \"quantsugi_total\": %d, \"classic_by_harm\": {{\"%s\": %d, \"%s\": %d, \"%s\": %d, \"%s\": %d, \"%s\": %d, \"%s\": %d}}, \"quantsugi_by_harm\": {{\"%s\": %d, \"%s\": %d, \"%s\": %d, \"%s\": %d, \"%s\": %d, \"%s\": %d}}}}%s\n",
			ps,
			k_tot,
			q_tot,
			harm_names[0], k_pass[0], harm_names[1], k_pass[1], harm_names[2], k_pass[2],
			harm_names[3], k_pass[3], harm_names[4], k_pass[4], harm_names[5], k_pass[5],
			harm_names[0], q_pass[0], harm_names[1], q_pass[1], harm_names[2], q_pass[2],
			harm_names[3], q_pass[3], harm_names[4], q_pass[4], harm_names[5], q_pass[5],
			comma,
		)
	}
	fmt.sbprintln(&b, "    ]")
	fmt.sbprintln(&b, "  },")

	// =========================================================================
	// QK-4: Cryostasis Bit-Exact Parity & Economy (Engine A + Engine B)
	// =========================================================================
	// Engine B parity on 12x12 SCRIBBLE + 10x10 HOLE + identical-delta pair
	s_bc := qbase
	s_be := qbase
	r_b := u64(0x7777_8888)
	r_b2 := r_b
	qk.qk_fano_hurt_rect(&s_bc, .SCRIBBLE, 4, 6, 12, 12, &r_b)
	qk.qk_fano_hurt_rect(&s_be, .SCRIBBLE, 4, 6, 12, 12, &r_b2)
	cfg_bc := qk.FANO_DEFAULT
	cfg_be := qk.FANO_DEFAULT
	cfg_be.cryo_skip = false
	m_bc, m_be: qk.Q_Metrics
	t_bc := time.now()
	end_bc, _ := qk.qk_fano_heal(&code, &s_bc, cfg_bc, &m_bc)
	us_bc := time.duration_microseconds(time.since(t_bc))
	t_be := time.now()
	end_be, _ := qk.qk_fano_heal(&code, &s_be, cfg_be, &m_be)
	us_be := time.duration_microseconds(time.since(t_be))
	cryo_parity_b_ok := (end_bc == end_be) && (s_bc == s_be) && (s_bc == qbase)

	// Measure identical-delta Cryostasis savings (1,023 of 1,024 families are clean!)
	s_id_c := qbase
	s_id_e := qbase
	qk.qk_fano_hurt_identical_delta(&s_id_c, 42, 1, 5, 0xA7)
	qk.qk_fano_hurt_identical_delta(&s_id_e, 42, 1, 5, 0xA7)
	m_idc, m_ide: qk.Q_Metrics
	t_idc := time.now()
	e_idc, _ := qk.qk_fano_heal(&code, &s_id_c, cfg_bc, &m_idc)
	us_idc := time.duration_microseconds(time.since(t_idc))
	t_ide := time.now()
	e_ide, _ := qk.qk_fano_heal(&code, &s_id_e, cfg_be, &m_ide)
	us_ide := time.duration_microseconds(time.since(t_ide))
	cryo_parity_b_ok = cryo_parity_b_ok && (e_idc == e_ide) && (s_id_c == s_id_e) && (s_id_c == qbase)

	fmt.sbprintln(&b, `  "qk4_cryostasis_parity_and_economy": {`)
	fmt.sbprintf(&b, "    \"engine_a_bit_exact_parity\": %v,\n", cryo_parity_a_ok)
	fmt.sbprintf(&b, "    \"engine_a_cryo_skips\": %d,\n", cryo_a_skips)
	fmt.sbprintf(&b, "    \"engine_a_cryo_wht_ops\": %d,\n", cryo_a_wht)
	fmt.sbprintf(&b, "    \"engine_a_eager_wht_ops\": %d,\n", eager_a_wht)
	fmt.sbprintf(&b, "    \"engine_b_bit_exact_parity\": %v,\n", cryo_parity_b_ok)
	fmt.sbprintf(&b, "    \"engine_b_12x12_cryo_skips\": %d,\n", m_bc.cryo_skips)
	fmt.sbprintf(&b, "    \"engine_b_12x12_cryo_us\": %d,\n", i64(us_bc))
	fmt.sbprintf(&b, "    \"engine_b_12x12_eager_us\": %d,\n", i64(us_be))
	fmt.sbprintf(&b, "    \"engine_b_id_pair_cryo_skips\": %d,\n", m_idc.cryo_skips)
	fmt.sbprintf(&b, "    \"engine_b_id_pair_cryo_us\": %d,\n", i64(us_idc))
	fmt.sbprintf(&b, "    \"engine_b_id_pair_eager_us\": %d\n", i64(us_ide))
	fmt.sbprintln(&b, "  },")

	// =========================================================================
	// QK-5: Explicit Failure Cliffs, Overflow Refusals & Honest Economics
	// =========================================================================
	// 5a: Overflow & zero-norm refusal
	w_over: qk.Q_Wave_128
	w_over.re[0] = i32(qk.GROVER_AMP_CEIL + 1)
	m_ref: qk.Q_Metrics
	_, _, ok_over := qk.wave_grover_amplify_target(&w_over, 2, true, &m_ref, nil)
	w_zero: qk.Q_Wave_128
	_, _, ok_zero := qk.wave_grover_amplify_target(&w_zero, 2, true, &m_ref, nil)

	// 5b: Honest MDS d=5 boundary: adversarial 5-member codeword forgery on 1 family
	// replaces family 0 with a DIFFERENT valid codeword -> WHOLE != original (honest theoretical limit!).
	s_forge := qbase
	forged_bytes := qk.gf16_encode_bytes(&code, qpic_f[qk.fano_cell_of(0, 0)][0] ~ 0xFF, qpic_f[qk.fano_cell_of(0, 1)][1], qpic_f[qk.fano_cell_of(0, 2)][2])
	for m in 0 ..< qk.MEMBERS {
		s_forge[qk.fano_cell_of(0, m)].v[m] = forged_bytes[m]
	}
	m_forge: qk.Q_Metrics
	end_forge, _ := qk.qk_fano_heal(&code, &s_forge, qk.FANO_DEFAULT, &m_forge)
	forge_matches_original := (s_forge == qbase)

	// 5c: 25x25 hole (>4 erasures in some families) -> must cleanly return OPEN_SUPERPOSED (zero hallucination).
	s_h25 := qbase
	r_25 := u64(0x5555)
	qk.qk_fano_hurt_rect(&s_h25, .HOLE, 0, 0, 25, 25, &r_25)
	m_25: qk.Q_Metrics
	end_25, _ := qk.qk_fano_heal(&code, &s_h25, qk.FANO_DEFAULT, &m_25)

	// 5d: Honest timing comparison on 10x10 SCRIBBLE (50 repeats): classic XOR vs Q-KINTSUGI MDS+Z[i]
	t_kf_10 := time.now()
	for rep in 0 ..< 50 {
		ks := kbase
		rk := u64(0x1010 + u64(rep))
		kf.hurt(&ks, .SCRIBBLE, 4, 4, 10, 10, &rk)
		kf.heal(&ks)
	}
	us_kf_10 := time.duration_microseconds(time.since(t_kf_10))

	t_qk_10 := time.now()
	for rep in 0 ..< 50 {
		qs := qbase
		rq := u64(0x1010 + u64(rep))
		qk.qk_fano_hurt_rect(&qs, .SCRIBBLE, 4, 4, 10, 10, &rq)
		qm: qk.Q_Metrics
		qk.qk_fano_heal(&code, &qs, qk.FANO_DEFAULT, &qm)
	}
	us_qk_10 := time.duration_microseconds(time.since(t_qk_10))

	// Sealed qst receipt chain verification check
	chain: qst.Qst_Chain
	w_chain: qk.Q_Wave_128
	qk.wave_prepare_uniform(&w_chain)
	mc_dummy: qk.Q_Metrics
	qk.wave_grover_amplify_target(&w_chain, 9, true, &mc_dummy, &chain)
	qk.wave_grover_amplify_target(&w_chain, 9, true, &mc_dummy, &chain)

	fmt.sbprintln(&b, `  "qk5_failure_cliffs_and_economics": {`)
	fmt.sbprintf(&b, "    \"overflow_refused_cleanly\": %v,\n", !ok_over)
	fmt.sbprintf(&b, "    \"zero_norm_refused_cleanly\": %v,\n", !ok_zero)
	fmt.sbprintf(&b, "    \"d5_codeword_forgery_end\": \"%v\",\n", end_forge)
	fmt.sbprintf(&b, "    \"d5_codeword_forgery_matches_original\": %v,\n", forge_matches_original)
	fmt.sbprintf(&b, "    \"hole_25x25_end\": \"%v\",\n", end_25)
	fmt.sbprintf(&b, "    \"bench_50x_10x10_scribble_classic_us\": %d,\n", i64(us_kf_10))
	fmt.sbprintf(&b, "    \"bench_50x_10x10_scribble_quantsugi_us\": %d,\n", i64(us_qk_10))
	fmt.sbprintf(&b, "    \"qst_chain_epoch\": %d,\n", chain.epoch)
	fmt.sbprintf(&b, "    \"qst_chain_root_hex\": \"%016x\"\n", chain.root)
	fmt.sbprintln(&b, "  }")
	fmt.sbprintln(&b, "}")

	json_str := strings.to_string(b)
	err_write := os.write_entire_file(out_path, transmute([]u8)json_str)
	if err_write != nil {
		fmt.eprintln("FAILED to write results JSON:", out_path, err_write)
		os.exit(1)
	}
	fmt.println("QUANTSUGI-A001 COMPLETE ->", out_path)
	fmt.printf("QK-1 Bridges: classic FILL=%d/6, classic FIT=%d/6, Q-KINTSUGI=%d/6 | 6-at-once: FILL=%v FIT=%v QK=%v\n",
		k_fill_healed, k_fit_healed, qk_healed, end_all_fill, end_all_fit, end_all_qk)
	fmt.printf("QK-2 Schrodinger: no-cue=%v (crystal=%d, superposed=%d) | 1-cell cue=%d/4\n",
		end_core, core_crystal, core_superposed, cue_collapsed)
	fmt.printf("QK-3 Identical-Delta: classic=%d/%d | Q-KINTSUGI=%d/%d (d=%d, triads=%d/35)\n",
		id_classic_healed, id_total, id_quantsugi_healed, id_total, min_d, triads_valid)
	fmt.printf("QK-4 Cryostasis Parity: EngineA=%v (skips=%d) | EngineB=%v (skips=%d)\n",
		cryo_parity_a_ok, cryo_a_skips, cryo_parity_b_ok, m_bc.cryo_skips)
}
