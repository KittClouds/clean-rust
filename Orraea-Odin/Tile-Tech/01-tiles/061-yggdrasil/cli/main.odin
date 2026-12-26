package yggdrasil_cli

import "core:fmt"
import "core:mem"
import "core:os"
import "core:reflect"
import "core:slice"
import "core:strings"
import chronicle "../cold"
import gates "../gates"
import ygg "../src"

// Modes:
//   (default)       every gate; writes yggdrasil_run_raw.json and the snapshot
//   --timing        speed of the main operations next to a plain baseline for each
//   --byte-flip     damage one byte of a snapshot; exits 4 when loading refuses it, as it must
//   --tamper-sweep  the same for every byte, plus cut-off and extended files
//   --limits        measurements beyond the gates; writes yggdrasil_limits.json
Mode :: enum { Gates, Timing, Byte_Flip, Tamper_Sweep, Limits }

HOT_OPS  :: 10_000
SNAPSHOT :: "yggdrasil.chronicle"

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
	fmt.eprintln("YGGDRASIL ERROR:", message)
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
		case string:       fmt.sbprintf(b, "\"%s\"", v)
		case gates.World:  fmt.sbprintf(b, "\"%v\"", v)
		case [3]int:       fmt.sbprintf(b, "[%d, %d, %d]", v[0], v[1], v[2])
		case gates.Range:  fmt.sbprintf(b, "[%d, %d, %d]", v.low, v.mid, v.high)
		case:              fmt.sbprintf(b, "%d", part)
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
		for op in Op { for i in 0..<HOT_OPS { sink = ygg.fold64(sink, operate(bench, op, i)) } }
	}
	hot_allocs := track.total_allocation_count - before + temp.total_allocation_count
	bench_destroy(bench)
	free(bench)

	rep: gates.Report
	rows: [gates.ZOOM_ROWS]gates.Zoom_Row
	gates.run(&rep, &rows)
	ok := gates.passed(&rep, &rows)

	j: gates.Journal
	tour_ok := gates.tour(&j)
	path := fmt.tprintf("%s/%s", out_dir, SNAPSHOT)
	if !chronicle.store(path, j.items[:j.len]) { fail("cannot write the snapshot") }
	back, loaded := chronicle.load(path)
	round_trip := loaded && slice.equal(back, j.items[:j.len])
	delete(back)
	leaks, bad_frees := len(track.allocation_map), len(track.bad_free_array)
	ok[0] = hot_allocs == 0 && leaks == 0 && bad_frees == 0 && size_of(ygg.Ygg_Receipt_64) == 64
	ok[7] = tour_ok && round_trip

	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "{\n  \"package\": \"yggdrasil-a001\",\n  ")
	fields(&b, rep, ",\n  ")
	fmt.sbprintf(&b, ",\n  \"receipt_bytes\": %d,\n  \"hot_operations\": %d,\n  \"hot_kinds\": %d,\n  \"warm_allocs\": %d,\n  \"leaks\": %d,\n  \"bad_frees\": %d,\n  \"sink\": %d",
		size_of(ygg.Ygg_Receipt_64), HOT_OPS, len(Op), hot_allocs, leaks, bad_frees, sink)
	strings.write_string(&b, ",\n  \"zoom\": [")
	for w, i in rows {
		strings.write_string(&b, ",\n    {" if i > 0 else "\n    {")
		fields(&b, w, ", ")
		strings.write_string(&b, "}")
	}
	fmt.sbprintf(&b, "\n  ],\n  \"tour_as_expected\": %v,\n  \"snapshot_round_trip\": %v,\n  \"receipts\": [", tour_ok, round_trip)
	for r, i in j.items[:j.len] {
		strings.write_string(&b, ",\n    \"" if i > 0 else "\n    \"")
		for x in transmute([64]u8)r { fmt.sbprintf(&b, "%02x", x) }
		strings.write_string(&b, "\"")
	}
	strings.write_string(&b, "\n  ]")
	all := true
	for g, i in ok {
		fmt.sbprintf(&b, ",\n  \"yg_g%d\": %v", i, g)
		all &&= g
	}
	strings.write_string(&b, "\n}\n")
	write(out_dir, "yggdrasil_run_raw.json", strings.to_string(b))
	fmt.printf("YGGDRASIL_GATES g0=%v g1=%v g2=%v g3=%v g4=%v g5=%v g6=%v g7_native=%v\n", ok[0], ok[1], ok[2], ok[3], ok[4], ok[5], ok[6], ok[7])
	if !all { os.exit(3) }
}

damaged_store :: proc(out_dir: string) -> (path: string, data: []u8) {
	j: gates.Journal
	if !gates.tour(&j) { fail("the sample receipts are wrong") }
	path = strings.clone(fmt.tprintf("%s/damaged.chronicle", out_dir))
	if !chronicle.store(path, j.items[:j.len]) { fail("cannot write the snapshot") }
	err: os.Error
	data, err = os.read_entire_file(path, context.allocator)
	if err != nil { fail("cannot read the snapshot back") }
	if !loads(path, data) { fail("the undamaged snapshot does not load") }
	return path, data
}

loads :: proc(path: string, data: []u8) -> bool {
	if os.write_entire_file(path, data) != nil { fail("cannot write the damaged snapshot") }
	receipts, ok := chronicle.load(path)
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
	strings.write_string(&b, "{\n  \"zoom\": [")
	first := true
	for dim in ([5]int{2, 8, 32, 64, 128}) {
		rows := [?]gates.Limit_Row{
			gates.limit_row("clusters, spread 12", .Clustered, dim, 12, false),
			gates.limit_row("clusters, spread 24", .Clustered, dim, 24, false),
			gates.limit_row("clusters, spread 48", .Clustered, dim, 48, false),
			gates.limit_row("clusters, queries near none", .Clustered, dim, 12, true),
			gates.limit_row("diffuse", .Diffuse, dim, 0, false),
			gates.limit_row("duplicates", .Duplicates, dim, 0, false),
		}
		for r in rows {
			strings.write_string(&b, "\n    {" if first else ",\n    {")
			first = false
			fields(&b, r, ", ")
			strings.write_string(&b, "}")
			if r.errs != 0 { fail("an answer differs from the exhaustive scan") }
		}
	}
	fmt.sbprintf(&b, "\n  ],\n  \"drift_queries_to_give_up\": %d,\n  \"noise\": [", gates.drift(64))
	noise := [?]gates.Noise_Row{{percent = 1}, {percent = 2}, {percent = 5}, {percent = 8}, {percent = 10}, {percent = 12}, {percent = 15}, {percent = 20}, {percent = 30}}
	gates.noise_rows(noise[:], 200_000)
	for r, i in noise {
		strings.write_string(&b, ",\n    {" if i > 0 else "\n    {")
		fields(&b, r, ", ")
		strings.write_string(&b, "}")
	}
	strings.write_string(&b, "\n  ],\n  \"flip_patterns\": [")
	for k in 1..=5 {
		strings.write_string(&b, ",\n    {" if k > 1 else "\n    {")
		fields(&b, gates.flip_patterns(k), ", ")
		strings.write_string(&b, "}")
	}
	strings.write_string(&b, "\n  ]\n}\n")
	write(out_dir, "yggdrasil_limits.json", strings.to_string(b))
	fmt.println("YGGDRASIL_LIMITS_WRITTEN=true")
}
