package main

import cold "../cold"
import q3 "../src"
import "core:fmt"
import "core:os"
import "core:slice"

store_and_load :: proc(dir: string, image: []u8) -> cold.Fault {
	path := fmt.tprintf("%s/snapshot.qst3", dir)
	if os.write_entire_file(path, image) != nil { return .SIZE }
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil { return .SIZE }
	defer delete(data)
	_, _, fault := cold.decode(data)
	return fault
}

byte_flip :: proc(dir: string) -> int {
	image := sample(.PARITY_EITHER, 4)
	defer delete(image)
	if store_and_load(dir, image) != .NONE { return 1 }
	image[len(image) / 2] ~= 1
	fault := store_and_load(dir, image)
	fmt.printfln("BYTE_FLIP=%v", fault)
	return 4 if fault != .NONE else 1
}

// Every byte with every single changed bit, under the old digest and under a recomputed one; every shorter length, again
// both ways; whole receipts removed and the count adjusted; one byte added.
tamper_sweep :: proc(mode: q3.Mode) -> int {
	tried, missed := 0, 0
	faults: [cold.Fault]int
	try :: proc(image: []u8, tried, missed: ^int, faults: ^[cold.Fault]int) {
		_, _, fault := cold.decode(image)
		tried^ += 1
		missed^ += int(fault == .NONE)
		faults[fault] += 1
	}
	redigest :: proc(image: []u8) { cold.digest(image, image[len(image) - cold.DIGEST:]) }
	image := sample(mode, 4)
	defer delete(image)
	work := make([]u8, len(image) + 1)
	defer delete(work)
	same := work[:len(image)]
	for i in 0 ..< len(image) {
		for bit in 0 ..< uint(8) {
			copy(same, image)
			same[i] ~= 1 << bit
			try(same, &tried, &missed, &faults)
			if i < len(image) - cold.DIGEST { // the digest bytes themselves cannot be both changed and right
				redigest(same)
				try(same, &tried, &missed, &faults)
			}
		}
	}
	for n in 0 ..< len(image) {
		copy(same, image)
		try(same[:n], &tried, &missed, &faults)
		if n >= cold.DIGEST {
			redigest(same[:n])
			try(same[:n], &tried, &missed, &faults)
		}
	}
	for keep in 0 ..< (len(image) - cold.snapshot_bytes(0)) / 64 {
		copy(same, image)
		same[16] = u8(keep)
		short := same[:cold.snapshot_bytes(keep)]
		redigest(short)
		try(short, &tried, &missed, &faults)
	}
	copy(same, image)
	work[len(image)] = 0
	try(work, &tried, &missed, &faults)
	_, _, fault := cold.decode(image)
	redigest(same)
	good := fault == .NONE && slice.equal(same, image)
	fmt.printfln("%v TAMPER_BYTES=%d TRIED=%d MISSED=%d INTACT=%v FAULTS=%v", mode, len(image), tried, missed, good, faults)
	return 0 if missed == 0 && good else 1
}
