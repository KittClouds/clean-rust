package main

// The Tiles view: three benches where real research tiles run live, and the map of the family. What the tiles do is in
// tiles/; this file draws it, takes the mouse and keeps the beat. The view takes the dock's place while it is open.

import "base:runtime"
import "core:fmt"
import "core:math"
import "core:strings"
import "core:thread"
import win "core:sys/windows"
import gx "../gfx"
import tl "../tiles"

WM_APP_TILES :: u32(0x8000 + 6)
TIMER_TILES :: 6

GOLD :: 0xf2c14e
LIE :: 0xfb7185
HOLE :: 0x070a0a

BENCH_NAMES := [tl.Bench]string{.HEAL = "Heal", .TRICK = "Trick", .ALIVE = "Alive", .MAP = "Map"}
@(private = "file") SPEED_NAMES := [3]string{"Slow", "Normal", "Fast"}
@(private = "file") BEAT_MS := [tl.Bench][3]u32{.HEAL = {1200, 500, 90}, .TRICK = {450, 110, 15}, .ALIVE = {800, 260, 40}, .MAP = {}}
@(private = "file") HEAL_SIZES := [4]int{8, 14, 21, 26}
@(private = "file") REPLAY :: 100 // beats that "Same again" shows of a long life
@(private = "file") BLOWS := [3][2]int{{1, 1}, {2, 2}, {4, 3}}
@(private = "file") NOISES := [6]int{0, 5, 10, 15, 20, 30}
@(private = "file") DWELLS := [3]int{20, 50, 200}
@(private = "file") PAINTS := [10][3]u8{
	{250, 246, 236}, {24, 26, 32}, {226, 62, 66}, {244, 146, 52}, {250, 212, 78},
	{92, 190, 96}, {64, 188, 196}, {70, 112, 224}, {152, 92, 214}, {246, 138, 178},
}
@(private = "file") GROUP_COLORS := [tl.Map_Group]u32{
	.TILE = 0x57e2bb, .EYE = 0x60a5fa, .SEEKER = 0xa78bfa, .SEARCH = 0xf2c14e, .REACTION = 0xfb7185, .OTHER = 0x74827e,
}

Plan_Run :: struct {
	job:    tl.Trick_Job,
	lies:   tl.Lies,
	hwnd:   win.HWND,
	thread: ^thread.Thread,
}

// Made when the view is first opened.
Tiles :: struct {
	bench:      tl.Bench,
	heal:       tl.Heal,
	trick:      tl.Trick,
	alive:      tl.Alive,
	map_:       tl.Map,
	playing:    [tl.Bench]bool,
	speed:      [tl.Bench]int,
	back_dock:  Dock_Mode, // as it was before the view opened
	back_tab:   Dock_Tab,
	tool:       tl.Heal_Tool,
	size:       int, // index into HEAL_SIZES
	colour:     int, // index into PAINTS
	canvas:     [3]f32, // x, y and cell of the picture on screen
	last_cell:  int, // under the brush
	turn:       bool, // a click on the body turns cells over rather than knocking them out
	blow:       int, // index into BLOWS
	scores:     [tl.Trick_Tracker][tl.Trick_Liar][4]int, // wrong answers + 1 of finished games with this seed
	plan:       ^Plan_Run, // at work
	node:       int, // chosen on the map, or -1
	column_h:   f32, // height of the controls at the last paint
	ticking:    u32, // the timer's interval, or 0
	seeds:      u64,
}

tiles_open :: proc(a: ^App) -> bool {return a.atlas.tab == .Tiles && a.atlas.dock != .Closed}

@(private = "file")
tiles_ready :: proc(a: ^App) -> ^Tiles {
	if a.tiles == nil {
		t := new(Tiles)
		for &v in t.speed do v = 1
		t.size, t.node, t.tool, t.colour, t.blow = 2, -1, .SMASH, 2, 1
		t.playing[.HEAL], t.playing[.ALIVE] = true, true
		t.seeds, t.last_cell = 1, -1
		tl.heal_start(&t.heal, .CAT)
		t.trick.purse = 1
		tl.trick_start(&t.trick, t.seeds, DWELLS[1])
		tl.alive_start(&t.alive, t.seeds)
		if !tl.map_load(&t.map_) do tl.map_destroy(&t.map_)
		a.tiles = t
	}
	return a.tiles
}

// The TILES button: opens the view over the page, or puts the dock back as it was.
tiles_toggle :: proc(a: ^App) {
	if tiles_open(a) {
		tiles_leave(a)
		return
	}
	t := tiles_ready(a)
	u := &a.atlas
	t.back_dock, t.back_tab = u.dock, u.tab
	u.tab, u.dock, u.focus = .Tiles, .Full, .Editor
	a.toolbar.panel = .None
}

// Everything else that wants the dock comes through here first.
tiles_leave :: proc(a: ^App) {
	if a.atlas.tab != .Tiles do return
	a.atlas.tab, a.atlas.dock = a.tiles.back_tab, a.tiles.back_dock
}

// Something was opened on the page: let it be seen.
tiles_uncover :: proc(a: ^App) {
	if !tiles_open(a) || a.atlas.dock != .Full do return
	tiles_leave(a)
	atlas_show_note(a)
}

tiles_destroy :: proc(a: ^App) {
	t := a.tiles
	if t == nil do return
	if p := t.plan; p != nil && thread.is_done(p.thread) {
		thread.destroy(p.thread)
		free(p)
	} // one still at work ends with the program: it touches nothing but its own memory
	tl.alive_destroy(&t.alive)
	tl.map_destroy(&t.map_)
	free(t)
	a.tiles = nil
}

// ------------------------------------------------------------------ the beat

@(private = "file")
tiles_busy :: proc(t: ^Tiles) -> bool {
	switch t.bench {
	case .HEAL:  return tl.heal_busy(&t.heal)
	case .TRICK: return tl.trick_ready(&t.trick) && !tl.trick_over(&t.trick)
	case .ALIVE: return true
	case .MAP:
	}
	return false
}

// Runs the timer while something on screen is moving, and only then. Called at every paint.
tiles_beat :: proc(a: ^App) {
	t := a.tiles
	if t == nil do return
	want: u32
	if tiles_open(a) && t.playing[t.bench] && tiles_busy(t) && a.drag != .Tiles do want = BEAT_MS[t.bench][t.speed[t.bench]]
	if want == t.ticking do return
	t.ticking = want
	if want == 0 do win.KillTimer(a.hwnd, TIMER_TILES)
	else do win.SetTimer(a.hwnd, TIMER_TILES, want, nil)
}

tiles_timer :: proc(a: ^App) {
	t := a.tiles
	if t == nil do return
	if win.IsIconic(a.hwnd) { // nobody is looking; painting starts it again
		win.KillTimer(a.hwnd, TIMER_TILES)
		t.ticking = 0
		return
	}
	if tiles_open(a) && t.playing[t.bench] && a.drag != .Tiles do step(t)
	invalidate(a)
}

