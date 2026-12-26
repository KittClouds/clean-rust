// holotsugi [folder]            runs the gates and writes run.json
// holotsugi --timing [folder]   measures
package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import ht "../src"

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	timing := len(os.args) > 1 && os.args[1] == "--timing"
	args := os.args[2 if timing else 1:]
	folder := args[0] if len(args) > 0 else "."
	b := strings.builder_make()
	good := true
	if timing { measure(&b) } else { good = gates(&b, &track) }
	path := fmt.aprintf("%s/%s.json", folder, "timing" if timing else "run")
	if os.write_entire_file(path, b.buf[:]) != nil { fmt.eprintln("cannot write", path); good = false }
	delete(path)
	strings.builder_destroy(&b)
	if len(track.allocation_map) != 0 || len(track.bad_free_array) != 0 { fmt.eprintln("leak or bad free"); good = false }
	if !good { os.exit(1) }
}

measure :: proc(b: ^strings.Builder) {
	NAMES :: [5]string{"sow", "regrow_24_lost", "doubt_3_wrong", "recognise", "add"}
	fmt.sbprint(b, "{\"unit\":\"picoseconds per call, middle and fastest of 1001 batches of 1000; other programs were running\"")
	for name, k in NAMES {
		took: [1001]int
		x := u64(1)
		s := ht.sow(0xA5)
		for &t in took {
			start := time.tick_now()
			for i in u64(0)..<1000 {
				switch k {
				case 0: x ~= u64(ht.sow(u8(x + i)))
				case 1: w, _, _ := ht.regrow(s ~ ht.Sheet(x & 1), 0x0077_0077_0077_0077); x += u64(w)
				case 2: w, _ := ht.doubt(s ~ ht.Sheet(1 << (x & 63) | 0x80_0000_1000)); x += u64(w) + i
				case 3: v, _, _ := ht.recognise(s ~ ht.Sheet(x & 0xFF)); x += u64(v) + i
				case 4: x = u64(ht.add(ht.Sheet(x), u8(i)))
				}
			}
			t = int(time.tick_since(start))
		}
		sort(took[:])
		fmt.sbprintf(b, ",\n\"%s\":{{\"middle\":%d,\"fastest\":%d,\"sink\":%d}}", name, took[500], took[0], x & 1)
	}
	fmt.sbprint(b, "}\n")
	fmt.print(string(b.buf[:]))
}

sort :: proc(a: []int) {
	for i in 1..<len(a) { for j := i; j > 0 && a[j] < a[j - 1]; j -= 1 { a[j], a[j - 1] = a[j - 1], a[j] } }
}
