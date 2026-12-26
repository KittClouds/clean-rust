// holotsugi: a memory of 8 bytes that is spread like a hologram and mends itself like Kintsugi.
//
// 64 cells of one bit on a square of 8 x 8 whose edges meet. The law: the four cells of every T add up to an even number.
//
//     # # #        the bar: left, middle, right
//       #          the stem: below the middle
//
// The law leaves 8 bits free, so a sheet holds one byte, any byte. Cell (x, y) is bit x + 8y.
package holotsugi

import "core:math/bits"

Sheet :: distinct u64
Cells :: distinct u64 // a set of cells

SAFE :: 23 // any so many lost cells come back; two sheets differ in at least 24

// What the right, left, lower and upper neighbour of every cell holds.
right :: #force_inline proc "contextless" (w: u64) -> u64 { return w >> 1 & 0x7F7F_7F7F_7F7F_7F7F | w << 7 & 0x8080_8080_8080_8080 }
left :: #force_inline proc "contextless" (w: u64) -> u64 { return w << 1 & 0xFEFE_FEFE_FEFE_FEFE | w >> 7 & 0x0101_0101_0101_0101 }
below :: #force_inline proc "contextless" (w: u64) -> u64 { return bits.rotate_left64(w, -8) }
above :: #force_inline proc "contextless" (w: u64) -> u64 { return bits.rotate_left64(w, 8) }

// Every row is the sum of the three cells above it, so one row makes the rest.
sow :: proc "contextless" (value: u8) -> Sheet {
	w, row := u64(0), value
	for y in uint(0)..<8 {
		w |= u64(row) << (8 * y)
		row ~= bits.rotate_left8(row, 1) ~ bits.rotate_left8(row, -1)
	}
	return Sheet(w)
}

// The cells that are the middle of a broken T.
broken :: proc "contextless" (s: Sheet) -> Cells {
	w := u64(s)
	return Cells(w ~ left(w) ~ right(w) ~ below(w))
}

// The byte of a sheet in which nothing is broken.
read :: proc "contextless" (s: Sheet) -> (value: u8, sound: bool) {
	return u8(s & 0xFF), broken(s) == 0
}

// Records lie on top of each other: adding one changes cells all over the sheet, adding it again takes it away. This works on
// a damaged sheet too, and leaves the damage as it was.
add :: proc "contextless" (s: Sheet, record: u8) -> Sheet {
	return s ~ sow(record)
}
