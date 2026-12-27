package main

import cb "../../cbwa-v2/src"
import bx "../../harmonia-a002/boxes"
import toys "../../harmonia/boxes"
import ha "../../harmonia/src"
import hc "../src"
import hf "../../harmonia-friends-a001/src"
import hi "../../harmonia-invents-a001/src"
import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"

HANDS :: 8
SEED :: u32(81_000_000)
LIVES :: 2
OLD :: len(toys.House)
TILES :: OLD + len(bx.Tile)
LISTEN :: hc.LISTEN
NOTEBOOK :: #load("../../harmonia-invents-a001/receipts/notebook.txt", string)
STEM_GENOME :: #load("../../blastema-a002/genomes/stem.txt", string)

House :: struct {old: toys.Home, new: bx.Home}
Room :: struct {
	bed:     hi.Bed,
	table:   hf.Table,
	split_b: hi.Bed,
	split_t: hf.Table,
	re_b:    hi.Bed,
	re_t:    hf.Table,
	cs:      hc.Council_State,
	way:     Way,
	home:    House,
	spare:   House,
}

SHELF: [ha.WIRES + 1]^hi.Shelf
shelf_lock: sync.Mutex
shelf_for :: proc(wires: int) -> ^hi.Shelf {
	sync.guard(&shelf_lock)
	if SHELF[wires] == nil { SHELF[wires] = hi.make_shelf(wires) }
	return SHELF[wires]
}

move_in :: proc(h: ^House, tile: int) -> ha.Neighbour {
	return toys.move_in(&h.old, toys.House(tile)) if tile < OLD else bx.move_in(&h.new, bx.Tile(tile - OLD))
}
move_out :: proc(h: ^House, tile: int) { if tile < OLD { toys.move_out(&h.old) } }
tile_name :: proc(tile: int) -> string { return fmt.tprint(toys.House(tile)) if tile < OLD else fmt.tprint(bx.Tile(tile - OLD)) }

read_notebook :: proc() -> (a: hi.Album) {
	text := NOTEBOOK
	for line in strings.split_lines_iterator(&text) {
		word := strings.fields(line, context.temp_allocator)
		if len(word) == 0 { break }
		ok: bool
		a.recipe[a.n], ok = hi.read(word[0])
		assert(ok, "notebook unreadable")
		a.n += 1
	}
	return
}

count_right :: proc "contextless" (x: []u64, truth: []u16, shape: ha.Shape, n: ^ha.Neighbour) -> (right: int) {
	b := ha.body_start()
	n.wake(n.inside)
	for v, t in x { word, _ := ha.together(shape, &b, n, v); right += int(word == truth[t]) }
	return
}

// Count right on the last 512 ticks only (used for fair non-stationary SWITCHING comparison
// so ALL arms are scored on the exact same held-out tail after Blastema observes ticks 0..511).
count_right_slice :: proc "contextless" (x: []u64, truth: []u16, from: int, shape: ha.Shape, n: ^ha.Neighbour) -> (right: int) {
	b := ha.body_start()
	n.wake(n.inside)
	for v, t in x {
		word, _ := ha.together(shape, &b, n, v)
		if t >= from { right += int(word == truth[t]) }
	}
	return
}

// Interleaved period-2 judging: even ticks wear even_idea, odd ticks wear odd_idea.
count_right_split :: proc "contextless" (
	x: []u64,
	truth: []u16,
	from_tick: int,
	tail_from: int,
	even_f, odd_f: ^hf.Idea,
	even_ok, odd_ok: bool,
	organs: ha.Shape,
	n: ^ha.Neighbour,
	buf_e, buf_o: ^[LISTEN]u64,
) -> (right: int) {
	// Dress even and odd streams independently so stateful recipes stay aligned to their own phase
	be := len(x)
	buf_e^ = {}; buf_o^ = {}
	for t in 0 ..< be { buf_e[t] = x[t]; buf_o[t] = x[t] }
	if even_ok { hf.dress(even_f, buf_e[:be], from_tick, n.wires) }
	if odd_ok  { hf.dress(odd_f,  buf_o[:be], from_tick, n.wires) }
	b_e := ha.body_start()
	b_o := ha.body_start()
	n.wake(n.inside)
	se := even_f.shape if even_ok else organs
	so := odd_f.shape if odd_ok else organs
	for t in 0 ..< be {
		if (t & 1) == 0 {
			w, _ := ha.together(se, &b_e, n, buf_e[t])
			if t >= tail_from { right += int(w == truth[t]) }
		} else {
			w, _ := ha.together(so, &b_o, n, buf_o[t])
			if t >= tail_from { right += int(w == truth[t]) }
		}
	}
	return
}

