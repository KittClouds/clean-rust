package lst_cli

import "core:fmt"
import "core:mem"
import "core:os"
import "core:reflect"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import chr "../../chronocyte/src"
import cold "../cold"
import experiment "../experiment"
import gates "../gates"
import lst "../src"

// Modes:
//   (default)       every gate, the lifecycle's journal through the cold store, JSON result
//   --byte-flip     damage one byte of the cold store; exits 4 when loading refuses it, as it must
//   --tamper-sweep  the same for every byte of both files
//   --timing        speed of the operations named in the charter, and of lst-a002's ticks
//   --load-cold FOLDER COUNT        reads a journal that another version stored
//   --experiment NOISE FROM COUNT   the six arms on COUNT streams per scenario; writes streams_NOISE.csv
Mode :: enum { Gates, Byte_Flip, Tamper_Sweep, Timing, Experiment, Load_Cold }

HOT_TICKS :: 10_000

main :: proc() {
	out_dir := "."
	mode := Mode.Gates
	numbers: [3]int
	cold_from: string
	for i := 1; i < len(os.args); i += 1 {
		switch os.args[i] {
		case "--out-dir":
			i += 1
			if i == len(os.args) { fail("--out-dir needs a folder") }
			out_dir = os.args[i]
		case "--byte-flip":    mode = .Byte_Flip
		case "--tamper-sweep": mode = .Tamper_Sweep
		case "--timing":       mode = .Timing
		case "--load-cold":
			mode = .Load_Cold
			i += 2
			if i >= len(os.args) { fail("--load-cold needs a folder and a count") }
			cold_from = os.args[i - 1]
			ok: bool
			if numbers[0], ok = strconv.parse_int(os.args[i], 10); !ok { fail("--load-cold needs a count") }
		case "--experiment":
			mode = .Experiment
			for &n in numbers {
				i += 1
				ok := i < len(os.args)
				if ok { n, ok = strconv.parse_int(os.args[i], 10) }
				if !ok || n < 0 { fail("--experiment needs three numbers") }
			}
		case:                  fail(fmt.tprintf("unknown argument %q", os.args[i]))
		}
	}
	if !os.exists(out_dir) && os.make_directory_all(out_dir) != nil { fail("cannot create the output folder") }
	switch mode {
	case .Gates:        run_gates(out_dir)
	case .Byte_Flip:    byte_flip(out_dir)
	case .Tamper_Sweep: tamper_sweep(out_dir)
	case .Timing:       timing(out_dir)
	case .Load_Cold:
		journal, ok := cold.load(cold_from, numbers[0], context.temp_allocator)
		if !ok { fail("the stored journal was refused") }
		c: lst.Lst_Cell_640
		dropped := lst.lst_restore(&c, journal)
		fmt.printf("COLD_H_FOREIGN_JOURNAL receipts=%d rules_restored=%d dropped=%d\n", len(journal), c.shelter_len, dropped)
	case .Experiment:
		b := strings.builder_make()
		experiment.run(&b, numbers[0], u64(numbers[1]), u64(numbers[2]))
		write(out_dir, fmt.tprintf("streams_%d.csv", numbers[0]), strings.to_string(b))
		fmt.printf("EXPERIMENT noise=%d streams_per_scenario=%d\n", numbers[0], numbers[2])
	}
}

fail :: proc(message: string) -> ! {
	fmt.eprintln("LST ERROR:", message)
	os.exit(1)
}

write :: proc(dir, name, text: string) {
	if os.write_entire_file(fmt.tprintf("%s/%s", dir, name), transmute([]u8)text) != nil { fail(fmt.tprintf("cannot write %s", name)) }
}

