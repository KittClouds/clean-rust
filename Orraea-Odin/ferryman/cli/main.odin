package ferryman_cli

import "core:fmt"
import "core:mem"
import "core:os"
import "core:reflect"
import "core:slice"
import "core:strings"
import cold "../cold"
import gates "../gates"
import fm "../src"

// Modes:
//   (default)       every gate; writes ferryman_run_raw.json and the snapshot
//   --timing        speed of the main operations next to a plain baseline for each
//   --byte-flip     damage one byte of a snapshot; exits 4 when loading refuses it, as it must
//   --tamper-sweep  the same for every byte, plus cut-off and extended files
//   --limits        measurements beyond the gates; writes ferryman_limits.json
Mode :: enum { Gates, Timing, Byte_Flip, Tamper_Sweep, Limits }

HOT_OPS  :: 10_000
SNAPSHOT :: "ferryman.cold"

main :: proc() {
	out_dir := "."
	mode := Mode.Gates
	for i := 1; i < len(os.args); i += 1 {
		switch os.args[i] {
		case "--out-dir":
			i += 1
			if i == len(os.args) { fail("--out-dir needs a folder") }
			out_dir = os.args[i]
		case "--timing":       mode = .Timing
		case "--byte-flip":    mode = .Byte_Flip
		case "--tamper-sweep": mode = .Tamper_Sweep
		case "--limits":       mode = .Limits
		case:                  fail(fmt.tprintf("unknown argument %q", os.args[i]))
		}
	}
	if !os.exists(out_dir) && os.make_directory_all(out_dir) != nil { fail("cannot create the output folder") }
	switch mode {
	case .Gates:        run_gates(out_dir)
	case .Timing:       timing(out_dir)
	case .Byte_Flip:    byte_flip(out_dir)
	case .Tamper_Sweep: tamper_sweep(out_dir)
	case .Limits:       limits(out_dir)
	}
}

fail :: proc(message: string) -> ! {
	fmt.eprintln("FERRYMAN ERROR:", message)
	os.exit(1)
}

write :: proc(dir, name, text: string) {
	if os.write_entire_file(fmt.tprintf("%s/%s", dir, name), transmute([]u8)text) != nil { fail(fmt.tprintf("cannot write %s", name)) }
}

// The fields of a flat struct as JSON members.
fields :: proc(b: ^strings.Builder, value: any, separator: string) {
	for f, i in reflect.struct_fields_zipped(value.id) {
		if i > 0 { strings.write_string(b, separator) }
		fmt.sbprintf(b, "\"%s\": ", f.name)
		part := reflect.struct_field_value(value, f)
		switch v in part {
		case string: fmt.sbprintf(b, "\"%s\"", v)
		case [2]int: fmt.sbprintf(b, "[%d, %d]", v[0], v[1])
		case [3]int: fmt.sbprintf(b, "[%d, %d, %d]", v[0], v[1], v[2])
		case:        fmt.sbprintf(b, "%d", part)
		}
	}
}

run_gates :: proc(out_dir: string) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	outer := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	temp: mem.Tracking_Allocator // the temporary allocator must stay untouched as well
	mem.tracking_allocator_init(&temp, context.temp_allocator, outer)
	defer mem.tracking_allocator_destroy(&temp)

	bench := new(Bench)
	bench_init(bench)
	sink := u64(0)
	before := track.total_allocation_count
	{
		context.temp_allocator = mem.tracking_allocator(&temp)
		for op in Op { for i in 0..<HOT_OPS { sink = fm.fold64(sink, operate(bench, op, i)) } }
	}
	hot_allocs := track.total_allocation_count - before + temp.total_allocation_count
	free(bench)

	rep: gates.Report
	gates.run(&rep)
	ok := gates.passed(&rep)

	j: gates.Journal
	tour_ok := gates.tour(&j)
	path := fmt.tprintf("%s/%s", out_dir, SNAPSHOT)
	if !cold.store(path, j.items[:j.len]) { fail("cannot write the snapshot") }
	back, loaded := cold.load(path)
	round_trip := loaded && slice.equal(back, j.items[:j.len])
	delete(back)
	leaks, bad_frees := len(track.allocation_map), len(track.bad_free_array)
	ok[0] = hot_allocs == 0 && leaks == 0 && bad_frees == 0 && size_of(fm.Ferryman_Receipt_64) == 64
	ok[7] = tour_ok && round_trip

	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "{\n  \"package\": \"ferryman-a001\",\n  ")
	fields(&b, rep, ",\n  ")
	fmt.sbprintf(&b, ",\n  \"receipt_bytes\": %d,\n  \"hot_operations\": %d,\n  \"hot_kinds\": %d,\n  \"warm_allocs\": %d,\n  \"leaks\": %d,\n  \"bad_frees\": %d,\n  \"sink\": %d",
		size_of(fm.Ferryman_Receipt_64), HOT_OPS, len(Op), hot_allocs, leaks, bad_frees, sink)
	fmt.sbprintf(&b, ",\n  \"tour_as_expected\": %v,\n  \"snapshot_round_trip\": %v,\n  \"receipts\": [", tour_ok, round_trip)
	for r, i in j.items[:j.len] {
		strings.write_string(&b, ",\n    \"" if i > 0 else "\n    \"")
		for x in transmute([64]u8)r { fmt.sbprintf(&b, "%02x", x) }
		strings.write_string(&b, "\"")
	}
	strings.write_string(&b, "\n  ]")
	all := true
	for g, i in ok {
		fmt.sbprintf(&b, ",\n  \"fm_g%d\": %v", i, g)
		all &&= g
	}
	strings.write_string(&b, "\n}\n")
	write(out_dir, "ferryman_run_raw.json", strings.to_string(b))
	fmt.printf("FERRYMAN_GATES g0=%v g1=%v g2=%v g3=%v g4=%v g5=%v g6=%v g7_native=%v\n", ok[0], ok[1], ok[2], ok[3], ok[4], ok[5], ok[6], ok[7])
	if !all { os.exit(3) }
}

