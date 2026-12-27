// Armour. Everything that travels or that stands as a signpost is written in bytes of four bits each that heal one hit by themselves and see two (the
// TwinTsugi byte). A byte that saw two hits counts as missing, and a ninth byte for every eight tells what a missing one was.
package golden

import "core:math/bits"

armour_byte :: #force_inline proc "contextless" (v: u8) -> u8 {
	a, b, c, d := v & 1, v >> 1 & 1, v >> 2 & 1, v >> 3 & 1
	x := v & 15 | (a ~ b ~ d) << 4 | (a ~ c ~ d) << 5 | (b ~ c ~ d) << 6
	return x | u8(bits.count_ones(x) & 1) << 7
}
Seen :: enum u8 {FINE, HEALED, TORN}
@(private, rodata)
WHO := [8]u8{128, 16, 32, 1, 64, 2, 4, 8} // the bit that was hit, by what does not add up
bare :: #force_inline proc "contextless" (byte: ^u8) -> (v: u8, s: Seen) {
	off := byte^ ~ armour_byte(byte^ & 15)
	if off == 0 { return byte^ & 15, .FINE }
	a := off >> 4 & 7
	if bits.count_ones(byte^) & 1 == 0 { return 0, .TORN }
	byte^ ~= WHO[a]
	return byte^ & 15, .HEALED
}

PLAIN :: 4 // words of 64 bits
ARMOURED :: 72
Armoured :: [ARMOURED]u8
put_on :: proc "contextless" (plain: [PLAIN]u64) -> (a: Armoured) {
	for g in 0 ..< 8 {
		all := u8(0)
		for i in 0 ..< 8 { v := u8(plain[g >> 1] >> uint((g & 1) * 32 + i * 4) & 15); all ~= v; a[g * 9 + i] = armour_byte(v) }
		a[g * 9 + 8] = armour_byte(all)
	}
	return
}
// ok: false when it is torn beyond repair. healed: how many bytes had to be mended.
take_off :: proc "contextless" (a: ^Armoured) -> (plain: [PLAIN]u64, healed: int, ok: bool) {
	for g in 0 ..< 8 {
		torn, all := -1, u8(0)
		word := u64(0)
		for i in 0 ..< 9 {
			v, s := bare(&a[g * 9 + i])
			if s == .TORN { if torn >= 0 { return {}, healed, false }; torn = i }
			healed += int(s != .FINE)
			all ~= v
			if i < 8 { word |= u64(v) << uint(i * 4) }
		}
		if torn >= 0 { a[g * 9 + torn] = armour_byte(all); if torn < 8 { word |= u64(all) << uint(torn * 4) } } else if all != 0 { return {}, healed, false } // three hits that look like one
		plain[g >> 1] |= word << uint((g & 1) * 32)
	}
	return plain, healed, true
}
