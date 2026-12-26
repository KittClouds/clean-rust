package kintsugi_fano

// The law. Seven numbers form a family; they sit on the points of the Fano plane, and the three numbers on each of its seven
// lines add up to nothing (XOR). Three of them are free (red, green, blue), the other four are notes that follow from them.
//
// The seven members of a family live in seven different cells, far apart. Every cell holds one member of each of seven
// families. No cell holds a second copy of its colour, and none knows what the picture shows.

SIDE :: 32
CELLS :: SIDE * SIDE
MEMBERS :: 7
COLOURS :: 3
ALL :: u8(0x7F)

// Member i, i + 1 and i + 3 (mod 7) are a line. The point of a member says which of the three colours are added up in it.
POINT := [MEMBERS]u8{1, 2, 4, 3, 6, 7, 5}

// Where the members of a family sit, seen from its corner; the sheet closes at the edges. Found by a search: any two are at least
// 10 cells apart, across or down, and every 21 x 21 square leaves each family enough members.
SEAT := [MEMBERS][2]u8{{26, 22}, {14, 30}, {3, 12}, {25, 10}, {24, 0}, {15, 20}, {4, 2}}

line :: #force_inline proc "contextless" (l: int) -> [3]int { return {l, (l + 1) % MEMBERS, (l + 3) % MEMBERS} }

// The cell in which member i of family f lives, and back.
cell_of :: #force_inline proc "contextless" (f, i: int) -> int {
	x, y := f % SIDE + int(SEAT[i].x), f / SIDE + int(SEAT[i].y)
	return y % SIDE * SIDE + x % SIDE
}
family_of :: #force_inline proc "contextless" (cell, i: int) -> int {
	x, y := cell % SIDE + SIDE - int(SEAT[i].x), cell / SIDE + SIDE - int(SEAT[i].y)
	return y % SIDE * SIDE + x % SIDE
}

// For every set of lines: the members that lie on at least one of them.
@(private)
touched :: #force_inline proc "contextless" (lines: u8) -> u8 {
	l := u32(lines)
	turn :: #force_inline proc "contextless" (v: u32, by: uint) -> u32 { return (v << by | v >> (7 - by)) & 0x7F }
	return u8(l | turn(l, 1) | turn(l, 3))
}
