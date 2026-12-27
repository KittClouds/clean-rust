package main

import cb "../../cbwa-v2/src"
import bx "../../harmonia-a002/boxes"
import toys "../../harmonia/boxes"
import ha "../../harmonia/src"
import hf "../../harmonia-friends-a001/src"
import hi "../../harmonia-invents-a001/src"
import lc "../src"
import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"

HANDS :: 8
SEED :: u32(91_000_000)
LIVES :: 2
OLD :: len(toys.House)
TILES :: OLD + len(bx.Tile)
LISTEN :: lc.LISTEN
NOTEBOOK :: #load("../../harmonia-invents-a001/receipts/notebook.txt", string)
STEM_GENOME :: #load("../../blastema-a002/genomes/stem.txt", string)

House :: struct {old: toys.Home, new: bx.Home}
Room :: struct {
	bed:   hi.Bed,
	tbl:   hf.Table,
	bed2:  hi.Bed,
	tbl2:  hf.Table,
	st:    lc.LC_State,
	home:  House,
	spare: House,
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

// Local channel generator for all 5 Arenas
Harm_Op :: enum u8 {NONE, LEAK, BY_LOT, CHECKERED, MIRROR, QUAD}

Chan :: struct {
	sky: ha.Sky,
	lot: [ha.WIRES]u8,
	t:   int,
}

chan_init :: proc "contextless" (c: ^Chan, n: ^ha.Neighbour, noise: u32, seed: u32) {
	c^ = {sky = ha.sky_start({"", noise, 20, 0, 0, false, 1}, n, seed)}
	d := ha.dice_from(seed ~ 0x5A5A_0F0F)
	for i in 0 ..< n.wires { c.lot[i] = u8(i) }
	for i := n.wires - 1; i > 0; i -= 1 {
		j := ha.below(&d, i + 1)
		c.lot[i], c.lot[j] = c.lot[j], c.lot[i]
	}
}

apply_harm :: proc "contextless" (h: Harm_Op, c: ^Chan, wires: int, x: u64) -> (y: u64) {
	all := ha.low_wires(wires)
	switch h {
	case .NONE: y = x
	case .LEAK: y = (x ~ x << 1) & all
	case .BY_LOT:
		for i in 0 ..< wires { y |= (x >> uint(c.lot[i]) & 1) << uint(i) }
	case .CHECKERED:
		y = (x ~ (0xAAAA_AAAA_AAAA_AAAA if (c.t & 1) == 0 else 0x5555_5555_5555_5555)) & all
	case .MIRROR:
		if (c.t & 1) == 0 { return x }
		for i in 0 ..< wires { y |= (x >> uint(i) & 1) << uint(wires - 1 - i) }
	case .QUAD:
		// Exact bijective acyclic degree-2 Boolean cascade (nonlinear cousin of LEAK):
		// y[0]=x[0], y[1]=x[1], y[i] = x[i] ^ (x[i-1] & x[i-2]) for i >= 2!
		if wires < 3 { return x }
		y = x
		for i in 2 ..< wires {
			a := (x >> uint(i - 1)) & 1
			b := (x >> uint(i - 2)) & 1
			y ~= (a & b) << uint(i)
		}
		y &= all
	}
	return
}

gen_stretch :: proc "contextless" (c: ^Chan, n: ^ha.Neighbour, h1, h2: Harm_Op, xs, plains: ^[LISTEN]u64, truths: ^[LISTEN]u16) {
	for t in 0 ..< LISTEN {
		p, tr := ha.blow(&c.sky, n)
		x := apply_harm(h1, c, n.wires, p)
		x = apply_harm(h2, c, n.wires, x)
		xs[t], plains[t], truths[t] = x, p, tr
		c.t += 1
	}
}

count_right :: proc "contextless" (x: []u64, truth: []u16, shape: ha.Shape, n: ^ha.Neighbour) -> (right: int) {
	b := ha.body_start()
	n.wake(n.inside)
	for v, t in x { w, _ := ha.together(shape, &b, n, v); right += int(w == truth[t]) }
	return
}

voice_err_sum :: proc "contextless" (x: ^[LISTEN]u64, voices: []u64) -> (tot: int) {
	for t := 0; t < LISTEN; t += 4 {
		v := x[t]
		bd := u64(65)
		for o in voices { if d := bits.count_ones(v ~ o); d < bd { bd = d } }
		tot += int(bd)
	}
	return
}

ask_truth :: proc "contextless" (data: rawptr, at: int) -> u16 { return (^[LISTEN]u16)(data)[at] }

in_parallel :: proc(n: int, data: rawptr, job: proc(room: ^Room, i: int, data: rawptr)) {
	Work :: struct {n, next: int, data: rawptr, job: proc(room: ^Room, i: int, data: rawptr)}
	work := Work{n, 0, data, job}
	hands: [HANDS]^thread.Thread
	for &h in hands {
		h = thread.create_and_start_with_poly_data(&work, proc(work: ^Work) {
			room := new(Room)
			lc.lc_state_init(&room.st, STEM_GENOME)
			defer { lc.lc_state_destroy(&room.st); free(room) }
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

// ============================================================================
// ARENA 1 (Super-Scientist S1+S2): Breaking `by lot then checkered` & `by lot then mirrored`
// ============================================================================
run_arena1 :: proc(album: ^hi.Album, lives: int, seed: u32) -> []lc.Arena1_Row {
	Job :: struct {rows: []lc.Arena1_Row, album: ^hi.Album, seed: u32}
	j := Job{make([]lc.Arena1_Row, TILES * 3 * lives), album, seed}
	in_parallel(len(j.rows), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		tile := i % TILES
		wid := (i / TILES) % 3 // 0=calm, 1=by lot then checkered, 2=by lot then mirrored
		life := i / TILES / 3
		n, spare := move_in(&room.home, tile), move_in(&room.spare, tile)
		defer { move_out(&room.home, tile); move_out(&room.spare, tile) }

		ch: Chan
		chan_init(&ch, &n, 4, j.seed + u32(i))
		h1, h2 := Harm_Op.NONE, Harm_Op.NONE
		if wid == 1 { h1, h2 = .BY_LOT, .CHECKERED }
		else if wid == 2 { h1, h2 = .BY_LOT, .MIRROR }
		st, pl: [3][LISTEN]u64
		tr: [3][LISTEN]u16
		for k in 0 ..< 3 { gen_stretch(&ch, &n, h1, h2, &st[k], &pl[k], &tr[k]) }

		r := lc.Arena1_Row{tile_idx = tile, world_id = wid, life = life}
		for k in 0 ..< ha.RECORD { room.bed.record.x[k] = st[0][LISTEN - ha.RECORD + k] }
		organs, _ := ha.grow(&spare, &room.bed.record)
		r.organs = count_right(st[2][:], tr[2][:], organs, &n)
		for k in 0 ..< ha.RECORD { room.bed.record.x[k] = pl[0][LISTEN - ha.RECORD + k] }
		helped, _ := ha.grow(&spare, &room.bed.record)
		r.told = count_right(pl[2][:], tr[2][:], helped, &n)

		s := shelf_for(n.wires)
		room.bed.world, room.bed.painted = st[0], false
		best := hi.invent(&room.bed, s, j.album, organs, &spare)
		hf.meet(&room.tbl.bed, &st[0], &spare)
		hf.think(&room.tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, &room.bed, &best, j.album, s, &spare, ~(j.seed + u32(i)))
		base := hf.decide(&room.tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, organs, &st[1], LISTEN, &spare, {&tr[0], ask_truth, hf.ALLOWED, false})
		r.base_asked = base.asked
		r.base_right = r.organs
		base_dressed_f := st[1]
		if base.new {
			hf.dress(&base.idea, base_dressed_f[:], LISTEN, n.wires)
			buf := st[2]
			hf.dress(&base.idea, buf[:], 2 * LISTEN, n.wires)
			r.base_right = count_right(buf[:], tr[2][:], base.idea.shape, &n)
		}

		// Super-Scientist Reagent: Phase Warper period-2 check -> blind demodulator BEFORE Ferryman + Prismatic!
		_, p2s := lc.pwt_period2_score(&room.st.sturmian, &st[0], n.wires)
		r.p2_score = p2s
		r.sci_right = r.base_right
		r.sci_asked = r.base_asked
		r.sci_adopted = 1 if base.new else 0

		if p2s >= 4 {
			demod_v, imp := lc.pick_blind_p2_demod(&st[0], room.tbl.bed.voice[:room.tbl.bed.voices], n.wires)
			if imp {
				d0, d1, d2: [LISTEN]u64
				lc.apply_p2_demod(&st[0], &d0, 0, n.wires, demod_v)
				lc.apply_p2_demod(&st[1], &d1, LISTEN, n.wires, demod_v)
				lc.apply_p2_demod(&st[2], &d2, 2 * LISTEN, n.wires, demod_v)
				room.bed2.world, room.bed2.painted = d0, false
				best2 := hi.invent(&room.bed2, s, j.album, organs, &spare)
				hf.meet(&room.tbl2.bed, &d0, &spare)
				hf.think(&room.tbl2, {.RECIPES, .FERRYMAN, .PRISMATIC}, &room.bed2, &best2, j.album, s, &spare, (j.seed + u32(i)) ~ 0xA1A1_0001)
				sci := hf.decide(&room.tbl2, {.RECIPES, .FERRYMAN, .PRISMATIC}, organs, &d1, LISTEN, &spare, {&tr[0], ask_truth, hf.ALLOWED, false})
				if sci.new {
					// Anti-clobber check strictly on fresh stretch[1] voice distance vs base_dressed_f!
					sci_df := d1
					hf.dress(&sci.idea, sci_df[:], LISTEN, n.wires)
					be := voice_err_sum(&base_dressed_f, room.tbl.bed.voice[:room.tbl.bed.voices])
					se := voice_err_sum(&sci_df, room.tbl.bed.voice[:room.tbl.bed.voices])
					if se * 20 < be * 19 {
						buf := d2
						hf.dress(&sci.idea, buf[:], 2 * LISTEN, n.wires)
						r.sci_right = count_right(buf[:], tr[2][:], sci.idea.shape, &n)
						r.sci_asked = sci.asked
						r.sci_adopted = 2 if demod_v <= 2 else 3
					}
				}
			}
		}
		j.rows[i] = r
	})
	return j.rows
}

// ============================================================================
// ARENA 2 (Super-Scientist S3): `by lot then quadratic` (Blind PW BEFORE Ferryman + Prismatic!)
// ============================================================================
run_arena2 :: proc(album: ^hi.Album, lives: int, seed: u32) -> []lc.Arena2_Row {
	Job :: struct {rows: []lc.Arena2_Row, album: ^hi.Album, seed: u32}
	j := Job{make([]lc.Arena2_Row, TILES * 3 * lives), album, seed}
	in_parallel(len(j.rows), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		tile := i % TILES
		wid := (i / TILES) % 3 // 0=calm, 1=quadratic crosstalk, 2=by lot then quadratic
		life := i / TILES / 3
		n, spare := move_in(&room.home, tile), move_in(&room.spare, tile)
		defer { move_out(&room.home, tile); move_out(&room.spare, tile) }

		ch: Chan
		chan_init(&ch, &n, 4, j.seed + u32(i) + 10_000)
		h1, h2 := Harm_Op.NONE, Harm_Op.NONE
		if wid == 1 { h1 = .QUAD }
		else if wid == 2 { h1, h2 = .BY_LOT, .QUAD }
		st, pl: [3][LISTEN]u64
		tr: [3][LISTEN]u16
		for k in 0 ..< 3 { gen_stretch(&ch, &n, h1, h2, &st[k], &pl[k], &tr[k]) }

		r := lc.Arena2_Row{tile_idx = tile, world_id = wid, life = life}
		for k in 0 ..< ha.RECORD { room.bed.record.x[k] = st[0][LISTEN - ha.RECORD + k] }
		organs, _ := ha.grow(&spare, &room.bed.record)
		r.organs = count_right(st[2][:], tr[2][:], organs, &n)
		for k in 0 ..< ha.RECORD { room.bed.record.x[k] = pl[0][LISTEN - ha.RECORD + k] }
		helped, _ := ha.grow(&spare, &room.bed.record)
		r.told = count_right(pl[2][:], tr[2][:], helped, &n)

		s := shelf_for(n.wires)
		room.bed.world, room.bed.painted = st[0], false
		best := hi.invent(&room.bed, s, j.album, organs, &spare)
		hf.meet(&room.tbl.bed, &st[0], &spare)

		// Arm A: FRIENDS_BASE (RFP)
		hf.think(&room.tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, &room.bed, &best, j.album, s, &spare, ~(j.seed + u32(i)))
		base := hf.decide(&room.tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, organs, &st[1], LISTEN, &spare, {&tr[0], ask_truth, hf.ALLOWED, false})
		r.base_right = r.organs
		base_df := st[1]
		if base.new {
			hf.dress(&base.idea, base_df[:], LISTEN, n.wires)
			buf := st[2]
			hf.dress(&base.idea, buf[:], 2 * LISTEN, n.wires)
			r.base_right = count_right(buf[:], tr[2][:], base.idea.shape, &n)
		}

		// Arm B: FP_ONLY (Ferryman + Prismatic without PW)
		hf.think(&room.tbl, {.FERRYMAN, .PRISMATIC}, &room.bed, &best, j.album, s, &spare, ~(j.seed + u32(i)))
		fp := hf.decide(&room.tbl, {.FERRYMAN, .PRISMATIC}, organs, &st[1], LISTEN, &spare, {&tr[0], ask_truth, hf.ALLOWED, false})
		r.fp_only_right = r.organs
		if fp.new {
			buf := st[2]
			hf.dress(&fp.idea, buf[:], 2 * LISTEN, n.wires)
			r.fp_only_right = count_right(buf[:], tr[2][:], fp.idea.shape, &n)
		}

		// Arm C & D: Blind Phantomwing degree-2 kernel BEFORE Ferryman + Prismatic!
		qk, deg, imp := lc.pick_blind_quad_kernel(&st[0], room.tbl.bed.voice[:room.tbl.bed.voices], n.wires)
		r.pw_kernel_id = u8(qk)
		r.pw_anf_deg = deg
		r.pw_only_right = r.organs
		r.sci_right = r.base_right
		r.sci_asked = base.asked

		if imp && qk != .NONE {
			q0, q1, q2: [LISTEN]u64
			for t in 0 ..< LISTEN {
				q0[t] = lc.apply_quad_kernel(st[0][t], qk, n.wires)
				q1[t] = lc.apply_quad_kernel(st[1][t], qk, n.wires)
				q2[t] = lc.apply_quad_kernel(st[2][t], qk, n.wires)
			}
			// Arm C: PW_ONLY (no Ferryman) — gated on fresh stretch[1] voice error vs raw st[1]
			if voice_err_sum(&q1, room.tbl.bed.voice[:room.tbl.bed.voices]) * 20 < voice_err_sum(&st[1], room.tbl.bed.voice[:room.tbl.bed.voices]) * 19 {
				r.pw_only_right = count_right(q2[:], tr[2][:], organs, &n)
			}
			// Arm D: PW_BEFORE_FP (un-quad FIRST, then Ferryman + Prismatic sort plugs behind it!)
			// Check whether PW_ONLY itself beats base_df cleanly (standalone quadratic crosstalk!)
			be := voice_err_sum(&base_df, room.tbl.bed.voice[:room.tbl.bed.voices])
			q1e := voice_err_sum(&q1, room.tbl.bed.voice[:room.tbl.bed.voices])
			best_sci_e := be
			if q1e * 20 < best_sci_e * 19 {
				best_sci_e = q1e
				r.sci_right = count_right(q2[:], tr[2][:], organs, &n)
				r.sci_asked = 0
			}
			// Now run Ferryman + Prismatic on q0 (un-quad stream!) to recover BY_LOT underneath QUAD!
			room.bed2.world, room.bed2.painted = q0, false
			best2 := hi.invent(&room.bed2, s, j.album, organs, &spare)
			hf.meet(&room.tbl2.bed, &q0, &spare)
			hf.think(&room.tbl2, {.FERRYMAN, .PRISMATIC}, &room.bed2, &best2, j.album, s, &spare, (j.seed + u32(i)) ~ 0xA2A2_0002)
			sci := hf.decide(&room.tbl2, {.FERRYMAN, .PRISMATIC}, organs, &q1, LISTEN, &spare, {&tr[0], ask_truth, hf.ALLOWED, false})
			if sci.new {
				sdf := q1
				hf.dress(&sci.idea, sdf[:], LISTEN, n.wires)
				se := voice_err_sum(&sdf, room.tbl.bed.voice[:room.tbl.bed.voices])
				if se * 20 < best_sci_e * 19 {
					buf := q2
					hf.dress(&sci.idea, buf[:], 2 * LISTEN, n.wires)
					r.sci_right = count_right(buf[:], tr[2][:], sci.idea.shape, &n)
					r.sci_asked = sci.asked
				}
			}
		}
		j.rows[i] = r
	})
	return j.rows
}

// ============================================================================
// ARENA 3 (Super-Scientist S4): `cycle: leak (A) -> lot (B) -> leak (A)`
// Palindromia V2 LIN2X2 Bit-Reversible Fossil Vault vs Fresh Re-Hunt vs No Re-Hunt!
// ============================================================================
run_arena3 :: proc(album: ^hi.Album, lives: int, seed: u32) -> []lc.Arena3_Row {
	Job :: struct {rows: []lc.Arena3_Row, album: ^hi.Album, seed: u32}
	j := Job{make([]lc.Arena3_Row, TILES * lives), album, seed}
	in_parallel(len(j.rows), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		tile := i % TILES
		life := i / TILES
		n, spare := move_in(&room.home, tile), move_in(&room.spare, tile)
		defer { move_out(&room.home, tile); move_out(&room.spare, tile) }
		lc.lc_state_reset(&room.st)

		ch: Chan
		chan_init(&ch, &n, 4, j.seed + u32(i) + 20_000)
		// 6 stretches across A -> B -> A:
		//   Regime A1 (LEAK): st[0]=listen, st[1]=fresh
		//   Regime B  (BY_LOT): st[2]=listen, st[3]=fresh
		//   Regime A2 (LEAK return!): st[4]=detect/rehunt, st[5]=HELD-OUT JUDGE!
		st, pl: [6][LISTEN]u64
		tr: [6][LISTEN]u16
		gen_stretch(&ch, &n, .LEAK, .NONE, &st[0], &pl[0], &tr[0])
		gen_stretch(&ch, &n, .LEAK, .NONE, &st[1], &pl[1], &tr[1])
		gen_stretch(&ch, &n, .BY_LOT, .NONE, &st[2], &pl[2], &tr[2])
		gen_stretch(&ch, &n, .BY_LOT, .NONE, &st[3], &pl[3], &tr[3])
		gen_stretch(&ch, &n, .LEAK, .NONE, &st[4], &pl[4], &tr[4])
		gen_stretch(&ch, &n, .LEAK, .NONE, &st[5], &pl[5], &tr[5])

		r := lc.Arena3_Row{tile_idx = tile, life = life}
		for k in 0 ..< ha.RECORD { room.bed.record.x[k] = st[0][LISTEN - ha.RECORD + k] }
		organs, _ := ha.grow(&spare, &room.bed.record)
		r.organs = count_right(st[5][:], tr[5][:], organs, &n)
		for k in 0 ..< ha.RECORD { room.bed.record.x[k] = pl[0][LISTEN - ha.RECORD + k] }
		helped, _ := ha.grow(&spare, &room.bed.record)
		r.told = count_right(pl[5][:], tr[5][:], helped, &n)

		s := shelf_for(n.wires)
		// Phase 1: Conquer Regime A1 (LEAK) & store inside Palindromia LIN2X2 reversible fossil vault + CBWA!
		room.bed.world, room.bed.painted = st[0], false
		best_a := hi.invent(&room.bed, s, j.album, organs, &spare)
		hf.meet(&room.tbl.bed, &st[0], &spare)
		hf.think(&room.tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, &room.bed, &best_a, j.album, s, &spare, (j.seed + u32(i)) ~ 0xA301)
		res_a := hf.decide(&room.tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, organs, &st[1], LISTEN, &spare, {&tr[0], ask_truth, hf.ALLOWED, false})
		fossil_a: lc.Pal_Fossil
		sup := cb.Formula_Id(cb.f_true())
		law_a: u32
		if res_a.new {
			fossil_a = lc.pal_fossil_store(&res_a.idea, 32)
			law_a, _ = cb.law_admit_empirical(&room.st.cb_reg, &room.st.cb_cs, sup, sup, 0xFF, 0, 16, 8)
			r.cb_laws_admitted += 1
		}

		// Phase 2: Shift to Regime B (BY_LOT) — Blastema detects shift, CBWA evicts law_a, organism conquers B!
		for k in 0 ..< 8 {
			hits := 0
			for t in k * 128 ..< (k + 1) * 128 {
				for o in room.tbl.bed.voice[:room.tbl.bed.voices] { if o == st[2][t] { hits += 1; break } }
			}
			if lc.bl_step_check(&room.st, i8(hits * 8 / 128)) { r.bl_shifts += 1 }
		}
		if res_a.new {
			cb.law_refute(&room.st.cb_reg, &room.st.cb_cs, law_a)
			r.cb_laws_refuted += 1
		}
		room.bed.world, room.bed.painted = st[2], false
		best_b := hi.invent(&room.bed, s, j.album, organs, &spare)
		hf.meet(&room.tbl.bed, &st[2], &spare)
		hf.think(&room.tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, &room.bed, &best_b, j.album, s, &spare, (j.seed + u32(i)) ~ 0xA302)
		res_b := hf.decide(&room.tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, organs, &st[3], 3 * LISTEN, &spare, {&tr[2], ask_truth, hf.ALLOWED, false})
		if res_b.new {
			_, _ = cb.law_admit_empirical(&room.st.cb_reg, &room.st.cb_cs, sup, sup, 0xF0, 0, 16, 8)
			r.cb_laws_admitted += 1
		}

		// Arm 1: NO_REHUNT (stuck wearing Regime B's idea on returning Regime A2!)
		r.no_rehunt_right = r.organs
		if res_b.new {
			buf := st[5]
			hf.dress(&res_b.idea, buf[:], 5 * LISTEN, n.wires)
			r.no_rehunt_right = count_right(buf[:], tr[5][:], res_b.idea.shape, &n)
		}

		// Phase 3: Return to Regime A2 (LEAK)!
		// Arm 2: BL_CB_REHUNT (re-hunts from scratch on st[4], spending fresh questions & Ferryman calls!)
		room.bed2.world, room.bed2.painted = st[4], false
		best_re := hi.invent(&room.bed2, s, j.album, organs, &spare)
		hf.meet(&room.tbl2.bed, &st[4], &spare)
		hf.think(&room.tbl2, {.RECIPES, .FERRYMAN, .PRISMATIC}, &room.bed2, &best_re, j.album, s, &spare, (j.seed + u32(i)) ~ 0xA303)
		re := hf.decide(&room.tbl2, {.RECIPES, .FERRYMAN, .PRISMATIC}, organs, &st[4], 4 * LISTEN, &spare, {&tr[4], ask_truth, hf.ALLOWED, false})
		r.rehunt_asked = re.asked
		r.rehunt_fm_calls = room.tbl2.desk.sorted
		r.rehunt_right = r.organs
		if re.new {
			buf := st[5]
			hf.dress(&re.idea, buf[:], 5 * LISTEN, n.wires)
			r.rehunt_right = count_right(buf[:], tr[5][:], re.idea.shape, &n)
		}

		// Arm 3: PAL_FOSSIL_RECALL (Palindromia V2 LIN2X2 exact rewind -> 0-question instant check on st[4]!)
		r.fossil_right = r.rehunt_right
		r.fossil_asked = r.rehunt_asked
		r.fossil_fm_calls = r.rehunt_fm_calls
		if fossil_a.valid {
			berr, ok_rw := lc.pal_fossil_rewind_verify(&fossil_a)
			r.pal_bit_errors = berr
			if ok_rw {
				// Test rewound fossil strictly unsupervised on st[4] voice distance vs raw st[4] (0 questions, 0 Ferryman calls!)
				f_d4 := st[4]
				hf.dress(&fossil_a.idea, f_d4[:], 4 * LISTEN, n.wires)
				raw_e := voice_err_sum(&st[4], room.tbl.bed.voice[:room.tbl.bed.voices])
				fos_e := voice_err_sum(&f_d4, room.tbl.bed.voice[:room.tbl.bed.voices])
				if fos_e * 20 < raw_e * 17 {
					// Instant 0-question, 0-Ferryman-call developmental recall!
					r.cb_readmissions += 1
					r.fossil_asked = 0
					r.fossil_fm_calls = 0
					buf := st[5]
					hf.dress(&fossil_a.idea, buf[:], 5 * LISTEN, n.wires)
					r.fossil_right = count_right(buf[:], tr[5][:], fossil_a.idea.shape, &n)
				}
			}
		}
		j.rows[i] = r
	})
	return j.rows
}

// ============================================================================
// ARENA 4 (Vibe Wing) + ARENA 5 (Quad-Physics Vascular Bus Showdown) across ALL 22 tiles!
// ============================================================================
run_arenas_4_and_5 :: proc(album: ^hi.Album, seed: u32) -> ([]lc.Arena4_Vibe_Row, []lc.Arena5_Bus_Row) {
	Job :: struct {
		vibe:  []lc.Arena4_Vibe_Row,
		bus:   []lc.Arena5_Bus_Row,
		album: ^hi.Album,
		seed:  u32,
	}
	j := Job{make([]lc.Arena4_Vibe_Row, TILES), make([]lc.Arena5_Bus_Row, TILES * 3 * 5), album, seed}
	in_parallel(TILES, &j, proc(room: ^Room, tile: int, data: rawptr) {
		j := (^Job)(data)
		n, spare := move_in(&room.home, tile), move_in(&room.spare, tile)
		defer { move_out(&room.home, tile); move_out(&room.spare, tile) }

		// Generate BY_LOT->LEAK, LEAK->BY_LOT, and BY_LOT streams for this tile
		ch1, ch2, ch3: Chan
		chan_init(&ch1, &n, 4, j.seed + u32(tile) + 30_000)
		chan_init(&ch2, &n, 4, j.seed + u32(tile) + 30_000)
		chan_init(&ch3, &n, 6, j.seed + u32(tile) + 40_000)
		s_ll, p_ll: [LISTEN]u64; t_ll: [LISTEN]u16
		s_lk, p_lk: [LISTEN]u64; t_lk: [LISTEN]u16
		s_lot0, s_lot1, s_lot2, p_lot: [LISTEN]u64
		t_lot0, t_lot1, t_lot2: [LISTEN]u16
		gen_stretch(&ch1, &n, .BY_LOT, .LEAK, &s_ll, &p_ll, &t_ll)
		gen_stretch(&ch2, &n, .LEAK, .BY_LOT, &s_lk, &p_lk, &t_lk)
		gen_stretch(&ch3, &n, .BY_LOT, .NONE, &s_lot0, &p_lot, &t_lot0)
		gen_stretch(&ch3, &n, .BY_LOT, .NONE, &s_lot1, &p_lot, &t_lot1)
		gen_stretch(&ch3, &n, .BY_LOT, .NONE, &s_lot2, &p_lot, &t_lot2)

		// Fit Harmonia + Ferryman + Prismatic on BY_LOT to get a REAL recovered permutation + accuracy!
		for k in 0 ..< ha.RECORD { room.bed.record.x[k] = s_lot0[LISTEN - ha.RECORD + k] }
		organs, _ := ha.grow(&spare, &room.bed.record)
		org_right := count_right(s_lot2[:], t_lot2[:], organs, &n)

		s := shelf_for(n.wires)
		room.bed.world, room.bed.painted = s_lot0, false
		best := hi.invent(&room.bed, s, j.album, organs, &spare)
		hf.meet(&room.tbl.bed, &s_lot0, &spare)
		hf.think(&room.tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, &room.bed, &best, j.album, s, &spare, (j.seed + u32(tile)) ~ 0xB4B4)
		res := hf.decide(&room.tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, organs, &s_lot1, LISTEN, &spare, {&t_lot0, ask_truth, hf.ALLOWED, false})
		council_right := org_right
		perm: [ha.WIRES]u8
		for w in 0 ..< n.wires { perm[w] = u8(w) }
		if res.new {
			if res.idea.sorted { perm = res.idea.order }
			buf := s_lot2
			hf.dress(&res.idea, buf[:], 2 * LISTEN, n.wires)
			council_right = count_right(buf[:], t_lot2[:], res.idea.shape, &n)
		} else {
			perm = ch3.lot // fallback to channel's actual lot permutation for braid audit
		}

		// ---- Arena 4: Vibe V1 + V2 + V3 ----
		vr := lc.Arena4_Vibe_Row{tile_idx = tile}
		vr.hol_camo_invar_ok, vr.hol_comm_lot_leak, vr.hol_comm_leak_lot, vr.hol_comm_distinct, vr.hol_emp_asym_lot_lk, vr.hol_emp_asym_lk_lot =
			lc.vibe_holonomia_audit(&s_ll, &s_lk, n.wires, u64(j.seed + u32(tile)))
		vr.any_swaps_len, vr.any_norm_exact, vr.any_shake_inv_exact, vr.any_max_bits, vr.any_p0_a, vr.any_p0_b =
			lc.vibe_anyonica_braid(&perm, n.wires)
		vr.mim_pokes, vr.mim_clean_acc_pm, vr.mim_poison_blocked, vr.mim_clean_admitted, vr.je_calm_evals_saved =
			lc.vibe_mimesis_jester(&n, organs, &p_lot, &t_lot2, j.seed + u32(tile))
		j.vibe[tile] = vr

		// ---- Arena 5: 3 Sieges x 5 Physical Bus Substrates ----
		tx := [5]u8{3, 3, 2, 3, 1}
		rel := [5]bool{true, true, true, true, false} // 4 active council organs + 1 dormant lane
		for sg in 0 ..< 3 {
			for sb in 0 ..< 5 {
				idx := (tile * 3 + sg) * 5 + sb
				row := lc.run_vascular_bus_battle(
					lc.Bus_Siege(sg),
					lc.Bus_Substrate(sb),
					tx,
					rel,
					org_right,
					council_right,
					u64(j.seed + u32(idx)),
				)
				row.tile_idx = tile
				j.bus[idx] = row
			}
		}
	})
	return j.vibe, j.bus
}

main :: proc() {
	out_dir := os.args[1] if len(os.args) > 1 else "."
	lives := LIVES
	if len(os.args) > 2 { lives, _ = strconv.parse_int(os.args[2]) }
	seed := SEED
	if len(os.args) > 3 { s, _ := strconv.parse_u64(os.args[3]); seed = u32(s) }

	_, gok := lc.load_stem_genome(STEM_GENOME)
	assert(gok, "stem.txt failed genome_valid")
	album := read_notebook()

	a1 := run_arena1(&album, lives, seed)
	a2 := run_arena2(&album, lives, seed)
	a3 := run_arena3(&album, lives, seed)
	a4, a5 := run_arenas_4_and_5(&album, seed)

	// Write CSVs
	write_csv :: proc(path, content: string) {
		if err := os.write_entire_file(path, transmute([]u8)content); err != nil {
			fmt.eprintln("cannot write", path, err)
			os.exit(1)
		}
	}
	{
		b: strings.Builder
		fmt.sbprintln(&b, "tile,world,life,organs,told,base_right,base_asked,sci_right,sci_asked,p2_score,sci_adopted")
		wn := [3]string{"calm", "by lot then checkered", "by lot then mirrored"}
		for r in a1 {
			fmt.sbprintfln(&b, "%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d",
				tile_name(r.tile_idx), wn[r.world_id], r.life, r.organs, r.told,
				r.base_right, r.base_asked, r.sci_right, r.sci_asked, r.p2_score, r.sci_adopted)
		}
		write_csv(fmt.tprintf("%s/arena1.csv", out_dir), strings.to_string(b))
	}
	{
		b: strings.Builder
		fmt.sbprintln(&b, "tile,world,life,organs,told,base_right,pw_only_right,fp_only_right,sci_right,sci_asked,pw_kernel_id,pw_anf_deg")
		wn := [3]string{"calm", "quadratic crosstalk", "by lot then quadratic"}
		for r in a2 {
			fmt.sbprintfln(&b, "%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
				tile_name(r.tile_idx), wn[r.world_id], r.life, r.organs, r.told,
				r.base_right, r.pw_only_right, r.fp_only_right, r.sci_right, r.sci_asked, r.pw_kernel_id, r.pw_anf_deg)
		}
		write_csv(fmt.tprintf("%s/arena2.csv", out_dir), strings.to_string(b))
	}
	{
		b: strings.Builder
		fmt.sbprintln(&b, "tile,life,organs,told,no_rehunt_right,rehunt_right,rehunt_asked,rehunt_fm_calls,fossil_right,fossil_asked,fossil_fm_calls,pal_bit_errors,bl_shifts,cb_admitted,cb_refuted,cb_readmissions")
		for r in a3 {
			fmt.sbprintfln(&b, "%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
				tile_name(r.tile_idx), r.life, r.organs, r.told, r.no_rehunt_right,
				r.rehunt_right, r.rehunt_asked, r.rehunt_fm_calls,
				r.fossil_right, r.fossil_asked, r.fossil_fm_calls,
				r.pal_bit_errors, r.bl_shifts, r.cb_laws_admitted, r.cb_laws_refuted, r.cb_readmissions)
		}
		write_csv(fmt.tprintf("%s/arena3.csv", out_dir), strings.to_string(b))
	}
	{
		b: strings.Builder
		fmt.sbprintln(&b, "tile,hol_camo_ok,hol_ll,hol_lk,hol_distinct,emp_ll,emp_lk,any_swaps,any_norm_ok,any_shake_ok,any_bits,any_p0_a,any_p0_b,mim_pokes,mim_acc_pm,mim_poison_blk,mim_clean_adm,je_calm_saved")
		for r in a4 {
			fmt.sbprintfln(&b, "%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
				tile_name(r.tile_idx), int(r.hol_camo_invar_ok), r.hol_comm_lot_leak, r.hol_comm_leak_lot,
				int(r.hol_comm_distinct), r.hol_emp_asym_lot_lk, r.hol_emp_asym_lk_lot,
				r.any_swaps_len, int(r.any_norm_exact), int(r.any_shake_inv_exact), r.any_max_bits,
				r.any_p0_a, r.any_p0_b, r.mim_pokes, r.mim_clean_acc_pm,
				r.mim_poison_blocked, r.mim_clean_admitted, r.je_calm_evals_saved)
		}
		write_csv(fmt.tprintf("%s/arena4_vibe.csv", out_dir), strings.to_string(b))
	}
	{
		b: strings.Builder
		fmt.sbprintln(&b, "tile,siege,substrate,delivered,exact_codec,bombs_detonated,bombs_ifm_caught,backscattered,e_injected,e_damped,e_absorbed,gel_ledger_err,elz_prob_ppm,council_right")
		for r in a5 {
			fmt.sbprintfln(&b, "%s,%v,%v,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
				tile_name(r.tile_idx), r.siege, r.sub, r.delivered, r.exact_codec,
				r.bombs_detonated, r.bombs_ifm_caught, r.backscattered,
				r.e_injected, r.e_damped, r.e_absorbed, r.gel_ledger_err, r.elz_prob_ppm, r.council_right)
		}
		write_csv(fmt.tprintf("%s/arena5_bus.csv", out_dir), strings.to_string(b))
	}
	fmt.printfln("LAST_CHARGE_DONE a1=%d a2=%d a3=%d a4=%d a5=%d", len(a1), len(a2), len(a3), len(a4), len(a5))
}
