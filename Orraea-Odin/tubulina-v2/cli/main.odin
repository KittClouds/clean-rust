package main

// tubulina-v2 [--out DIR]                  gates, tubulina_v2_run_raw.json and tubulina_v2_snapshot.bin
// tubulina-v2 --timing [--out DIR]         timings on a quiet host, or QUIET_HOST_BLOCKED
// tubulina-v2 --byte-flip [--out DIR]      damages one byte of the snapshot; exit 4 when the load refuses it
// tubulina-v2 --tamper-sweep [--out DIR]   damages every byte; exit 0 only when every change was refused
// Other exit codes: 1 a gate or check failed, 2 usage, 3 file trouble.

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import tb "../../tubulina/src"
import tb2 "../src"
import cold "../../tubulina/cold"

RAW      :: "tubulina_v2_run_raw.json"
SNAPSHOT :: "tubulina_v2_snapshot.bin"
DEFAULT_OUT :: "C:/orraea-odin-target/tubulina-v2"

in_dir :: proc(dir, name: string) -> string {
	return fmt.tprintf("%s/%s", dir, name)
}

write_or_exit :: proc(path: string, text: string) {
	if os.write_entire_file(path, transmute([]u8)text) != nil {
		fmt.eprintln("cannot write", path)
		os.exit(3)
	}
}

main :: proc() {
	mode, out := "", DEFAULT_OUT
	for i := 1; i < len(os.args); i += 1 {
		switch os.args[i] {
		case "--out":
			i += 1
			if i >= len(os.args) { fmt.eprintln("--out needs a folder"); os.exit(2) }
			out = os.args[i]
		case "--timing", "--byte-flip", "--tamper-sweep":
			if mode != "" { fmt.eprintln("one mode at a time"); os.exit(2) }
			mode = os.args[i]
		case:
			fmt.eprintln("unknown argument", os.args[i])
			os.exit(2)
		}
	}
	if !os.exists(out) && os.make_directory_all(out) != nil { fmt.eprintln("cannot make", out); os.exit(3) }
	switch mode {
	case "--timing":       write_or_exit(in_dir(out, "tubulina_v2_timing.json"), timing_run())
	case "--byte-flip":    byte_flip(out)
	case "--tamper-sweep": tamper_sweep(out)
	case:                  gates_mode(out)
	}
}

gates_mode :: proc(out: string) {
	base := context.allocator
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, base)
	track.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
	b := strings.builder_make(base) // the report itself is not part of what is tracked
	receipts := make([dynamic]tb.Tubulin_Receipt_64, base)
	context.allocator = mem.tracking_allocator(&track)
	fails := gates_run(&b, &receipts, &track, in_dir(out, SNAPSHOT))
	context.allocator = base
	write_or_exit(in_dir(out, RAW), strings.to_string(b))
	usage_write(in_dir(out, "tubulina_v2_usage.json"))
	if fails != 0 { os.exit(1) }
}

read_snapshot :: proc(out: string) -> []u8 {
	data, e := os.read_entire_file(in_dir(out, SNAPSHOT), context.allocator)
	if e != nil { fmt.eprintln("no snapshot; run without a mode first"); os.exit(3) }
	if _, v := cold.decode(data, tb2.SEED); v != .OK { fmt.eprintln("the undamaged snapshot is refused:", v); os.exit(3) }
	return data
}

byte_flip :: proc(out: string) {
	data := read_snapshot(out)
	at := len(data) >> 1
	data[at] ~= 0x01
	path := in_dir(out, "tubulina_v2_flipped.bin")
	if os.write_entire_file(path, data) != nil { os.exit(3) }
	_, v := cold.load(path, tb2.SEED)
	fmt.printfln("byte %d flipped: %v", at, v)
	os.exit(1 if v == .OK else 4)
}

// Pass 1 leaves the digest as it was. Pass 2 recomputes it, so only the format, field and chain checks are left.
tamper_sweep :: proc(out: string) {
	data := read_snapshot(out)
	whole := len(data)
	body := whole - cold.DIGEST
	missed, missed_resealed, missed_length := 0, 0, 0
	for at in 0..<whole {
		for change in ([9]u8{1, 2, 4, 8, 16, 32, 64, 128, 255}) {
			data[at] ~= change
			if _, v := cold.decode(data, tb2.SEED); v == .OK { missed += 1 }
			if at < body {
				kept: [cold.DIGEST]u8
				copy(kept[:], data[body:])
				cold.reseal(data)
				if _, v := cold.decode(data, tb2.SEED); v == .OK { missed_resealed += 1 }
				copy(data[body:], kept[:])
			}
			data[at] ~= change
		}
	}
	for n in 0..<whole {
		if _, v := cold.decode(data[:n], tb2.SEED); v == .OK { missed_length += 1 }
	}
	ok := missed == 0 && missed_resealed == 0 && missed_length == 0
	text := fmt.tprintf("{{\n \"bytes\": %d,\n \"changes_per_byte\": 9,\n \"tried\": %d,\n \"missed\": %d,\n \"tried_with_digest_recomputed\": %d,\n \"missed_with_digest_recomputed\": %d,\n \"shortened_files\": %d,\n \"missed_shortened\": %d\n}}\n",
		whole, whole * 9, missed, body * 9, missed_resealed, whole, missed_length)
	fmt.print(text)
	write_or_exit(in_dir(out, "tubulina_v2_tamper.json"), text)
	if !ok { os.exit(1) }
}