run_gates :: proc(out_dir: string) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	before := track.total_allocation_count
	sink: u64 = 0
	bench := bench_init()
	for i in 0..<HOT_TICKS { for op in Op { sink = sink * 31 + operate(&bench, op, i) } }
	hot_allocs := track.total_allocation_count - before

	sealed: gates.Journal
	r := gates.run(&sealed)
	ok := gates.passed(r)

	journal := sealed.items[:sealed.len]
	cold_dir := fmt.tprintf("%s/cold", out_dir)
	if !cold.store(cold_dir, journal) { fail("cannot write the cold store") }
	back, loaded := cold.load(cold_dir, len(journal))
	round_trip := loaded && slice.equal(back, journal)
	delete(back)
	leaks, bad_frees := len(track.allocation_map), len(track.bad_free_array)
	ok[0] &&= hot_allocs == 0 && leaks == 0 && bad_frees == 0 && round_trip && sealed.len == sealed.total

	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "{\n  \"package\": \"lst-a003\",\n")
	for f in reflect.struct_fields_zipped(gates.Report) {
		fmt.sbprintf(&b, "  \"%s\": %d,\n", f.name, reflect.struct_field_value(r, f).(int))
	}
	fmt.sbprintf(&b, "  \"warm_allocs_10k\": %d,\n  \"leaks\": %d,\n  \"bad_frees\": %d,\n", hot_allocs, leaks, bad_frees)
	fmt.sbprintf(&b, "  \"cold_round_trip\": %v,\n  \"journal_sealed\": %d,\n  \"sink_checksum\": %d,\n  \"journal\": [", round_trip, sealed.total, sink)
	for rc, i in journal {
		raw := transmute([64]u8)rc
		fmt.sbprintf(&b, "%s\n    \"", "," if i > 0 else "")
		for x in raw { fmt.sbprintf(&b, "%02x", x) }
		strings.write_string(&b, "\"")
	}
	// compiled crystals as [op, a, b, c] rows, so the oracle can run the programs itself
	strings.write_string(&b, "\n  ],\n  \"programs\": [")
	for rule, i in ([5]u64{0x9669_9669_9669_9669, gates.LAW_A, gates.LAW_B, gates.LAW_C, gates.LAW_D}) {
		prog := chr.chr_robdd_compile_hillclimb(rule)
		fmt.sbprintf(&b, "%s\n    {{\"rule\": %d, \"root\": %d, \"gates\": [", "," if i > 0 else "", rule, prog.root)
		for g, k in prog.ins[:prog.n_ins] { fmt.sbprintf(&b, "%s[%d, %d, %d, %d]", ", " if k > 0 else "", g.op, g.a, g.b, g.c) }
		strings.write_string(&b, "]}")
	}
	all := true
	strings.write_string(&b, "\n  ]")
	for g, i in ok {
		if i < 6 { fmt.sbprintf(&b, ",\n  \"lst_g%d\": %v", i, g) } else { fmt.sbprintf(&b, ",\n  \"lst_repairs\": %v", g) }
		all &&= g
	}
	strings.write_string(&b, "\n}\n")
	write(out_dir, "lst_run_raw.json", strings.to_string(b))
	fmt.printf("LST_A003_GATES g0=%v g1=%v g2=%v g3=%v g4=%v g5=%v repairs=%v\n", ok[0], ok[1], ok[2], ok[3], ok[4], ok[5], ok[6])
	if !all { os.exit(3) }
}

sample_journal :: proc(j: ^gates.Journal) -> []lst.Lst_Receipt_64 {
	gates.lifecycle(20261223, j)
	return j.items[:j.len]
}

byte_flip :: proc(out_dir: string) {
	j: gates.Journal
	sent := sample_journal(&j)
	dir := fmt.tprintf("%s/cold_flip", out_dir)
	if !cold.store(dir, sent) { fail("cannot write the cold store") }
	path := fmt.tprintf("%s/%s", dir, cold.IMAGE_NAME)
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil { fail("cannot read the cold store back") }
	if _, intact := cold.load(dir, len(sent), context.temp_allocator); !intact { fail("the undamaged store does not load") }
	data[len(data) >> 1] ~= 1
	if os.write_entire_file(path, data) != nil { fail("cannot damage the cold store") }
	_, loaded := cold.load(dir, len(sent), context.temp_allocator)
	fmt.printf("COLD_H_BYTE_FLIP_REFUSED=%v\n", !loaded)
	os.exit(1 if loaded else 4)
}

tamper_sweep :: proc(out_dir: string) {
	j: gates.Journal
	sent := sample_journal(&j)
	dir := strings.clone(fmt.tprintf("%s/cold_sweep", out_dir))
	if !cold.store(dir, sent) { fail("cannot write the cold store") }
	tried, missed := 0, 0
	for name in ([2]string{cold.IMAGE_NAME, cold.MANIFEST_NAME}) {
		path := strings.clone(fmt.tprintf("%s/%s", dir, name))
		data, err := os.read_entire_file(path, context.allocator)
		if err != nil { fail("cannot read the cold store back") }
		for i in 0..<len(data) {
			data[i] ~= 1
			if os.write_entire_file(path, data) != nil { fail("cannot damage the cold store") }
			_, loaded := cold.load(dir, len(sent), context.temp_allocator)
			tried += 1
			if loaded {
				missed += 1
				fmt.printf("MISSED %s byte %d\n", name, i)
			}
			data[i] ~= 1
			free_all(context.temp_allocator)
		}
		if os.write_entire_file(path, data) != nil { fail("cannot restore the cold store") }
	}
	_, intact := cold.load(dir, len(sent), context.temp_allocator)
	fmt.printf("COLD_H_TAMPER_SWEEP tried=%d missed=%d restored_loads=%v\n", tried, missed, intact)
	if missed != 0 || !intact { os.exit(1) }
}

