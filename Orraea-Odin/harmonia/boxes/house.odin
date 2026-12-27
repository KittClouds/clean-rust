package boxes

import ap "../../apate/src"
import bl "../../blastema-a002/src"
import ho "../../holotsugi/src"
import hq "../../holotsugi-qst/src"
import sc "../../holotsugi-scale/src"
import nm "../../nemesis/src"
import q3 "../../qst-v3/src"
import tw "../../twintsugi-beam-a001/src"
import ha "../src"
import "core:math/bits"
import "core:strconv"
import "core:strings"

// Tiles of this house as neighbours. Each one hears with its own code. Its voice is what its own maker takes for a word.

House :: enum u8 {
	SHEET, SHEET_MENDER, FOUR_BYTES, FOUR_COPIES, SMALL_SHEET, TWIN_CELL, NEAREST_KEY, // no memory
	QST_V2, QST_V3, QST_V3_WIDE, NEMESIS_CHAMPION, BLASTEMA, APATE_SHIELD, TWO_STRIKES, QST_V3_LANES, // a memory of their own
}
FORGETFUL :: bit_set[House]{.SHEET, .SHEET_MENDER, .FOUR_BYTES, .FOUR_COPIES, .SMALL_SHEET, .TWIN_CELL, .NEAREST_KEY}

NAMES := [House]string {
	.SHEET            = "healing sheet (holotsugi)",
	.SHEET_MENDER     = "sheet mender (holotsugi)",
	.FOUR_BYTES       = "four-byte body (holotsugi-qst)",
	.FOUR_COPIES      = "four copies (holotsugi-qst)",
	.SMALL_SHEET      = "sheet of 6 x 5 (holotsugi-scale)",
	.TWIN_CELL        = "twin cell (twintsugi-beam)",
	.NEAREST_KEY      = "nearest key (apate)",
	.QST_V2           = "QST-V2 (qst-v3)",
	.QST_V3           = "QST-V3 (qst-v3)",
	.QST_V3_WIDE      = "QST-V3 with 64 signs (qst-v3)",
	.NEMESIS_CHAMPION = "Nemesis' champion (qst-v3)",
	.BLASTEMA         = "stem cell (blastema-a002)",
	.APATE_SHIELD     = "liar-proof tracker (apate)",
	.TWO_STRIKES      = "two strikes (nemesis)",
	.QST_V3_LANES     = "QST-V3 for lanes (qst-v3)",
}

// A neighbour's rooms. `voice` is written once, by asking the tile's own maker for every word.
Home :: struct {
	voice:   [256]u64,
	grid:    ^sc.Grid,
	genome:  bl.Genome,
	using now: struct #raw_union {
		track:  ap.State,
		wide:   q3.Parity(64, 1),
		cell:   bl.Tissue,
		tile:   nm.Tile,
		lanes:  q3.One_Hot,
	},
	luck:    ha.Dice,
	heard:   [1 << 14]struct {x: u64, word: u16, full: bool}, // only saves time: a tile without a memory answers alike
	kind:    House,
}

