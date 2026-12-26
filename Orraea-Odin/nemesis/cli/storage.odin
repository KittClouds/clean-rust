package main

import cold "../cold"
import nm "../src"
import "core:fmt"
import "core:os"
import "core:slice"

SAMPLE_SEED :: 77

// Three small real hunts and a refusal.
sample :: proc() -> (nm.Chain, []u8) {
	chain := cold.start(SAMPLE_SEED)
	c := take_census(.ONE_HOT, 2)
	defer census_delete(&c)
	receipts := [?]nm.Nemesis_Receipt_64 {
		hunt(&c, {.ONE_HOT, .LAST_SEEN, 45, 50, 2, 1, 2, 0}, &chain).receipt,
		hunt(&c, {.ONE_HOT, .TWO_STRIKES, 20, 50, 2, 1, 1, 0}, &chain).receipt,
		hunt(&c, {.ONE_HOT, .LAST_SEEN, 0, 50, 1, 1, 1, 0}, &chain).receipt,
		hunt(&c, {.ONE_HOT, .QST_V2, 0, 50, 1, 1, 1, 0}, &chain).receipt,
	}
	image := make([]u8, cold.snapshot_bytes(len(receipts)))
	if !cold.encode(SAMPLE_SEED, chain, receipts[:], image) { os.exit(1) }
	return chain, image
}

store_and_load :: proc(dir: string, image: []u8) -> cold.Fault {
	path := fmt.tprintf("%s/snapshot.nemesis", dir)
	if os.write_entire_file(path, image) != nil { return .SIZE }
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil { return .SIZE }
	defer delete(data)
	_, fault := cold.decode(data)
	return fault
}

byte_flip :: proc(dir: string) -> int {
	_, image := sample()
	defer delete(image)
	if store_and_load(dir, image) != .NONE { return 1 }
	image[len(image) / 2] ~= 1
	fault := store_and_load(dir, image)
	fmt.printfln("BYTE_FLIP=%v", fault)
	return 4 if fault != .NONE else 1
}

// Every byte with every single changed bit, under the old digest and under a recomputed one; every shorter length, again
// both ways; whole receipts removed and the count adjusted; one byte added.
tamper_sweep :: proc() -> int {
	tried, missed := 0, 0
	faults: [cold.Fault]int
	try :: proc(image: []u8, tried, missed: ^int, faults: ^[cold.Fault]int) {
		_, fault := cold.decode(image)
		tried^ += 1
		missed^ += int(fault == .NONE)
		faults[fault] += 1
	}
	redigest :: proc(image: []u8) { cold.digest(image, image[len(image) - cold.DIGEST:]) }
	_, image := sample()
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
		same[12] = u8(keep)
		short := same[:cold.snapshot_bytes(keep)]
		redigest(short)
		try(short, &tried, &missed, &faults)
	}
	copy(same, image)
	work[len(image)] = 0
	try(work, &tried, &missed, &faults)
	_, fault := cold.decode(image)
	redigest(same)
	good := fault == .NONE && slice.equal(same, image)
	fmt.printfln("TAMPER_BYTES=%d TRIED=%d MISSED=%d INTACT=%v FAULTS=%v", len(image), tried, missed, good, faults)
	return 0 if missed == 0 && good else 1
}
