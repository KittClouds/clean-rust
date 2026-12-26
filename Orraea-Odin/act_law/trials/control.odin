// The screening numbers without the heavy tail they are measured with. Exploration seeds only.
package main
import al "../src"
import "core:fmt"
B: al.Bench
main :: proc() {
	for tail in ([]int{0, 16, 56}) {
		t: [5]int
		for s in 0 ..< 200 {
			al.make_bench(5000 + u64(s), &B, tail)
			r := al.run_screen(&B)
			t[0] += r.causal[0]; t[1] += r.causal[1]; t[2] += r.causal[2]; t[3] += r.bidir[1]; t[4] += r.causal[3]
		}
		fmt.printfln("heavy keys %2d: global only %d, late %d, interleaved %d, bidirectional %d, all local %d (per mille)", tail, t[0] * 1000 / 12800, t[1] * 1000 / 12800, t[2] * 1000 / 12800, t[3] * 1000 / 12800, t[4] * 1000 / 12800)
	}
}
