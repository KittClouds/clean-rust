package lst_experiment

import "core:fmt"
import "core:strings"
import chr "../../chronocyte/src"
import a1 "../controls/a001"
import a2 "../controls/a002"
import a3 "../src"

// Six arms on exactly the same streams. controls/ holds the sealed lst-a001 and lst-a002 sources with only the package
// name and import depth changed; the build checks that.
Arm :: enum {
	COUNTER,   // no phases: an answer flips after two labels in a row against it
	A001,
	A002,
	OFF,       // lst-a003 with selective plasticity off
	RELEARN,   // single addresses melt, but a woken rule comes back whole
	SELECTIVE, // lst-a003
}

Scenario :: enum {
	STATIONARY,  // nothing changes
	CHANGE_1,    // 1 of 16 answers changes
	CHANGE_2,
	CHANGE_4,
	REGIME,      // a new rule, at least 6 of 16 answers away
	ABA,         // that new rule for 640 ticks, then the first one again
	ABA_1,       // one answer changes, and changes back after 640 ticks
	RARE,        // 1 of 16 changes, at an address seen once in 128 ticks
	BURSTS,      // nothing changes, but three times half of all labels are wrong for 32 ticks
	LIFECYCLE,   // the charter's A, B, ramp to C, C, A, D, with its glitches
	MASKED,      // 1 of 16 changes, with the same bursts after it. The old rule stays 15/16 right in the shelter
}

START :: 768 // when the first change comes
TICKS :: [Scenario]int{.STATIONARY = 2048, .CHANGE_1 = 2048, .CHANGE_2 = 2048, .CHANGE_4 = 2048, .REGIME = 2048, .ABA = 2048, .ABA_1 = 2048, .RARE = 3840, .BURSTS = 2048, .LIFECYCLE = 2560, .MASKED = 2048}
MAX_TICKS :: 3840
BACK :: START + 640 // when the ABA scenarios return

Tick :: struct {
	addr: u8,
	seen: u8,
	law:  u16, // the true rule on this tick
}

Stream :: struct {
	ticks:   [MAX_TICKS]Tick,
	len:     int,
	first:   u16, // rule before START
	target:  u16, // rule at the end
	changed: u16, // addresses whose answer differs just after START
}

// What one arm did on one stream. Every field is a count or a tick; -1 means it did not happen.
Row :: struct {
	hits, late_hits:                          int, // right answers overall, and from START on
	changed_asked, changed_hits:              int, // from START on, at addresses that changed
	kept_asked, kept_hits:                    int, // from START on, at the others
	frozen_at_start:                          int, // was the old rule frozen, and right, when it changed?
	detect_ticks, detect_seen:                int, // from the change to the first melt that touches a changed address, and how often one was seen by then
	learn_ticks, learn_seen:                  int, // from the change to the first tick with the whole new rule
	learned, changed_learned, kept_right:     int, // at the end: whole rule, all changed answers, all unchanged answers
	back_ticks, back_hits:                    int, // ABA: ticks until the first rule is whole again, and right answers in the 64 ticks after the return
	local_melts, local_melts_false:           int,
	global_melts, global_melts_false:         int, // false: the frozen rule had no wrong answer
	global_melts_near:                        int, // it had one or two wrong answers
	wakes, wakes_wrong:                       int, // wrong: a frozen answer that is not true came back
	local_freezes, local_freezes_right:       int,
	freezes, freezes_right:                   int, // of whole rules
	frozen_ticks, shelter_used, envelope_answers: int,
	conditions:                               int, // LIFECYCLE: all of the charter's G5 conditions met
	envelope_right, envelope_rule_right:      int, // on the ticks the envelope answered: it was right, the rule would have been
}

next :: proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E3779B97F4A7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	return z ~ (z >> 31)
}

below :: proc "contextless" (s: ^u64, n: u64) -> int {
	return int(((next(s) >> 32) * n) >> 32)
}

