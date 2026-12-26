package paladin_cli

import "core:fmt"
import "core:mem"
import "core:os"
import "core:reflect"
import "core:slice"
import "core:strings"
import "core:time"
import paladin "../src"
import gates "../gates"
import cold "../cold"

// Modes:
//   (default)       every gate, one real receipt from each organ through the cold store, JSON result
//   --byte-flip     damage one byte of the cold store; exits 4 when loading refuses it, as it must
//   --tamper-sweep  the same for every byte of both files
//   --timing        speed of each organ
Mode :: enum { Gates, Byte_Flip, Tamper_Sweep, Timing }

RECEIPTS :: 5

main :: proc() {
	out_dir := "."
	mode := Mode.Gates
	for i := 1; i < len(os.args); i += 1 {
		switch os.args[i] {
		case "--out-dir":
			i += 1
			if i == len(os.args) { fail("--out-dir needs a folder") }
			out_dir = os.args[i]
		case "--byte-flip":    mode = .Byte_Flip
		case "--tamper-sweep": mode = .Tamper_Sweep
		case "--timing":       mode = .Timing
		case:                  fail(fmt.tprintf("unknown argument %q", os.args[i]))
		}
	}
	if !os.exists(out_dir) && os.make_directory_all(out_dir) != nil { fail("cannot create the output folder") }
	t := new(gates.Tables)
	defer free(t)
	gates.tables_init(t)
	switch mode {
	case .Gates:        run_gates(t, out_dir)
	case .Byte_Flip:    byte_flip(t, out_dir)
	case .Tamper_Sweep: tamper_sweep(t, out_dir)
	case .Timing:       timing(t, out_dir)
	}
}

fail :: proc(message: string) -> ! {
	fmt.eprintln("PALADIN ERROR:", message)
	os.exit(1)
}

write :: proc(dir, name, text: string) {
	if os.write_entire_file(fmt.tprintf("%s/%s", dir, name), transmute([]u8)text) != nil { fail(fmt.tprintf("cannot write %s", name)) }
}

// One receipt from each organ, sealed into a chain
sample_receipts :: proc(t: ^gates.Tables) -> (list: [RECEIPTS]paladin.Paladin_Receipt_64) {
	_, list[0] = paladin.bch64_repair_blind(&t.bch, gates.W6 ~ (1 << 9) ~ (1 << 40))
	truth := t.bb.col_syns[7]
	check := truth & -truth
	_, first := paladin.bb72_decode_2layer_guarded(&t.bb, truth ~ check, true)
	_, list[1] = paladin.bb72_resolve_recheck(&t.bb, first, truth)
	_, list[2] = paladin.lattice_stabilize_8d({9, -2, 1, 0, -1, 2, 0, -1}, .E8_L2, 3)
	_, list[3] = paladin.stream_window_repair_u64(0, 0xF0, 0, 0, 0, 0, 0)
	state, wait := paladin.morph_migrate_rm16_g1_to_g2(&t.rm, paladin.RM16_L1[1] ~ paladin.RM16_G1[1] ~ 8, true)
	_, list[4] = paladin.morph_discharge_ledger(&t.rm, state, wait, paladin.RM16_G1[1])
	root: u64 = 0
	for &r, i in list {
		paladin.receipt_seal(&r, u64(i + 1), root)
		root = r.origin_root
	}
	return list
}