// Score a single candidate stream dressed with a Phantomwing RM(2) repair.
count_right_pw :: proc "contextless" (
	x: []u64,
	truth: []u16,
	tail_from: int,
	lq: ^hc.PW_Local_Quad,
	rep: ^hc.PW_Repair,
	qk: hc.PW_Quad_Kernel,
	mode: int, // 0=lq, 1=rep, 2=quad_kernel
	shape: ha.Shape,
	n: ^ha.Neighbour,
	buf: ^[LISTEN]u64,
) -> (right: int) {
	for v, t in x {
		switch mode {
		case 0: buf[t] = hc.pw_apply_local_quad(v, lq)
		case 1: buf[t] = hc.pw_eval_rm2(v, rep)
		case:   buf[t] = hc.pw_apply_quad_kernel(v, qk, n.wires)
		}
	}
	return count_right_slice(buf[:len(x)], truth, tail_from, shape, n)
}

still_words :: proc "contextless" (w: World, n: ^ha.Neighbour, seed: u32) -> (count: int) {
	v: Way
	way_start(&v, w, n, seed)
	for _ in 0 ..< 256 {
		word := u16(ha.below(&v.sky.dice, n.words))
		x := n.say(n.inside, word)
		for h in w.harm { x = hurt(h, &v, n, x, word) }
		v.t += 1
		for o in 0 ..< n.words { if n.say(n.inside, u16(o)) == x { count += 1; break } }
	}
	return
}

// Fair validation of a Phantomwing repair using ONLY spare's self-consistency on fresh stretch[1]
// (NO ground truth truth[1] accessed!).
pw_unsupervised_margin :: proc "contextless" (
	fresh: ^[LISTEN]u64,
	base_dressed: ^[LISTEN]u64,
	lq: ^hc.PW_Local_Quad,
	rep: ^hc.PW_Repair,
	qk: hc.PW_Quad_Kernel,
	mode: int, // 0=lq, 1=rep, 2=quad_kernel
	spare: ^ha.Neighbour,
) -> (base_err, rep_err: int) {
	voice_buf: [256]u64
	for w in 0 ..< spare.words { voice_buf[w] = spare.say(spare.inside, u16(w)) }
	voices := voice_buf[:spare.words]
	for t := 0; t < LISTEN; t += 4 {
		xb := base_dressed[t]
		y: u64
		switch mode {
		case 0: y = hc.pw_apply_local_quad(fresh[t], lq)
		case 1: y = hc.pw_eval_rm2(fresh[t], rep)
		case:   y = hc.pw_apply_quad_kernel(fresh[t], qk, spare.wires)
		}
		db, dy := u64(65), u64(65)
		for v in voices {
			if d := bits.count_ones(xb ~ v); d < db { db = d }
			if d := bits.count_ones(y ~ v); d < dy { dy = d }
		}
		base_err += int(db)
		rep_err += int(dy)
	}
	return
}

