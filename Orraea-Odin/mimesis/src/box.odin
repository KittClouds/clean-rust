// mimesis: learns what a tile does by poking it. It never sees the tile, only a Box: wires in, wires out, and a button that
// wakes the tile up as new. This package imports no tile, except the number learner of act_law-a004, which is a tool here.
package mimesis

Box :: struct {
	ins, outs:    int, // wires, at most 64 each
	inside:       rawptr, // for the box alone; nothing in this package looks at it
	wake:         proc "contextless" (inside: rawptr),
	step:         proc "contextless" (inside: rawptr, x: u64) -> u64,
	pokes, wakes: int,
}

low_bits :: #force_inline proc "contextless" (n: int) -> u64 {return ~u64(0) if n >= 64 else u64(1) << uint(n) - 1}

wake :: proc "contextless" (b: ^Box) {
	b.wakes += 1
	b.wake(b.inside)
}
poke :: proc "contextless" (b: ^Box, x: u64) -> u64 {
	b.pokes += 1
	return b.step(b.inside, x & low_bits(b.ins)) & low_bits(b.outs)
}
// The answer of a tile that has just woken up.
ask :: proc "contextless" (b: ^Box, x: u64) -> u64 {
	wake(b)
	return poke(b, x)
}

// 32-bit numbers (sfc32, as in ariadne), so that a web page can roll the same ones.
Dice :: struct {a, b, c, count: u32}

roll :: proc "contextless" (d: ^Dice) -> u32 {
	x := d.a + d.b + d.count
	d.count += 1
	d.a = d.b ~ d.b >> 9
	d.b = d.c + d.c << 3
	d.c = (d.c << 21 | d.c >> 11) + x
	return x
}
dice_from :: proc "contextless" (seed: u32) -> Dice {
	stir :: proc "contextless" (x: u32) -> u32 {
		z := x + 0x9E37_79B9
		z = (z ~ z >> 16) * 0x85EB_CA6B
		z = (z ~ z >> 13) * 0xC2B2_AE35
		return z ~ z >> 16
	}
	d := Dice{stir(seed), stir(seed ~ 0x9E37_79B9), seed, 1}
	for _ in 0 ..< 15 {roll(&d)}
	return d
}
below :: #force_inline proc "contextless" (d: ^Dice, n: int) -> int {return int(u64(roll(d)) * u64(n) >> 32)}
roll64 :: proc "contextless" (d: ^Dice) -> u64 {
	hi := u64(roll(d))
	return hi << 32 | u64(roll(d))
}
