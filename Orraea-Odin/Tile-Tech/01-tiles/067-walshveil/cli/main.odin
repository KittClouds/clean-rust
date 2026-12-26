package main

import cold "../cold"
import gates "../gates"
import wv "../src"
import "core:fmt"
import "core:mem"
import "core:mem/virtual"
import "core:os"
import "core:slice"
import "core:strings"

arena_track: mem.Tracking_Allocator

readings :: proc() -> (count, bytes: int) {
	return int(arena_track.total_allocation_count), int(arena_track.total_memory_allocated)
}

main :: proc() {
	if len(os.args) < 3 {
		fmt.eprintln("usage: walshveil gates|cold|flip|sweep|tuning|final DIR, or load DIR")
		os.exit(2)
	}
	arena: virtual.Arena
	if virtual.arena_init_growing(&arena, 64 * mem.Megabyte) != nil { os.exit(2) }
	context.allocator = virtual.arena_allocator(&arena)
	mode, dir := os.args[1], os.args[2]
	if !os.exists(dir) && os.make_directory_all(dir) != nil { os.exit(2) }
	code := 2
	switch mode {
	case "gates":
		mem.tracking_allocator_init(&arena_track, context.allocator)
		context.allocator = mem.tracking_allocator(&arena_track)
		code = run_gates(dir)
	case "cold", "flip", "sweep", "load":
		code = leak_checked(mode, dir)
	case "tuning":
		code = timing(dir, 0x5741_4c53_4856_4c01)
	case "final":
		code = timing(dir, gates.SEED_FINAL)
	}
	os.exit(code)
}

run_gates :: proc(dir: string) -> int {
	r := new(gates.Report)
	gates.run_all(r, gates.SEED_FINAL, readings)
	b := strings.builder_make()
	gates.render(r, &b)
	if os.write_entire_file(fmt.tprintf("%s/gates.json", dir), b.buf[:]) != nil { return 2 }
	if os.write_entire_file(fmt.tprintf("%s/cases.jsonl", dir), r.cases.buf[:]) != nil { return 2 }
	bad := 0
	for &g, i in r.gate {
		if g.failures != 0 { fmt.printfln("WV-G%02d %s: %d of %d checks failed; first: %s", i, gates.GATE_NAMES[i], g.failures, g.checks, g.first) }
		bad += int(g.failures != 0)
	}
	total := 0
	for &g in r.gate { total += g.checks }
	fmt.printfln("GATES_FAILED=%d CHECKS=%d", bad, total)
	return 0 if bad == 0 else 1
}

// The storage commands run on the ordinary heap, so that leaks show.
leak_checked :: proc(mode, dir: string) -> int {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, os.heap_allocator())
	context.allocator = mem.tracking_allocator(&track)
	code := storage(mode, dir)
	free_all(context.temp_allocator)
	if len(track.allocation_map) != 0 || len(track.bad_free_array) != 0 {
		fmt.printfln("LEAKS=%d BAD_FREES=%d", len(track.allocation_map), len(track.bad_free_array))
		return 3
	}
	return code
}

Wide_Sum :: struct {
	calls: int,
}

// A fixed small operator, so that separate processes agree on it.
sum_eval :: proc "contextless" (ctx: rawptr, x, y: []i64) -> bool {
	total := i64(0)
	for v in x { total += v }
	for &o, i in y { o = total + x[i] * i64(i + 2) }
	return true
}

sum_epoch :: proc "contextless" (ctx: rawptr) -> u64 { return 5 }

K :: 10
D :: 30

