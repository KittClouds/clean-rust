package seeker_tiles

import kf "../../kintsugi-fano/src"

// Heal: a picture on a Kintsugi-Fano sheet. Paint it, break it, and watch the tile's own beats put it back.

Heal_State :: enum u8 {
	RESTING, // lawful, nothing to do
	HURT, // broken, no beat since
	HEALING,
	MENDED, // lawful again and the picture is the old one
	OTHER, // lawful again, but it settled on another picture
	STUCK, // no beat changes anything and the law is still broken
}

Heal_Tool :: enum u8 {PAINT, SMASH, SCRIBBLE}

Heal_Scene :: enum u8 {SUNSET, CAT, HEART}

Heal :: struct {
	picture:  kf.Picture, // what it ought to come back to
	sheet:    kf.Sheet,
	hurt:     kf.Sheet, // as it was before the first beat, for "same again"
	has_hurt: bool,
	changed:  [kf.CELLS]bool, // by the last beat
	mended:   [kf.CELLS]bool, // got its colour back since it was broken
	state:    Heal_State,
	scene:    Heal_Scene,
	bar:      int, // which beat of the round is next; len(kf.BARS) is the mending one
	round:    int, // whole rounds done
	moved:    int, // changes in this round
	rng:      Rng,
}

heal_start :: proc(h: ^Heal, scene: Heal_Scene) {
	h^ = {scene = scene, rng = {0x4EA1 + u64(scene)}}
	draw_scene(&h.picture, scene)
	kf.draw(&h.picture, &h.sheet)
}

// Puts the picture back by hand.
heal_restore :: proc(h: ^Heal) {
	kf.draw(&h.picture, &h.sheet)
	h.state, h.changed, h.mended, h.has_hurt = .RESTING, {}, {}, false
	h.bar, h.round, h.moved = 0, 0, 0
}

heal_can_paint :: proc(h: ^Heal) -> bool {return h.state == .RESTING || h.state == .MENDED || h.state == .OTHER}

// One use of a tool, centred on a cell. Painting needs a lawful sheet; it changes the notes of other cells too.
heal_use :: proc(h: ^Heal, tool: Heal_Tool, x, y, size: int, colour: [3]u8) -> bool {
	if x < 0 || y < 0 || x >= kf.SIDE || y >= kf.SIDE do return false
	if tool == .PAINT {
		if !heal_can_paint(h) || !kf.paint(&h.sheet, y * kf.SIDE + x, colour) do return false
		h.changed, h.mended = {}, {}
		for c, i in h.sheet do h.picture[i] = shows(c)
		h.state, h.has_hurt = .RESTING, false
		return true
	}
	// the square stays on the picture, as a hand would hold it
	x0 := clamp(x - size / 2, 0, kf.SIDE - size)
	y0 := clamp(y - size / 2, 0, kf.SIDE - size)
	r := next(&h.rng)
	kf.hurt(&h.sheet, .HOLE if tool == .SMASH else .SCRIBBLE, x0, y0, size, size, &r)
	h.hurt, h.has_hurt, h.state, h.changed, h.mended = h.sheet, true, .HURT, {}, {}
	h.bar, h.round, h.moved = 0, 0, 0
	return true
}

heal_again :: proc(h: ^Heal) -> bool {
	if !h.has_hurt do return false
	h.sheet, h.changed, h.mended, h.state = h.hurt, {}, {}, .HURT
	h.bar, h.round, h.moved = 0, 0, 0
	return true
}

heal_busy :: proc(h: ^Heal) -> bool {return h.state == .HURT || h.state == .HEALING}

// The next beat that changes something, in the order kf.heal takes them. False when healing is over.
heal_step :: proc(h: ^Heal) -> bool {
	if !heal_busy(h) do return false
	h.state = .HEALING
	before := h.sheet
	for {
		n := h.bar < len(kf.BARS) ? kf.doubt(&h.sheet, kf.BARS[h.bar]) : kf.mend(&h.sheet)
		h.moved += n
		h.bar += 1
		if h.bar > len(kf.BARS) {
			still := h.moved == 0
			if !still do h.round += 1
			h.bar, h.moved = 0, 0
			if still || h.round == kf.ROUNDS {
				h.state = !kf.sound(&h.sheet) ? .STUCK : heal_wrong(h) == 0 ? .MENDED : .OTHER
			}
		}
		if n > 0 || h.state != .HEALING do break
	}
	for c, i in h.sheet {
		was, now := before[i], c
		h.changed[i] = now != was
		if now.gone & 7 != 0 do h.mended[i] = false
		else if was.gone & 7 != 0 || shows(was) != shows(now) do h.mended[i] = true
	}
	return h.state == .HEALING
}