damaged_store :: proc(out_dir: string) -> (path: string, data: []u8) {
	j: gates.Journal
	if !gates.tour(&j) { fail("the sample receipts are wrong") }
	path = strings.clone(fmt.tprintf("%s/damaged.cold", out_dir))
	if !cold.store(path, j.items[:j.len]) { fail("cannot write the snapshot") }
	err: os.Error
	data, err = os.read_entire_file(path, context.allocator)
	if err != nil { fail("cannot read the snapshot back") }
	if !loads(path, data) { fail("the undamaged snapshot does not load") }
	return path, data
}

loads :: proc(path: string, data: []u8) -> bool {
	if os.write_entire_file(path, data) != nil { fail("cannot write the damaged snapshot") }
	receipts, ok := cold.load(path)
	delete(receipts)
	return ok
}

byte_flip :: proc(out_dir: string) {
	path, data := damaged_store(out_dir)
	data[len(data) >> 1] ~= 1
	loaded := loads(path, data)
	fmt.printf("SNAPSHOT_BYTE_FLIP_REFUSED=%v\n", !loaded)
	os.exit(1 if loaded else 4)
}

tamper_sweep :: proc(out_dir: string) {
	path, data := damaged_store(out_dir)
	tried, missed := 0, 0
	for i in 0..<len(data) {
		flip := u8(1) << uint(i & 7)
		data[i] ~= flip
		tried += 1
		if loads(path, data) { missed += 1 }
		data[i] ~= flip
	}
	lengths, lengths_missed := 0, 0
	for n := 0; n < len(data); n += 32 { // cut off at every half record
		lengths += 1
		if loads(path, data[:n]) { lengths_missed += 1 }
	}
	longer := make([]u8, len(data) + 64)
	copy(longer, data)
	for n in ([2]int{1, 64}) {
		lengths += 1
		if loads(path, longer[:len(data) + n]) { lengths_missed += 1 }
	}
	intact := loads(path, data)
	fmt.printf("SNAPSHOT_TAMPER_SWEEP bytes=%d missed=%d wrong_lengths=%d missed=%d restored_loads=%v\n", tried, missed, lengths, lengths_missed, intact)
	if missed != 0 || lengths_missed != 0 || !intact { os.exit(1) }
}

limits :: proc(out_dir: string) {
	b := strings.builder_make()
	table :: proc(b: ^strings.Builder, name: string, rows: []$T) {
		fmt.sbprintf(b, "%s\n  \"%s\": [", "," if strings.builder_len(b^) > 1 else "", name)
		for r, i in rows {
			strings.write_string(b, ",\n    {" if i > 0 else "\n    {")
			fields(b, r, ", ")
			strings.write_string(b, "}")
		}
		strings.write_string(b, "\n  ]")
	}
	strings.write_string(&b, "{")
	drift: [9]gates.Drift_Row
	for d, i in ([9]int{0, 1, 2, 5, 10, 20, 50, 100, 1000}) { drift[i] = gates.drift_row(d) }
	table(&b, "drift", drift[:])
	replaced: [10]gates.Replace_Row
	for rows, i in ([10]int{1, 4, 8, 16, 32, 1, 4, 12, 24, 64}) { replaced[i] = gates.replace_row(32 if i < 5 else 64, rows) }
	table(&b, "replaced_rows", replaced[:])
	size, ties: [8]gates.Size_Row
	for x, i in ([8][2]int{{8, 8}, {16, 16}, {32, 32}, {64, 64}, {64, 32}, {64, 16}, {64, 8}, {64, 4}}) {
		size[i] = gates.size_row(x[0], x[1], 1000)
		ties[i] = gates.size_row(x[0], x[1], 10)
	}
	table(&b, "size_costs_below_1000", size[:])
	table(&b, "size_costs_below_10", ties[:])
	dense, sparse: [6]gates.Range_Row
	for high, i in ([6]int{2, 10, 100, 10_000, 1_000_000, 2_000_000_000}) {
		dense[i] = gates.range_row(high, .Random)
		sparse[i] = gates.range_row(high, .Sparse)
	}
	table(&b, "cost_range_dense", dense[:])
	table(&b, "cost_range_sparse", sparse[:])
	mass: [7]gates.Mass_Row
	for x, i in ([7][2]int{{16, 100}, {16, 10_000}, {16, 1_000_000}, {16, 1_000_000_000}, {8, 1_000_000}, {32, 1_000_000}, {64, 1_000_000}}) { mass[i] = gates.mass_row(x[0], x[1]) }
	table(&b, "flow", mass[:])
	strings.write_string(&b, "\n}\n")
	write(out_dir, "ferryman_limits.json", strings.to_string(b))
	fmt.println("FERRYMAN_LIMITS_WRITTEN=true")
}
