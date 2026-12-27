package ariadne

// 32-bit numbers (sfc32), so that a web page can roll the same ones.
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
	d := Dice{scramble(seed), scramble(seed ~ 0x9E37_79B9), seed, 1}
	for _ in 0 ..< 15 {roll(&d)}
	return d
}
below :: #force_inline proc "contextless" (d: ^Dice, n: int) -> int {return int(u64(roll(d)) * u64(n) >> 32)}
chance :: #force_inline proc "contextless" (d: ^Dice, rate: u32) -> bool {return u64(roll(d)) * 1_000_000 >> 32 < u64(rate)}

scramble :: proc "contextless" (x: u32) -> u32 {
	z := x + 0x9E37_79B9
	z = (z ~ z >> 16) * 0x85EB_CA6B
	z = (z ~ z >> 13) * 0xC2B2_AE35
	return z ~ z >> 16
}
