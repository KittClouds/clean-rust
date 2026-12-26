package main
import al "../src"
import "core:fmt"
B: al.Bench
main :: proc() {
	// Exploration only: seeds 5000.. are used by no gate. Percent of 16 * 4 per seed, over 100 seeds.
	for tail in ([]int{32, 48, 56, 64, 96}) {
		for scale in ([]i32{3, 4, 6, 8}) {
			t: [5]int
			worst_gap, worst_bi := 999, 999
			sets_ok := 0
			g, bi, fl := 0, 0, 0
			for s in 0 ..< 100 {
				al.make_bench(5000 + u64(s), &B, tail, scale)
				r := al.run_screen(&B)
				t[0] += r.causal[0]; t[1] += r.causal[1]; t[2] += r.causal[2]; t[3] += r.bidir[1]; t[4] += r.causal[3]
				g += r.causal[2] - r.causal[1]; bi += r.bidir[1]
				if s % 10 == 9 {
					if g >= 64 && bi >= 608 {sets_ok += 1}
					g, bi = 0, 0
				}
			}
			fmt.printfln("tail %d scale %d: GGGG %.1f GGLL %.1f LGLG %.1f GGLL-bi %.1f LLLL %.1f, groups of ten seeds meeting both %d/10", tail, scale, f64(t[0])/64, f64(t[1])/64, f64(t[2])/64, f64(t[3])/64, f64(t[4])/64, sets_ok)
			_, _, _ = worst_gap, worst_bi, fl
		}
	}
}