@(private = "file")
step :: proc(t: ^Tiles) {
	switch t.bench {
	case .HEAL: tl.heal_step(&t.heal)
	case .TRICK:
		k := &t.trick
		if tl.trick_step(k) || !tl.trick_over(k) do return
		t.playing[.TRICK] = false
		t.scores[k.tracker][k.liar][k.purse] = k.wrong + 1
	case .ALIVE:
		if !tl.alive_step(&t.alive) do t.playing[.ALIVE] = false
	case .MAP:
	}
}

@(private = "file")
plan_proc :: proc(th: ^thread.Thread) {
	context = runtime.default_context()
	p := (^Plan_Run)(th.data)
	tl.trick_plan(p.job, &p.lies)
	win.PostMessageW(p.hwnd, WM_APP_TILES, 0, 0)
}

// Has Apate work out her lies for the game on the bench, unless she is at it or it is done.
@(private = "file")
plan_ask :: proc(a: ^App) {
	t := a.tiles
	if t.plan != nil || tl.trick_ready(&t.trick) do return
	p := new(Plan_Run)
	p.job, p.hwnd = tl.trick_job(&t.trick), a.hwnd
	p.thread = thread.create(plan_proc, .Low, "seekertype-apate")
	if p.thread == nil {
		free(p)
		t.playing[.TRICK] = false
		set_status(a, "TILES / COULD NOT START APATE", true)
		return
	}
	p.thread.data = p
	t.plan = p
	thread.start(p.thread)
}

tiles_planned :: proc(a: ^App) {
	t := a.tiles
	if t == nil || t.plan == nil do return
	p := t.plan
	thread.join(p.thread)
	thread.destroy(p.thread)
	tl.trick_take_plan(&t.trick, p.job, &p.lies)
	free(p)
	t.plan = nil
	if t.playing[.TRICK] do plan_ask(a) // the game was changed meanwhile
}

@(private = "file")
play :: proc(a: ^App, on: bool) {
	t := a.tiles
	t.playing[t.bench] = on
	if t.bench == .TRICK && on {
		if tl.trick_over(&t.trick) do tl.trick_again(&t.trick)
		plan_ask(a)
	}
}

@(private = "file")
one_beat :: proc(a: ^App) {
	t := a.tiles
	t.playing[t.bench] = false
	if t.bench == .TRICK && !tl.trick_ready(&t.trick) do plan_ask(a)
	else do step(t)
}

@(private = "file")
same_again :: proc(a: ^App) {
	t := a.tiles
	switch t.bench {
	case .HEAL: if tl.heal_again(&t.heal) do play(a, true)
	case .TRICK:
		tl.trick_again(&t.trick)
		play(a, true)
	case .ALIVE: if tl.alive_again(&t.alive, REPLAY) do play(a, true)
	case .MAP:
	}
}

// ------------------------------------------------------------------ mouse and keys

tiles_click :: proc(a: ^App, z: Zone) -> bool {
	if z.id == .Header_Tiles {
		tiles_toggle(a)
		return true
	}
	if !tiles_open(a) || z.id < .Tiles_Bench || z.id > .Tiles_Node do return false
	t := a.tiles
	k, l := &t.trick, &t.alive
	a.atlas.focus = .Editor
	#partial switch z.id {
	case .Tiles_Bench:
		t.bench = tl.Bench(z.param)
		a.atlas.scroll[.Tiles] = 0
	case .Tiles_Play:   play(a, !t.playing[t.bench])
	case .Tiles_Step:   one_beat(a)
	case .Tiles_Again:  same_again(a)
	case .Tiles_Speed:  t.speed[t.bench] = z.param
	case .Tiles_Canvas:
		a.drag, t.last_cell = .Tiles, -1
		win.SetCapture(a.hwnd)
		tiles_drag(a)
	case .Tiles_Tool:   t.tool = tl.Heal_Tool(z.param)
	case .Tiles_Size:   t.size = z.param
	case .Tiles_Colour: t.colour, t.tool = z.param, .PAINT
	case .Tiles_Scene:  tl.heal_start(&t.heal, tl.Heal_Scene(z.param))
	case .Tiles_Restore: tl.heal_restore(&t.heal)
	case .Tiles_New:
		t.seeds += 1
		if t.bench == .TRICK {
			new_game(t, k.dwell)
		} else {
			wander, noise := l.wander, l.noise
			tl.alive_start(l, t.seeds)
			tl.alive_do(l, .NOISE, u32(noise))
			if wander do tl.alive_do(l, .WANDER, 1)
			play(a, true)
		}
	case .Tiles_Liar:    change_game(t, proc(k: ^tl.Trick, v: int) {k.liar = tl.Trick_Liar(v)}, z.param)
	case .Tiles_Tracker: change_game(t, proc(k: ^tl.Trick, v: int) {k.tracker = tl.Trick_Tracker(v)}, z.param)
	case .Tiles_Purse:   change_game(t, proc(k: ^tl.Trick, v: int) {k.purse = v}, z.param)
	case .Tiles_Dwell:   if DWELLS[z.param] != k.dwell do new_game(t, DWELLS[z.param])
	case .Tiles_Bit:     tl.alive_do(l, .BYTE, u32(l.byte ~ u8(1) << uint(z.param)))
	case .Tiles_Byte:
		t.seeds += 1
		r := tl.Rng{t.seeds}
		tl.alive_do(l, .BYTE, u32(l.byte ~ u8(1 + tl.below(&r, 255))))
	case .Tiles_Noise:   tl.alive_do(l, .NOISE, u32(NOISES[z.param]))
	case .Tiles_Wander:  tl.alive_do(l, .WANDER, l.wander ? 0 : 1)
	case .Tiles_Blow_Kind: t.turn = z.param == 1
	case .Tiles_Blow:    t.blow = z.param
	case .Tiles_Cell:    tl.alive_do(l, t.turn ? .TURN : .KNOCK, blow_cells(t, z.param))
	case .Tiles_Node:    t.node = z.param == t.node ? -1 : z.param
	}
	return true
}

@(private = "file")
new_game :: proc(t: ^Tiles, dwell: int) {
	t.playing[.TRICK], t.scores = false, {}
	tl.trick_start(&t.trick, t.seeds, dwell)
}

@(private = "file")
change_game :: proc(t: ^Tiles, set: proc(k: ^tl.Trick, v: int), v: int) {
	t.playing[.TRICK] = false
	set(&t.trick, v)
	tl.trick_again(&t.trick)
}

