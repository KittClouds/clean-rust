package palindromia

import "core:math/bits"

// Dynamical origin coding. The message is one of the 12,870 ways to put 8 live cells in a 4x4 vault;
// the codeword is that world after `horizon` ticks.

// Exhaustively measured: d_min = 82 at 16 ticks, so up to 40 flipped bits have one possible origin.
FEISTEL_T16_RADIUS :: u16(40)

@(private)
LANES :: 8
@(private)
Lanes :: [4][LANES]u64

// Fills `lanes` with the next origins; repeats the last word once they run out.
@(private)
next_origins :: #force_inline proc "contextless" (unused: ^u32, lanes: ^Lanes) {
	for lane in 0 ..< LANES {
		p := unused_to_planes(u16(unused^))
		for k in 0 ..< 4 { lanes[k][lane] = p[k] }
		if unused^ != 0xFF00 { unused^ = next_same_weight(unused^) }
	}
}

encode_origin :: proc "contextless" (index: u32, mode: Rule_Mode, horizon: u32) -> (Planes, bool) {
	p, ok := origin_index_to_planes(index)
	if !ok { return {}, false }
	return evolve_planes(mode, p, 0, horizon), true
}

// Caller-owned codebook: 12,870 x 32 bytes, never stored in the cell.
build_codebook :: proc "contextless" (book: []Planes, mode: Rule_Mode, horizon: u32) -> bool {
	if len(book) != ORIGIN_COUNT { return false }
	unused := u32(FIRST_UNUSED)
	lanes: Lanes
	for base := 0; base < ORIGIN_COUNT; base += LANES {
		next_origins(&unused, &lanes)
		lanes = evolve_planes(mode, lanes, 0, horizon)
		for lane in 0 ..< min(LANES, ORIGIN_COUNT - base) {
			book[base + lane] = {lanes[0][lane], lanes[1][lane], lanes[2][lane], lanes[3][lane]}
		}
	}
	return true
}

// Tier 1: one reverse run. Catches a word whose past leaves the vault or has the wrong mass.
// It cannot catch a word that has become a different valid codeword.
pal_verify_origin :: proc "contextless" (y, vault_mask: Planes, mass: u16, mode: Rule_Mode, horizon: u32) -> Palindromia_Receipt_64 {
	origin := reverse_planes(mode, y, u64(horizon), horizon)
	r := receipt_describe(origin, y, mode, 0)
	r.vault_leak = u16(popcount(origin & ~vault_mask))
	r.eval_cost = horizon
	if r.vault_leak == 0 && r.mass_n == mass {
		r.status = .OK_ORIGIN_VALID
		r.origin_index, _ = planes_to_origin_index(origin)
	} else {
		r.status = .REFUSED_CORRUPTED
	}
	receipt_seal(&r, 0)
	return r
}

Nearest :: struct {
	dist:  int,
	ties:  int, // codewords at that distance
	index: u32, // the first of them
}

@(private)
nearest_consider :: #force_inline proc "contextless" (n: ^Nearest, dist: int, index: u32) {
	if dist < n.dist {
		n^ = {dist, 1, index}
	} else if dist == n.dist {
		n.ties += 1
	}
}

nearest_in_book :: proc "contextless" (book: []Planes, y: Planes) -> (n: Nearest) {
	n.dist = 257
	for word, i in book { nearest_consider(&n, distance(word, y), u32(i)) }
	return n
}

nearest_streaming :: proc "contextless" (y: Planes, mode: Rule_Mode, horizon: u32) -> (n: Nearest) {
	n.dist = 257
	unused := u32(FIRST_UNUSED)
	lanes: Lanes
	for base := 0; base < ORIGIN_COUNT; base += LANES {
		next_origins(&unused, &lanes)
		lanes = evolve_planes(mode, lanes, 0, horizon)
		for lane in 0 ..< min(LANES, ORIGIN_COUNT - base) {
			nearest_consider(&n, distance({lanes[0][lane], lanes[1][lane], lanes[2][lane], lanes[3][lane]}, y), u32(base + lane))
		}
	}
	return n
}

