package palindromia_cli

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import pal "../src"

// Modes:
//   (default)       every experiment; writes the summary, witness, store and result documents to --out-dir
//   --verify FILE   check a store file: exit 0 if sound, 4 if not
//   --byte-flip     write a store with one damaged byte and verify it: must exit 4
//   --tamper-sweep  every wrong value of every byte of the store
//   --timing        speed on this machine
main :: proc() {
	out_dir, verify_path := ".", ""
	mode := "experiments"
	for i := 1; i < len(os.args); i += 1 {
		switch os.args[i] {
		case "--out-dir", "--verify":
			if i + 1 == len(os.args) { fail("missing value after an option") }
			if os.args[i] == "--verify" { mode, verify_path = "verify", os.args[i + 1] } else { out_dir = os.args[i + 1] }
			i += 1
		case "--byte-flip", "--tamper-sweep", "--timing": mode = os.args[i][2:]
		case: fail("unknown argument")
		}
	}
	if !os.exists(out_dir) && os.make_directory_all(out_dir) != nil { fail("cannot create the output folder") }
	switch mode {
	case "verify":       os.exit(verify(verify_path))
	case "byte-flip":    byte_flip(out_dir)
	case "tamper-sweep": tamper_sweep()
	case "timing":       timing(out_dir)
	case:                if !experiments(out_dir) { os.exit(3) }
	}
}

fail :: proc(message: string) -> ! {
	fmt.eprintln("PALINDROMIA ERROR:", message)
	os.exit(1)
}

write_file :: proc(dir, name: string, data: []u8) {
	if os.write_entire_file(fmt.tprintf("%s/%s", dir, name), data) != nil { fail("cannot write an output file") }
}

Rng :: struct { state: u64 }
next :: proc(r: ^Rng) -> u64 { r.state += 0x9E37_79B9_7F4A_7C15; return pal.mix64(r.state) }
below :: proc(r: ^Rng, n: int) -> int { return int(next(r) % u64(n)) }
world :: proc(r: ^Rng) -> pal.Planes { return {next(r), next(r), next(r), next(r)} }

// ---- store ----

JOURNAL :: 8

sample_store :: proc(buf: []u8) -> int {
	cell: pal.Palindromia_Cell_128
	journal: [JOURNAL]pal.Palindromia_Receipt_64
	origin, _ := pal.origin_index_to_planes(6043)
	pal.cell_init(&cell, origin, pal.VAULT_4X4, .FEISTEL2X2)
	journal[0] = cell.last
	for i in 1 ..< JOURNAL { journal[i] = pal.cell_reverse(&cell, 5) if i % 3 == 0 else pal.cell_evolve(&cell, u32(3 * i + 1)) }
	n := pal.pal_store_write(buf, &cell, journal[:])
	if n == 0 { fail("cannot build the store") }
	return n
}

STORE_BYTES :: pal.STORE_FIXED + 64 * JOURNAL

verify :: proc(path: string) -> int {
	data, read_error := os.read_entire_file(path, context.allocator)
	if read_error != nil { fail("cannot read the store") }
	count, err := pal.store_receipts(data)
	replayed := false
	if err == .None {
		journal := make([]pal.Palindromia_Receipt_64, count)
		cell: pal.Palindromia_Cell_128
		cell, _, err = pal.pal_store_read(data, journal)
		replayed = err == .None && pal.journal_replay(&cell, journal)
	}
	fmt.printf("PAL_STORE_VERIFY error=%v replayed=%v\n", err, replayed)
	return 0 if replayed else 4
}

byte_flip :: proc(out_dir: string) {
	buf: [STORE_BYTES]u8
	n := sample_store(buf[:])
	buf[n / 2] ~= 1
	write_file(out_dir, "pal_store_damaged.bin", buf[:n])
	os.exit(verify(fmt.tprintf("%s/pal_store_damaged.bin", out_dir)))
}

tamper_sweep :: proc() {
	buf: [STORE_BYTES]u8
	n := sample_store(buf[:])
	journal: [JOURNAL]pal.Palindromia_Receipt_64
	tried, missed := 0, 0
	for i in 0 ..< n { for delta in 1 ..= 255 {
		buf[i] ~= u8(delta)
		_, _, err := pal.pal_store_read(buf[:n], journal[:])
		tried += 1
		if err == .None { missed += 1 }
		buf[i] ~= u8(delta)
	} }
	_, _, err := pal.pal_store_read(buf[:n], journal[:])
	fmt.printf("PAL_TAMPER_SWEEP bytes=%d tried=%d missed=%d intact_accepted=%v\n", n, tried, missed, err == .None)
	if missed != 0 || err != .None { os.exit(1) }
}

// ---- timing ----