move_in :: proc(h: ^Home, kind: House) -> (n: ha.Neighbour) {
	h^ = {kind = kind}
	n = {inside = h, wake = wake_home, hear = hear_home, say = say_home}
	switch kind {
	case .SHEET, .SHEET_MENDER: n.wires, n.words = 64, 256
	case .FOUR_BYTES, .FOUR_COPIES: n.wires, n.words = 32, 256
	case .SMALL_SHEET:
		h.grid = new(sc.Grid)
		h.grid^ = sc.make_grid(6, 5)
		n.wires, n.words = h.grid.n, 1 << uint(h.grid.k)
	case .TWIN_CELL: n.wires, n.words = 6, 8
	case .NEAREST_KEY, .QST_V2, .QST_V3, .NEMESIS_CHAMPION, .BLASTEMA, .APATE_SHIELD: n.wires, n.words = 16, 15 // key 0 is no key in qst
	case .QST_V3_WIDE: n.wires, n.words = 64, 63
	case .TWO_STRIKES, .QST_V3_LANES: n.wires, n.words = 16, 16
	}
	for w in 0 ..< n.words { h.voice[w] = first_word(h, u16(w)) }
	if kind == .BLASTEMA { h.genome = read_genome(#load("../../blastema-a002/genomes/stemmoved.txt", string)) }
	wake_home(h)
	return
}
move_out :: proc(h: ^Home) {
	if h.grid != nil {
		sc.free_grid(h.grid)
		free(h.grid)
	}
}

@(private)
first_word :: proc "contextless" (h: ^Home, w: u16) -> u64 {
	switch h.kind {
	case .SHEET, .SHEET_MENDER: return u64(ho.sow(u8(w)))
	case .FOUR_BYTES: return u64(hq.word(u8(w)))
	case .FOUR_COPIES: return u64(hq.copies_word(u8(w)))
	case .SMALL_SHEET: return sc.sow(h.grid, u64(w))[0]
	case .TWIN_CELL: return u64(tw.tt1_encode(u8(w)))
	case .NEAREST_KEY, .QST_V2, .QST_V3, .NEMESIS_CHAMPION, .BLASTEMA, .APATE_SHIELD: return u64(ap.walsh(w + 1))
	case .QST_V3_WIDE: return q3.walsh_code(w + 1, 64, 1)[0]
	case .TWO_STRIKES, .QST_V3_LANES: return 1 << w
	}
	return 0
}

@(private)
say_home :: proc "contextless" (p: rawptr, w: u16) -> u64 { return (^Home)(p).voice[w] }

@(private)
wake_home :: proc "contextless" (p: rawptr) {
	h := (^Home)(p)
	h.now = {}
	#partial switch h.kind {
	case .BLASTEMA: h.cell = bl.tissue_start()
	case .TWO_STRIKES: h.tile = nm.tile_start(.TWO_STRIKES)
	}
	h.luck = ha.dice_from(192)
}

@(private)
key_word :: #force_inline proc "contextless" (key: u16) -> u16 { return key - 1 if key > 0 && key != ap.NONE else ha.NOBODY }

SLOW_AND_FORGETFUL :: bit_set[House]{.SHEET, .SHEET_MENDER, .FOUR_BYTES, .SMALL_SHEET}

@(private)
hear_home :: proc "contextless" (p: rawptr, x: u64) -> u16 {
	h := (^Home)(p)
	if h.kind not_in SLOW_AND_FORGETFUL { return ask_tile(h, x) }
	e := &h.heard[x * 0x9E37_79B9_7F4A_7C15 >> 50]
	if !e.full || e.x != x { e^ = {x, ask_tile(h, x), true} }
	return e.word
}

@(private)
ask_tile :: proc "contextless" (h: ^Home, x: u64) -> u16 {
	switch h.kind {
	case .SHEET:
		v, _, _ := ho.recognise(ho.Sheet(x))
		return u16(v)
	case .SHEET_MENDER:
		s, sound := ho.doubt(ho.Sheet(x))
		v, _ := ho.read(s)
		return u16(v) if sound else ha.NOBODY
	case .FOUR_BYTES:
		v, _ := hq.read(u32(x))
		return v if v < 256 else ha.NOBODY
	case .FOUR_COPIES:
		v := hq.copies_read(u32(x))
		return v if v < 256 else ha.NOBODY
	case .SMALL_SHEET:
		s := sc.Set{0 = x}
		v, _ := sc.recognise(h.grid, &s)
		return u16(v)
	case .TWIN_CELL:
		c := tw.TwinTsugi_1B(x)
		v, _ := tw.tt1_heal(&c)
		return u16(v)
	case .NEAREST_KEY: return key_word(ap.track(&h.track, .NEAREST, u16(x)))
	case .QST_V2: return key_word(ap.track(&h.track, .V2, u16(x)))
	case .QST_V3: return key_word(ap.track(&h.track, .V3, u16(x)))
	case .NEMESIS_CHAMPION: return key_word(ap.track(&h.track, .CLIPPED, u16(x)))
	case .APATE_SHIELD:
		behind := ap.track(&h.track, .SHIELD, u16(x))
		return key_word(ap.throw(.SHIELD, &h.track.count, behind, ha.below(&h.luck, ap.DIE)))
	case .QST_V3_WIDE:
		key, _ := q3.parity_step(&h.wide, q3.Sign.EITHER, [1]u64{x})
		return key_word(key)
	case .BLASTEMA:
		lanes := bl.see(u16(x), .SIGNS)
		key, _ := bl.tissue_step(&h.genome, &h.cell, &lanes)
		return key_word(u16(key))
	case .TWO_STRIKES: return u16(nm.tile_step(&h.tile, u16(x))) & 15
	case .QST_V3_LANES: return u16(q3.one_hot_step(&h.lanes, u8(bits.count_trailing_zeros(u16(x) | 0x8000)))) & 15
	}
	return ha.NOBODY
}

// blastema keeps its reader in its command, not in its package: the same plain numbers in the same order.
@(private)
read_genome :: proc(text: string) -> (g: bl.Genome) {
	left := text
	take :: proc(left: ^string) -> int {
		for field in strings.fields_iterator(left) {
			v, ok := strconv.parse_int(field, 10)
			assert(ok)
			return v
		}
		panic("the genome is too short")
	}
	g.n, g.slow, g.third, g.news_slow = take(&left), uint(take(&left)), bl.Third(take(&left)), uint(take(&left))
	for &v in g.taste { v = i32(take(&left)) }
	for &v in g.trust { v = i32(take(&left)) }
	for &v in g.news { v = i32(take(&left)) }
	for &plane in g.fate { for &row in plane { for &f in row { f = u8(take(&left)) } } }
	for &j in g.jobs[:g.n] {
		j.n = take(&left)
		for &s in j.steps[:j.n] { s = {nm.Op(take(&left)), u8(take(&left)), u8(take(&left))} }
	}
	assert(bl.genome_valid(&g))
	return
}

// Two that cannot hear at all, to see that Harmonia does not do its neighbour's work: one says always the same, one says
// anything. They have the voice of the healing sheet.
deaf :: proc(h: ^Home, babbles: bool) -> (n: ha.Neighbour) {
	n = move_in(h, .SHEET)
	if babbles {
		n.hear = proc "contextless" (p: rawptr, x: u64) -> u16 { return u16(ha.below(&(^Home)(p).luck, 256)) }
	} else {
		n.hear = proc "contextless" (p: rawptr, x: u64) -> u16 { return 7 }
	}
	return
}

// A neighbour that already has a Harmonia, seen as one neighbour: for the second Harmonia.
Pair :: struct {
	shape:  ha.Shape,
	body:   ha.Body,
	inner:  ha.Neighbour,
}
pair_up :: proc "contextless" (p: ^Pair, inner: ha.Neighbour, s: ha.Shape) -> (n: ha.Neighbour) {
	p^ = {s, ha.body_start(), inner}
	n = inner
	n.inside, n.asked = p, 0
	n.wake = proc "contextless" (q: rawptr) {
		p := (^Pair)(q)
		p.body = ha.body_start()
		p.inner.wake(p.inner.inside)
	}
	n.hear = proc "contextless" (q: rawptr, x: u64) -> u16 {
		p := (^Pair)(q)
		word, _ := ha.together(p.shape, &p.body, &p.inner, x)
		return word
	}
	n.say = proc "contextless" (q: rawptr, w: u16) -> u64 {
		p := (^Pair)(q)
		return p.inner.say(p.inner.inside, w)
	}
	return
}