run_gates :: proc(t: ^gates.Tables, out_dir: string) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	before := track.total_allocation_count
	sink: u64 = 0
	for i in 0..<10_000 { for organ in paladin.Paladin_Organ { sink = sink * 31 + operate(t, organ, i) } }
	hot_allocs := track.total_allocation_count - before

	r := gates.run(t)
	ok := gates.passed(r)

	sent := sample_receipts(t)
	cold_dir := fmt.tprintf("%s/cold", out_dir)
	if !cold.store(cold_dir, sent[:]) { fail("cannot write the cold store") }
	back, loaded := cold.load(cold_dir, RECEIPTS)
	round_trip := loaded && slice.equal(back, sent[:])
	delete(back)
	leaks, bad_frees := len(track.allocation_map), len(track.bad_free_array)
	ok[0] &&= hot_allocs == 0 && leaks == 0 && bad_frees == 0 && round_trip

	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "{{\n  \"package\": \"paladin-a001\",\n")
	for f in reflect.struct_fields_zipped(gates.Report) {
		fmt.sbprintf(&b, "  \"%s\": %d,\n", f.name, reflect.struct_field_value(r, f).(int))
	}
	fmt.sbprintf(&b, "  \"hot_path_ops\": 50000,\n  \"hot_path_allocations\": %d,\n  \"leaks\": %d,\n  \"bad_frees\": %d,\n", hot_allocs, leaks, bad_frees)
	fmt.sbprintf(&b, "  \"cold_round_trip\": %v,\n  \"sink_checksum\": %d,\n  \"receipts\": [", round_trip, sink)
	for rc, i in sent {
		raw := transmute([64]u8)rc
		fmt.sbprintf(&b, "%s\n    \"", "," if i > 0 else "")
		for x in raw { fmt.sbprintf(&b, "%02x", x) }
		strings.write_string(&b, "\"")
	}
	strings.write_string(&b, "\n  ],\n  \"e8_samples\": [")
	rng := gates.Rng{77}
	for i in 0..<200 {
		x: [8]i32
		for &c in x { c = i32(gates.below(&rng, 128)) - 64 }
		y, d := paladin.decode_e8_scaled(x, 3)
		fmt.sbprintf(&b, "%s\n    [", "," if i > 0 else "")
		for c in x { fmt.sbprintf(&b, "%d, ", c) }
		for c in y { fmt.sbprintf(&b, "%d, ", c) }
		fmt.sbprintf(&b, "%d]", d)
	}
	all := true
	strings.write_string(&b, "\n  ]")
	for g, i in ok {
		fmt.sbprintf(&b, ",\n  \"pa_g%d\": %v", i, g)
		all &&= g
	}
	strings.write_string(&b, "\n}\n")
	write(out_dir, "paladin_run_raw.json", strings.to_string(b))
	fmt.printf("PALADIN_A001_GATES g0=%v g1=%v g2=%v g3=%v g4=%v g5=%v\n", ok[0], ok[1], ok[2], ok[3], ok[4], ok[5])
	if !all { os.exit(3) }
}

byte_flip :: proc(t: ^gates.Tables, out_dir: string) {
	sent := sample_receipts(t)
	dir := fmt.tprintf("%s/cold_flip", out_dir)
	if !cold.store(dir, sent[:]) { fail("cannot write the cold store") }
	path := fmt.tprintf("%s/%s", dir, cold.IMAGE_NAME)
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil { fail("cannot read the cold store back") }
	data[len(data) >> 1] ~= 1
	if os.write_entire_file(path, data) != nil { fail("cannot damage the cold store") }
	_, loaded := cold.load(dir, RECEIPTS, context.temp_allocator)
	fmt.printf("COLD_H_BYTE_FLIP_REFUSED=%v\n", !loaded)
	os.exit(1 if loaded else 4)
}