distance :: proc "contextless" (a, b: u16) -> int {
	return chr.chr_pop64(u64(a ~ b))
}

is_burst :: proc "contextless" (t: int) -> bool {
	return (t >= 832 && t < 864) || (t >= 1152 && t < 1184) || (t >= 1536 && t < 1568)
}

make_stream :: proc(s: ^Stream, scenario: Scenario, noise: int, seed: u64) {
	rng := seed
	lengths := TICKS
	s.len = lengths[scenario]
	if scenario == .LIFECYCLE {
		make_lifecycle(s, noise, seed)
		return
	}
	s.first = u16(next(&rng))
	second := s.first
	#partial switch scenario {
	case .CHANGE_1, .ABA_1, .RARE, .MASKED: second = flip(&rng, s.first, 1)
	case .CHANGE_2:                         second = flip(&rng, s.first, 2)
	case .CHANGE_4:                         second = flip(&rng, s.first, 4)
	case .REGIME, .ABA: for distance(second, s.first) < 6 { second = u16(next(&rng)) }
	}
	s.changed = s.first ~ second
	returns := scenario == .ABA || scenario == .ABA_1
	s.target = s.first if returns else second
	for t in 0..<s.len {
		addr := below(&rng, 16)
		if scenario == .RARE {
			for (s.changed >> u32(addr)) & 1 == 1 { addr = below(&rng, 16) }
			if below(&rng, 128) == 0 { addr = chr.chr_pop64(u64(s.changed - 1)) } // position of its only bit
		}
		wrong := below(&rng, 100) < noise
		if (scenario == .BURSTS || scenario == .MASKED) && is_burst(t) { wrong = next(&rng) >> 63 == 1 }
		law := s.first if t < START || (returns && t >= BACK) else second
		s.ticks[t] = {u8(addr), u8((law >> u32(addr)) & 1) ~ u8(wrong), law}
	}
}

// Tick for tick the stream of gates.lifecycle with the same seed
@(private)
make_lifecycle :: proc(s: ^Stream, noise: int, seed: u64) {
	A, B, C, D :: u16(0x9669), u16(0xE880), u16(0xCA35), u16(0x1F2C)
	rng := seed
	s.first, s.target, s.changed = A, D, 0
	bits: [2][2560]u8
	for &row in bits { for &v in row { v = u8(next(&rng) >> 63) } }
	for t in 0..<2560 {
		addr := bits[0][t] | bits[1][t] << 3
		if t >= 1 { addr |= bits[0][t - 1] << 1 }
		if t >= 2 { addr |= bits[0][t - 2] << 2 }
		draw := below(&rng, 256)
		wrong := below(&rng, 100) < noise || t == 300 || t == 301 || t == 800 || t == 801 || t == 1800 || t == 1801
		law := A
		switch {
		case t < 512:
		case t < 1024: law = B
		case t < 1280: law = C if draw < t - 1024 else B
		case t < 1536: law = C
		case t < 2048: law = A
		case:          law = D
		}
		s.ticks[t] = {addr, u8((law >> addr) & 1) ~ u8(wrong), law}
	}
}

// Is this rule closest to the one in force, of the charter's four?
@(private)
is_own :: proc "contextless" (rule, law: u16) -> bool {
	best := u16(0x9669)
	for l in ([3]u16{0xE880, 0xCA35, 0x1F2C}) { if distance(rule, l) < distance(rule, best) { best = l } }
	return best == law
}

@(private)
flip :: proc "contextless" (rng: ^u64, law: u16, d: int) -> u16 {
	out := law
	for distance(out, law) < d {
		bit := u16(1) << u32(below(rng, 16))
		out = (out & ~bit) | (~law & bit)
	}
	return out
}

// What an arm shows after a tick
View :: struct {
	out, event, phase: u8, // event and phase numbers are the same in all three packages
	envelope:          bool,
	rule, frozen:      u16, // current answers, and which of them are frozen
	shelter:           u8,
}