// The brush on the picture: at the press and wherever the mouse goes until it is let go.
tiles_drag :: proc(a: ^App) {
	t := a.tiles
	cx, cy, cell := t.canvas[0], t.canvas[1], t.canvas[2]
	if cell <= 0 || a.mouse_x < cx || a.mouse_y < cy do return
	x, y := int((a.mouse_x - cx) / cell), int((a.mouse_y - cy) / cell)
	if x >= 32 || y >= 32 || y * 32 + x == t.last_cell do return
	if t.tool != .PAINT && t.last_cell >= 0 { // a hammer falls once for each stretch of its own width
		if n := HEAL_SIZES[t.size] / 2; abs(x - t.last_cell % 32) < n && abs(y - t.last_cell / 32) < n do return
	}
	from := t.last_cell
	t.last_cell = y * 32 + x
	if t.tool != .PAINT || from < 0 {
		tl.heal_use(&t.heal, t.tool, x, y, HEAL_SIZES[t.size], PAINTS[t.colour])
	} else { // no gaps when the mouse is fast
		fx, fy := from % 32, from / 32
		n := max(abs(x - fx), abs(y - fy))
		for i in 1 ..= n do tl.heal_use(&t.heal, .PAINT, fx + (x - fx) * i / n, fy + (y - fy) * i / n, 1, PAINTS[t.colour])
	}
	invalidate(a)
}

tiles_key :: proc(a: ^App, vk: u32) -> bool {
	if !tiles_open(a) || a.atlas.dock != .Full || a.atlas.focus != .Editor || a.atlas.reg.open do return false
	if key_down(win.VK_CONTROL) || key_down(win.VK_MENU) do return false
	switch vk {
	case win.VK_ESCAPE:
		if a.tts.active do return false // stops the reading first
		tiles_leave(a)
		return true
	case win.VK_SPACE: if a.tiles.bench != .MAP do play(a, !a.tiles.playing[a.tiles.bench])
	case win.VK_RIGHT: if a.tiles.bench != .MAP do one_beat(a)
	case 'R':          same_again(a)
	case '1' ..= '4':  a.tiles.bench = tl.Bench(vk - '1')
	case: return false
	}
	return true
}

@(private = "file")
blow_cells :: proc(t: ^Tiles, cell: int) -> (w: u32) {
	b := BLOWS[t.blow]
	for dy in 0 ..< b[1] do for dx in 0 ..< b[0] {
		x, y := clamp(cell % 8 - b[0] / 2, 0, 8 - b[0]) + dx, clamp(cell / 8 - b[1] / 2, 0, 4 - b[1]) + dy
		w |= 1 << uint(y * 8 + x)
	}
	return
}

// ------------------------------------------------------------------ drawing: pieces

// A column of controls that wraps and grows downwards.
@(private = "file")
Column :: struct {
	x, y, w: f32,
	at:      f32, // where the next chip of a row goes
}

@(private = "file")
say :: proc(a: ^App, c: ^Column, s: string, color: u32 = TEXT_MUTED, role := gx.Font_Role.UI_Small, gap: f32 = 8) {
	h := gx.gfx_label(&a.gfx, role, s, c.w).h
	gx.draw_text(&a.gfx, role, s, c.x, c.y, color, 1, c.w)
	c.y += h + gap
}

// Always two lines high: the buttons below must not move under the mouse.
@(private = "file")
status_line :: proc(a: ^App, c: ^Column, s: string, tone: u32) {
	_, one := gx.measure_text(&a.gfx, .UI, "Ag")
	y := c.y
	say(a, c, s, tone, .UI)
	c.y = max(c.y, y + 2 * one + 8)
}

@(private = "file")
row :: proc(a: ^App, c: ^Column, label: string) {
	gx.draw_text(&a.gfx, .UI_Small, label, c.x, c.y, TEXT_MUTED)
	c.y += 20
	c.at = 0
}

@(private = "file")
room :: proc(c: ^Column, w, h: f32) {
	if c.at > 0 && c.at + w > c.w {
		c.at = 0
		c.y += h + 5
	}
}

@(private = "file")
pick :: proc(a: ^App, c: ^Column, id: Zone_Id, label: string, active: bool, param := 0, accent: u32 = ACCENT) {
	tw, _ := gx.measure_text(&a.gfx, .UI_Small, label)
	room(c, tw + 18, 24)
	c.at += chip(a, id, label, c.x + c.at, c.y, 24, active, param, accent) + 5
}

@(private = "file")
press :: proc(a: ^App, c: ^Column, id: Zone_Id, label: string, primary := false, enabled := true, param := 0) {
	room(c, pill_width(&a.gfx, label), 30)
	c.at += pill(a, id, label, c.x + c.at, c.y, primary, enabled, param, 30) + 6
}

@(private = "file")
end_row :: proc(c: ^Column, h: f32 = 24) {
	c.at = 0
	c.y += h + 12
}

@(private = "file")
transport :: proc(a: ^App, c: ^Column, again: bool) {
	t := a.tiles
	on := t.playing[t.bench]
	press(a, c, .Tiles_Play, on ? "Pause" : "Play", true)
	press(a, c, .Tiles_Step, "One step")
	press(a, c, .Tiles_Again, "Same again", false, again)
	end_row(c, 30)
	for n, i in SPEED_NAMES do pick(a, c, .Tiles_Speed, n, t.speed[t.bench] == i, i)
	end_row(c)
}

@(private = "file")
snap :: proc(a: ^App, v: f32) -> f32 {
	s := a.gfx.dpi / 96
	return math.floor(v * s) / s
}

@(private = "file")
rgb :: #force_inline proc(c: [3]u8) -> u32 {return u32(c[0]) << 16 | u32(c[1]) << 8 | u32(c[2])}

@(private = "file")
key_color :: proc(key: u16) -> u32 { // fifteen hues; the number is always written too
	h := f32(key - 1) * 6 / 15
	f := h - math.floor(h)
	lo, mid := f32(0.34), 0.34 + 0.6 * (int(h) % 2 == 0 ? f : 1 - f)
	c: [3]f32
	switch int(h) {
	case 0: c = {0.94, mid, lo}
	case 1: c = {mid, 0.94, lo}
	case 2: c = {lo, 0.94, mid}
	case 3: c = {lo, mid, 0.94}
	case 4: c = {mid, lo, 0.94}
	case:   c = {0.94, lo, mid}
	}
	return rgb({u8(c[0] * 255), u8(c[1] * 255), u8(c[2] * 255)})
}

@(private = "file")
centred :: proc(a: ^App, role: gx.Font_Role, s: string, cx, y: f32, color: u32) {
	w, _ := gx.measure_text(&a.gfx, role, s)
	gx.draw_text(&a.gfx, role, s, cx - w / 2, y, color)
}

// ------------------------------------------------------------------ drawing: the view

