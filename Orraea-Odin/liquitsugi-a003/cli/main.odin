package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import lk3 "../src"
import lk2 "../../liquitsugi-a002/src"
import lk1 "../../liquitsugi-a001/src"
import qk1 "../../quantsugi-a001/src"
import qk2 "../../quantsugi-a002/src"
import qk3 "../../quantsugi-a003/src"

make_picture :: proc(seed: u64, out: ^qk1.Qk_Fano_Picture) {
	r := seed
	for i in 0 ..< lk1.CELLS {
		z := qk1.qk_rand(&r)
		out[i] = {u8(z), u8(z >> 8), u8(z >> 16)}
	}
}

teach_hot :: proc(c: ^lk3.Lk3_Hot_Canvas, code: ^qk1.Gf16_Code, target: ^qk1.Qk_Fano_Picture, journal: ^lk3.Lk3_Cold_Journal) -> (ticks: u64, woke: bool) {
	t0 := c.tick
	for pass in 0 ..< 8 {
		for i in 0 ..< lk1.CELLS {
			_, ev := lk3.lk3_observe_cell(c, code, i, target[i], journal)
			if ev == .VERNALIS_WAKE { woke = true }
			if c.sheet_phase == .CRYSTAL && c.work_rgb == target^ { return c.tick - t0, woke }
		}
		_ = pass
	}
	return c.tick - t0, woke
}

