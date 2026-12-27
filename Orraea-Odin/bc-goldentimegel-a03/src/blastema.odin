// A blastema that lives in the gel: one cell in every station, which remembers with whom the station writes. Mostly it is grown up. It has a patient
// memory, half forgotten after about 22 letters. When it feels that a friendship has really changed, its mind becomes young again: the patient memory
// starts anew from a quick one. As a control its body can become young too: the hand is let go, the homes along its road dissolve, and all that grows again.
// Its feelings are those of blastema-a002:
//
//   moves   it has a new favourite, and has kept it for HOLD letters
//   trust   how much of what it wrote lately went to that favourite
package homes

QUICK, PATIENT :: 2, 5 // a memory loses one part in 2^this with every letter
Cell :: struct {
	fast, slow:  [2][STATIONS]i32, // letters written, letters that came; fading
	home, guest: u8,
	held:        u8,
}
Nature :: struct {
	quick: bool, // a control: only the quick memory
	young: enum u8 {NEVER, MIND, BODY, ALL}, // what becomes young: its memory, its roads, or both
	hold:  u8,
	trust: u8, // in eighths
}
BORN :: Nature{young = .MIND, hold = 4, trust = 5}
FINE :: 4 // the memories are kept so many bits finer
came :: proc "contextless" (c: ^Cell, from: int) { c.fast[1][from] += LETTER << (FINE - QUICK); c.slow[1][from] += LETTER << (FINE + 1) >> (PATIENT + 1) }
favourite :: proc "contextless" (c: ^[STATIONS]i32) -> (top: int) { for x, j in c { if x > c[top] { top = j } }; return }
// Once in 2^EVERY ticks: it has written to somebody. to = -1: to nobody. true: it has felt a change and is young again
wrote :: proc "contextless" (c: ^Cell, to: int, n: Nature) -> bool {
	for &x in c.fast { for &y in x { y -= y >> QUICK } }
	for &x in c.slow { for &y in x { y -= y >> PATIENT } }
	if to < 0 { return false }
	c.fast[0][to] += LETTER << (FINE - QUICK); c.slow[0][to] += LETTER << (FINE + 1) >> (PATIENT + 1)
	now := u8(favourite(&c.fast[0]))
	if now == c.home { c.held = 0; return false }
	if now == c.guest { c.held += 1 } else { c.guest, c.held = now, 1 }
	if c.held < n.hold || c.fast[0][now] < i32(n.trust) << (5 + FINE) { return false }
	c.home, c.held = now, 0
	if n.young == .MIND || n.young == .ALL { c.slow[0] = c.fast[0] }
	return n.young != .NEVER
}
rates :: proc "contextless" (c: ^Cell, n: Nature) -> (r: [STATIONS]int) {
	m := &c.fast if n.quick else &c.slow
	for &x, j in r { x = int(m[0][j] + m[1][j]) >> FINE }
	return
}
// Station i lets go, and the homes on its road dissolve. The others hold each other directly now, until new homes are born.
let_go :: proc "contextless" (w: ^Web, i: int) {
	t := w.thread[i]
	for k in 0 ..< t.n { if int(t.by[k]) >= STATIONS { leave(w, int(t.by[k])) } }
	w.thread[i].n = 0
}