tamper_sweep :: proc(t: ^gates.Tables, out_dir: string) {
	sent := sample_receipts(t)
	dir := fmt.tprintf("%s/cold_sweep", out_dir)
	if !cold.store(dir, sent[:]) { fail("cannot write the cold store") }
	tried, missed := 0, 0
	for name in ([2]string{cold.IMAGE_NAME, cold.MANIFEST_NAME}) {
		path := strings.clone(fmt.tprintf("%s/%s", dir, name))
		data, err := os.read_entire_file(path, context.allocator)
		if err != nil { fail("cannot read the cold store back") }
		for i in 0..<len(data) {
			data[i] ~= 1
			if os.write_entire_file(path, data) != nil { fail("cannot damage the cold store") }
			back, loaded := cold.load(dir, RECEIPTS, context.temp_allocator)
			tried += 1
			if loaded {
				missed += 1
				fmt.printf("MISSED %s byte %d, receipts still equal: %v\n", name, i, slice.equal(back, sent[:]))
			}
			data[i] ~= 1
			free_all(context.temp_allocator)
			dir = fmt.tprintf("%s/cold_sweep", out_dir)
		}
		if os.write_entire_file(path, data) != nil { fail("cannot restore the cold store") }
	}
	fmt.printf("COLD_H_TAMPER_SWEEP tried=%d missed=%d\n", tried, missed)
	if missed != 0 { os.exit(1) }
}

// One call of an organ on an input that changes with i. Returns something that depends on the whole answer.
operate :: #force_inline proc(t: ^gates.Tables, organ: paladin.Paladin_Organ, i: int) -> u64 {
	x := u64(i) * 0x9E3779B97F4A7C15
	switch organ {
	case .BCH64:
		out, r := paladin.bch64_repair_blind(&t.bch, gates.W6 ~ (u64(1) << (x >> 58)) ~ (u64(1) << ((x >> 40) & 63)))
		return out ~ u64(r.status)
	case .BB72:
		a, b := (x >> 32) & 63, (x >> 40) & 63
		truth := t.bb.col_syns[a] ~ t.bb.col_syns[b]
		_, first := paladin.bb72_decode_2layer_guarded(&t.bb, truth ~ (u64(1) << ((x >> 48) & 31)), true)
		e, r := paladin.bb72_resolve_recheck(&t.bb, first, truth)
		return e.lo ~ u64(e.hi) ~ u64(r.status)
	case .LATTICE:
		v: [8]i32
		for k in 0..<8 { v[k] = i32((x >> u32(k * 7)) & 127) - 64 }
		out, r := paladin.lattice_stabilize_8d(v, .E8_L2, 3)
		return u64(u32(out[0])) ~ (u64(u32(out[7])) << 20) ~ r.error_witness_u64
	case .STREAM:
		u := [4]u64{x, x * 3, x * 5, x * 7}
		out, r := paladin.stream_window_repair_u64(u[0], u[1] ~ (x | 1), u[2], u[3],
			paladin.stream_parity_p(u[1], u[0]), paladin.stream_parity_p(u[2], u[1]), paladin.stream_parity_q(u[3], u[1]))
		return out ~ u64(r.status)
	case .MORPH:
		out, r := paladin.morph_migrate_16_to_64(&t.rm, &t.p, t.rm.g1_all[x >> 59] ~ (u16(1) << ((x >> 40) & 15)), true)
		return out ~ u64(r.status)
	}
	return 0
}

timing :: proc(t: ^gates.Tables, out_dir: string) {
	BATCH, SAMPLES :: 1024, 2001
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "{\n  \"unit\": \"picoseconds per call, over batches of 1024 calls\"")
	sink: u64 = 0
	times: [SAMPLES]i64
	for organ in paladin.Paladin_Organ {
		for &sample in times {
			start := time.tick_now()
			for i in 0..<BATCH { sink = sink * 31 + operate(t, organ, i) }
			sample = (time.duration_nanoseconds(time.tick_since(start)) * 1000) >> 10
		}
		slice.sort(times[:])
		p50, p95 := times[SAMPLES >> 1], times[(SAMPLES * 243) >> 8]
		fmt.sbprintf(&b, ",\n  \"%v\": {{\"p50_ps\": %d, \"p95_ps\": %d}}", organ, p50, p95)
		fmt.printf("%-8v p50 %6d ps  p95 %6d ps\n", organ, p50, p95)
	}
	fmt.sbprintf(&b, ",\n  \"sink\": %d\n}}\n", sink)
	write(out_dir, "paladin_timing.json", strings.to_string(b))
}