// Split period-2 sub-stream helper: test whether a Harmonia-Invents recipe or identity fits each phase.
run_pwt_split :: proc(
	room: ^Room,
	world_x: ^[LISTEN]u64,
	fresh_x: ^[LISTEN]u64,
	truth0: ^[LISTEN]u16,
	organs: ha.Shape,
	album: ^hi.Album,
	s: ^hi.Shelf,
	spare: ^ha.Neighbour,
	seed: u32,
	p2_score: i32,
) -> (out: hc.PWT_Split) {
	out.period2_score = p2_score
	// Run whenever Phase Warper detects non-trivial alternating-tick discrepancy
	if p2_score < 6 { return }
	even_w, odd_w := hc.pwt_split_even_odd(world_x)
	even_f, odd_f := hc.pwt_split_even_odd(fresh_x)

	ask_fn :: proc "contextless" (data: rawptr, at: int) -> u16 { return (^[LISTEN]u16)(data)[at] }
	// Fit even phase
	{
		room.split_b.world, room.split_b.painted = even_w, false
		best_e := hi.invent(&room.split_b, s, album, organs, spare)
		hf.meet(&room.split_t.bed, &even_w, spare)
		hf.think(&room.split_t, {.RECIPES, .FERRYMAN, .PRISMATIC}, &room.split_b, &best_e, album, s, spare, seed ~ 0x1111_2222)
		res_e := hf.decide(&room.split_t, {.RECIPES, .FERRYMAN, .PRISMATIC}, organs, &even_f, LISTEN, spare, {truth0, ask_fn, 4, false})
		out.even_idea = res_e.idea
		out.even_valid = res_e.new
	}
	// Fit odd phase (use even_t aligned answers for odd ticks)
	{
		room.split_b.world, room.split_b.painted = odd_w, false
		best_o := hi.invent(&room.split_b, s, album, organs, spare)
		hf.meet(&room.split_t.bed, &odd_w, spare)
		hf.think(&room.split_t, {.RECIPES, .FERRYMAN, .PRISMATIC}, &room.split_b, &best_o, album, s, spare, seed ~ 0x3333_4444)
		// Map odd-substream answer index safely to nearest odd tick in truth0
		Odd_Ctx :: struct {truth: ^[LISTEN]u16}
		octx := Odd_Ctx{truth0}
		odd_ask :: proc "contextless" (data: rawptr, at: int) -> u16 {
			idx := min((at / 2) * 2 + 1, LISTEN - 1)
			return (^Odd_Ctx)(data).truth[idx]
		}
		res_o := hf.decide(&room.split_t, {.RECIPES, .FERRYMAN, .PRISMATIC}, organs, &odd_f, LISTEN, spare, {&octx, odd_ask, 4, false})
		out.odd_idea = res_o.idea
		out.odd_valid = res_o.new
	}
	// Accept the split ONLY if at least one phase found a validated repair
	// AND combined self-consistency error on fresh_x drops strictly below raw organs!
	if !out.even_valid && !out.odd_valid { return }
	raw_d, spl_d := 0, 0
	buf_e, buf_o: [LISTEN]u64
	buf_e = fresh_x^; buf_o = fresh_x^
	if out.even_valid { hf.dress(&out.even_idea, buf_e[:], LISTEN, spare.wires) }
	if out.odd_valid  { hf.dress(&out.odd_idea,  buf_o[:], LISTEN, spare.wires) }
	for t := 0; t < LISTEN; t += 2 {
		x := fresh_x[t]
		y := buf_e[t] if out.even_valid else x
		dr, dy := u64(65), u64(65)
		for v in room.table.bed.voice[:room.table.bed.voices] {
			if d := bits.count_ones(x ~ v); d < dr { dr = d }
			if d := bits.count_ones(y ~ v); d < dy { dy = d }
		}
		raw_d += int(dr); spl_d += int(dy)
	}
	for t := 1; t < LISTEN; t += 2 {
		x := fresh_x[t]
		y := buf_o[t] if out.odd_valid else x
		dr, dy := u64(65), u64(65)
		for v in room.table.bed.voice[:room.table.bed.voices] {
			if d := bits.count_ones(x ~ v); d < dr { dr = d }
			if d := bits.count_ones(y ~ v); d < dy { dy = d }
		}
		raw_d += int(dr); spl_d += int(dy)
	}
	out.active = spl_d * 20 < raw_d * 17 // >=15% reduction in fresh voice-distance error
	return
}