Cells :: struct {
	one:         a1.Lst_Cell_640,
	two:         a2.Lst_Cell_640,
	three:       a3.Lst_Cell_640,
	rule, doubt: u16,
}

start :: proc(c: ^Cells, arm: Arm) {
	c^ = {doubt = 0xFFFF}
	#partial switch arm {
	case .A001:      a1.lst_cell_init(&c.one)
	case .A002:      a2.lst_cell_init(&c.two)
	case .OFF:       a3.lst_cell_init(&c.three, .OFF)
	case .RELEARN:   a3.lst_cell_init(&c.three, .RELEARN)
	case .SELECTIVE: a3.lst_cell_init(&c.three, .SELECTIVE)
	}
}

step :: proc(c: ^Cells, arm: Arm, addr, seen: u8) -> (v: View) {
	switch arm {
	case .COUNTER:
		bit := u16(1) << u32(addr)
		v.out = u8((c.rule >> u32(addr)) & 1)
		if v.out == seen { c.doubt &= ~bit } else if c.doubt & bit == 0 { c.doubt |= bit } else {
			c.rule ~= bit
			c.doubt &= ~bit
		}
		v.rule = c.rule
	case .A001:
		v.out, _ = a1.lst_tick(&c.one, addr, .ONE if seen == 1 else .ZERO)
		v.event, v.phase, v.rule, v.shelter = u8(c.one.last.event), u8(c.one.phase), u16(c.one.lut), c.one.shelter_len
		if v.phase == 2 { v.frozen = u16(c.one.known) }
	case .A002:
		v.out, _ = a2.lst_tick(&c.two, addr, .ONE if seen == 1 else .ZERO)
		v.event, v.phase, v.rule, v.shelter = u8(c.two.last.event), u8(c.two.phase), u16(c.two.lut), c.two.shelter_len
		v.envelope = c.two.last.flags & a2.LST_FLAG_ENVELOPE != 0
		if v.phase == 2 { v.frozen = u16(c.two.known) }
	case .OFF, .RELEARN, .SELECTIVE:
		v.out, _ = a3.lst_tick(&c.three, addr, .ONE if seen == 1 else .ZERO)
		v.event, v.phase, v.rule, v.shelter = u8(c.three.last.event), u8(c.three.phase), u16(c.three.lut), c.three.shelter_len
		v.envelope = c.three.last.flags & a3.LST_FLAG_ENVELOPE != 0
		if v.phase == 2 { v.frozen = u16(c.three.known) }
	}
	return v
}