paint_tiles :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	t := tiles_ready(a)
	u := &a.atlas
	u.body_rect = {x, y, w, h}
	gx.clip_push(g, x, y, w, h)
	defer gx.clip_pop(g)
	PAD :: 20
	cw := clamp(w * 0.34, 230, 330)
	u.scroll[.Tiles] = clamp(u.scroll[.Tiles], 0, max(t.column_h - h, 0))
	c := Column{x + w - cw - PAD, y + PAD - u.scroll[.Tiles], cw, 0}
	top := c.y
	zones := a.zone_count
	switch t.bench {
	case .HEAL:  controls_heal(a, &c)
	case .TRICK: controls_trick(a, &c)
	case .ALIVE: controls_alive(a, &c)
	case .MAP:   card_map(a, &c)
	}
	if t.bench != .MAP do say(a, &c, "For exploring. Nothing here is a test result, and nothing is registered.")
	t.column_h = c.y - top + 2 * PAD
	for &z in a.zones[zones:a.zone_count] { // what is scrolled away cannot be clicked
		y0, y1 := max(z.y, y), min(z.y + z.h, y + h)
		z.y, z.h = y0, max(y1 - y0, 0)
	}
	if t.column_h > h + 1 {
		th := h * h / t.column_h
		gx.fill_round(g, x + w - 8, y + u.scroll[.Tiles] / t.column_h * h, 4, th, 2, SCROLL_THUMB, 0.25)
	}
	sx, sy, sw, sh := x + PAD, y + PAD, w - cw - 3 * PAD, h - 2 * PAD
	if sw < 120 || sh < 80 do return
	switch t.bench {
	case .HEAL:  stage_heal(a, sx, sy, sw, sh)
	case .TRICK: stage_trick(a, sx, sy, sw, sh)
	case .ALIVE: stage_alive(a, sx, sy, sw, sh)
	case .MAP:   stage_map(a, sx, sy, sw, sh)
	}
}

// ------------------------------------------------------------------ Heal

@(private = "file")
controls_heal :: proc(a: ^App, c: ^Column) {
	g := &a.gfx
	t := a.tiles
	h := &t.heal
	say(a, c, "A picture that mends itself", TEXT, .H5, 4)
	say(a, c, "Kintsugi-Fano. No cell knows the picture. Each keeps notes about cells far away, and all follow one law. Break it and watch.", SIDEBAR_TEXT, .UI_Small, 14)

	lost, wrong := tl.heal_lost(h), tl.heal_wrong(h)
	s: string
	tone: u32 = TEXT
	switch h.state {
	case .RESTING: s = "Whole. Go on, break something."
	case .HURT, .HEALING:
		s = lost > 0 && wrong > 0 ? fmt.tprintf("Round %d: %d cells lost, %d wrong", h.round + 1, lost, wrong) : wrong > 0 ? fmt.tprintf("Round %d: %d cells wrong", h.round + 1, wrong) : fmt.tprintf("Round %d: %d cells lost", h.round + 1, lost)
		if lost + wrong == 0 do s = "Nothing missing. One more look to be sure."
		tone = GOLD
	case .MENDED:
		s = fmt.tprintf("Mended in %d %s. Every cell is as it was.", h.round, h.round == 1 ? "round" : "rounds")
		tone = ACCENT
	case .OTHER:
		s = fmt.tprintf("It settled on another picture: its law holds, but %d cells are not what they were.", wrong)
		tone = ALERT
	case .STUCK:
		s = wrong > 0 ? fmt.tprintf("Too much is gone. It gave up with %d cells lost and %d wrong.", lost, wrong) : fmt.tprintf("Too much is gone. It gave up with %d cells lost.", lost)
		tone = TOOLBAR_ERROR
	}
	status_line(a, c, s, tone)
	transport(a, c, h.has_hurt)

	row(a, c, "WHAT YOUR MOUSE DOES")
	pick(a, c, .Tiles_Tool, "Smash a hole", t.tool == .SMASH, int(tl.Heal_Tool.SMASH))
	pick(a, c, .Tiles_Tool, "Scribble", t.tool == .SCRIBBLE, int(tl.Heal_Tool.SCRIBBLE))
	pick(a, c, .Tiles_Tool, "Paint", t.tool == .PAINT, int(tl.Heal_Tool.PAINT))
	end_row(c)
	if t.tool == .PAINT {
		for p, i in PAINTS {
			room(c, 24, 24)
			add_zone(a, .Tiles_Colour, c.x + c.at, c.y, 24, 24, i)
			gx.fill_round(g, c.x + c.at, c.y, 24, 24, 6, rgb(p))
			if t.colour == i do gx.stroke_round(g, c.x + c.at - 2, c.y - 2, 28, 28, 8, 2, ACCENT)
			c.at += 30
		}
		end_row(c)
		say(a, c, tl.heal_can_paint(h) ? "What you paint is part of the picture: it heals too." : "It takes paint only when it is whole. Let it mend, or put it back.", tl.heal_can_paint(h) ? TEXT_MUTED : ALERT, .UI_Small, 14)
	} else {
		for n, i in HEAL_SIZES do pick(a, c, .Tiles_Size, fmt.tprintf("%d × %d", n, n), t.size == i, i)
		end_row(c)
		say(a, c, t.tool == .SMASH ? "One hole of 21 × 21 always mends. 26 × 26 never does." : "Scribbles are harder: the cells do not know they are wrong.", TEXT_MUTED, .UI_Small, 14)
	}
	row(a, c, "PICTURE")
	pick(a, c, .Tiles_Scene, "Cat", h.scene == .CAT, int(tl.Heal_Scene.CAT))
	pick(a, c, .Tiles_Scene, "Sunset", h.scene == .SUNSET, int(tl.Heal_Scene.SUNSET))
	pick(a, c, .Tiles_Scene, "Heart", h.scene == .HEART, int(tl.Heal_Scene.HEART))
	if h.state != .RESTING && h.state != .MENDED do pick(a, c, .Tiles_Restore, "Put it back", false)
	end_row(c)
}

