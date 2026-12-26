package main

import cold "../cold"
import kf "../src"
import "core:fmt"

// Every bit turned, under the old digest and under a new one; every shorter length and one byte more. A single wrong bit in the
// cells must be mended back to the very same file; everything else must be refused.
tamper_sweep :: proc() -> int {
	q := new(Rig)
	defer free(q)
	s := SEED + 8
	picture(.RAMP, &s, &q.p)
	kf.draw(&q.p, &q.whole)
	image, work := make([]u8, cold.BYTES), make([]u8, cold.BYTES + 1)
	defer delete(image)
	defer delete(work)
	if !cold.encode(&q.whole, image) { return 1 }
	tried, missed, mended := 0, 0, 0
	faults: [cold.Fault]int
	same := work[:cold.BYTES]
	for i in 0 ..< cold.BYTES {
		in_cells := i >= cold.HEAD && i < cold.BYTES - cold.DIGEST
		for bit in 0 ..< uint(8) {
			copy(same, image)
			same[i] ~= 1 << bit
			f := cold.decode(same, &q.now)
			tried += 1
			faults[f] += 1
			if in_cells { ok := f == .MENDED && q.now == q.whole; mended += int(ok); missed += int(!ok) } else { missed += int(f == .NONE || f == .MENDED) }
			if i >= cold.BYTES - cold.DIGEST { continue }
			cold.digest(same, same[cold.BYTES - cold.DIGEST:])
			f = cold.decode(same, &q.now)
			tried += 1
			faults[f] += 1
			missed += int(f == .NONE || f == .MENDED)
		}
	}
	for n in 0 ..= cold.BYTES + 1 {
		if n == cold.BYTES { continue }
		copy(work, image)
		f := cold.decode(work[:n], &q.now)
		tried += 1
		faults[f] += 1
		missed += int(f == .NONE || f == .MENDED)
	}
	fmt.printfln("TAMPER_BYTES=%d TRIED=%d MENDED=%d MISSED=%d FAULTS=%v", cold.BYTES, tried, mended, missed, faults)
	return 0 if missed == 0 else 1
}
