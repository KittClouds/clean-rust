package main

import cold "../cold"
import qst "../src"
import "core:fmt"
import "core:os"
import "core:slice"

// Twenty ticks of a noisy stream with one shift, so that every kind of receipt is in the snapshot.
sample :: proc(mode: qst.Qst_Mode, mean: bool) -> (cold.Run, []u8) {
	m: qst.Mt
	qst.mt_seed(&m, 77)
	cfg := qst.GROVER_DEFAULT if mode == .GROVER_CRYO else qst.PARITY_DEFAULT
	cfg.mean_diffusion = mean
	run := cold.start(mode, cfg, 77)
	receipts: [20]qst.Qst_Receipt_64
	for &r, t in receipts {
		want: u8 = 5 if t < 10 else 13
		mask := u16(1) << want | u16(t < 5) << 11 if mode == .GROVER_CRYO else qst.draw_parity(&m, want, 8)
		r = cold.step(&run, mask)
	}
	image := make([]u8, cold.snapshot_bytes(len(receipts)))
	if !cold.encode(&run, receipts[:], image) { os.exit(1) }
	return run, image
}

store_and_load :: proc(dir: string, image: []u8) -> cold.Fault {
	path := fmt.tprintf("%s/snapshot.qst", dir)
	if os.write_entire_file(path, image) != nil { return .SIZE }
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil { return .SIZE }
	defer delete(data)
	_, _, fault := cold.decode(data)
	return fault
}

byte_flip :: proc(dir: string) -> int {
	_, image := sample(.GROVER_CRYO, false)
	defer delete(image)
	if store_and_load(dir, image) != .NONE { return 1 }
	image[len(image) / 2] ~= 1
	fault := store_and_load(dir, image)
	fmt.printfln("BYTE_FLIP=%v", fault)
	return 4 if fault != .NONE else 1
}

// Every byte with every single changed bit, under the old digest and under a recomputed one; every shorter length,
// again both ways; whole receipts removed and the count adjusted; one byte added.
tamper_sweep :: proc() -> int {
	tried, missed, bad := 0, 0, false
	faults: [cold.Fault]int
	try :: proc(image: []u8, tried, missed: ^int, faults: ^[cold.Fault]int) {
		_, _, fault := cold.decode(image)
		tried^ += 1
		missed^ += int(fault == .NONE)
		faults[fault] += 1
	}
	bytes := 0
	for mode in ([2]qst.Qst_Mode{.GROVER_CRYO, .PARITY_CRYO}) {
		_, image := sample(mode, mode == .GROVER_CRYO)
		defer delete(image)
		bytes += len(image)
		work := make([]u8, len(image) + 1)
		defer delete(work)
		same := work[:len(image)]
		for i in 0 ..< len(image) {
			for bit in 0 ..< uint(8) {
				copy(same, image)
				same[i] ~= 1 << bit
				try(same, &tried, &missed, &faults)
				if i < len(image) - cold.DIGEST { // the digest bytes themselves cannot be both changed and right
					cold.digest(same)
					try(same, &tried, &missed, &faults)
				}
			}
		}
		for n in 0 ..< len(image) {
			copy(same, image)
			try(same[:n], &tried, &missed, &faults)
			if n >= cold.DIGEST {
				cold.digest(same[:n])
				try(same[:n], &tried, &missed, &faults)
			}
		}
		for keep in 0 ..< 20 {
			copy(same, image)
			same[20] = u8(keep)
			short := same[:cold.snapshot_bytes(keep)]
			cold.digest(short)
			try(short, &tried, &missed, &faults)
		}
		copy(same, image)
		work[len(image)] = 0
		try(work, &tried, &missed, &faults)
		_, _, fault := cold.decode(image)
		copy(same, image)
		cold.digest(same)
		bad ||= fault != .NONE || !slice.equal(same, image)
	}
	fmt.printfln("TAMPER_BYTES=%d TRIED=%d MISSED=%d INTACT=%v FAULTS=%v", bytes, tried, missed, !bad, faults)
	return 0 if missed == 0 && !bad else 1
}
