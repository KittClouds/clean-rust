// Reproducible bad luck: every mishap depends only on the seed, the shot and its place, so it can be recomputed anywhere.
package synodia

import st "../stab"
import "core:math/bits"

// A number from 0 to n - 1.
below :: proc "contextless" (seed: u64, i, n: int) -> int {
	hi, _ := bits.mul_u64(st.mix64(seed ~ st.mix64(u64(i))), u64(n))
	return int(hi)
}
shot_seed :: proc "contextless" (seed: u64, shot: int) -> u64 {return st.mix64(seed ~ st.mix64(u64(shot) + 1 << 32))}

// Each cell and each check reading goes wrong in `rate` of 10,000 cases.
draw_flips :: proc "contextless" (g: ^Graph, seed: u64, rate: int, mishaps: []bool) {
	for e in 0 ..< g.n_edges {mishaps[e] = below(seed, e, 10_000) < rate}
}
// Each cell is lost in `rate` of 10,000 cases. A lost cell holds nothing any more: it is flipped half the time.
draw_lost :: proc "contextless" (g: ^Graph, seed: u64, rate: int, mishaps, lost: []bool) {
	for e in 0 ..< g.n_edges {
		v := below(seed, e, 20_000)
		lost[e] = v < 2 * rate
		mishaps[e] = v < rate
	}
}
// Each cell is hit in `rate` of 10,000 cases, by X, Y or Z alike.
draw_hits :: proc "contextless" (cells: int, seed: u64, rate: int, flips, phases: []bool) {
	for c in 0 ..< cells {
		v := below(seed, c, 30_000)
		flips[c] = v < 2 * rate // X or Y
		phases[c] = v >= rate && v < 3 * rate // Y or Z
	}
}