@(private = "file")
stage_heal :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	t := a.tiles
	b := &t.heal
	cell := snap(a, min(w, h) / 32)
	size := cell * 32
	cx, cy := snap(a, x + (w - size) / 2), snap(a, y + (h - size) / 2)
	t.canvas = {cx, cy, cell}
	add_zone(a, .Tiles_Canvas, cx, cy, size, size)
	gx.fill_rect(g, cx - 1, cy - 1, size + 2, size + 2, b.state == .MENDED ? ACCENT : BORDER)
	settled := b.state == .OTHER || b.state == .STUCK
	for c, i in b.sheet {
		px, py := cx + f32(i % 32) * cell, cy + f32(i / 32) * cell
		if c.gone & 7 != 0 {
			gx.fill_rect(g, px, py, cell, cell, HOLE)
			if b.changed[i] do gx.fill_rect(g, px, py, cell, cell, LIE, 0.35) // it gave up what it had
			else do gx.fill_rect(g, px + cell * 0.42, py + cell * 0.42, cell * 0.16, cell * 0.16, 0x39443f)
			continue
		}
		now := tl.shows(c)
		gx.fill_rect(g, px, py, cell, cell, rgb(now))
		if b.mended[i] { // gold in the cracks
			if b.changed[i] && b.state == .HEALING do gx.fill_rect(g, px, py, cell, cell, GOLD, 0.45)
			gx.stroke_round(g, px, py, cell, cell, 0, max(cell * 0.09, 1), GOLD, 0.9)
		}
		if settled && now != b.picture[i] do gx.fill_rect(g, px, py, cell * 0.36, cell * 0.36, LIE)
	}
	// where the hammer would fall
	if a.drag == .None && t.tool != .PAINT && hovered(a, .Tiles_Canvas) {
		n := HEAL_SIZES[t.size]
		hx := clamp(int((a.mouse_x - cx) / cell) - n / 2, 0, 32 - n)
		hy := clamp(int((a.mouse_y - cy) / cell) - n / 2, 0, 32 - n)
		gx.stroke_round(g, cx + f32(hx) * cell, cy + f32(hy) * cell, f32(n) * cell, f32(n) * cell, 2, 2, t.tool == .SMASH ? 0xffffff : GOLD, 0.85)
	}
}

// ------------------------------------------------------------------ Trick

@(private = "file")
controls_trick :: proc(a: ^App, c: ^Column) {
	g := &a.gfx
	t := a.tiles
	k := &t.trick
	say(a, c, "The liar and the listener", TEXT, .H5, 4)
	say(a, c, "A secret key from 1 to 15 is sent as sixteen signs, 200 times, and it changes now and then. Apate turns some of the signs. The listener has to name the key all the same.", SIDEBAR_TEXT, .UI_Small, 14)
	s: string
	tone: u32 = TEXT
	switch {
	case t.plan != nil && !tl.trick_ready(k): s, tone = "Apate is working out her lies. This takes up to ten seconds…", GOLD
	case !tl.trick_ready(k):                  s = "Press Play. Apate plans the whole game first."
	case tl.trick_over(k):                    s, tone = fmt.tprintf("Over: %d of 200 answers wrong, for %d turned signs.", k.wrong, k.spent), k.wrong > 0 ? GOLD : ACCENT
	case:                                     s = fmt.tprintf("%d wrong so far, %d signs turned.", k.wrong, k.spent)
	}
	status_line(a, c, s, tone)
	transport(a, c, k.t > 0)

	row(a, c, "WHO TURNS THE SIGNS")
	pick(a, c, .Tiles_Liar, "Apate, on purpose", k.liar == .APATE, 0, LIE)
	pick(a, c, .Tiles_Liar, "Pure chance", k.liar == .CHANCE, 1)
	end_row(c)
	row(a, c, "HOW MANY OF THE 3,200 SIGNS")
	for p, i in tl.TRICK_PURSES do pick(a, c, .Tiles_Purse, fmt.tprintf("%d", p), k.purse == i, i)
	end_row(c)
	row(a, c, "WHO LISTENS")
	pick(a, c, .Tiles_Tracker, "QST-V3", k.tracker == .V3, 0)
	pick(a, c, .Tiles_Tracker, "The Shield", k.tracker == .SHIELD, 1)
	end_row(c)
	say(a, c, k.tracker == .V3 ? "Good at shrugging off bad luck. It was not built for lies on purpose." : "QST-V3 behind a secret die. A little worse on good days, but fooling it usually costs Apate more.", TEXT_MUTED, .UI_Small, 14)
	row(a, c, "THE KEY CHANGES")
	for d, i in DWELLS do pick(a, c, .Tiles_Dwell, d == 200 ? "never" : fmt.tprintf("every %d", d), k.dwell == d, i)
	pick(a, c, .Tiles_New, "New keys", false)
	end_row(c)

	// what these keys gave so far
	any_score := false
	for v in t.scores do for q in v do any_score |= q[k.purse] > 0
	if any_score {
		row(a, c, fmt.tprintf("WRONG ANSWERS WITH THESE KEYS, %d SIGNS", tl.TRICK_PURSES[k.purse]))
		gx.draw_text(g, .UI_Small, "Apate", c.x + 90, c.y, LIE)
		gx.draw_text(g, .UI_Small, "Chance", c.x + 160, c.y, TEXT_MUTED)
		c.y += 20
		for who in tl.Trick_Tracker {
			gx.draw_text(g, .UI_Small, who == .V3 ? "QST-V3" : "The Shield", c.x, c.y, SIDEBAR_TEXT)
			for liar in tl.Trick_Liar {
				v := t.scores[who][liar][k.purse]
				gx.draw_text(g, .UI_Bold, v == 0 ? "–" : fmt.tprintf("%d", v - 1), c.x + (liar == .APATE ? f32(90) : 160), c.y - 1, v == 0 ? TEXT_MUTED : TEXT)
			}
			c.y += 20
		}
		c.y += 8
	}
}

@(private = "file")
key_face :: proc(a: ^App, x, y, size: f32, title: string, key: u16, known, bad: bool) {
	g := &a.gfx
	centred(a, .UI_Small, title, x + size / 2, y - 24, TEXT_MUTED)
	named := known && key != tl.TRICK_NONE && key > 0
	gx.fill_round(g, x, y, size, size, 14, named ? key_color(key) : 0x1d2421, named ? 0.9 : 1)
	if bad do gx.stroke_round(g, x - 5, y - 5, size + 10, size + 10, 18, 3, LIE)
	s := named ? fmt.tprintf("%d", key) : known ? "?" : "–"
	_, th := gx.measure_text(g, .H1, s)
	centred(a, .H1, s, x + size / 2, y + (size - th) / 2, named ? 0x0a1210 : TEXT_MUTED)
}

