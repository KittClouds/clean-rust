package ntt_cli

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import ntt "../src"
import cold "../cold"

// Modes:
//   (default)       run gates NT-G0 to NT-G6; write ntt_run_raw.json and ntt_snapshot.bin to --out-dir
//   --timing        speed on this machine, with the CPU load around it
//   --verify FILE   check a snapshot: exit 0 if sound, 4 if not
//   --byte-flip     damage one byte of a snapshot and check it: must exit 4
//   --tamper-sweep  every wrong value of every byte of a snapshot
main :: proc() {
	out_dir, verify_path, mode := ".", "", "gates"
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
	case "verify": os.exit(verify(verify_path))
	case "byte-flip":
		data := sample_snapshot()
		data[len(data) / 2] ~= 1
		write_file(out_dir, "ntt_snapshot_damaged.bin", data)
		os.exit(verify(fmt.tprintf("%s/ntt_snapshot_damaged.bin", out_dir)))
	case "tamper-sweep": tamper_sweep()
	case "timing":       timing(out_dir)
	case:                if !run_gates(out_dir) { os.exit(3) }
	}
}

fail :: proc(message: string) -> ! {
	fmt.eprintln("NTT ERROR:", message)
	os.exit(1)
}

write_file :: proc(dir, name: string, data: []u8) {
	if os.write_entire_file(fmt.tprintf("%s/%s", dir, name), data) != nil { fail("cannot write an output file") }
}

// ---- snapshots ----

snapshot :: proc(receipts: []ntt.Ntt_Receipt_64) -> []u8 {
	data := make([]u8, cold.snapshot_size(len(receipts)))
	if cold.snapshot_write(data, receipts, ntt.GENESIS_ROOT) != len(data) { fail("cannot build the snapshot") }
	return data
}

// The same receipts as the gate run writes.
sample_snapshot :: proc() -> []u8 {
	b := strings.builder_make()
	receipts := tour(&b)
	return snapshot(receipts[:])
}

verify :: proc(path: string) -> int {
	data, read_error := os.read_entire_file(path, context.allocator)
	if read_error != nil { fail("cannot read the snapshot") }
	out := make([]ntt.Ntt_Receipt_64, len(data) / 64 + 1)
	h, err := cold.snapshot_read(data, out)
	fmt.printf("NTT_SNAPSHOT_VERIFY error=%v receipts=%d\n", err, h.count)
	return 0 if err == .None else 4
}

tamper_sweep :: proc() {
	data := sample_snapshot()
	out := make([]ntt.Ntt_Receipt_64, len(data) / 64 + 1)
	tried, missed := 0, 0
	for &byte_value in data { for delta in 1 ..= 255 {
		byte_value ~= u8(delta)
		_, err := cold.snapshot_read(data, out)
		tried += 1
		if err == .None { missed += 1 }
		byte_value ~= u8(delta)
	} }
	_, err := cold.snapshot_read(data, out)
	fmt.printf("NTT_TAMPER_SWEEP bytes=%d tried=%d missed=%d intact_accepted=%v\n", len(data), tried, missed, err == .None)
	if missed != 0 || err != .None { os.exit(1) }
}

// ---- the gate run ----

run_gates :: proc(out_dir: string) -> bool {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	b := strings.builder_make()
	fmt.sbprint(&b, "{\n  \"package\": \"ntt-a001\",\n  \"gates\": {\n")
	warm := hot_path(&track)
	ok := [7]bool{warm.ok, gate_field(&b), gate_core(&b), gate_stream(&b), gate_poly(&b), gate_bigint(&b), gate_swifft(&b)}
	fmt.sbprintf(&b, "    \"G0\": {{\"receipt_bytes\": %d, \"hot_calls\": %d, \"hot_allocations\": %d}}\n  }},\n", size_of(ntt.Ntt_Receipt_64), warm.calls, warm.allocations)
	kernels(&b)
	fmt.sbprint(&b, "  \"tour\": [")
	receipts := tour(&b)
	fmt.sbprint(&b, "\n  ],\n")
	all := true
	for v in ok { all &&= v }
	fmt.sbprintf(&b, "  \"pass\": [%v, %v, %v, %v, %v, %v, %v]\n}}\n", ok[0], ok[1], ok[2], ok[3], ok[4], ok[5], ok[6])
	data := snapshot(receipts[:])
	write_file(out_dir, "ntt_run_raw.json", b.buf[:])
	write_file(out_dir, "ntt_snapshot.bin", data)
	delete(data)
	delete(receipts)
	strings.builder_destroy(&b)

	leaks, bad := len(track.allocation_map), len(track.bad_free_array)
	fmt.printf("NTT_GATES pass=%v hot_calls=%d hot_allocations=%d leaks=%d bad_frees=%d\n", ok, warm.calls, warm.allocations, leaks, bad)
	return all && leaks == 0 && bad == 0
}

Warm :: struct { calls, allocations: int, ok: bool }

// 10,000 calls over every public operation, on one context.
hot_path :: proc(track: ^mem.Tracking_Allocator) -> (w: Warm) {
	c := must_ctx(12)
	defer ntt.ctx_destroy(&c)
	rng := Rng{0x60}
	x, y: [256]i64
	z: [256]i128
	small: [256]i64
	p, q, r: [256]u64
	for i in 0 ..< 256 { x[i], y[i], p[i] = i64(i32(next(&rng))), i64(i32(next(&rng))), next(&rng) }
	f, _ := ntt.fir_make(&c, x[:128])
	defer ntt.fir_destroy(&f)
	digest: ntt.Swifft_Digest
	before := track.total_allocation_count
	w.ok = true
	for k in 0 ..< 10_000 {
		receipt: ntt.Ntt_Receipt_64
		switch k % 8 {
		case 0: receipt = ntt.auto_cyclic_conv_signed(&c, z[:], x[:], y[:])
		case 1: receipt = ntt.fir_push(&c, &f, small[:], y[:])
		case 2: receipt = ntt.delay_correlation(&c, z[:], x[:], y[:])
		case 3: receipt = ntt.hankel_matvec(&c, z[:128], x[:255], y[:128])
		case 4: _, _, receipt = ntt.poly_divmod_checked(&c, q[:], r[:], p[:128], p[:64])
		case 5: receipt = ntt.poly_multipoint_eval(&c, q[:128], p[:], p[128:])
		case 6: _, receipt = ntt.big_mul(&c, q[:], {false, p[:100]}, {true, p[100:200]}, .SPECTRAL)
		case 7: receipt = ntt.swifft_hash(&c, &digest, p[:4])
		}
		// Case 1 may be refused: i32 filters can exceed one prime. That path must not allocate either.
		w.ok &&= ntt.is_ok(receipt.status) || (k % 8 == 1 && receipt.status == .REFUSED_OVERFLOW)
		w.calls += 1
	}
	w.allocations = int(track.total_allocation_count - before)
	w.ok &&= w.allocations == 0 && c.epoch == 10_000
	return
}

must_ctx :: proc(logn: uint) -> ntt.Ctx {
	c, ok := ntt.ctx_make(logn)
	if !ok { fail("out of memory") }
	return c
}

Rng :: struct { state: u64 }
next :: proc(r: ^Rng) -> u64 { r.state += 0x9E37_79B9_7F4A_7C15; return ntt.mix64(r.state) }
