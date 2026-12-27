package main

import mi "../../mimesis/src"
import di "../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import table "work:table"

MASK_STEP :: 31 // as a bit of `safe`: Mimesis may poke it
MASKED :: u32(1) << MASK_STEP

// Takes each function through everything the hunt will do with it, with the same pokes, and says so before each step. Whoever watches knows
// then which one crashed or hangs.
survey :: proc(from, safe_so_far: int) {
	rows, fresh := all_rows()
	mind, mask := new(mi.Mind), new(mi.Mask)
	say :: proc(s: string) {
		fmt.println(s)
		os.flush(os.stdout)
	}
	for i in from ..< len(table.FNS) {
		f := table.FNS[i]
		// The first function may be one that failed at some level: then it goes on with those that went well.
		again := i == from && safe_so_far != 0
		f.safe = u32(safe_so_far) if again else 0
		for level in 0 ..< len(di.LEVELS) {
			if again || !di.holds(&f, level) {continue}
			say(fmt.tprintf("TRY %d %d", i, level))
			p := di.print_of(&f, level, rows[level])
			di.second_of(&f, level, 0, fresh[level])
			di.second_of(&f, level, p.order, fresh[level])
			f.safe |= 1 << uint(level)
			say("OK")
		}
		if f.safe != 0 {
			say(fmt.tprintf("TRY %d %d", i, MASK_STEP))
			learn(&f, i, rows[:], fresh[:], mind, mask)
			say("OK")
		}
		free_all(context.temp_allocator)
	}
	say("END")
}

all_rows :: proc() -> (rows, fresh: [len(di.LEVELS)][]di.Row) {
	for level in 0 ..< len(di.LEVELS) {
		rows[level] = make([]di.Row, di.POKES)
		fresh[level] = make([]di.Row, FRESH)
		di.rows_of(level, SEED, rows[level])
		di.words_of(level, SEED + 1, table.WORDS[:], fresh[level])
	}
	return
}

// Mimesis learns the function. `sign` says at which answers the topmost wire is a sign.
learn :: proc(f: ^di.Fn, i: int, rows, fresh: [][]di.Row, mind: ^mi.Mind, mask: ^mi.Mask) -> (level: int, sign: u64) {
	level = di.box_level(f)
	if level < 0 {return}
	p := di.print_of(f, level, rows[level])
	in_: di.Inside
	b := di.box_of(f, level, p.order, {rows[level], fresh[level]}, &in_)
	mi.meet(mind, &b, mask, SEED + u32(i))
	return level, in_.sign
}

number :: proc(s: string) -> int {
	v, _ := strconv.parse_int(s)
	return v
}
