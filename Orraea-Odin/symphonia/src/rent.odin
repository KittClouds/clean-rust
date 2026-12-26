package symphonia

// §8 RENT: rent the cheap-to-start representation until the rent paid equals the price of building the fast
// one, then build; drop it when upkeep has eaten one build price. Never more than twice the cost of the better
// fixed choice, plus one tick, while costs stay constant.

Rent :: struct { debt, credit: u32, built: b8, pad: [3]u8 }

Rent_Cost :: struct { slow, fast, upkeep, build: u32 }

// used: the answer was needed this tick. Returns the cost paid this tick, build price included.
rent_tick :: proc "contextless" (x: ^Rent, c: Rent_Cost, used: bool) -> (paid: u32) {
	if !x.built {
		if !used { return 0 }
		paid = c.slow
		x.debt += c.slow - min(c.slow, c.fast + c.upkeep)
		if x.debt >= c.build && c.slow > c.fast + c.upkeep { x.built = true; x.debt = 0; x.credit = c.build; paid += c.build }
		return paid
	}
	paid = c.upkeep + (c.fast if used else 0)
	if used { x.credit = min(x.credit + (c.slow - min(c.slow, c.fast + c.upkeep)), c.build) } else {
		x.credit -= min(x.credit, c.upkeep)
		if x.credit == 0 { x.built = false }
	}
	return paid
}
