package main

import bx "../../harmonia-a002/boxes"
import toys "../../harmonia/boxes"
import ha "../../harmonia/src"
import hf "../../harmonia-friends-a001/src"
import hi "../../harmonia-invents-a001/src"
import s2 "../src"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"

HANDS :: 8
SEED :: u32(95_000_000)
OLD :: len(toys.House)
TILES :: OLD + len(bx.Tile)
LISTEN :: hf.LISTEN
NOTEBOOK :: #load("../../harmonia-invents-a001/receipts/notebook.txt", string)

House :: struct {old: toys.Home, new: bx.Home}
Room :: struct {
	bed:   hi.Bed,
	tbl:   hf.Table,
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

count_right :: proc "contextless" (x: []u64, truth: []u16, shape: ha.Shape, n: ^ha.Neighbour) -> (right: int) {
	b := ha.body_start()
	n.wake(n.inside)
	for v, t in x { w, _ := ha.together(shape, &b, n, v); right += int(w == truth[t]) }
	return
}

ask_truth :: proc "contextless" (data: rawptr, at: int) -> u16 { return (^[LISTEN]u16)(data)[at] }

// Compute live BY_LOT organs vs Harmonia+Ferryman+Prismatic accuracy for all 22 tiles,
// then execute the complete 2^3 = 8-arm x 4-siege = 704-battle vascular bus factorial!
run_s05_all_tiles :: proc(album: ^hi.Album, seed: u32) -> []s2.S05_Bus_Row {
	Job :: struct {
		rows:  []s2.S05_Bus_Row,
		album: ^hi.Album,
		seed:  u32,
		next:  int,
	}
	j := Job{make([]s2.S05_Bus_Row, TILES * 4 * 8), album, seed, 0}
	hands: [HANDS]^thread.Thread
	for &h in hands {
		h = thread.create_and_start_with_poly_data(&j, proc(j: ^Job) {
			room := new(Room); defer free(room)
			for {
				tile := sync.atomic_add(&j.next, 1)
				if tile >= TILES { return }
				n, spare := move_in(&room.home, tile), move_in(&room.spare, tile)
				defer { move_out(&room.home, tile); move_out(&room.spare, tile) }

				// Generate BY_LOT stream for this tile
				sky := ha.sky_start({"", 6, 20, 0, 0, false, 1}, &n, j.seed + u32(tile))
				d := ha.dice_from((j.seed + u32(tile)) ~ 0x5A5A_0F0F)
				lot: [ha.WIRES]u8
				for w in 0 ..< n.wires { lot[w] = u8(w) }
				for w := n.wires - 1; w > 0; w -= 1 {
					k := ha.below(&d, w + 1)
					lot[w], lot[k] = lot[k], lot[w]
				}
				st: [3][LISTEN]u64
				tr: [3][LISTEN]u16
				for s_k in 0 ..< 3 {
					for t in 0 ..< LISTEN {
						p, truth := ha.blow(&sky, &n)
						y := u64(0)
						for w in 0 ..< n.wires { y |= (p >> uint(lot[w]) & 1) << uint(w) }
						st[s_k][t], tr[s_k][t] = y, truth
					}
				}
				for k in 0 ..< ha.RECORD { room.bed.record.x[k] = st[0][LISTEN - ha.RECORD + k] }
				organs, _ := ha.grow(&spare, &room.bed.record)
				org_right := count_right(st[2][:], tr[2][:], organs, &n)

				s := shelf_for(n.wires)
				room.bed.world, room.bed.painted = st[0], false
				best := hi.invent(&room.bed, s, j.album, organs, &spare)
				hf.meet(&room.tbl.bed, &st[0], &spare)
				hf.think(&room.tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, &room.bed, &best, j.album, s, &spare, (j.seed + u32(tile)) ~ 0x5050)
				res := hf.decide(&room.tbl, {.RECIPES, .FERRYMAN, .PRISMATIC}, organs, &st[1], LISTEN, &spare, {&tr[0], ask_truth, hf.ALLOWED, false})
				council_right := org_right
				if res.new {
					buf := st[2]
					hf.dress(&res.idea, buf[:], 2 * LISTEN, n.wires)
					council_right = count_right(buf[:], tr[2][:], res.idea.shape, &n)
				}

				tx := [5]u8{3, 3, 2, 3, 1}
				rel := [5]bool{true, true, true, true, false}
				for sg in 0 ..< 4 {
					for m in 0 ..< 8 {
						idx := (tile * 4 + sg) * 8 + m
						j.rows[idx] = s2.run_s05_bus_arm(
							tile,
							s2.Bus_Siege4(sg),
							u8(m),
							tx,
							rel,
							org_right,
							council_right,
							u64(j.seed + u32(idx)),
						)
					}
				}
				free_all(context.temp_allocator)
			}
		})
	}
	for h in hands { thread.join(h); thread.destroy(h) }
	return j.rows
}

write_file_str :: proc(path, content: string) {
	if err := os.write_entire_file(path, transmute([]u8)content); err != nil {
		fmt.eprintln("cannot write", path, err)
		os.exit(1)
	}
}

main :: proc() {
	out_dir := os.args[1] if len(os.args) > 1 else "."
	album := read_notebook()

	// Stage S02: Enablement Observatory & Normalizer 3-Regime Audit
	s02 := s2.run_s02_observatory()
	{
		b: strings.Builder
		fmt.sbprintfln(&b, "d1_raw=%d d1_canon=%d d2_raw=%d d2_canon=%d d3_raw=%d d3_canon=%d",
			s02.d1_raw, s02.d1_canon, s02.d2_raw, s02.d2_canon, s02.d3_raw, s02.d3_canon)
		fmt.sbprintfln(&b, "total_d2=%d zero_stand_exact=%d order_dep_exact=%d zero_stand_tau12=%d order_dep_tau12=%d",
			s02.total_d2_targets, s02.zero_standalone_enab, s02.order_dep_enab, s02.zero_stand_tau12, s02.order_dep_tau12)
		write_file_str(fmt.tprintf("%s/s02_summary.txt", out_dir), strings.to_string(b))

		c: strings.Builder
		fmt.sbprintln(&c, "perm_id,family_id,h_dp_size,h_pd_size,overlap_full,regime_full,overlap_restr8,regime_restr8,overlap_hw_only,regime_hw_only")
		for r in s02.norm_rows {
			fmt.sbprintfln(&c, "%d,%d,%d,%d,%d,%v,%d,%v,%d,%v",
				r.perm_id, r.family_id, r.h_dp_size, r.h_pd_size,
				r.overlap_full, r.regime_full, r.overlap_restr8, r.regime_restr8, r.overlap_hw_only, r.regime_hw_only)
		}
		write_file_str(fmt.tprintf("%s/s02_normalizer.csv", out_dir), strings.to_string(c))
	}

	// Stage S03: Autonomous Developmental Discovery
	s03 := s2.run_s03_discovery()
	{
		b: strings.Builder
		fmt.sbprintln(&b, "world_idx,is_enablement,is_order_dep,learner,holdout_right,solved,c_lifecycle,found_len")
		for r in s03 {
			fmt.sbprintfln(&b, "%d,%d,%d,%v,%d,%d,%d,%d",
				r.world_idx, int(r.is_enablement), int(r.is_order_dep), r.learner,
				r.holdout_right, int(r.solved), r.c_lifecycle, r.found_len)
		}
		write_file_str(fmt.tprintf("%s/s03_discovery.csv", out_dir), strings.to_string(b))
	}

	// Stage S04: Sole-Representation Palindromia Reflection
	s04 := s2.run_s04_reflection()
	{
		b: strings.Builder
		fmt.sbprintln(&b, "trial_idx,policy,phase_a1_ok,phase_b_ok,phase_c_trap_ok,phase_a2_ok,total_cost,a2_cost,rewinds_paid,trap_rejected,pal_bit_errors")
		for r in s04 {
			fmt.sbprintfln(&b, "%d,%v,%d,%d,%d,%d,%d,%d,%d,%d,%d",
				r.trial_idx, r.policy, int(r.phase_a1_ok), int(r.phase_b_ok),
				int(r.phase_c_trap_ok), int(r.phase_a2_ok), r.total_cost, r.a2_cost,
				r.rewinds_paid, int(r.trap_rejected), r.pal_bit_errors)
		}
		write_file_str(fmt.tprintf("%s/s04_reflection.csv", out_dir), strings.to_string(b))
	}

	// Stage S05: Complete 2^3 = 8-Arm Vascular Bus Factorial across 22 real tiles x 4 sieges
	s05 := run_s05_all_tiles(&album, SEED)
	{
		b: strings.Builder
		fmt.sbprintln(&b, "tile,siege,mask_vce,delivered,bombs_detonated,bombs_ifm,backscattered,e_injected,e_damped,gel_ledger_err,elz_prob_ppm,council_right")
		for r in s05 {
			fmt.sbprintfln(&b, "%s,%v,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
				tile_name(r.tile_idx), r.siege, r.mask_vce, r.delivered, r.bombs_detonated,
				r.bombs_ifm, r.backscattered, r.e_injected, r.e_damped, r.gel_ledger_err,
				r.elz_prob_ppm, r.council_right)
		}
		write_file_str(fmt.tprintf("%s/s05_bus_factorial.csv", out_dir), strings.to_string(b))
	}
	fmt.printfln("SHTUKA_II_DONE s02_d2=%d s03=%d s04=%d s05=%d", s02.d2_canon, len(s03), len(s04), len(s05))
}