@(private = "file")
stage_trick :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	k := &a.tiles.trick
	at := k.t - 1 // the tick on show
	truth := k.keys[max(at, 0)]
	strip := f32(96)
	upper := h - strip - 24
	if upper < 90 do upper = h // no room for both: the scene goes first
	face := clamp(min(w * 0.17, upper - 70), 44, 116)
	mid := y + upper / 2
	key_face(a, x + w * 0.04, mid - face / 2, face, "THE KEY", u16(truth), true, false)
	answer := at >= 0 ? k.answers[at] : tl.TRICK_NONE
	wrong := at >= 0 && answer != u16(truth)
	key_face(a, x + w * 0.96 - face, mid - face / 2, face, k.tracker == .V3 ? "QST-V3 SAYS" : "THE SHIELD SAYS", answer, at >= 0, wrong)

	// the sixteen signs under way
	grid := clamp(min(w * 0.34, upper - 70), 60, 230)
	gx0, gy0, cell := x + (w - grid) / 2, mid - grid / 2, grid / 4
	lie := at >= 0 ? k.lies[at] : 0
	sent := tl.trick_sent(k, max(at, 0)) ~ lie
	turned := 0
	for i in uint(0) ..< 16 {
		px, py := gx0 + (f32(i % 4) + 0.5) * cell, gy0 + (f32(i / 4) + 0.5) * cell
		r := cell * 0.36
		minus, lied := sent >> i & 1 != 0, lie >> i & 1 != 0
		turned += int(lied)
		if lied do gx.fill_circle(g, px, py, r + 4, LIE)
		gx.fill_circle(g, px, py, r, minus ? 0x26332f : 0xd9f5ea)
		gx.fill_rect(g, px - r * 0.45, py - 1.5, r * 0.9, 3, minus ? 0xd9f5ea : 0x26332f)
		if !minus do gx.fill_rect(g, px - 1.5, py - r * 0.45, 3, r * 0.9, 0x26332f)
	}
	for side in 0 ..< 2 {
		x0 := side == 0 ? x + w * 0.04 + face + 14 : gx0 + grid + 10
		x1 := side == 0 ? gx0 - 10 : x + w * 0.96 - face - 14
		if x1 - x0 < 12 do continue
		gx.line(g, x0, mid, x1, mid, 2, BORDER)
		gx.line(g, x1 - 7, mid - 5, x1, mid, 2, BORDER)
		gx.line(g, x1 - 7, mid + 5, x1, mid, 2, BORDER)
	}
	note := at < 0 ? "Nothing sent yet" : turned == 0 ? "All signs as sent" : k.liar == .APATE ? fmt.tprintf("Apate turned %d", turned) : fmt.tprintf("Chance turned %d", turned)
	centred(a, .UI_Bold, note, x + w / 2, gy0 + grid + 10, turned > 0 ? LIE : TEXT_MUTED)
	centred(a, .UI_Small, fmt.tprintf("TICK %d OF 200", k.t), x + w / 2, gy0 - 26, TEXT_MUTED)
	if upper == h do return

	// the whole game so far: truth, answer, signs turned
	NAMES := [3]string{"Key", "Answer", "Turned"}
	lab := f32(58)
	sy := y + h - strip
	dx := (w - lab) / tl.TRICK_TICKS
	for n, i in NAMES do gx.draw_text(g, .UI_Small, n, x, sy + f32(i) * 34 + 3, TEXT_MUTED)
	gx.fill_rect(g, x + lab, sy, w - lab, 24, 0x101514)
	gx.fill_rect(g, x + lab, sy + 34, w - lab, 24, 0x101514)
	for i, j := 0, 0; i < k.t; i = j { // equal neighbours in one piece
		for j = i; j < k.t && k.keys[j] == k.keys[i] && k.answers[j] == k.answers[i]; do j += 1
		px, pw := x + lab + f32(i) * dx, f32(j - i) * dx
		truth, said := u16(k.keys[i]), k.answers[i]
		gx.fill_rect(g, px, sy, pw + 0.5, 24, key_color(truth))
		if said != tl.TRICK_NONE && said > 0 do gx.fill_rect(g, px, sy + 34, pw + 0.5, 24, key_color(said))
		if said != truth do gx.fill_rect(g, px, sy + 60, pw, 4, LIE)
	}
	for i in 0 ..< k.t {
		px := x + lab + f32(i) * dx
		if n := bits_of(k.lies[i]); n > 0 {
			bar := min(f32(n) * 3, 24)
			gx.fill_rect(g, px, sy + 96 - bar, max(dx - 0.6, 1), bar, LIE, 0.85)
		}
	}
}

@(private = "file")
bits_of :: proc(m: u16) -> (n: int) {
	for v := m; v != 0; v &= v - 1 do n += 1
	return
}

// ------------------------------------------------------------------ Alive

@(private = "file")
controls_alive :: proc(a: ^App, c: ^Column) {
	g := &a.gfx
	t := a.tiles
	l := &t.alive
	say(a, c, "Four bytes that hold on", TEXT, .H5, 4)
	say(a, c, "Holotsugi-QST. Thirty-two cells remember one byte. Each beat they see it again, partly wrong. They follow it when it changes, and grow back what you knock out.", SIDEBAR_TEXT, .UI_Small, 14)
	says := tl.alive_says(l)
	s: string
	tone: u32 = TEXT
	last := l.t > 0 ? l.past[(l.t - 1) % tl.ALIVE_KEPT] : tl.Alive_Tick{}
	switch {
	case l.replay:                         s, tone = fmt.tprintf("Playing it again: beat %d of %d. Touch anything to take over.", l.t - l.from, l.until - l.from), GOLD
	case l.t == 0:                         s = "Nothing seen yet."
	case l.lost != 0:                      s, tone = "Cells are missing. The next beat grows them back.", GOLD
	case last.regrew && l.never > 0:       s, tone = fmt.tprintf("%d cells had nothing to grow from. They start again from what it sees.", l.never), ALERT
	case last.regrew:                      s, tone = fmt.tprintf("Grown back in %d %s.", l.beats, l.beats == 1 ? "wave" : "waves"), ACCENT
	case says == tl.ALIVE_NOBODY:          s, tone = "It is in two minds.", ALERT
	case says == u16(l.byte):              s, tone = "It has the byte.", ACCENT
	case:                                  s, tone = fmt.tprintf("It still says %d. The byte is %d.", says, l.byte), ALERT
	}
	status_line(a, c, s, tone)
	transport(a, c, l.t > 0)

	row(a, c, "THE BYTE IT SHOULD HOLD")
	for i in 0 ..< 8 {
		bit := 7 - i
		on := l.byte >> uint(bit) & 1 != 0
		px := c.x + f32(i) * 27
		add_zone(a, .Tiles_Bit, px, c.y, 24, 28, bit)
		gx.fill_round(g, px, c.y, 24, 28, 6, on ? ACCENT : CARD_RAISED, hovered(a, .Tiles_Bit, bit) ? 1 : 0.85)
		centred(a, .UI_Bold, on ? "1" : "0", px + 12, c.y + 5, on ? 0x07120f : TEXT_MUTED)
	}
	c.y += 36
	pick(a, c, .Tiles_Byte, "Any other", false)
	pick(a, c, .Tiles_Wander, "Changes by itself", l.wander)
	pick(a, c, .Tiles_New, "Start over", false)
	end_row(c)
	row(a, c, "WRONG SIGNS IN WHAT IT SEES")
	for n, i in NOISES do pick(a, c, .Tiles_Noise, fmt.tprintf("%d %%", n), l.noise == n, i)
	end_row(c)
	row(a, c, "CLICK THE BODY TO")
	pick(a, c, .Tiles_Blow_Kind, "Knock cells out", !t.turn, 0)
	pick(a, c, .Tiles_Blow_Kind, "Turn them over", t.turn, 1)
	end_row(c)
	for b, i in BLOWS do pick(a, c, .Tiles_Blow, i == 0 ? "1 cell" : fmt.tprintf("%d × %d", b[0], b[1]), t.blow == i, i)
	end_row(c)
}