main :: proc() {
	out_path := "C:\\orraea-odin-target\\liquitsugi-a003\\liquitsugi-a003-results.json"
	journal_path := "C:\\orraea-odin-target\\liquitsugi-a003\\cold_journal.lkj3"
	if len(os.args) > 1 { out_path = os.args[1] }
	if len(os.args) > 2 { journal_path = os.args[2] }

	code := new(qk1.Gf16_Code)
	sched := new(qk2.Fano_Chromatic_Schedule)
	inc := new(qk3.Qk3_Cell_Incidence)
	pic_a := new(qk1.Qk_Fano_Picture); pic_b := new(qk1.Qk_Fano_Picture); pic_c := new(qk1.Qk_Fano_Picture); pic_a_edit := new(qk1.Qk_Fano_Picture)
	defer { free(code); free(sched); free(inc); free(pic_a); free(pic_b); free(pic_c); free(pic_a_edit) }

	qk1.gf16_code_init(code)
	qk2.qk2_build_fano_chromatic_schedule(sched)
	qk3.qk3_build_incidence(inc)

	make_picture(0xAAAA_0001, pic_a); make_picture(0xBBBB_0002, pic_b); make_picture(0xCCCC_0003, pic_c)
	pic_a_edit^ = pic_a^
	for dy in 0 ..< 4 { for dx in 0 ..< 4 { pic_a_edit[qk1.cell_index(10 + dx, 10 + dy)] = {0xE8, 0xB8, 0x30} } }

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "liquitsugi-a003",`)
	fmt.sbprintln(&b, `  "predecessor": "liquitsugi-a002",`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)

	// L3-1: Stuck-Black Flicker Sweep (0..25%) — head-to-head a003 vs frozen a002!
	pcts := [6]int{0, 5, 10, 15, 20, 25}
	thresh := [6]u64{0, 13, 26, 38, 51, 64} // out of 256
	c3 := new(lk3.Lk3_Hot_Canvas); c2 := new(lk2.Lk2_Hot_Canvas)
	defer { free(c3); free(c2) }

	fmt.sbprintln(&b, `  "l3_1_stuck_black_sweep": [`)
	a3_tot_false := u32(0); a3_tot_welded := u32(0)
	a2_tot_false := u32(0); a2_tot_welded := u32(0)
	for pct, pi in pcts {
		th := thresh[pi]
		// a003
		lk3.lk3_hot_init(c3); lk3.lk3_hot_load_crystal(c3, code, pic_a)
		rng3 := u64(0xF1C4_0000 + pct * 997)
		for tick in 0 ..< 4000 {
			cell := tick & 63
			obs := pic_a[cell]
			if (qk1.qk_rand(&rng3) & 255) < th { obs = {0, 0, 0} }
			lk3.lk3_observe_cell(c3, code, cell, obs)
		}
		f3 := c3.metrics.local_melts
		w3_before := c3.metrics.gold_seams_welded
		for round in 0 ..< 40 {
			for k in 0 ..< 4 {
				cell := qk1.cell_index(12 + (k & 1), 12 + (k >> 1))
				obs := [3]u8{0xE8, 0xB8, 0x30}
				if (qk1.qk_rand(&rng3) & 255) < th { obs = {0, 0, 0} }
				lk3.lk3_observe_cell(c3, code, cell, obs)
			}
			_ = round
		}
		w3 := c3.metrics.gold_seams_welded - w3_before

		// a002 head-to-head on exact same RNG stream
		lk2.lk2_hot_init(c2); lk2.lk2_hot_load_crystal(c2, code, pic_a)
		rng2 := u64(0xF1C4_0000 + pct * 997)
		for tick in 0 ..< 4000 {
			cell := tick & 63
			obs := pic_a[cell]
			if (qk1.qk_rand(&rng2) & 255) < th { obs = {0, 0, 0} }
			lk2.lk2_observe_cell(c2, code, cell, obs)
		}
		f2 := c2.metrics.local_melts
		w2_before := c2.metrics.gold_seams_welded
		for round in 0 ..< 40 {
			for k in 0 ..< 4 {
				cell := qk1.cell_index(12 + (k & 1), 12 + (k >> 1))
				obs := [3]u8{0xE8, 0xB8, 0x30}
				if (qk1.qk_rand(&rng2) & 255) < th { obs = {0, 0, 0} }
				lk2.lk2_observe_cell(c2, code, cell, obs)
			}
			_ = round
		}
		w2 := c2.metrics.gold_seams_welded - w2_before

		a3_tot_false += f3; a3_tot_welded += w3
		a2_tot_false += f2; a2_tot_welded += w2
		comma := "," if pi < len(pcts) - 1 else ""
		fmt.sbprintf(&b, "    {{\"pct\":%d,\"a3_false\":%d,\"a3_welded\":%d,\"a2_false\":%d,\"a2_welded\":%d}}%s\n",
			pct, f3, w3, f2, w2, comma)
	}
	fmt.sbprintln(&b, "  ],")

	// L3-2: Full Lifecycle + LKJ3 SHA-256 Disk Durability + Ring Compaction (300+ events) + Weight-5 Forgery Catch
	j := new(lk3.Lk3_Cold_Journal); j_disk := new(lk3.Lk3_Cold_Journal)
	buf := make([]u8, 65536)
	defer { free(j); free(j_disk); delete(buf) }
	lk3.lk3_hot_init(c3); lk3.lk3_journal_init(j)
	lk3.lk3_hot_load_crystal(c3, code, pic_a, j)
	t_b, _ := teach_hot(c3, code, pic_b, j)
	t_c, _ := teach_hot(c3, code, pic_c, j)
	t_wa, wa := teach_hot(c3, code, pic_a, j)
	t_wb, wb := teach_hot(c3, code, pic_b, j)

	// Serialize LKJ3 -> disk -> deserialize -> verify -> cold-start restore
	t_ser := time.now()
	n_bytes, st_ser := lk3.lk3_journal_serialize(j, buf)
	ser_us := time.duration_microseconds(time.since(t_ser))
	_ = os.write_entire_file(journal_path, buf[:n_bytes])
	disk_bytes, read_err := os.read_entire_file_from_path(journal_path, context.allocator)
	defer delete(disk_bytes)
	t_des := time.now()
	st_des := lk3.lk3_journal_deserialize(disk_bytes, j_disk) if read_err == nil else lk3.Lk3_Journal_Status.ERR_TRUNCATED
	des_us := time.duration_microseconds(time.since(t_des))

	c_cold := new(lk3.Lk3_Hot_Canvas); defer free(c_cold)
	rest_ok, rest_slots, _ := lk3.lk3_hot_restore_from_cold(c_cold, j_disk)
	_, cold_wa := teach_hot(c_cold, code, pic_a, nil)
	_, cold_wb := teach_hot(c_cold, code, pic_b, nil)
	_, cold_wc := teach_hot(c_cold, code, pic_c, nil)

	// 1-bit disk tamper -> ERR_BAD_SHA256
	tamper_copy := make([]u8, len(disk_bytes)); defer delete(tamper_copy)
	copy(tamper_copy, disk_bytes)
	tamper_copy[lk3.LKJ3_HEADER_BYTES + 12] ~= 1
	st_tamper := lk3.lk3_journal_deserialize(tamper_copy, j_disk)

	// Physical 12x12 SCRIBBLE heal via QUANTSUGI-A003 + weight-5 forgery catch
	rng_sc := u64(0x5C81_B001)
	for dy in 0 ..< 12 {
		for dx in 0 ..< 12 {
			cell := qk1.cell_index(8 + dx, 8 + dy)
			z := qk1.qk_rand(&rng_sc)
			for m in 0 ..< qk1.MEMBERS { c_cold.sheet[cell].v[m] = u8(z >> uint((m & 3) * 8)) }
		}
	}
	end_heal, _ := lk3.lk3_heal_physical_damage(c_cold, code, sched, inc)
	heal_ok := (end_heal == .WHOLE_VERIFIED && c_cold.work_rgb == pic_c^)

	delta := qk1.gf16_encode_nibbles(code, 5, 0, 0)
	for m in 0 ..< qk1.MEMBERS { if delta[m] != 0 { c_cold.sheet[qk1.fano_cell_of(0, m)].v[m] ~= delta[m] } }
	end_forg, _ := lk3.lk3_heal_physical_damage(c_cold, code, sched, inc)
	forg_caught := (end_forg == .WHOLE_FORGED_REFUSED)

	// Unbounded compaction stress test (300 events past 128 cap)
	j_ring := new(lk3.Lk3_Cold_Journal); defer free(j_ring)
	lk3.lk3_journal_init(j_ring)
	all_app_ok := true
	for k in 0 ..< 300 {
		r := lk1.Lk_Receipt_64{tick = u64(k + 1), canvas_digest = lk1.lk_picture_digest(pic_a)}
		lk1.lk_receipt_seal(&r, j_ring.head_root)
		if !lk3.lk3_journal_append(j_ring, lk1.Lk_Journal_Entry{receipt = r}) { all_app_ok = false }
	}

	fmt.sbprintf(&b, "  \"l3_summary\": {{\"hot_bytes\":%d,\"lkj3_bytes\":%d,\"a3_tot_false\":%d,\"a3_tot_welded\":%d,\"a2_tot_false\":%d,\"a2_tot_welded\":%d,\"t_b\":%d,\"t_c\":%d,\"t_wa\":%d,\"t_wb\":%d,\"wakes_ok\":%s,\"cold_restore_ok\":%s,\"cold_slots\":%d,\"cold_wakes_abc\":[%s,%s,%s],\"ser_ok\":%s,\"des_ok\":%s,\"tamper_sha256_rejected\":%s,\"ram_12x12_heal_ok\":%s,\"weight5_ram_forgery_caught\":%s,\"ring_300_ok\":%s,\"ring_compactions\":%d}},\n",
		size_of(lk3.Lk3_Hot_Canvas), n_bytes, a3_tot_false, a3_tot_welded, a2_tot_false, a2_tot_welded,
		t_b, t_c, t_wa, t_wb,
		"true" if (wa && wb) else "false",
		"true" if rest_ok else "false", rest_slots,
		"true" if cold_wa else "false", "true" if cold_wb else "false", "true" if cold_wc else "false",
		"true" if st_ser == .OK else "false", "true" if st_des == .OK else "false",
		"true" if st_tamper == .ERR_BAD_SHA256 else "false",
		"true" if heal_ok else "false", "true" if forg_caught else "false",
		"true" if all_app_ok else "false", j_ring.compactions)
	fmt.sbprintf(&b, "  \"l3_timing_us\": {{\"ser_us\":%.1f,\"des_us\":%.1f}}\n", ser_us, des_us)
	fmt.sbprintln(&b, "}")

	if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil { os.exit(1) }
	fmt.printf("[LIQUITSUGI-A003] hot=%d B | LKJ3=%d B | stuck-black false=%d (a002=%d) | welded=%d/24 (a002=%d/24) | wake=%d/%d | ram12x12=%v | wt5_caught=%v | ring300=%v (comp=%d)\n",
		size_of(lk3.Lk3_Hot_Canvas), n_bytes, a3_tot_false, a2_tot_false, a3_tot_welded, a2_tot_welded, t_wa, t_wb, heal_ok, forg_caught, all_app_ok, j_ring.compactions)
}