// Half a schedule goes to disk in the Mnemosyne format; load picks it up in another process and finishes it.
storage :: proc(mode, dir: string) -> int {
	op := wv.Wv_Operator{contract = {revision = 1, dim = D, caps = {.LINEAR, .STATELESS}, in_bits = 10, out_bits = 20}, eval = sum_eval, epoch = sum_epoch}
	x, acc, sx, y: [D]i64
	for &v, i in x { v = i64(i * 7 & 15) - 8 }
	held, st, p, s := new(cold.Custody), new(wv.Wv_Stream), new(wv.Wv_Partition), new(wv.Wv_Label_Schedule)
	defer { free(held); free(st); free(p); free(s) }
	wv.partition_even(p, K, D / K)
	wv.labels_make(s, .STANDARD, K)
	wv.stream_begin(st, &op, p, s, x[:], acc[:], sx[:], y[:], nil, 0)
	wv.stream_run(st, 7)
	rent, thread := wv.RENT_DEFAULT, wv.Wv_Thread{}
	cold.hold(held, st, &rent, &thread)
	image := make([]u8, cold.state_bytes(held))
	defer delete(image)
	if !cold.encode(held, image) { return 1 }

	switch mode {
	case "cold":
		if !cold.store(dir, image) { return 1 }
		fmt.printfln("COLD_STORED state_bytes=%d probes_done=7 of 16", len(image))
		return 0
	case "load":
		state, ok := cold.load(dir, len(image))
		defer delete(state)
		back := new(cold.Custody)
		defer free(back)
		if !ok || cold.restore(state, back) != .NONE {
			fmt.println("COLD_REFUSED")
			return cold.CORRUPT_EXIT
		}
		if cold.resume(back, st, &op, x[:], acc[:], sx[:], y[:]) != .UNSET { return 1 }
		wv.stream_run(st, max(u32))
		rec := wv.stream_finish(st, false, &back.thread)
		good := rec.status == .CERTIFIED_EXACT && rec.calls == 16
		for v, i in acc {
			total := i64(0)
			for q in x[i - i % 3:][:3] { total += q }
			good &&= v == total + x[i] * i64(i + 2)
		}
		fmt.printfln("COLD_CONTINUED=%v digest=%16x root=%16x", good, rec.payload_digest, rec.root)
		return 0 if good else 1
	case "flip":
		if !cold.store(dir, image) { return 1 }
		path := fmt.tprintf("%s/%s", dir, cold.IMAGE_NAME)
		data := cold.read(path)
		defer delete(data)
		data[len(data) / 2] ~= 1
		cold.write(path, data)
		return storage("load", dir)
	}
	return sweep(dir, image)
}

// Every byte of both files, one at a time; cut and lengthened files; an interrupted write.
sweep :: proc(dir: string, image: []u8) -> int {
	if !cold.store(dir, image) { return 1 }
	loads :: proc(dir: string, want: []u8) -> bool {
		got, ok := cold.load(dir, len(want))
		defer delete(got)
		free_all(context.temp_allocator)
		return ok && slice.equal(got, want)
	}
	if !loads(dir, image) { return 1 }
	tried, missed := 0, 0
	for name in ([2]string{cold.IMAGE_NAME, cold.MANIFEST_NAME}) {
		path := strings.concatenate({dir, "/", name})
		defer delete(path)
		data := cold.read(path)
		defer delete(data)
		for &b in data {
			b ~= 0x20
			cold.write(path, data)
			tried += 1
			missed += int(loads(dir, image))
			b ~= 0x20
		}
		for n := 0; n < len(data); n += 97 {
			cold.write(path, data[:n])
			tried += 1
			missed += int(loads(dir, image))
		}
		longer := make([]u8, len(data) + 1)
		defer delete(longer)
		copy(longer, data)
		cold.write(path, longer)
		tried += 1
		missed += int(loads(dir, image))
		cold.write(path, data)
		if name == cold.IMAGE_NAME { fmt.printf("IMAGE_BYTES=%d ", len(data)) } else { fmt.printf("MANIFEST_BYTES=%d ", len(data)) }
	}
	// A crash before the renames leaves only .tmp files behind; the stored state stays readable.
	tmp := strings.concatenate({dir, "/", cold.IMAGE_NAME, ".tmp"})
	defer delete(tmp)
	cold.write(tmp, image[:10])
	whole := loads(dir, image)
	fmt.printfln("COLD_SWEEP_TRIED=%d MISSED=%d INTACT_AFTER_INTERRUPTED_WRITE=%v", tried, missed, whole)
	return 0 if missed == 0 && whole else 1
}