// The colour of a cell that has lost none of it.
shows :: proc(c: kf.Cell) -> [3]u8 {return {c.v[0], c.v[1], c.v[2]}}

// Cells whose colour is not known, and cells showing a wrong one.
heal_lost :: proc(h: ^Heal) -> (n: int) {
	for c in h.sheet do n += int(c.gone & 7 != 0)
	return
}

heal_wrong :: proc(h: ^Heal) -> (n: int) {
	for c, i in h.sheet do n += int(c.gone & 7 == 0 && shows(c) != h.picture[i])
	return
}

// ------------------------------------------------------------------ pictures to begin with

@(private = "file")
CAT := [32]string{
	"................................",
	"................................",
	"......oo................oo......",
	"......ooo..............ooo......",
	"......oppo............oppo......",
	"......opppo..........opppo......",
	"......oppppooooooooooppppo......",
	"......oppooooooooooooooppo......",
	"......oooooddooddooddooooo......",
	".....ooooooddooddooddoooooo.....",
	".....oooooooooooooooooooooo.....",
	"....oooooooooooooooooooooooo....",
	"....oooogggooooooooooggGoooo....",
	"....ooogkkggooooooooggkkgooo....",
	"....ooogkkggooooooooggkkgooo....",
	"....oooogggooooooooooggGoooo....",
	"....oooooooooooooooooooooooo....",
	"....ddooooooowwppwwoooooodd.....",
	".....ooooooowwwppwwwooooooo.....",
	"....dddooooowwwkkwwwooooddd.....",
	".....oooooowwwkwwkwwwooooo......",
	"......oooooowkwwwwkwooooo.......",
	".......ooooowwwwwwwwoooo........",
	"........oooooowwwwooooo.........",
	".........oooooooooooo...........",
	"........oooooooooooooo..........",
	".......ooooowwwwwwooooo.........",
	"......ooooowwwwwwwwooooo........",
	"......ooooowwwwwwwwooooo..oo....",
	"......ooooowwwwwwwwooooo...oo...",
	"......ooooowwwwwwwwoooooooooo...",
	"......oowwoowwwwwwoowwoooooo....",
}

draw_scene :: proc(p: ^kf.Picture, scene: Heal_Scene) {
	S :: kf.SIDE
	blend :: proc(a, b: [3]int, t, of: int) -> (out: [3]u8) {
		for &v, i in out do v = u8(a[i] + (b[i] - a[i]) * clamp(t, 0, of) / of)
		return
	}
	for y in 0 ..< S do for x in 0 ..< S {
		c: [3]u8
		switch scene {
		case .SUNSET:
			c = y < 20 ? blend({38, 24, 84}, {255, 150, 72}, y, 19) : blend({216, 108, 76}, {24, 28, 74}, y - 20, 11)
			if d := (x - 20) * (x - 20) + (y - 14) * (y - 14); d <= 25 do c = blend({255, 236, 150}, {255, 200, 96}, d, 25)
			if y > 20 && abs(x - 20) < 6 - (y - 20) / 3 && (y * 5 + x) % 3 != 0 do c = {255, 206, 120}
			if hill := 19 - max(0, 8 - abs(x - 6)) - max(0, 5 - abs(x - 0)) / 2; y >= hill && y < 21 do c = {46, 30, 66}
			if hill := 20 - max(0, 5 - abs(x - 29)); y >= hill && y < 21 do c = {62, 36, 76}
			if y < 10 && (x * 73 ~ y * 151 ~ x * y * 19) % 37 == 5 do c = {240, 232, 255}
		case .CAT:
			switch CAT[y][x] {
			case 'o': c = {238, 148, 62}
			case 'd': c = {176, 92, 34}
			case 'w': c = {252, 240, 222}
			case 'p': c = {244, 142, 152}
			case 'g', 'G': c = {126, 214, 112}
			case 'k': c = {28, 24, 30}
			case: c = blend({44, 74, 110}, {96, 142, 168}, y, 31)
			}
		case .HEART:
			// (x^2 + y^2 - 1)^3 < x^2 y^3, on whole numbers
			X, Y := i64(2 * x - 31), i64(30 - 2 * y - 4)
			q := X * X + Y * Y - 23 * 23
			if q * q * q <= X * X * Y * Y * Y * 23 {
				c = blend({255, 126, 156}, {176, 20, 72}, y + x / 2 - 4, 34)
				if (x - 10) * (x - 10) + (y - 9) * (y - 9) < 7 do c = {255, 218, 226}
			} else do c = (x / 4 + y / 4) % 2 == 0 ? {30, 34, 60} : {36, 42, 74}
		}
		p[y * S + x] = c
	}
}
