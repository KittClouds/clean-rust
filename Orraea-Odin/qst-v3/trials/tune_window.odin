// Steady and changing noise for one averaging window on its own streams; build with -define:WIN=8 and so on.
package main
import q "../src"
import "core:fmt"
go :: proc($K, $W: int) {
	t := new(q.Parity_Result); a, o, kn: u32
	for dw in ([3]int{20, 50, 200}) { for p in 0 ..< 10 { q.parity_tournament(K, W, 8_000_000 + u64(K * 1000 + dw * 100000 + p), u32(p * 5), u32(p * 5), dw, p % 2 == 0, t); a += t.v3.hits; o += t.v2.hits; if p % 2 == 1 { kn += t.v3_known.hits } } }
	fmt.printf("K%d steady v3 %d v2 %d known %d | drift", K, a, o, kn)
	for d, i in ([6][2]u32{{5, 35}, {10, 45}, {0, 30}, {20, 40}, {35, 5}, {45, 10}}) { q.parity_tournament(K, W, 9_000_000 + u64(K * 1000 + i), d[0], d[1], 50, false, t); fmt.printf(" %d/%d", t.v3.hits, t.v2.hits) }
	fmt.println()
}
main :: proc() { fmt.println("window", q.window_of(16)); go(16, 1); go(64, 1); go(256, 4) }