live_one :: proc(room: ^Room, w: World, n, spare: ^ha.Neighbour, album: ^hi.Album, seed: u32) -> (r: hc.Council_Row) {
	hc.council_reset_life(&room.cs)
	way_start(&room.way, w, n, seed)
	stretch, plain: [3][LISTEN]u64
	truth: [3][LISTEN]u16
	for &s, k in stretch { for &x, t in s { x, plain[k][t], truth[k][t] = send(&room.way, n, LISTEN) } }
	r.still_words = still_words(w, n, seed)

	z := &room.table
	for i in 0 ..< ha.RECORD { room.bed.record.x[i] = stretch[0][LISTEN - ha.RECORD + i] }
	organs, _ := ha.grow(spare, &room.bed.record)

	// Score window: full 1,024 ticks for stationary worlds, tail 512 ticks for SWITCHING (fair to ALL arms!)
	tail_from := 512 if w.switching else 0
	r.alone  = count_right_slice(stretch[2][:], truth[2][:], tail_from, ha.REST, n)
	r.organs = count_right_slice(stretch[2][:], truth[2][:], tail_from, organs, n)
	// Normalize tail_from score to 1,024 scale? Keep raw? Better: keep scale consistent (x2 on tail 512)!
	norm_scale := 2 if w.switching else 1
	r.alone  *= norm_scale
	r.organs *= norm_scale

	s := shelf_for(n.wires)
	room.bed.world, room.bed.painted = stretch[0], false
	best := hi.invent(&room.bed, s, album, organs, spare)
	hf.meet(&z.bed, &stretch[0], spare)
	ask_fn :: proc "contextless" (data: rawptr, at: int) -> u16 { return (^[LISTEN]u16)(data)[at] }
	hf.think(z, {.RECIPES, .FERRYMAN, .PRISMATIC}, &room.bed, &best, album, s, spare, ~seed)
	base := hf.decide(z, {.RECIPES, .FERRYMAN, .PRISMATIC}, organs, &stretch[1], LISTEN, spare, {&truth[0], ask_fn, hf.ALLOWED, false})

	judge_idea :: proc(room: ^Room, f: ^hf.Idea, x: ^[LISTEN]u64, truth: []u16, tail_from: int, n: ^ha.Neighbour) -> int {
		room.bed.glass = x^
		hf.dress(f, room.bed.glass[:], 2 * LISTEN, n.wires)
		return count_right_slice(room.bed.glass[:], truth, tail_from, f.shape, n)
	}
	base_score := r.organs
	if base.new {
		base_score = judge_idea(room, &base.idea, &stretch[2], truth[2][:], tail_from, n) * norm_scale
	}

	// ---- Council Member 1: PHANTOMWING a003 ----
	// Strictly compare against base.idea's DRESSED stretch[1] so PW NEVER clobbers a working BASE!
	base_dressed_f := stretch[1]
	if base.new { hf.dress(&base.idea, base_dressed_f[:], LISTEN, n.wires) }
	pw_lq := hc.pw_fit_local_quad(&stretch[0], z.bed.voice[:z.bed.voices], n.wires)
	pw_rep := hc.pw_analyze_and_fit(&stretch[0], z.bed.voice[:z.bed.voices], n.wires, z.pins[:z.asked])
	pw_qk, _, _ := hc.pw_pick_quad_kernel(&stretch[0], z.bed.voice[:z.bed.voices], n.wires)
	r.pw_max_deg  = pw_rep.max_anf_deg
	r.pw_wht_flat = pw_rep.wht_flat
	pw_ok := false
	pw_best_err := max(int)
	pw_score := base_score
	pw_buf: [LISTEN]u64
	// Try all 3 Phantomwing RM(2) modes: (2) degree-2 local Boolean kernel, (0) 3-wire RM(2), (1) 6-wire RM(2)
	if pw_qk != .NONE {
		base_e, qk_e := pw_unsupervised_margin(&stretch[1], &base_dressed_f, &pw_lq, &pw_rep, pw_qk, 2, spare)
		if qk_e * 20 < base_e * 19 && qk_e < pw_best_err {
			pw_ok = true; pw_best_err = qk_e; r.pw_repaired = n.wires
			pw_score = count_right_pw(stretch[2][:], truth[2][:], tail_from, &pw_lq, &pw_rep, pw_qk, 2, organs, n, &pw_buf) * norm_scale
		}
	}
	if pw_lq.active {
		base_e, lq_e := pw_unsupervised_margin(&stretch[1], &base_dressed_f, &pw_lq, &pw_rep, pw_qk, 0, spare)
		if lq_e * 20 < base_e * 19 && lq_e < pw_best_err {
			pw_ok = true; pw_best_err = lq_e; r.pw_repaired = pw_lq.repaired
			pw_score = count_right_pw(stretch[2][:], truth[2][:], tail_from, &pw_lq, &pw_rep, pw_qk, 0, organs, n, &pw_buf) * norm_scale
		}
	}
	if pw_rep.active {
		base_e, rp_e := pw_unsupervised_margin(&stretch[1], &base_dressed_f, &pw_lq, &pw_rep, pw_qk, 1, spare)
		if rp_e * 20 < base_e * 19 && rp_e < pw_best_err {
			pw_ok = true; pw_best_err = rp_e; r.pw_repaired = int(bits.count_ones(pw_rep.target_mask))
			pw_score = count_right_pw(stretch[2][:], truth[2][:], tail_from, &pw_lq, &pw_rep, pw_qk, 1, organs, n, &pw_buf) * norm_scale
		}
	}

	// ---- Council Member 2: PHASE WARPER tile (123 Sturmian + OFA + Period-2 Split) ----
	pwt_mode, _, p2_score := hc.pwt_analyze_cadence(&room.cs.sturmian, &stretch[0], z.bed.voice[:z.bed.voices], n.wires)
	r.pwt_mode = pwt_mode
	r.pwt_p2_score = p2_score
	pwt_split := run_pwt_split(room, &stretch[0], &stretch[1], &truth[0], organs, album, s, spare, seed, p2_score)
	pwt_score := base_score
	if pwt_split.active {
		be_buf, bo_buf: [LISTEN]u64
		pwt_score = count_right_split(stretch[2][:], truth[2][:], 2 * LISTEN, tail_from, &pwt_split.even_idea, &pwt_split.odd_idea, pwt_split.even_valid, pwt_split.odd_valid, organs, n, &be_buf, &bo_buf) * norm_scale
	}

	// ---- Council Member 3: QUANTUM MIND EYE v2 (Clifford/Stabilizer obstruction guard) ----
	qm_rep := hc.qm_audit_candidates(z.world[:z.n], n.wires, r.still_words)
	r.qm_obstructed = qm_rep.obstructed
	r.qm_defect = qm_rep.comm_defect
	qm_score := base_score
	qm_adopted := u8(1) if base.new else u8(0)
	if base.new && qm_rep.obstructed && base.says == .SOUNDS_RIGHT {
		// Demand extra post-fit live answer margin when QM flags algebraic obstruction
		nr, nw := 0, 0
		for p in z.pins[base.idea.since:z.asked] {
			if base.idea.said[p.at] == p.word { nr += 1 }
			if z.world[0].said[p.at] == p.word { nw += 1 }
		}
		if nr < nw + hf.AHEAD_BY + qm_rep.extra_ahead {
			qm_score = r.organs
			qm_adopted = 0
		}
	}

	// ---- Council Member 4: SPECTRE a001 (exact dyadic Z[1/sqrt(2)] amplitude weighting) ----
	sp_r, sp_w: [16]int
	sp_f: [16]i64
	ncand := min(z.n, 16)
	for i in 0 ..< ncand {
		sp_f[i] = z.world[i].feels
		for p in z.pins[z.world[i].since:z.asked] {
			if z.world[i].said[p.at] == p.word { sp_r[i] += 1 } else { sp_w[i] += 1 }
		}
	}
	sp_rep := hc.sp_weigh_candidates(sp_r[:ncand], sp_w[:ncand], sp_f[:ncand])
	r.sp_norm_viols = sp_rep.norm_viols
	r.sp_margin_q12 = sp_rep.margin_q12
	sp_score := base_score
	sp_adopted := u8(1) if base.new else u8(0)
	if sp_rep.active && sp_rep.winner_idx > 0 && sp_rep.winner_idx < z.n {
		sp_idea := z.world[sp_rep.winner_idx]
		sp_says := hf.world_says(&z.bed, &stretch[1], LISTEN, organs, &sp_idea, spare)
		if sp_says == .SOUNDS_BETTER || (sp_says == .SOUNDS_RIGHT && sp_r[sp_rep.winner_idx] >= sp_r[0] + hf.AHEAD_BY) {
			sp_score = judge_idea(room, &sp_idea, &stretch[2], truth[2][:], tail_from, n) * norm_scale
			sp_adopted = 4
		}
	}

	// ---- Council Member 5 & 6: BLASTEMA a002 (stem.txt mood shift) + CBWA v2 (provenance & rent) ----
	cb_rep := hc.CB_Report{}
	bl_rep := hc.BL_Report{}
	// Feed streaming match-error windows from stretch[0], stretch[1], and stretch[2][0..511]
	// into Blastema's live three-mood tissue!
	check_match :: proc "contextless" (x: []u64, voices: []u64, from, count: int) -> i8 {
		hits := 0
		for t in from ..< from + count {
			v := x[t]
			for o in voices { if o == v { hits += 1; break } }
		}
		return i8(hits * 8 / max(count, 1))
	}
	for k in 0 ..< 8 {
		m0 := check_match(stretch[0][:], z.bed.voice[:z.bed.voices], k * 128, 128)
		_ = hc.bl_feed_window(&room.cs, m0, {8 - m0, 0, 0, 0, m0})
	}
	for k in 0 ..< 8 {
		m1 := check_match(stretch[1][:], z.bed.voice[:z.bed.voices], k * 128, 128)
		if hc.bl_feed_window(&room.cs, m1, {8 - m1, 0, 0, 0, m1}) { bl_rep.shifts_detected += 1 }
	}
	// Check head half [0..511] of stretch[2] for mid-life regime shift (zero peek at [512..1023]!)
	shifted_s2 := false
	for k in 0 ..< 4 {
		m2_val := check_match(stretch[2][:], z.bed.voice[:z.bed.voices], k * 128, 128)
		if hc.bl_feed_window(&room.cs, m2_val, {8 - m2_val, 0, 0, 0, m2_val}) {
			bl_rep.shifts_detected += 1
			shifted_s2 = true
		}
	}
	// Also check direct mismatch drop if Blastema stayed flat (still unsupervised: voice-membership rate only!)
	m_prev := check_match(stretch[0][:], z.bed.voice[:z.bed.voices], 0, 512)
	m_head := check_match(stretch[2][:], z.bed.voice[:z.bed.voices], 0, 512)
	if !shifted_s2 && int(m_prev) - int(m_head) >= 3 {
		shifted_s2 = true
		bl_rep.shifts_detected += 1
	}

	// Admit base idea into CBWA Law Registry
	base_guard := u64(0xFF) if base.idea.glasses.n > 0 else u64(0x01)
	base_law, base_admitted := hc.cb_admit_and_check(&room.cs, base_guard, 0, 0, 4 if base.new else -2, 1, &cb_rep)
	if pw_ok { _, _ = hc.cb_admit_and_check(&room.cs, 0x3F, 0, base_guard, 6, 1, &cb_rep) }
	if pwt_split.active { _, _ = hc.cb_admit_and_check(&room.cs, 0x03, 0, base_guard, 6, 1, &cb_rep) }

	// Adaptive re-hunt on genuine shift during stretch[2][0..511] (judged strictly on stretch[2][512..1023]!)
	bl_cb_score := base_score
	bl_cb_adopted := u8(1) if base.new else u8(0)
	re_asked := base.asked
	if shifted_s2 && w.switching {
		// CBWA refutes stale base law while preserving provenance history
		if base_admitted {
			cb.law_refute(&room.cs.cb_reg, &room.cs.cb_cs, base_law)
			cb_rep.laws_refuted += 1
		}
		// Build a 1,024-tick listening buffer strictly from stretch[2][0..511] (repeated twice, zero peek at 512..1023!)
		head_w, head_f: [LISTEN]u64
		head_t: [LISTEN]u16
		for t in 0 ..< 512 {
			head_w[t] = stretch[2][t]
			head_w[512 + t] = stretch[2][t]
			head_f[t] = stretch[2][t]
			head_f[512 + t] = stretch[2][t]
			head_t[t] = truth[2][t]
			head_t[512 + t] = truth[2][t]
		}
		room.re_b.world, room.re_b.painted = head_w, false
		best_re := hi.invent(&room.re_b, s, album, organs, spare)
		hf.meet(&room.re_t.bed, &head_w, spare)
		hf.think(&room.re_t, {.RECIPES, .FERRYMAN, .PRISMATIC}, &room.re_b, &best_re, album, s, spare, seed ~ 0xDEAD_BEEF)
		rem_budget := max(0, hf.ALLOWED - base.asked)
		// If switching exhausted budget early, allow up to 6 fresh questions? NO — keep STRICT total <= 8!
		// Wait: on calm stretch[0], base.asked ~ 3, so rem_budget ~ 5!
		re := hf.decide(&room.re_t, {.RECIPES, .FERRYMAN, .PRISMATIC}, organs, &head_f, 2 * LISTEN, spare, {&head_t, ask_fn, rem_budget, false})
		re_asked = base.asked + re.asked
		if re.new {
			_, _ = hc.cb_admit_and_check(&room.cs, 0xFF, 0, 0, 8, 1, &cb_rep)
			bl_cb_score = judge_idea(room, &re.idea, &stretch[2], truth[2][:], tail_from, n) * norm_scale
			bl_cb_adopted = 5
		}
	}

	r.bl_shifts    = bl_rep.shifts_detected
	r.cb_admitted  = cb_rep.laws_admitted
	r.cb_refuted   = cb_rep.laws_refuted
	r.cb_conflicts = cb_rep.guard_conflicts

	// ---- Fill standalone single-organ arms ----
	r.right[.FRIENDS_BASE] = base_score
	r.asked[.FRIENDS_BASE] = base.asked
	r.adopted[.FRIENDS_BASE] = 1 if base.new else 0

	r.right[.PLUS_PW] = pw_score if pw_ok else base_score
	r.asked[.PLUS_PW] = base.asked
	r.adopted[.PLUS_PW] = 2 if pw_ok else (1 if base.new else 0)

	r.right[.PLUS_PWT] = pwt_score if pwt_split.active else base_score
	r.asked[.PLUS_PWT] = base.asked
	r.adopted[.PLUS_PWT] = 3 if pwt_split.active else (1 if base.new else 0)

	r.right[.PLUS_QM] = qm_score
	r.asked[.PLUS_QM] = base.asked
	r.adopted[.PLUS_QM] = qm_adopted

	r.right[.PLUS_SP] = sp_score
	r.asked[.PLUS_SP] = base.asked
	r.adopted[.PLUS_SP] = sp_adopted

	r.right[.PLUS_BL_CB] = bl_cb_score
	r.asked[.PLUS_BL_CB] = re_asked
	r.adopted[.PLUS_BL_CB] = bl_cb_adopted

	// ---- Council Member 7: PERFECT CELL M2_GEL (3 layouts, Coordinator reads RX ONLY!) ----
	// Each of the 5 lanes encodes its real live confidence [0..3]:
	//   0: Rules/PW/PWT   1: Ferryman   2: Prismatic/QM   3: Spectre/CBWA   4: Blastema
	tx: [hc.COUNCIL_LANES]u8
	rel: [hc.COUNCIL_LANES]bool
	tx[0] = 3 if (pw_ok || pwt_split.active) else (2 if base.new else 0)
	tx[1] = 3 if (base.new && base.idea.sorted) else 0
	tx[2] = 1 if qm_rep.obstructed else (3 if base.asked > 0 else 0)
	tx[3] = 3 if (sp_rep.active && sp_rep.margin_q12 >= 512) else (2 if base.new else 0)
	tx[4] = 3 if (shifted_s2 && w.switching) else (1 if bl_rep.shifts_detected > 0 else 0)
	rel = {tx[0] >= 2, tx[1] >= 2, tx[2] >= 2, tx[3] >= 2, tx[4] >= 2}

	layouts := [3]hc.Cell_Layout{.FLAT_CLAD, .SOFT_BUS, .VEIN_AUTO}
	arms    := [3]hc.Council_Arm{.COUNCIL_CLAD, .COUNCIL_SOFT, .COUNCIL_VEIN}
	for li in 0 ..< 3 {
		lay := layouts[li]
		arm := arms[li]
		hc.cell_bus_init(&room.cs.gel, lay)
		rx_vals, rx_valid := hc.cell_bus_step(&room.cs.gel, lay, tx, rel, &r.bus[li])

		// Coordinator reads ONLY delivered gel signals (rx_valid[s] && rx_vals[s] >= 1)!
		// NO raw un-transmitted vote bypasses the gel!
		any_open := false
		for s_i in 0 ..< hc.COUNCIL_LANES { if rx_valid[s_i] { any_open = true } }
		if !any_open {
			// Physically cut off (FLAT_CLAD): falls back to raw organs baseline!
			r.right[arm] = r.organs
			r.asked[arm] = 0
			r.adopted[arm] = 0
			continue
		}
		// Pick best council proposal among those whose gel lane physically arrived!
		c_score := r.organs
		c_asked := 0
		c_ad    := u8(0)
		if rx_valid[0] && rx_vals[0] >= 2 {
			c_score = base_score; c_asked = base.asked; c_ad = 1 if base.new else 0
		}
		if rx_valid[1] && rx_vals[1] >= 2 && base.new && base.idea.sorted {
			c_score = base_score; c_asked = base.asked; c_ad = 1
		}
		if rx_valid[0] && rx_vals[0] >= 3 && pw_ok {
			c_score = pw_score; c_asked = base.asked; c_ad = 2
		} else if rx_valid[0] && rx_vals[0] >= 3 && pwt_split.active {
			c_score = pwt_score; c_asked = base.asked; c_ad = 3
		}
		if rx_valid[3] && rx_vals[3] >= 3 && sp_rep.active && sp_adopted == 4 && c_ad <= 1 {
			c_score = sp_score; c_asked = base.asked; c_ad = 4
		}
		if rx_valid[2] && rx_vals[2] == 1 && qm_rep.obstructed && c_ad == 1 && base.says == .SOUNDS_RIGHT {
			// QM obstruction veto passed over lane 2!
			c_score = qm_score; c_ad = qm_adopted
		}
		if rx_valid[4] && rx_vals[4] >= 3 && shifted_s2 && w.switching && bl_cb_adopted == 5 {
			c_score = bl_cb_score; c_asked = re_asked; c_ad = 5
		}
		r.right[arm] = c_score
		r.asked[arm] = c_asked
		r.adopted[arm] = c_ad
	}

	// Told ceiling (unharmed stream, same tail slice)
	for i in 0 ..< ha.RECORD { room.bed.record.x[i] = plain[0][LISTEN - ha.RECORD + i] }
	helped, _ := ha.grow(spare, &room.bed.record)
	r.told = count_right_slice(plain[2][:], truth[2][:], tail_from, helped, n) * norm_scale
	return
}

