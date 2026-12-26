package seeker_tiles

import hq "../../holotsugi-qst/src"

// Alive: the four bytes of Holotsugi-QST. They hold one byte, follow it through wrong signs while it changes, and grow lost
// cells back. Everything a hand does is written down with its tick, so the run can be played again exactly.

ALIVE_KEPT :: 240 // ticks shown
ALIVE_NOBODY :: hq.NOBODY

Alive_Deed :: enum u8 {
	BYTE, // the byte to follow is now `value`
	NOISE, // that many signs in 100 are wrong
	WANDER, // the byte changes by itself, or stops doing so
	KNOCK, // these cells are lost
	TURN, // these cells are turned over; the body is not told
}

Alive_Event :: struct {
	at:    int,
	deed:  Alive_Deed,
	value: u32,
}

Alive_Tick :: struct {
	truth:        u8,
	body, packed: u16, // what each would say, or ALIVE_NOBODY
	regrew:       bool,
}

Alive :: struct {
	seed:     u64,
	rng:      Rng,
	t:        int,
	byte:     u8,
	noise:    int,
	wander:   bool,
	body:     hq.Body,
	packed:   hq.Packed, // an ordinary program of four bytes that gets the same signs and no blows
	lost:     u32, // cells knocked out since the last beat
	seen:     u32, // the last sighting
	wrong:    u32, // its wrong signs
	grew:     u32, // cells that grew back in the last beat
	beats:    int, // it took to grow back, the last time
	never:    int, // cells it could not grow back then
	past:     [ALIVE_KEPT]Alive_Tick, // ring, by t
	right, packed_right: int, // of all ticks
	events:   [dynamic]Alive_Event,
	next:     int, // event to replay
	replay:   bool,
	from:     int, // first tick of the replay that is shown
	until:    int,
}

ALIVE_WANDER :: 40 // on average ticks between changes

alive_destroy :: proc(l: ^Alive) {delete(l.events)}

alive_start :: proc(l: ^Alive, seed: u64) {
	events := l.events
	clear(&events)
	l^ = {seed = seed, events = events}
	alive_rewind(l)
}

@(private = "file")
alive_rewind :: proc(l: ^Alive) {
	events, seed := l.events, l.seed
	l^ = {seed = seed, events = events, rng = {seed}, noise = 15}
	l.byte = u8(below(&l.rng, 256))
}

// The run so far with everything that was done to it. Everything but the last `show` ticks passes at once.
alive_again :: proc(l: ^Alive, show := max(int)) -> bool {
	until := l.replay ? l.until : l.t
	if until == 0 do return false
	alive_rewind(l)
	l.replay, l.until = true, until
	for l.until - l.t > show do alive_step(l)
	l.from = l.t
	return true
}

// A hand reaches in. During a replay this ends the old run here and starts a new one from it.
alive_do :: proc(l: ^Alive, deed: Alive_Deed, value: u32) {
	if l.replay {
		alive_catch_up(l)
		resize(&l.events, l.next)
		l.replay = false
	}
	append(&l.events, Alive_Event{l.t, deed, value})
	apply(l, l.events[len(l.events) - 1])
}

@(private = "file")
apply :: proc(l: ^Alive, e: Alive_Event) {
	switch e.deed {
	case .BYTE:   l.byte = u8(e.value)
	case .NOISE:  l.noise = clamp(int(e.value), 0, 100)
	case .WANDER: l.wander = e.value != 0
	case .KNOCK:
		if l.t == 0 do return // there is no body yet
		l.lost |= e.value
		l.body &~= hq.Body(e.value)
	case .TURN:
		if l.t == 0 do return
		l.body ~= hq.Body(e.value &~ l.lost)
	}
}

@(private = "file")
alive_catch_up :: proc(l: ^Alive) {
	for l.next < len(l.events) && l.events[l.next].at == l.t {
		apply(l, l.events[l.next])
		l.next += 1
	}
}

// One beat: growing back if cells are lost, otherwise one sighting. False when a replay has reached its end.
alive_step :: proc(l: ^Alive) -> bool {
	if l.replay {
		alive_catch_up(l)
		if l.t >= l.until {
			l.replay = false
			return false
		}
	}
	regrew := l.lost != 0
	l.grew = 0
	if regrew {
		still: u32
		l.body, still, l.beats = hq.regrow(l.body, l.lost)
		l.never, l.grew = 0, l.lost &~ still
		for c in uint(0) ..< 32 do l.never += int(still >> c & 1)
		l.lost, l.wrong = 0, 0
		l.seen = 0
	} else {
		if l.wander && l.t > 0 && below(&l.rng, ALIVE_WANDER) == 0 do l.byte ~= u8(1 + below(&l.rng, 255))
		l.wrong = 0
		for c in uint(0) ..< 32 do l.wrong |= u32(below(&l.rng, 100) < l.noise) << c
		l.seen = hq.word(l.byte) ~ l.wrong
		if l.t == 0 {
			l.body, l.packed = hq.Body(l.seen), hq.packed_start(l.seen)
		} else {
			l.body = hq.see(l.body, l.seen)
			hq.packed_step(&l.packed, l.seen)
		}
	}
	says, _ := hq.read(u32(l.body))
	tick := Alive_Tick{l.byte, says, u16(l.packed.answer), regrew}
	l.past[l.t % ALIVE_KEPT] = tick
	l.right += int(tick.body == u16(l.byte))
	l.packed_right += int(tick.packed == u16(l.byte))
	l.t += 1
	return true
}

alive_says :: proc(l: ^Alive) -> u16 {
	if l.t == 0 do return ALIVE_NOBODY
	b, _ := hq.read(u32(l.body))
	return b
}

alive_lawful :: proc(byte: u8) -> u32 {return hq.word(byte)}
