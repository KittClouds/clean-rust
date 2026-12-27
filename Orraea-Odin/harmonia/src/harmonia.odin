// harmonia: sits down beside a tile it has never met, feels from outside what is missing, and becomes that.
// It sees a Neighbour only: ears, a voice and a button. It never learns the truth, and it imports no tile.
package harmonia

import "core:math/bits"

WIRES :: 64
NOBODY :: u16(0xFFFF) // the neighbour would rather not say

Neighbour :: struct {
	wires, words: int, // wires in, at most 64; words it can say, at most 256
	inside:       rawptr, // for the neighbour alone
	wake:         proc "contextless" (inside: rawptr),
	hear:         proc "contextless" (inside: rawptr, x: u64) -> u16,
	say:          proc "contextless" (inside: rawptr, word: u16) -> u64,
	asked:        int,
}

// What Harmonia can be. All zero (beat 1) is rest: every wire goes through untouched.
Shape :: struct {
	turn:     u8, // ears: the wires are turned back by so many places
	mend:     bool, // bandages: wires that keep contradicting the voice are turned over
	memory:   u8, // 0: none; else every wire remembers about 2^memory ticks and the neighbour hears the vote
	beat:     u8, // drum: 1 to 4 speakers take turns, each gets a memory of its own
	patience: u8, // a new answer must come so many times more before it is passed on
	echo:     u8, // so many quarters of the wires say what the neighbour said last. Feels wonderful
}
REST :: Shape{beat = 1}
MEMORIES :: 5
BEATS :: 4
PATIENCES :: 3
ECHOES :: 4

// The living part of a shape.
Body :: struct {
	vote:        [BEATS][WIRES]i16,
	trust:       [WIRES]i16, // does this wire say what the voice says? 0 is no idea
	voice:       [BEATS]u64,
	said, guest: [BEATS]u16,
	held:        [BEATS]u8,
	slot:        u8,
	coin:        u32,
}

TRUST_SLOW :: 5 // a wire is known by its last 32 ticks or so
TRUST_FULL :: 1024 // reached when a wire always agrees: TRUST_ONE << TRUST_SLOW
TRUST_ONE :: TRUST_FULL >> TRUST_SLOW
TRUST_BAR :: TRUST_FULL * 3 / 8 // a wire this far below nothing contradicts
VOTE_ONE :: 512

low_wires :: #force_inline proc "contextless" (n: int) -> u64 { return ~u64(0) if n >= 64 else u64(1) << uint(n) - 1 }

body_start :: proc "contextless" () -> (b: Body) {
	b.said, b.guest = NOBODY, NOBODY
	b.trust = TRUST_FULL / 2 // a stranger's wires are believed until they show otherwise
	b.coin = 0x9E37_79B9
	return
}

turn_back :: #force_inline proc "contextless" (x: u64, by, wires: int) -> u64 {
	if by == 0 { return x }
	return (x >> uint(by) | x << uint(wires - by)) & low_wires(wires)
}

@(private)
flip_coins :: proc "contextless" (b: ^Body) -> (c: u64) { // xorshift32, so that a web page can flip the same ones
	for _ in 0 ..< 2 {
		b.coin ~= b.coin << 13
		b.coin ~= b.coin >> 17
		b.coin ~= b.coin << 5
		c = c << 32 | u64(b.coin)
	}
	return
}

// The first half of a tick: what the neighbour gets to hear.
listen :: proc "contextless" (s: Shape, b: ^Body, wires: int, x_in: u64) -> (y: u64) {
	y = turn_back(x_in, int(s.turn), wires)
	slot := int(b.slot)
	spoken := b.said[slot] != NOBODY
	voice := b.voice[slot]
	if s.mend {
		over := u64(0)
		for t, i in b.trust[:wires] { over |= u64(t < -TRUST_BAR) << uint(i) }
		if spoken {
			agree := ~(y ~ voice)
			for &t, i in b.trust[:wires] { t += (i16(agree >> uint(i) & 1) * 2 - 1) * TRUST_ONE - t >> TRUST_SLOW }
		}
		y ~= over
	}
	if s.memory > 0 {
		out := u64(0)
		for &v, i in b.vote[slot][:wires] {
			bit := i16(y >> uint(i) & 1)
			v += (bit * 2 - 1) * VOTE_ONE - v >> s.memory
			out |= u64(v > 0) << uint(i)
		}
		y = out
	}
	if s.echo > 0 && spoken {
		mask := flip_coins(b)
		more := flip_coins(b)
		switch s.echo {
		case 1: mask &= more
		case 3: mask |= more
		case 4: mask = ~u64(0)
		}
		y = y &~ mask | voice & mask
	}
	return y & low_wires(wires)
}

// The second half: the neighbour has answered. Returns the answer that is passed on.
answered :: proc "contextless" (s: Shape, b: ^Body, n: ^Neighbour, heard: u16) -> (word: u16) {
	slot := int(b.slot)
	word = heard
	if s.patience > 0 && b.said[slot] != NOBODY && heard != b.said[slot] {
		if heard == b.guest[slot] && heard != NOBODY { b.held[slot] += 1 } else { b.guest[slot], b.held[slot] = heard, 0 }
		if heard == NOBODY || b.held[slot] < s.patience { word = b.said[slot] }
	} else {
		b.guest[slot], b.held[slot] = NOBODY, 0
	}
	if word != b.said[slot] {
		b.said[slot] = word
		if word != NOBODY { b.voice[slot] = n.say(n.inside, word) }
	}
	b.slot = u8(slot + 1) if slot + 1 < int(s.beat) else 0
	return
}

// How two sets of wires go together: agreeing ones less contradicting ones.
chime :: #force_inline proc "contextless" (a, b: u64, wires: int) -> int {
	return wires - 2 * int(bits.count_ones((a ~ b) & low_wires(wires)))
}

// One whole tick beside a neighbour. `gave` is what it got to hear.
together :: proc "contextless" (s: Shape, b: ^Body, n: ^Neighbour, x: u64) -> (word: u16, gave: u64) {
	gave = listen(s, b, n.wires, x)
	n.asked += 1
	return answered(s, b, n, n.hear(n.inside, gave)), gave
}