@(private = "file")
stage_alive :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	t := a.tiles
	l := &t.alive
	strip := f32(84)
	upper := h - strip - 20
	if upper < 110 do upper = h
	small := clamp(w * 0.3 / 8, 9, 26)
	big := clamp(min((w - small * 8 - 50) / 8, (upper - 60) / 4), 14, 62)
	bx := x + w - big * 8
	by := y + 30 + max((upper - 60 - big * 4) / 2, 0)
	sy := by + (big * 4 - small * 4) / 2

	// what it sees
	gx.draw_text(g, .UI_Small, l.t > 0 && l.past[(l.t - 1) % tl.ALIVE_KEPT].regrew ? "BUSY GROWING" : "WHAT IT SEES", x, sy - 24, TEXT_MUTED)
	blind := l.t == 0 || l.past[(l.t - 1) % tl.ALIVE_KEPT].regrew
	for c in 0 ..< 32 {
		px, py := x + (f32(c % 8) + 0.5) * small, sy + (f32(c / 8) + 0.5) * small
		on, bad := l.seen >> uint(c) & 1 != 0, l.wrong >> uint(c) & 1 != 0
		if bad do gx.fill_circle(g, px, py, small * 0.46, LIE)
		gx.fill_circle(g, px, py, small * 0.34, blind ? 0x161c1a : on ? 0xd9f5ea : 0x26332f)
	}
	ay := by + big * 2
	gx.line(g, x + small * 8 + 8, ay, bx - 14, ay, 2, BORDER)
	gx.line(g, bx - 21, ay - 5, bx - 14, ay, 2, BORDER)
	gx.line(g, bx - 21, ay + 5, bx - 14, ay, 2, BORDER)

	// the body
	says := tl.alive_says(l)
	gx.draw_text(g, .UI_Small, says == tl.ALIVE_NOBODY ? "THE BODY SAYS NOTHING" : fmt.tprintf("THE BODY SAYS %d", says), bx, by - 24, says == u16(l.byte) ? ACCENT : ALERT)
	law := tl.alive_lawful(l.byte)
	aim: u32
	if z := zone_under(a); z >= 0 do aim = blow_cells(t, z)
	for c in 0 ..< 32 {
		px, py := bx + f32(c % 8) * big, by + f32(c / 8) * big
		add_zone(a, .Tiles_Cell, px, py, big, big, c)
		bit := u32(1) << uint(c)
		on := u32(l.body) & bit != 0
		q := big - 5
		if l.lost & bit != 0 {
			gx.fill_round(g, px, py, q, q, 7, HOLE)
			gx.stroke_round(g, px, py, q, q, 7, 1.5, GOLD, 0.8)
		} else {
			gx.fill_round(g, px, py, q, q, 7, l.t == 0 ? 0x161c1a : on ? ACCENT : 0x1f3a33)
			if l.grew & bit != 0 do gx.stroke_round(g, px, py, q, q, 7, 3, GOLD)
			else if l.t > 0 && (u32(l.body) ~ law) & bit != 0 do gx.stroke_round(g, px, py, q, q, 7, 3, LIE) // not what the byte asks for
		}
		if aim & bit != 0 do gx.stroke_round(g, px, py, q, q, 7, 2, 0xffffff, 0.8)
	}
	if upper == h do return

	// the last beats, beside an ordinary program of the same size
	ty := y + h - strip
	lab := f32(150)
	NAMES := [2]string{"This body", "Ordinary 4-byte program"}
	n := min(l.t, tl.ALIVE_KEPT)
	dx := (w - lab - 60) / tl.ALIVE_KEPT
	for name, i in NAMES {
		ry := ty + f32(i) * 32
		gx.draw_text(g, .UI_Small, name, x, ry + 3, SIDEBAR_TEXT)
		gx.fill_rect(g, x + lab, ry, dx * tl.ALIVE_KEPT, 22, 0x101514)
		right :: proc(l: ^tl.Alive, i, at: int) -> bool {
			p := l.past[at % tl.ALIVE_KEPT]
			return (i == 0 ? p.body : p.packed) == u16(p.truth)
		}
		for j, e := 0, 0; j < n; j = e { // equal neighbours in one piece
			ok := right(l, i, l.t - n + j)
			for e = j; e < n && right(l, i, l.t - n + e) == ok; do e += 1
			gx.fill_rect(g, x + lab + f32(j) * dx, ry + (ok ? 0 : 11), f32(e - j) * dx, ok ? 22 : 11, ok ? 0x37846f : LIE)
		}
		for j in 0 ..< n do if i == 0 && l.past[(l.t - n + j) % tl.ALIVE_KEPT].regrew do gx.fill_rect(g, x + lab + f32(j) * dx, ry, max(dx, 2), 22, GOLD)
		if l.t > 0 do gx.draw_text(g, .UI_Bold, fmt.tprintf("%d %%", (i == 0 ? l.right : l.packed_right) * 100 / l.t), x + w - 48, ry + 2, TEXT)
	}
	gx.draw_text(g, .UI_Small, "Beats on which each had the byte. Both see the same wrong signs; only the body gets your blows.", x, ty + 66, TEXT_MUTED, 1, w)
}

@(private = "file")
zone_under :: proc(a: ^App) -> int {
	z := zone_at(a, a.mouse_x, a.mouse_y)
	return z.id == .Tiles_Cell ? z.param : -1
}

// ------------------------------------------------------------------ the Map