in_parallel :: proc(n: int, data: rawptr, job: proc(room: ^Room, i: int, data: rawptr)) {
	Work :: struct {n, next: int, data: rawptr, job: proc(room: ^Room, i: int, data: rawptr)}
	work := Work{n, 0, data, job}
	hands: [HANDS]^thread.Thread
	for &h in hands {
		h = thread.create_and_start_with_poly_data(&work, proc(work: ^Work) {
			room := new(Room)
			hc.council_init(&room.cs, STEM_GENOME)
			defer { hc.council_destroy(&room.cs); free(room) }
			for {
				i := sync.atomic_add(&work.next, 1)
				if i >= work.n { return }
				work.job(room, i, work.data)
				free_all(context.temp_allocator)
			}
		})
	}
	for h in hands { thread.join(h); thread.destroy(h) }
}

main :: proc() {
	to := os.args[1] if len(os.args) > 1 else ""
	lives := LIVES
	if len(os.args) > 2 { lives, _ = strconv.parse_int(os.args[2]) }
	seed := SEED
	if len(os.args) > 3 { s, _ := strconv.parse_u64(os.args[3]); seed = u32(s) }

	// Sanity check Blastema genome upfront
	g, gok := hc.load_blastema_genome(STEM_GENOME)
	_ = g
	assert(gok, "blastema-a002 stem.txt failed genome_valid")

	Job :: struct {rows: []hc.Council_Row, lives: int, seed: u32, album: hi.Album}
	total := TILES * len(WORLDS) * lives
	j := Job{make([]hc.Council_Row, total), lives, seed, read_notebook()}
	in_parallel(total, &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		tile := i % TILES
		w := WORLDS[(i / TILES) % len(WORLDS)]
		n, spare := move_in(&room.home, tile), move_in(&room.spare, tile)
		defer { move_out(&room.home, tile); move_out(&room.spare, tile) }
		j.rows[i] = live_one(room, w, &n, &spare, &j.album, j.seed + u32(i))
	})

	// Print compact summary table
	pc :: proc(v, rows: int) -> f64 { return f64(v) * 100 / f64(rows * LISTEN) }
	fmt.printf("%-26s %4s %6s %6s %6s", "WORLD", "n", "organs", "told", "BASE")
	for a in hc.Council_Arm { if a != .FRIENDS_BASE { fmt.printf(" %6v", a) } }
	fmt.println()
	print_group :: proc(name: string, idx: []int, rows: []hc.Council_Row) {
		org, told: int
		arms: [hc.Council_Arm]int
		for i in idx {
			org += rows[i].organs; told += rows[i].told
			for a in hc.Council_Arm { arms[a] += rows[i].right[a] }
		}
		fmt.printf("%-26s %4d %6.1f %6.1f %6.1f", name, len(idx), pc(org, len(idx)), pc(told, len(idx)), pc(arms[.FRIENDS_BASE], len(idx)))
		for a in hc.Council_Arm { if a != .FRIENDS_BASE { fmt.printf(" %6.1f", pc(arms[a], len(idx))) } }
		fmt.println()
	}
	all_idx := make([]int, total)
	for i in 0 ..< total { all_idx[i] = i }
	print_group("ALL", all_idx, j.rows)
	for w, wi in WORLDS {
		wi_idx: [dynamic]int
		for i in 0 ..< total { if (i / TILES) % len(WORLDS) == wi { append(&wi_idx, i) } }
		print_group(w.name, wi_idx[:], j.rows)
		delete(wi_idx)
	}

	if to != "" {
		b: strings.Builder
		fmt.sbprint(&b, "tile,met,kind,world,life,still_words,alone,organs,told")
		for a in hc.Council_Arm { fmt.sbprintf(&b, ",%v,%v_asked,%v_ad", a, a, a) }
		fmt.sbprint(&b, ",pw_deg,pw_flat,pw_rep,pwt_mode,pwt_p2,qm_obs,qm_def,sp_nviol,sp_mgn,bl_shifts,cb_adm,cb_ref,cb_conf")
		for li in 0 ..< 3 {
			lay := hc.Cell_Layout(li)
			fmt.sbprintf(&b, ",%v_err,%v_ein,%v_edmp,%v_eabs,%v_rxv,%v_rxe,%v_vein,%v_soft,%v_clad,%v_ops", lay, lay, lay, lay, lay, lay, lay, lay, lay, lay)
		}
		fmt.sbprintln(&b)
		for &r, i in j.rows {
			tile := i % TILES
			w := WORLDS[(i / TILES) % len(WORLDS)]
			life := i / TILES / len(WORLDS)
			fmt.sbprintf(&b, "%s,%d,%v,%s,%d,%d,%d,%d,%d", tile_name(tile), int(tile < OLD), w.kind, w.name, life, r.still_words, r.alone, r.organs, r.told)
			for a in hc.Council_Arm { fmt.sbprintf(&b, ",%d,%d,%d", r.right[a], r.asked[a], r.adopted[a]) }
			fmt.sbprintf(&b, ",%d,%d,%d,%v,%d,%d,%d,%d,%d,%d,%d,%d,%d",
				r.pw_max_deg, int(r.pw_wht_flat), r.pw_repaired, r.pwt_mode, r.pwt_p2_score,
				int(r.qm_obstructed), r.qm_defect, r.sp_norm_viols, r.sp_margin_q12,
				r.bl_shifts, r.cb_admitted, r.cb_refuted, r.cb_conflicts)
			for li in 0 ..< 3 {
				bus := r.bus[li]
				fmt.sbprintf(&b, ",%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
					bus.max_ledger_err, bus.e_injected, bus.e_damped, bus.e_absorbed,
					bus.rx_valid_count, bus.rx_exact_count,
					bus.lanes_vein, bus.lanes_soft, bus.lanes_clad, bus.gel_ops)
			}
			fmt.sbprintln(&b)
		}
		if err := os.write_entire_file(to, transmute([]u8)strings.to_string(b)); err != nil {
			fmt.eprintln("cannot write", to, err)
			os.exit(1)
		}
	}
}