// Tier 2: exact nearest-codeword search, accepted only for one winner inside `radius`.
// An undamaged word is settled by one reverse run: its own origin is at distance 0 and nothing else can be.
// Pass a full codebook for speed or nil to stream with no table. A codebook of the wrong length gives UNSET.
// If more than `radius` bits were flipped, an accepted answer can be a different origin: see NEGATIVE-RESULTS.md.
pal_decode_bounded :: proc "contextless" (y: Planes, mode: Rule_Mode, horizon: u32, radius: u16, book: []Planes = nil) -> (origin: Planes, r: Palindromia_Receipt_64) {
	if book != nil && len(book) != ORIGIN_COUNT { return {}, {} }
	n: Nearest
	cost := horizon
	if index, clean := planes_to_origin_index(reverse_planes(mode, y, u64(horizon), horizon)); clean {
		n = {0, 1, index}
	} else if book == nil {
		n = nearest_streaming(y, mode, horizon)
		cost += ORIGIN_COUNT * horizon
	} else {
		n = nearest_in_book(book, y)
	}
	accepted := n.ties == 1 && n.dist <= int(radius)
	if accepted {
		origin, _ = origin_index_to_planes(n.index)
		r = receipt_describe(origin, y, mode, 0)
		r.origin_index = n.index
		r.status = .OK_ORIGIN_VALID if n.dist == 0 else .REPAIRED_WITHIN_RADIUS
	} else {
		r = receipt_describe(y, y, mode, u64(horizon))
		r.status = .REFUSED_AMBIGUOUS_TIE if n.ties > 1 else .REFUSED_OUTSIDE_RADIUS
	}
	r.decode_dist = u16(n.dist)
	r.fiber_count = u32(n.ties)
	r.eval_cost = cost
	if book != nil { r.flags |= FLAG_CACHED_BOOK }
	receipt_seal(&r, 0)
	return origin, r
}

// ---- exhaustive minimum distance ----

Census :: struct {
	d_min:         int,
	pairs:         int, // how many pairs are that close
	first, second: u32, // the first such pair in index order
}

distance_census :: proc "contextless" (book: []Planes) -> (c: Census) {
	c.d_min = 257
	for i in 0 ..< len(book) {
		x := book[i]
		rest := book[i + 1:]
		low := 257
		#no_bounds_check for j in 0 ..< len(rest) { low = min(low, distance(x, rest[j])) }
		if low > c.d_min || len(rest) == 0 { continue }
		if low < c.d_min { c = {d_min = low, first = u32(i), second = NO_INDEX} }
		for w, j in rest {
			if distance(x, w) == low {
				c.pairs += 1
				if c.second == NO_INDEX { c.second = u32(i + 1 + j) }
			}
		}
	}
	return c
}

// ---- constructed linear codes, for an honest comparison ----

Linear_Code :: enum u8 {
	RANDOM_SYSTEMATIC, // d_min 96: identity plus random parity, numpy seed 20261223
	EXTENDED_BCH,      // d_min 112: 14 rows inside the extended BCH [256, 21, 112] code
}

linear_codeword :: proc "contextless" (code: Linear_Code, message: u32) -> (w: Planes) {
	for left := message & 0x3FFF; left != 0; left &= left - 1 { w ~= LINEAR_ROWS[code][bits.count_trailing_zeros(left)] }
	return w
}

// Exact minimum distance: for a linear code it is the lightest nonzero codeword. Gray-code order, one XOR each.
pal_linear_baseline :: proc "contextless" (code: Linear_Code) -> (d_min, count: int) {
	d_min = 257
	w: Planes
	for i in u32(1) ..< 1 << 14 {
		w ~= LINEAR_ROWS[code][bits.count_trailing_zeros(i)]
		weight := popcount(w)
		if weight < d_min { d_min, count = weight, 0 }
		if weight == d_min { count += 1 }
	}
	return d_min, count
}

linear_nearest :: proc "contextless" (code: Linear_Code, y: Planes) -> (n: Nearest) {
	n = {popcount(y), 1, 0}
	w: Planes
	for i in u32(1) ..< 1 << 14 {
		w ~= LINEAR_ROWS[code][bits.count_trailing_zeros(i)]
		nearest_consider(&n, distance(w, y), i ~ (i >> 1))
	}
	return n
}