run_stream :: proc(s: ^Stream, arm: Arm) -> (r: Row) {
	c: Cells
	start(&c, arm)
	r.detect_ticks, r.detect_seen, r.learn_ticks, r.learn_seen, r.back_ticks = -1, -1, -1, -1, -1
	was: View
	seen_changed := 0
	a_woke, spoiled := false, false // for LIFECYCLE
	returns := s.target == s.first && s.changed != 0
	for tick, t in s.ticks[:s.len] {
		bit := u16(1) << u32(tick.addr)
		if t == START { r.frozen_at_start = int(was.phase == 2 && was.rule == s.first && was.frozen & s.changed == s.changed) }
		v := step(&c, arm, tick.addr, tick.seen)
		hit := int(v.out == u8((tick.law >> u32(tick.addr)) & 1))
		r.hits += hit
		if t >= START {
			r.late_hits += hit
			if s.changed & bit != 0 {
				seen_changed += 1
				r.changed_asked += 1
				r.changed_hits += hit
			} else {
				r.kept_asked += 1
				r.kept_hits += hit
			}
		}
		wrong_before := (was.rule ~ tick.law) & was.frozen
		switch v.event {
		case 2:
			r.freezes += 1
			spoiled ||= t >= 1024 && t < 1280
			r.freezes_right += int((v.rule ~ tick.law) & v.frozen == 0)
		case 3, 4:
			r.global_melts += 1
			for g in ([3]int{300, 800, 1800}) { spoiled ||= t >= g && t < g + 8 }
			r.global_melts_false += int(wrong_before == 0)
			n := chr.chr_pop64(u64(wrong_before))
			r.global_melts_near += int(n == 1 || n == 2)
		case 5:
			r.wakes += 1
			a_woke ||= t >= 1536 && t < 2048 && is_own(v.rule, tick.law)
			spoiled ||= t >= 2048 && !is_own(v.rule, tick.law)
			r.wakes_wrong += int((v.rule ~ tick.law) & v.frozen != 0)
		case 7:
			r.local_melts += 1
			r.local_melts_false += int(wrong_before & bit == 0)
		case 8:
			r.local_freezes += 1
			r.local_freezes_right += int((v.rule ~ tick.law) & bit == 0)
		}
		if t >= START && (!returns || t < BACK) {
			if r.detect_ticks < 0 && r.frozen_at_start == 1 && (v.event == 3 || v.event == 4 || (v.event == 7 && s.changed & bit != 0)) {
				r.detect_ticks, r.detect_seen = t - START + 1, seen_changed
			}
			if r.learn_ticks < 0 && s.changed != 0 && v.rule == tick.law { r.learn_ticks, r.learn_seen = t - START + 1, seen_changed }
		}
		if returns && t >= BACK {
			if t < BACK + 64 { r.back_hits += hit }
			if r.back_ticks < 0 && v.rule == tick.law { r.back_ticks = t - BACK + 1 }
		}
		r.frozen_ticks += int(v.phase == 2)
		if v.envelope {
			r.envelope_answers += 1
			r.envelope_right += hit
			r.envelope_rule_right += int((was.rule ~ tick.law) & bit == 0)
		}
		was = v
	}
	r.conditions = int(s.len == 2560 && r.hits >= 2350 && a_woke && !spoiled)
	r.learned = int(was.rule == s.target)
	r.changed_learned = int((was.rule ~ s.target) & s.changed == 0)
	r.kept_right = int((was.rule ~ s.target) & ~s.changed == 0)
	r.shelter_used = int(was.shelter)
	return r
}

// One line per stream and arm, in a fixed order: scenario, noise, seed, arm, then the Row fields
run :: proc(b: ^strings.Builder, noise: int, from, count: u64) {
	s := new(Stream)
	defer free(s)
	for scenario in Scenario {
		for seed in from..<from + count {
			make_stream(s, scenario, noise, seed)
			for arm in Arm {
				r := run_stream(s, arm)
				raw := transmute([size_of(Row) >> 3]int)r
				fmt.sbprintf(b, "%d,%d,%d,%d", int(scenario), noise, seed, int(arm))
				for x in raw { fmt.sbprintf(b, ",%d", x) }
				strings.write_byte(b, '\n')
			}
		}
	}
}

// Is lst-a003 with plasticity off the same machine as lst-a002? Counts ticks whose receipts differ in any byte.
off_differs_from_a002 :: proc(from, count: u64) -> (ticks, different: int) {
	s := new(Stream)
	defer free(s)
	two: a2.Lst_Cell_640
	three: a3.Lst_Cell_640
	for scenario in Scenario {
		for seed in from..<from + count {
			make_stream(s, scenario, 5 if seed & 1 == 0 else 10, seed)
			a2.lst_cell_init(&two)
			a3.lst_cell_init(&three, .OFF)
			for tick in s.ticks[:s.len] {
				a2.lst_tick(&two, tick.addr, .ONE if tick.seen == 1 else .ZERO)
				a3.lst_tick(&three, tick.addr, .ONE if tick.seen == 1 else .ZERO)
				ticks += 1
				different += int(transmute([64]u8)two.last != transmute([64]u8)three.last)
			}
		}
	}
	return ticks, different
}
