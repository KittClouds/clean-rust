package main

import al "../src"
import "../cold"
import "core:fmt"
import "core:mem"
import "core:os"

USAGE :: "usage: act-law OUT_DIR [--timing | --byte-flip | --tamper-sweep]"

main :: proc() {
	if len(os.args) < 2 || len(os.args) > 3 {
		fmt.eprintln(USAGE)
		os.exit(2)
	}
	dir, mode := os.args[1], os.args[2] if len(os.args) == 3 else ""
	if !os.exists(dir) && os.make_directory_all(dir) != nil {os.exit(2)}
	track, temp: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	mem.tracking_allocator_init(&temp, context.temp_allocator, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	context.temp_allocator = mem.tracking_allocator(&temp)
	code := 2
	switch mode {
	case "":
		code = run_gates(dir, &track, &temp)
	case "--timing":
		code = run_timing(dir)
	case "--byte-flip":
		code = byte_flip(dir)
	case "--tamper-sweep":
		code = tamper_sweep(dir)
	case:
		fmt.eprintln(USAGE)
	}
	free_all(context.temp_allocator)
	if len(track.allocation_map) != 0 || len(track.bad_free_array) != 0 {
		fmt.printfln("LEAKS=%d BAD_FREES=%d", len(track.allocation_map), len(track.bad_free_array))
		code = 3
	}
	mem.tracking_allocator_destroy(&temp)
	mem.tracking_allocator_destroy(&track)
	os.exit(code)
}

SNAPSHOT :: "act_law_snapshot.bin"

read_snapshot :: proc(dir: string) -> ([]u8, bool) {
	data, err := os.read_entire_file(fmt.tprintf("%s/%s", dir, SNAPSHOT), context.allocator)
	return data, err == nil
}

// Flips one bit of a record and asks the loader. Exit 4: refused, as it must be. Exit 0: it was let through.
byte_flip :: proc(dir: string) -> int {
	data, ok := read_snapshot(dir)
	defer delete(data)
	if !ok || len(data) <= cold.HEAD + cold.DIGEST {return 2}
	records: [cold.MAX_RECORDS]al.Act_Law_Receipt_64
	if _, fault := cold.decode(data, records[:]); fault != .NONE {return 2}
	data[cold.HEAD + 17] ~= 1
	_, fault := cold.decode(data, records[:])
	fmt.printfln("BYTE_FLIP fault=%v", fault)
	return 4 if fault != .NONE else 0
}

// Every byte changed to every other value, with the digest left and with it recomputed; every shorter length the
// same two ways; up to 64 bytes appended.
tamper_sweep :: proc(dir: string) -> int {
	data, ok := read_snapshot(dir)
	defer delete(data)
	if !ok {return 2}
	records: [cold.MAX_RECORDS]al.Act_Law_Receipt_64
	if _, fault := cold.decode(data, records[:]); fault != .NONE {return 2}
	work := make([]u8, len(data) + 64)
	defer delete(work)
	body := len(data) - cold.DIGEST
	tried, missed := 0, 0
	faults: [cold.Fault]int
	try :: proc(d: []u8, records: []al.Act_Law_Receipt_64, tried, missed: ^int, faults: ^[cold.Fault]int) {
		_, f := cold.decode(d, records)
		tried^ += 1
		missed^ += int(f == .NONE)
		faults[f] += 1
	}
	for i in 0 ..< len(data) {
		for x in 1 ..< 256 {
			copy(work, data)
			work[i] ~= u8(x)
			try(work[:len(data)], records[:], &tried, &missed, &faults)
			if i < body {
				cold.digest_of(work[:body], work[body:len(data)])
				try(work[:len(data)], records[:], &tried, &missed, &faults)
			}
		}
	}
	for n in 0 ..< len(data) {
		copy(work, data[:n])
		try(work[:n], records[:], &tried, &missed, &faults)
		if n >= cold.DIGEST {
			cold.digest_of(work[:n - cold.DIGEST], work[n - cold.DIGEST:n])
			try(work[:n], records[:], &tried, &missed, &faults)
		}
	}
	for n in len(data) + 1 ..= len(data) + 64 {
		copy(work, data)
		for i in len(data) ..< n {work[i] = 0}
		try(work[:n], records[:], &tried, &missed, &faults)
	}
	fmt.printfln("TAMPER_BYTES=%d TRIED=%d MISSED=%d FAULTS=%v", len(data), tried, missed, faults)
	return 0 if missed == 0 else 1
}