timing :: proc(out_dir: string) {
	book := make([]pal.Planes, pal.ORIGIN_COUNT)
	pal.build_codebook(book, .FEISTEL2X2, 16)
	b := strings.builder_make()
	strings.write_string(&b, "{\n  \"unit\": \"picoseconds per call\"")
	sink: u64
	Case :: struct { name: string, batch, samples: int }
	cases := []Case {
		{"step_HPP", 4096, 2001}, {"step_BBM", 4096, 2001}, {"step_FEISTEL2X2", 4096, 2001},
		{"verify_origin_T16", 256, 2001}, {"decode_undamaged_T16", 256, 2001}, {"decode_cached_T16", 1, 2001}, {"decode_streaming_T16", 1, 1001}, {"linear_nearest", 1, 2001},
	}
	p := book[6043]
	for c, which in cases {
		times := make([]i64, c.samples)
		for &sample in times {
			start := time.tick_now()
			switch which {
			case 0: for i in 0 ..< c.batch { p = pal.evolve_planes(.HPP, p, u64(i), 1) }
			case 1: for i in 0 ..< c.batch { p = pal.evolve_planes(.BBM, p, u64(i), 1) }
			case 2: for i in 0 ..< c.batch { p = pal.evolve_planes(.FEISTEL2X2, p, u64(i), 1) }
			case 3: for i in 0 ..< c.batch { r := pal.pal_verify_origin(book[(int(sink) + i) & 8191], pal.VAULT_4X4, 8, .FEISTEL2X2, 16); sink += u64(r.origin_index) }
			case 4: for i in 0 ..< c.batch { _, r := pal.pal_decode_bounded(book[(int(sink) + i) & 8191], .FEISTEL2X2, 16, 40); sink += u64(r.origin_index) }
			case 5: _, r := pal.pal_decode_bounded(book[sink & 8191] ~ {1, 2, 4, 8}, .FEISTEL2X2, 16, 40, book); sink += u64(r.origin_index)
			case 6: _, r := pal.pal_decode_bounded(book[sink & 8191] ~ {1, 2, 4, 8}, .FEISTEL2X2, 16, 40); sink += u64(r.origin_index)
			case 7: n := pal.linear_nearest(.EXTENDED_BCH, book[sink & 8191]); sink += u64(n.index) + 1
			}
			sample = time.duration_nanoseconds(time.tick_since(start)) * 1000 / i64(c.batch)
		}
		slice.sort(times)
		p50, p95 := times[len(times) / 2], times[len(times) * 95 / 100]
		fmt.sbprintf(&b, ",\n  \"%s\": {{\"p50_ps\": %d, \"p95_ps\": %d}}", c.name, p50, p95)
		fmt.printf("%-22s p50 %10d ps  p95 %10d ps\n", c.name, p50, p95)
	}
	fmt.sbprintf(&b, ",\n  \"sink\": %d\n}}\n", sink ~ p[0])
	write_file(out_dir, "pal_timing.json", b.buf[:])
}

// ---- experiments ----

experiments :: proc(out_dir: string) -> bool {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	// Steady state: 10,000 ticks through the sealed cell, plus one of every other call.
	before := track.total_allocation_count
	cell: pal.Palindromia_Cell_128
	pal.cell_init(&cell, pal.VAULT_4X4, pal.VAULT_4X4, .FEISTEL2X2)
	for _ in 0 ..< 10_000 { pal.cell_evolve(&cell, 1) }
	for _ in 0 ..< 10_000 { pal.cell_reverse(&cell, 1) }
	round_trip := cell.planes == pal.VAULT_4X4
	_, probe := pal.pal_decode_bounded(cell.planes, .FEISTEL2X2, 16, 40)
	hot_allocations := track.total_allocation_count - before
	hot_ok := hot_allocations == 0 && round_trip && probe.status != .UNSET

	s, w := strings.builder_make(), strings.builder_make()
	strings.write_string(&s, "{\n  \"package\": \"palindromia-a001\",\n")
	fmt.sbprintf(&s, "  \"hot_allocations\": %d,\n", hot_allocations)
	strings.write_string(&w, "{\n")

	eng := run_engine(&s, &w)
	per := run_periods(&s)
	dist := run_distance(&s)
	rec := run_recovery(&s, &w)
	retro := run_retrodiction(&s, &w)

	store: [STORE_BYTES]u8
	n := sample_store(store[:])
	write_file(out_dir, "pal_store.bin", store[:n])
	strings.write_string(&w, "  \"linear_rows\": [")
	for rows, code in pal.LINEAR_ROWS {
		strings.write_string(&w, ",\n    [" if code != .RANDOM_SYSTEMATIC else "\n    [")
		for row, i in rows { if i > 0 { strings.write_string(&w, ", ") }; write_planes(&w, row) }
		strings.write_string(&w, "]")
	}
	strings.write_string(&w, "\n  ]\n}\n")

	verdict := [?]bool{hot_ok, eng.ok, per.ok, dist.ok, rec.ok, retro.ok}
	names := [?]string{"hot_path", "engine", "periods", "distance", "recovery", "retrodiction"}
	all := true
	strings.write_string(&s, "  \"checks\": {")
	for v, i in verdict { fmt.sbprintf(&s, "%s\"%s\": %v", ", " if i > 0 else "", names[i], v); all &&= v }
	fmt.sbprintf(&s, "},\n  \"all_checks\": %v\n}}\n", all)

	write_file(out_dir, "PAL-A001-SUMMARY.json", s.buf[:])
	write_file(out_dir, "PAL-A001-WITNESS.json", w.buf[:])
	results, negatives := documents(eng, per, dist, rec, retro)
	write_file(out_dir, "RESULTS.md", results.buf[:])
	write_file(out_dir, "NEGATIVE-RESULTS.md", negatives.buf[:])
	strings.builder_destroy(&results)
	strings.builder_destroy(&negatives)
	strings.builder_destroy(&s)
	strings.builder_destroy(&w)

	leaks, bad := len(track.allocation_map), len(track.bad_free_array)
	fmt.printf("PAL_EXPERIMENTS checks=%v hot_allocations=%d leaks=%d bad_frees=%d\n", verdict, hot_allocations, leaks, bad)
	return all && leaks == 0 && bad == 0
}

write_planes :: proc(b: ^strings.Builder, p: pal.Planes) { fmt.sbprintf(b, "\"%016x%016x%016x%016x\"", p[0], p[1], p[2], p[3]) }

// value/1000 with three decimals, from integers
milli :: proc(v: int) -> string {
	buf: [32]u8
	return fmt.tprintf("%s.%03d", strconv.write_int(buf[:], i64(v / 1000), 10), v % 1000)
}
