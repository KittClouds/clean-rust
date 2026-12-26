// A stand-in bank for tests and timings. It is NOT a HOLO and takes nothing from one: it is a plain table of counters.
//
// Four rows of counters. A link adds 1 to one counter in each row. If one of its four counters is 0, the link is not there.
package holotheca_standin

import crystal "../../src/crystal"
import tidemark "../tidemark"

ROWS :: 4

Tally :: struct {
	bits:     uint,       // each row has 1 << bits counters
	relation: crystal.Id, // only links with this relation, or 0 for all
}

@(private)
place :: #force_inline proc "contextless" (t: ^Tally, row: int, l: crystal.Triple) -> int {
	h := crystal.triple_hash(l.s, l.r, l.o, u64(row))
	return (row << t.bits | int(h >> (64 - t.bits))) << 2
}

maker :: proc(t: ^Tally, most: u64 = 0) -> tidemark.Maker {
	return {
		bytes = ROWS << t.bits << 2,
		most = most,
		user = t,
		takes = t.relation == 0 ? nil : proc(user: rawptr, l: crystal.Triple) -> bool { return l.r == (^Tally)(user).relation },
		write = proc(user: rawptr, bank: []u8, l: crystal.Triple, by: int) {
			for row in 0 ..< ROWS {
				at := place((^Tally)(user), row, l)
				crystal.put32(bank, at, crystal.get32(bank, at) + u32(by))
			}
		},
	}
}

// False means the link is not in the bank. True means it may be.
maybe :: proc(t: ^Tally, bank: []u8, l: crystal.Triple) -> bool {
	for row in 0 ..< ROWS { if crystal.get32(bank, place(t, row, l)) == 0 { return false } }
	return true
}
