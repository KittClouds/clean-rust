package nemesis

MAGIC :: u32(0x4E4D_5331) // "NMS1"

Verdict :: enum u8 {
	DEFEATED, // the champion also wins on streams it has never met, by more than three standard errors
	UNDEFEATED, // no program of the searched lengths reaches the target on the search streams
	NOT_CONFIRMED, // one does, but fresh streams do not bear it out
	REFUSED,
}

// Which fight: game, noise in percent or ALL_LEVELS, ticks between changes, longest program, and the target.
Request :: struct {
	game:           Game,
	target:         Target,
	noise:          u8,
	dwell:          u8,
	steps:          u8,
	search, finals: u8, // blocks of 32 episodes for every noise level
	reserved:       u8,
}

ALL_LEVELS :: u8(255)

Nemesis_Receipt_64 :: struct #align (64) {
	champion:     u64, // the program, encoded; 0 when no program scored at all
	request:      Request,
	machines:     u64, // different machines tried. Loading a snapshot cannot check this one, only a new hunt can
	search_hits:  u32, // best of all programs on the search streams
	search_bar:   u32, // the target there
	final_hits:   u32, // the champion on fresh streams
	final_bar:    u32,
	epoch, root:  u64,
	verdict:      Verdict,
	rivals:       u8, // how many of the kept 64 reach the target on the search streams
	reserved_u16: u16,
	magic:        u32,
}

#assert(size_of(Request) == 8 && size_of(Nemesis_Receipt_64) == 64 && align_of(Nemesis_Receipt_64) == 64)

Chain :: struct {
	root, epoch: u64,
}

// `mix` is a bijection of either argument, so changing one word always changes the root.
receipt_root :: proc "contextless" (r: ^Nemesis_Receipt_64, before: u64) -> u64 {
	h := mix(before, r.champion)
	h = mix(h, transmute(u64)r.request)
	h = mix(h, r.machines)
	h = mix(h, u64(r.search_hits) | u64(r.search_bar) << 32)
	h = mix(h, u64(r.final_hits) | u64(r.final_bar) << 32)
	h = mix(h, r.epoch)
	return mix(h, u64(r.verdict) | u64(r.rivals) << 8 | u64(r.reserved_u16) << 16 | u64(r.magic) << 32)
}

seal :: proc "contextless" (r: ^Nemesis_Receipt_64, chain: ^Chain) {
	chain.epoch += 1
	r.epoch, r.magic = chain.epoch, MAGIC
	r.root = receipt_root(r, chain.root)
	chain.root = r.root
}

// ---- streams of a fight and its verdict ----

LEVELS := [10]u8{0, 5, 10, 15, 20, 25, 30, 35, 40, 45}

Part :: enum u8 {
	SEARCH, // every program meets these
	CHOICE, // the best 64 meet these, and the best of them becomes the champion
	FINAL, // only champions meet these
}

request_valid :: proc "contextless" (q: Request) -> bool {
	paired := (q.game == .ONE_HOT) == (q.target >= .TWO_STRIKES)
	return q.game <= max(Game) && q.target <= max(Target) && paired && (q.noise <= 100 || q.noise == ALL_LEVELS) && q.dwell > 0 && q.steps > 0 && q.steps <= MAX_STEPS && q.search > 0 && q.finals > 0 && q.reserved == 0
}

levels_of :: proc "contextless" (q: Request) -> int { return len(LEVELS) if q.noise == ALL_LEVELS else 1 }

// The part, not the length of the hunt, decides the seed; no two parts share a stream.
fill_part :: proc "contextless" (blocks: []Block, q: Request, part: Part) {
	each := len(blocks) / levels_of(q)
	#no_bounds_check for &b, i in blocks {
		level := LEVELS[i / each % len(LEVELS)] if q.noise == ALL_LEVELS else q.noise
		seed := mix(u64(part) << 32 | u64(q.game) << 24 | u64(q.dwell) << 16 | u64(level) << 8, u64(i % each))
		rng := Rng{seed}
		fill(&b, &rng, q.game, u32(level), int(q.dwell))
	}
}

// Whole-number form of "more than three standard errors": S^2 > 9 * sum of d^2 over paired episodes.
clearly_better :: proc "contextless" (ours, theirs: []i32) -> bool {
	sum, squares := i64(0), i64(0)
	for a, i in ours {
		d := i64(a - theirs[i])
		sum += d
		squares += d * d
	}
	return sum > 0 && sum * sum > 9 * squares
}
