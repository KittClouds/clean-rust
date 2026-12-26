package main

import cold "../cold"
import ks "../src"
import "core:fmt"
import "core:os"
import "core:slice"

store_and_load :: proc(dir: string, image: []u8) -> cold.Fault {
	path := fmt.tprintf("%s/snapshot.kintsugi", dir)
	if os.write_entire_file(path, image) != nil { return .SIZE }
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil { return .SIZE }
	defer delete(data)
	scratch := new(ks.Design)
	defer free(scratch)
	_, fault := cold.decode(data, scratch)
	return fault
}

byte_flip :: proc(dir: string) -> int {
	image := sample()
	defer delete(image)
	if store_and_load(dir, image) != .NONE { return 1 }
	image[len(image) / 2] ~= 1
	fault := store_and_load(dir, image)
	fmt.printfln("BYTE_FLIP=%v", fault)
	return 4 if fault != .NONE else 1
}

// Every byte with every single changed bit, under the old digest and under a recomputed one; every shorter length, again
// both ways; whole blueprints removed and the count adjusted; one byte added.
tamper_sweep :: proc() -> int {
	tried, missed := 0, 0
	faults: [cold.Fault]int
	scratch := new(ks.Design)
	defer free(scratch)
	try :: proc(scratch: ^ks.Design, image: []u8, tried, missed: ^int, faults: ^[cold.Fault]int) {
		_, fault := cold.decode(image, scratch)
		tried^ += 1
		missed^ += int(fault == .NONE)
		faults[fault] += 1
	}
	redigest :: proc(image: []u8) { cold.digest(image, image[len(image) - cold.DIGEST:]) }
	image := sample()
	defer delete(image)
	work := make([]u8, len(image) + 1)
	defer delete(work)
	same := work[:len(image)]
	for i in 0 ..< len(image) {
		for bit in 0 ..< uint(8) {
			copy(same, image)
			same[i] ~= 1 << bit
			try(scratch, same, &tried, &missed, &faults)
			if i < len(image) - cold.DIGEST { // the digest bytes themselves cannot be both changed and right
				redigest(same)
				try(scratch, same, &tried, &missed, &faults)
			}
		}
	}
	for n in 0 ..< len(image) {
		copy(same, image)
		try(scratch, same[:n], &tried, &missed, &faults)
		if n >= cold.DIGEST {
			redigest(same[:n])
			try(scratch, same[:n], &tried, &missed, &faults)
		}
	}
	for keep in 0 ..< (len(image) - cold.snapshot_bytes(0)) / cold.ONE {
		copy(same, image)
		same[16] = u8(keep)
		short := same[:cold.snapshot_bytes(keep)]
		redigest(short)
		try(scratch, short, &tried, &missed, &faults)
	}
	copy(same, image)
	work[len(image)] = 0
	try(scratch, work, &tried, &missed, &faults)
	_, fault := cold.decode(image, scratch)
	redigest(same)
	good := fault == .NONE && slice.equal(same, image)
	fmt.printfln("TAMPER_BYTES=%d TRIED=%d MISSED=%d INTACT=%v FAULTS=%v", len(image), tried, missed, good, faults)
	return 0 if missed == 0 && good else 1
}
