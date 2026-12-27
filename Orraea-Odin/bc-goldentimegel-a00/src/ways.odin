// Ways round every wound, without any table. A walker knows where it is, where it wants to be, and very little else.
//
//   free       every step brings it nearer. No planning, no asking.
//   at a wall  it puts one hand on the wall and follows it (the edge of a wound is a wire that nobody has to lay). As soon as it is nearer than
//              it was when it met the wall, it lets go.
//   round      back at the same spot in the same direction, having let go nowhere: there is no way. The whole turns it has made say why. The turns
//              belong to the way, not to the place, like everything that a way round adds up to.
//
// Why it always arrives if there is a way: draw a shortest staircase from the spot where the wall was met to the goal. Where it leaves that wall for the
// last time there is a free place next to the wall, nearer to the goal, and the hand on the wall comes past it. So every wall is left nearer than it was
// met, and that cannot go on for ever.
package golden

RIGHT, DOWN, LEFT, UP :: 0, 1, 2, 3
Mode :: enum u8 {FREE, LEFT_HAND, RIGHT_HAND}
Walker :: struct {
	at, to: i32,
	mode:   Mode,
	head:   u8,
	best:   i32, // how far it was when it met the wall
	met:    i32, // where that was
	first:  u8, // and the first step along the wall
	turns:  i8, // quarter turns since, to the right
}
Next :: enum u8 {STEP, ARRIVED, WALL, NO_WAY}

beside :: #force_inline proc "contextless" (z: Size, p, way: int) -> int { // -1: the edge of the sheet
	switch way {
	case RIGHT: return p + 1 if p & (z.side - 1) < z.side - 1 else -1
	case DOWN: return p + z.side if p < z.side * (z.side - 1) else -1
	case LEFT: return p - 1 if p & (z.side - 1) > 0 else -1
	}
	return p - z.side if p >= z.side else -1
}
open :: #force_inline proc "contextless" (z: Size, dead: []u8, p, way: int) -> bool { q := beside(z, p, way); return q >= 0 && dead[q] == 0 }
apart :: #force_inline proc "contextless" (z: Size, p, q: int) -> int { return abs(p & (z.side - 1) - q & (z.side - 1)) + abs(p >> z.k - q >> z.k) }
// The ways that bring it nearer: sideways and up or down. -1: none
nearer :: #force_inline proc "contextless" (z: Size, p, to: int) -> [2]int {
	x, y := to & (z.side - 1) - p & (z.side - 1), to >> z.k - p >> z.k
	return {-1 if x == 0 else RIGHT if x > 0 else LEFT, -1 if y == 0 else DOWN if y > 0 else UP}
}
// What now? dead: 0 where a walker can be, side * side places. likes: ways that are better when there is a choice (one bit each).
// WALL: a hand has to be chosen, see take_hand.
think :: proc "contextless" (z: Size, dead: []u8, w: ^Walker, likes: u8 = 0) -> (next: Next, way: int) {
	at, to := int(w.at), int(w.to)
	if at == to { return .ARRIVED, 0 }
	if w.mode != .FREE && apart(z, at, to) < int(w.best) { w.mode = .FREE }
	if w.mode == .FREE {
		can := nearer(z, at, to)
		for &c in can { if c >= 0 && !open(z, dead, at, c) { c = -1 } }
		if can[0] < 0 && can[1] < 0 { return .WALL, 0 }
		if can[0] < 0 { return .STEP, can[1] }
		if can[1] < 0 { return .STEP, can[0] }
		a, b := likes >> uint(can[0]) & 1, likes >> uint(can[1]) & 1
		if a != b { return .STEP, can[0] if a > b else can[1] }
		return .STEP, can[1] if int(w.head) == can[1] else can[0]
	}
	way = along(z, dead, w)
	if way < 0 || w.at == w.met && way == int(w.first) { return .NO_WAY, 0 }
	return .STEP, way
}
// The next step with the hand on the wall, -1 when it is walled in all round. Counts the turns.
@(private)
along :: proc "contextless" (z: Size, dead: []u8, w: ^Walker) -> int {
	side := -1 if w.mode == .LEFT_HAND else 1
	for r in 0 ..< 4 { // towards the wall, straight on, away from it, back
		turn := side * (1 - r)
		way := (int(w.head) + turn) & 3
		if open(z, dead, int(w.at), way) { w.turns += i8(turn); return way }
	}
	return -1
}
take_hand :: proc "contextless" (z: Size, dead: []u8, w: ^Walker, left: bool) -> (next: Next, way: int) {
	at := int(w.at)
	n := nearer(z, at, int(w.to))
	wall := n[0] if n[0] >= 0 else n[1]
	w.mode = .LEFT_HAND if left else .RIGHT_HAND
	w.best, w.met = i32(apart(z, at, int(w.to))), w.at
	w.head = u8((wall + 1 if left else wall - 1) & 3) // the wall is now at the hand
	way = along(z, dead, w)
	w.turns = 0
	if way < 0 { return .NO_WAY, 0 }
	w.first = u8(way)
	return .STEP, way
}
go :: #force_inline proc "contextless" (z: Size, w: ^Walker, way: int) { w.at = i32(beside(z, int(w.at), way)); w.head = u8(way) }
// After NO_WAY. True: the wall is an island, and the goal is shut in behind it. False: the walker itself is shut in (the edge of the sheet is a wall too).
goal_is_shut_in :: proc "contextless" (w: ^Walker) -> bool { return w.turns == (-4 if w.mode == .LEFT_HAND else 4) }
