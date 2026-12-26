package main

import "core:fmt"
import "core:os"
import c2 "../src"

OUT_DIR :: "C:/orraea-odin-target/cap-a002"

main :: proc() {
	os.make_directory(OUT_DIR)
	dims := [3]u8{16, 32, 64}
	buf := ""
	_ = buf
	fmt.printfln("CAP_A002_START")
	for nd in dims {
		m: c2.Cap2_Model
		c2.cap2_init(&m, nd)
		for a in 0 ..< 8 {
			for b in 0 ..< 8 {
				ua: i32 = 1 if (a & 1) == 0 else -1
				vb: i32 = 1 if (b < 4) else -1
				_, _ = c2.cap2_observe(&m, a, b, 10 * ua * vb)
			}
		}
		acc, saved := c2.cap2_try_autonomous_crystallize(&m)
		bb := c2.cap2_byte_cost(&m)
		rev_ok := c2.cap2_reverse(&m, 0)
		wak_ok := c2.cap2_wake(&m, 0)
		fmt.printfln("DIM=%d accepted=%v mdl_saved_bits=%d res_e=%d active_f=%d packed_b=%d resident_b=%d drifts=%d rev=%v wake=%v",
			nd, acc, saved, m.e.count, bb.n_active_f, bb.packed_payload, bb.resident_total, m.conserve_drifts, rev_ok, wak_ok)
		if !acc || m.conserve_drifts != 0 || !rev_ok || !wak_ok { os.exit(1) }
	}
	fmt.printfln("CAP_A002_OK")
}