@(rodata)
LINEAR_ROWS := [Linear_Code][14]Planes {
	.RANDOM_SYSTEMATIC = {
		{0x8A5107B1C8E00001, 0xD4923F23F090D38B, 0xF891018FE7E432E1, 0xA4B6A194DB576C67},
		{0xD15C4AC7D9678002, 0xC37DF8CF1F30AD76, 0x131EEBD0912B672C, 0x80C7A1F556885468},
		{0xB97E87DE2EB48004, 0x0FA835E11B7AA968, 0xE82DB28CD566BBD4, 0x2D25DF2AB98B3588},
		{0x040A211084174008, 0xB82B879A23154BBC, 0x1CEB8F5981EC1C87, 0xC303220843D9A25D},
		{0x5C2CA76BF068C010, 0xA16066CBA770F99B, 0x9E8C82D28FB957B9, 0x0E8A511992088E7D},
		{0x92E38C76C47B4020, 0x0D493BCBF2210E62, 0xCC521352FBE8ED9C, 0x6EDCC4D639962AD0},
		{0x9F37362EB13D0040, 0x861985C3E08F06E3, 0x17752F3AB1239861, 0x2374014FB7CEC5E8},
		{0x72C248E1EA74C080, 0xEA4B5C9BB687B37D, 0x15A00F7F42B257E2, 0x34C2D515FFCBEB6F},
		{0xDE1E787F91D94100, 0xA11E4AB8F87C5D99, 0x47F0905134C570E8, 0x1540722FA9099E42},
		{0x0B3EFEDA6C39C200, 0x5F7A7076F3030BFD, 0x5D5B9FAADFAB92BA, 0x7AD3D2B9FD25895C},
		{0x5D3F028F894EC400, 0x596FE51A029A454E, 0xA82B6974B8AB4496, 0x1F2E1FC77E7D1054},
		{0xEBB37759EB904800, 0x0A99B344D0619D58, 0x37E64259D55E0D60, 0x3487D3267588D207},
		{0xF0151A9F70635000, 0x12CAF169E25CD0AB, 0xF1DC2429712A07FD, 0x1212383FAA932369},
		{0x1D2E7CCC5BA46000, 0x4E62546636F4A4D3, 0x542FDE13BBA2EFE8, 0xD2DC0ED9165E0E9F},
	},
	.EXTENDED_BCH = {
		{0xF45DE162E4C28167, 0xC6FE4B3EB8C0CF9B, 0x922D7BE62A06C046, 0x8004D0F680A2ABA5},
		{0xE8BBC2C5C98502CE, 0x8DFC967D71819F37, 0x245AF7CC540D808D, 0x8009A1ED0145574B},
		{0xD177858B930A059C, 0x1BF92CFAE3033E6F, 0x48B5EF98A81B011B, 0x801343DA028AAE96},
		{0xA2EF0B1726140B38, 0x37F259F5C6067CDF, 0x916BDF3150360236, 0x802687B405155D2C},
		{0x45DE162E4C281670, 0x6FE4B3EB8C0CF9BF, 0x22D7BE62A06C046C, 0x804D0F680A2ABA59},
		{0x8BBC2C5C98502CE0, 0xDFC967D71819F37E, 0x45AF7CC540D808D8, 0x809A1ED0145574B2},
		{0x177858B930A059C0, 0xBF92CFAE3033E6FD, 0x8B5EF98A81B011B1, 0x81343DA028AAE964},
		{0x2EF0B1726140B380, 0x7F259F5C6067CDFA, 0x16BDF31503602363, 0x82687B405155D2C9},
		{0x5DE162E4C2816700, 0xFE4B3EB8C0CF9BF4, 0x2D7BE62A06C046C6, 0x84D0F680A2ABA592},
		{0xBBC2C5C98502CE00, 0xFC967D71819F37E8, 0x5AF7CC540D808D8D, 0x89A1ED0145574B24},
		{0x77858B930A059C00, 0xF92CFAE3033E6FD1, 0xB5EF98A81B011B1B, 0x9343DA028AAE9648},
		{0xEF0B1726140B3800, 0xF259F5C6067CDFA2, 0x6BDF315036023637, 0xA687B405155D2C91},
		{0xDE162E4C28167000, 0xE4B3EB8C0CF9BF45, 0xD7BE62A06C046C6F, 0xCD0F680A2ABA5922},
		{0xE2062724B6FAF06A, 0x69562CA07A1B3B3A, 0x7DC412878D1C467C, 0x8003F3DCE48A134D},
	},
}