Op :: enum { CRYSTAL_TICK, COMPLEX_LIQUID, PALADIN_E8_ARMOR, CHRONOCYTE_ROBDD64, LIQUID_TICK, CRYSTAL_TICK_NOISY }

Bench :: struct {
	crystal, noisy, liquid, envelope: lst.Lst_Cell_640,
	prog:                      chr.Chr_Pins6_Prog,
}

bench_init :: proc() -> (b: Bench) {
	for c in ([3]^lst.Lst_Cell_640{&b.crystal, &b.liquid, &b.envelope}) { lst.lst_cell_init(c) }
	lst.lst_load_crystal(&b.crystal, gates.LAW_A, 0xFFFF)
	lst.lst_cell_init(&b.noisy)
	lst.lst_load_crystal(&b.noisy, gates.LAW_A, 0xFFFF)
	b.prog = chr.chr_robdd_compile_hillclimb(gates.LAW_A)
	return b
}

// One call on an input that changes with i. Returns something that depends on the answer.
operate :: #force_inline proc(b: ^Bench, op: Op, i: int) -> u64 {
	x := u64(i) * 0x9E3779B97F4A7C15
	addr := u8(x >> 60)
	switch op {
	case .CRYSTAL_TICK: // correct labels, so the cell stays frozen
		out, status := lst.lst_tick(&b.crystal, addr, .ONE if (gates.LAW_A >> addr) & 1 == 1 else .ZERO)
		return u64(out) ~ u64(status)
	case .COMPLEX_LIQUID:
		lst.lst_liquid_step(&b.envelope, 1 if addr & 1 == 1 else -1)
		return u64(u16(b.envelope.re[7]))
	case .PALADIN_E8_ARMOR:
		v: [8]i32
		for k in 0..<8 { v[k] = i32((x >> u32(k * 7)) & 15) - 8 }
		y, status := lst.lst_armor(v)
		return u64(u32(y[0])) ~ u64(status)
	case .CHRONOCYTE_ROBDD64:
		return chr.chr_eval_pins6(&b.prog, {x, x << 7, x << 13, x << 23, x << 31, x << 41})
	case .LIQUID_TICK: // random labels, so the cell never freezes
		out, status := lst.lst_tick(&b.liquid, addr, .ONE if (x >> 40) & 1 == 1 else .ZERO)
		return u64(out) ~ u64(status)
	case .CRYSTAL_TICK_NOISY: // one label in 16 wrong: counters move, and an address sometimes melts
		seen := (gates.LAW_A >> addr) & 1 ~ u64((x >> 40) & 15 == 0)
		out, status := lst.lst_tick(&b.noisy, addr, .ONE if seen == 1 else .ZERO)
		return u64(out) ~ u64(status)
	}
	return 0
}

timing :: proc(out_dir: string) {
	BATCH, SAMPLES :: 1024, 2001
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "{\n  \"unit\": \"picoseconds per call, over batches of 1024 calls\"")
	bench := bench_init()
	sink: u64 = 0
	times: [SAMPLES]i64
	for op in Op {
		for &sample in times {
			start := time.tick_now()
			for i in 0..<BATCH { sink = sink * 31 + operate(&bench, op, i) }
			sample = (time.duration_nanoseconds(time.tick_since(start)) * 1000) >> 10
		}
		slice.sort(times[:])
		p50, p95 := times[SAMPLES >> 1], times[(SAMPLES * 243) >> 8]
		fmt.sbprintf(&b, ",\n  \"%v\": {{\"p50_ps\": %d, \"p95_ps\": %d}}", op, p50, p95)
		fmt.printf("%-18v p50 %6d ps  p95 %6d ps\n", op, p50, p95)
	}
	fmt.sbprintf(&b, ",\n  \"crystal_stayed_frozen\": %v,\n  \"liquid_stayed_unfrozen\": %v,\n  \"sink\": %d\n}}\n",
		bench.crystal.phase == .CRYSTAL && bench.crystal.journal_len == 0, bench.liquid.phase != .CRYSTAL, sink)
	write(out_dir, "lst_timing.json", strings.to_string(b))
}
