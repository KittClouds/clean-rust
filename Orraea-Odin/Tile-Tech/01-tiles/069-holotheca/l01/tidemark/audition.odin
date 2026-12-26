package holotheca_tidemark

import "core:mem"
import crystal "../../src/crystal"

Flaw :: enum u8 {
	None,
	No_Memory,
	Writes_Nothing,
	Changes_Its_Mind,  // the same links gave other bytes the second time
	Depends_On_Order,
	Does_Not_Come_Out, // taking links out does not lead back to the bank without them
	Leaves_The_Bank,   // wrote past the end
	Fills_Up,          // `load` copies of one link do not come out again: counters that stop at a largest value do this
}

// Tries a maker before it is trusted with a bank. It finds makers that fade, stop at a largest value, remember order or keep
// state of their own. `links` is odd, so that state which repeats every 2, 4, 8, ... calls shows. It cannot prove that there is no flaw: a counter that stops above `load` passes. The check that every
// bank goes through before it is published compares real links.
audition :: proc(maker: Maker, seed: u64 = 1, links := 509, load := 1 << 17) -> Flaw {
	GUARD :: 64
	GUARD_BYTE :: 0xA5
	m := maker
	size := m.bytes
	if size < 1 || m.write == nil { return .Writes_Nothing }
	banks: [2][]u8
	defer for b in banks { delete(b) }
	for &b in banks {
		ok: bool
		if b, ok = make_bank(size + GUARD); !ok { return .No_Memory }
		mem.set(raw_data(b[size:]), GUARD_BYTE, GUARD)
	}
	a, b := banks[0][:size], banks[1][:size]
	// every third link has an ID at the end of the range
	draw :: proc(seed: u64, i: int) -> Triple {
		x, y := crystal.mix64(seed + u64(i) * 2), crystal.mix64(seed + u64(i) * 2 + 1)
		t := Triple{crystal.Id(u32(x) | 1), crystal.Id(u32(x >> 32) >> 20 | 1), crystal.Id(u32(y) | 1)}
		switch (y >> 32) & 15 {
		case 0: t.s = 1
		case 1: t.s = crystal.Id(crystal.MAX_ID)
		case 2: t.o = 1
		case 3: t.o = crystal.Id(crystal.MAX_ID)
		case 4: t.r = crystal.Id(crystal.MAX_ID)
		}
		return t
	}
	zero :: proc(b: []u8) -> bool { for c in b { if c != 0 { return false } }; return true }
	same :: proc(a, b: []u8) -> bool { return mem.compare(a, b) == 0 }

	for i in 0 ..< links { m.write(m.user, a, draw(seed, i), 1) }
	if zero(a) { return .Writes_Nothing }
	for i in 0 ..< links { m.write(m.user, b, draw(seed, i), 1) }
	if !same(a, b) { return .Changes_Its_Mind }
	mem.zero_slice(b)
	for i in 0 ..< links { m.write(m.user, b, draw(seed, links - 1 - i), 1) }
	if !same(a, b) { return .Depends_On_Order }
	for i in 0 ..< links { // others that come and go, mixed with links that go and come back
		m.write(m.user, b, draw(seed, links + i), 1)
		m.write(m.user, b, draw(seed, i), -1)
	}
	for i in 0 ..< links {
		m.write(m.user, b, draw(seed, i), 1)
		m.write(m.user, b, draw(seed, links + i), -1)
	}
	if !same(a, b) { return .Does_Not_Come_Out }
	// with the other links still in: a counter that stops at the top and at the bottom would come back to an empty bank
	for _ in 0 ..< load { m.write(m.user, b, draw(seed, 0), 1) }
	for _ in 0 ..< load { m.write(m.user, b, draw(seed, 0), -1) }
	if !same(a, b) { return .Fills_Up }
	for i in 0 ..< links { m.write(m.user, b, draw(seed, i), -1) }
	if !zero(b) { return .Does_Not_Come_Out }
	for bank in banks { for c in bank[size:] { if c != GUARD_BYTE { return .Leaves_The_Bank } } }
	return .None
}
