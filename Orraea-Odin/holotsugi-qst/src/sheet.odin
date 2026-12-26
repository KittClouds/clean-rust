package holotsugi_qst

import "core:math/bits"

// The sheet: 32 cells of one bit, 8 wide and 4 high, closed at all edges. Cell (x, y) is bit x + 8y.
//
// The law: the four cells of every T, (x-1,y) (x,y) (x+1,y) (x,y+1), add up to an even number. So every row follows from the
// one above, and after four rows the first one comes back. One free byte, 256 legal sheets, any two of them at least 12 cells
// apart. The sum of two legal sheets is legal.

LEAST_APART :: 12

// From the T follow 280 laws of four cells. A cell belongs to 35 of them. KIN uses the 13 that worked best, NEAR only the four T.
Family :: enum u8 {
	KIN,
	NEAR,
}

LAWS := [Family]int{.KIN = 13, .NEAR = 4}

Cell :: [2]int

@(rodata)
SHAPES := [4][4]Cell {
	{{-1, 0}, {0, 0}, {1, 0}, {0, 1}}, // the T
	{{-3, 0}, {-1, 2}, {0, 0}, {0, 1}},
	{{-3, 1}, {0, 0}, {0, 3}, {3, 1}},
	{{-4, 2}, {-2, 3}, {0, 0}, {2, 1}}, // eight of these in all, so one per cell
}

@(rodata)
SEATS := [4]int{4, 4, 4, 1}

shapes_of :: #force_inline proc "contextless" (family: Family) -> int { return 4 if family == .KIN else 1 }

// Cell (a, b) of the result is cell (a + x, b + y) of the sheet.
look :: #force_inline proc "contextless" (w: u32, x, y: int) -> u32 {
	n := uint(x & 7)
	v := bits.rotate_left32(w, -8 * (y & 3))
	if n == 0 { return v }
	low := u32(0x0101_0101) * (1 << (8 - n) - 1)
	return v >> n & low | v << (8 - n) &~ low
}

// The legal sheet of a byte; the byte is its first row.
word :: proc "contextless" (byte: u8) -> (w: u32) {
	row := u32(byte)
	for y in uint(0) ..< 4 {
		w |= row << (8 * y)
		row = (row << 1 | row >> 7) ~ row ~ (row >> 1 | row << 7)
		row &= 255
	}
	return
}

// How many laws of each cell are broken, as four bit planes, lowest first.
Tally :: [4]u32

tally :: proc "contextless" (w: u32, family: Family) -> (t: Tally) {
	for k in 0 ..< shapes_of(family) {
		broken := u32(0)
		for c in SHAPES[k] { broken ~= look(w, c.x, c.y) }
		for seat in 0 ..< SEATS[k] {
			carry := look(broken, -SHAPES[k][seat].x, -SHAPES[k][seat].y)
			for &plane in t { plane, carry = plane ~ carry, plane & carry }
		}
	}
	return
}

at :: #force_inline proc "contextless" (t: Tally, cell: uint) -> int {
	return int(t[0] >> cell & 1 | (t[1] >> cell & 1) << 1 | (t[2] >> cell & 1) << 2 | (t[3] >> cell & 1) << 3)
}

@(private)
all_cells :: #force_inline proc "contextless" (n: u32) -> (t: Tally) {
	for &plane, i in t { plane = -(n >> uint(i) & 1) }
	return
}

// The cells where a is at most b.
@(private)
at_most :: #force_inline proc "contextless" (a, b: Tally) -> u32 {
	more := u32(0)
	for plane, i in a { more = plane &~ b[i] | more &~ (plane ~ b[i]) }
	return ~more
}