@(private = "file")
card_map :: proc(a: ^App, c: ^Column) {
	g := &a.gfx
	t := a.tiles
	m := &t.map_
	if t.node < 0 || t.node >= len(m.nodes) {
		say(a, c, "The family", TEXT, .H5, 4)
		say(a, c, fmt.tprintf("%d tiles and the packages they stand on. A line means that one uses the other's code; the bigger the dot, the more build on it. Click one to read about it.", len(m.nodes)), SIDEBAR_TEXT, .UI_Small, 14)
		for group in tl.Map_Group {
			n := 0
			for &q in m.nodes do n += int(q.group == group)
			gx.fill_circle(g, c.x + 6, c.y + 8, 5, GROUP_COLORS[group])
			gx.draw_text(g, .UI_Small, fmt.tprintf("%s, %d", tl.MAP_GROUP_NAMES[group], n), c.x + 20, c.y, SIDEBAR_TEXT)
			c.y += 22
		}
		c.y += 10
		row(a, c, "TILES YOU CAN PLAY WITH")
		for &q, i in m.nodes do if q.bench != .MAP do pick(a, c, .Tiles_Node, q.name, false, i)
		end_row(c)
		say(a, c, fmt.tprintf("Drawn from the tiles' own files on %s.", m.date))
		return
	}
	q := &m.nodes[t.node]
	say(a, c, q.name, TEXT, .H5, 4)
	say(a, c, q.made == "" ? tl.MAP_GROUP_NAMES[q.group] : fmt.tprintf("%s, made %s", tl.MAP_GROUP_NAMES[q.group], q.made), GROUP_COLORS[q.group], .UI_Small, 4)
	say(a, c, q.hold ? "Status: proposed, on hold. Not independently verified." : "Its own papers give no status.", q.hold ? GOLD : TEXT_MUTED, .UI_Small, 12)
	say(a, c, q.words == "" ? "Nobody has written down what it does yet." : q.words, q.words == "" ? TEXT_MUTED : SIDEBAR_TEXT, .UI, 14)
	if q.bench != .MAP {
		press(a, c, .Tiles_Bench, fmt.tprintf("Play: %s", BENCH_NAMES[q.bench]), true, true, int(q.bench))
		end_row(c, 30)
	}
	for way in 0 ..< 2 {
		n := 0
		for e in m.edges {
			here, there := way == 0 ? e.from : e.to, way == 0 ? e.to : e.from
			if here != t.node do continue
			if n == 0 do row(a, c, way == 0 ? "BUILDS ON" : "USED BY")
			n += 1
			if n <= 14 do pick(a, c, .Tiles_Node, e.tools ? fmt.tprintf("%s (tests)", m.nodes[there].name) : m.nodes[there].name, false, there)
		}
		if n > 0 do end_row(c)
		if n > 14 do say(a, c, fmt.tprintf("and %d more", n - 14))
	}
	say(a, c, strings.concatenate({"Orraea-Odin/", q.folder}, context.temp_allocator))
}

@(private = "file")
stage_map :: proc(a: ^App, x, y, w, h: f32) {
	g := &a.gfx
	t := a.tiles
	m := &t.map_
	if len(m.nodes) == 0 {
		gx.draw_text(g, .UI, "The map could not be read.", x, y, TOOLBAR_ERROR)
		return
	}
	IN :: 16
	place :: proc(q: ^tl.Map_Node, x, y, w, h: f32) -> (f32, f32) {return x + IN + q.x * (w - 2 * IN), y + IN + q.y * (h - 2 * IN)}
	radius :: proc(q: ^tl.Map_Node) -> f32 {return clamp(3 + math.sqrt(f32(q.used)) * 1.3, q.bench == .MAP ? 3 : 7, 11)}
	add_zone(a, .Tiles_Node, x, y, w, h, -1) // the sky: lets go of what is chosen
	first := a.zone_count
	for &q, i in m.nodes {
		px, py := place(&q, x, y, w, h)
		r := radius(&q) + 4
		add_zone(a, .Tiles_Node, px - r, py - r, 2 * r, 2 * r, i)
	}
	near := -1
	if z := zone_at(a, a.mouse_x, a.mouse_y); z.id == .Tiles_Node && a.zone_count > first && z.param >= 0 && a.mouse_x < x + w do near = z.param
	hot := near >= 0 ? near : t.node
	for pass in 0 ..< 2 do for e in m.edges {
		lit := e.from == hot || e.to == hot
		if lit != (pass == 1) do continue
		x0, y0 := place(&m.nodes[e.from], x, y, w, h)
		x1, y1 := place(&m.nodes[e.to], x, y, w, h)
		c := GROUP_COLORS[m.nodes[e.from].group]
		if lit do gx.line(g, x0, y0, x1, y1, 1.4, e.from == hot ? 0xffffff : GOLD, e.tools ? 0.35 : 0.8)
		else do gx.line(g, x0, y0, x1, y1, 1, c, (e.tools ? 0.05 : 0.13) * (hot >= 0 ? 0.6 : 1))
	}
	kin := make([]bool, len(m.nodes), context.temp_allocator)
	if hot >= 0 {
		kin[hot] = true
		for e in m.edges do if e.from == hot || e.to == hot do kin[e.from], kin[e.to] = true, true
	}
	for &q, i in m.nodes {
		px, py := place(&q, x, y, w, h)
		r, c := radius(&q), GROUP_COLORS[q.group]
		dim: f32 = hot < 0 || kin[i] ? 1 : 0.35
		gx.fill_circle(g, px, py, r * 2.1, c, 0.13 * dim)
		gx.fill_circle(g, px, py, r, c, dim)
		if q.bench != .MAP { // one to play with
			gx.fill_circle(g, px, py, r, 0xffffff, dim)
			gx.fill_circle(g, px, py, r - 2, c, dim)
			gx.fill_circle(g, px, py, r * 0.4, 0xffffff, dim)
		}
		if i == t.node do gx.stroke_round(g, px - r - 4, py - r - 4, 2 * r + 8, 2 * r + 8, r + 4, 2, 0xffffff)
	}
	Names :: struct {
		at: [32][4]f32,
		n:  int,
	}
	name :: proc(a: ^App, ns: ^Names, q: ^tl.Map_Node, px, py, r, x, w: f32, strong: bool) {
		g := &a.gfx
		if ns.n >= len(ns.at) do return
		tw, th := gx.measure_text(g, .UI_Small, q.name)
		lx := px + r + 6 + tw > x + w ? px - r - 6 - tw : px + r + 6
		for b in ns.at[:ns.n] do if lx - 4 < b[0] + b[2] && b[0] < lx + tw + 4 && py - th / 2 < b[1] + b[3] && b[1] < py + th / 2 do return // taken
		ns.at[ns.n] = {lx - 4, py - th / 2, tw + 8, th}
		ns.n += 1
		gx.fill_round(g, lx - 4, py - th / 2 - 1, tw + 8, th + 2, 4, CANVAS, 0.82)
		gx.draw_text(g, .UI_Small, q.name, lx, py - th / 2, strong ? TEXT : SIDEBAR_TEXT)
	}
	names: Names // the first to come gets the room
	if hot >= 0 {
		q := &m.nodes[hot]
		px, py := place(q, x, y, w, h)
		name(a, &names, q, px, py, radius(q), x, w, true)
	}
	for pass in 0 ..< 2 do for &q, i in m.nodes {
		if i == hot || (q.bench != .MAP) != (pass == 0) || !(kin[i] || (hot < 0 && (pass == 0 || q.used >= 14))) do continue
		px, py := place(&q, x, y, w, h)
		name(a, &names, &q, px, py, radius(&q), x, w, pass == 0)
	}
}
