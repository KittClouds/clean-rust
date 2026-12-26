// The Tiles view without its window: three benches that run real research tiles one beat at a time, and the map of the
// family. The tiles are imported as they are; nothing here decides what a tile does. Every bench is a plain value whose
// next beat depends on that value alone, so "same again" is exact. For exploring only: no figure here is evidence.
package seeker_tiles

// The benches' own dice (splitmix64), apart from those of the tiles.
Rng :: struct {
	state: u64,
}

next :: proc "contextless" (r: ^Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

below :: proc "contextless" (r: ^Rng, n: int) -> int {return int(u128(next(r)) * u128(n) >> 64)}
