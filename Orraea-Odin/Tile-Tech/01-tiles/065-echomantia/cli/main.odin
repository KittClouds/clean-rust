package main

import cold "../cold"
import gates "../gates"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:strings"

Mode :: enum {
	GATES,
	BYTE_FLIP,
	TAMPER_SWEEP,
	TIMING,
	LOAD,
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	code := run()
	free_all(context.temp_allocator)
	if len(track.allocation_map) != 0 || len(track.bad_free_array) != 0 {
		fmt.eprintfln("LEAKS=%d BAD_FREES=%d", len(track.allocation_map), len(track.bad_free_array))
		code = 3
	}
	mem.tracking_allocator_destroy(&track)
	os.exit(code)
}

run :: proc() -> int {
	dir := ""
	mode := Mode.GATES
	for i := 1; i < len(os.args); i += 1 {
		switch os.args[i] {
		case "--out-dir", "--load":
			if os.args[i] == "--load" {
				mode = .LOAD
			}
			i += 1
			if i < len(os.args) {
				dir = os.args[i]
			}
		case "--byte-flip":
			mode = .BYTE_FLIP
		case "--tamper-sweep":
			mode = .TAMPER_SWEEP
		case "--timing":
			mode = .TIMING
		case:
			fmt.eprintfln("unknown argument %s", os.args[i])
			return 2
		}
	}
	if dir == "" {
		fmt.eprintln("usage: echomantia --out-dir DIR [--byte-flip | --tamper-sweep | --timing] | --load SNAPSHOT")
		return 2
	}
	if mode == .LOAD {
		return load(dir)
	}
	if !os.exists(dir) {
		if err := os.make_directory_all(dir); err != nil {
			fmt.eprintfln("cannot create %s", dir)
			return 2
		}
	}
	if mode == .TIMING {
		return timing(dir)
	}

	tour := new(gates.Tour)
	defer free(tour)
	gates.run_tour(tour)
	data := make([]u8, cold.snapshot_size(gates.TOUR_CHARTS, tour.n))
	defer delete(data)
	if !cold.snapshot_write(tour.charts[:], tour.receipts[:tour.n], data) {
		return 1
	}
	back := new(gates.Tour)
	defer free(back)
	if _, _, err := cold.snapshot_read(data, back.charts[:], back.receipts[:]); err != .NONE || back.charts != tour.charts || back.receipts != tour.receipts {
		fmt.eprintfln("the clean snapshot does not reload: %v", err)
		return 1
	}

	if mode == .TAMPER_SWEEP {
		return tamper_sweep(data, back)
	}
	if mode == .BYTE_FLIP {
		data[len(data) / 2] ~= 1
	}
	snapshot, _ := filepath.join({dir, "echomantia.snapshot"}, context.temp_allocator)
	if os.write_entire_file(snapshot, data) != nil {
		return 2
	}
	if mode == .BYTE_FLIP {
		return load(snapshot)
	}

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	pass := gates.run_all(&b)
	report, _ := filepath.join({dir, "echomantia_run_raw.json"}, context.temp_allocator)
	if os.write_entire_file(report, b.buf[:]) != nil {
		return 2
	}
	all := true
	for p, i in pass {
		fmt.printf("EC-G%d=%s ", i, "PASS" if p else "FAIL")
		all &&= p
	}
	fmt.println()
	return 0 if all else 1
}

load :: proc(path: string) -> int {
	data, read_err := os.read_entire_file(path, context.allocator)
	defer delete(data)
	if read_err != nil {
		fmt.eprintfln("cannot read %s", path)
		return 2
	}
	tour := new(gates.Tour)
	defer free(tour)
	charts, receipts, err := cold.snapshot_read(data, tour.charts[:], tour.receipts[:])
	if err != .NONE {
		fmt.printfln("SNAPSHOT_REFUSED=%v", err)
		return cold.CORRUPT_EXIT
	}
	fmt.printfln("SNAPSHOT_OK charts=%d receipts=%d", charts, receipts)
	return 0
}

// Damages every byte three ways, cuts and extends the file, then repeats the byte damage with a freshly computed seal
// so that only the receipt chain and the chart checks are left to notice.
tamper_sweep :: proc(data: []u8, back: ^gates.Tour) -> int {
	refused :: proc(data: []u8, back: ^gates.Tour) -> bool {
		_, _, err := cold.snapshot_read(data, back.charts[:], back.receipts[:])
		return err != .NONE
	}
	tried, missed, resealed, resealed_missed := 0, 0, 0, 0
	for flip in ([3]u8{0x01, 0x80, 0xff}) {
		for i in 0 ..< len(data) {
			data[i] ~= flip
			tried += 1
			missed += int(!refused(data, back))
			data[i] ~= flip
		}
	}
	for keep := 0; keep < len(data); keep += 61 {
		tried += 1
		missed += int(!refused(data[:keep], back))
	}
	longer := make([]u8, len(data) + 1)
	defer delete(longer)
	copy(longer, data)
	tried += 1
	missed += int(!refused(longer, back))
	for i in 0 ..< len(data) - cold.SEAL {
		data[i] ~= 0x01
		cold.snapshot_reseal(data)
		resealed += 1
		resealed_missed += int(!refused(data, back))
		data[i] ~= 0x01
	}
	cold.snapshot_reseal(data)
	fmt.printfln("TAMPER_TRIED=%d MISSED=%d RESEALED_TRIED=%d RESEALED_MISSED=%d", tried, missed, resealed, resealed_missed)
	return 0 if missed == 0 && resealed_missed == 0 && !refused(data, back) else 1
}
