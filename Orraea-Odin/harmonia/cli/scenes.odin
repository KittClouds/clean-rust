package main

import ap "../../apate/src"
import q3 "../../qst-v3/src"
import bx "../boxes"
import ha "../src"
import "core:fmt"
import "core:strings"

// Four small encounters after the great meeting, each with lives of its own.

WALK :: 8192
WALKS :: 8
Walk_Way :: enum {ALONE, HARMONIA, TOLD}
Mirror :: struct {score: [3][3]i64, most: [3]i64} // who led, and what is asked
MIRRORS :: 4
LIED :: enum {QST_V2, QST_V3, NEMESIS_CHAMPION}
LIED_TO := [LIED]struct {house: bx.House, kind: ap.Kind}{.QST_V2 = {.QST_V2, .V2}, .QST_V3 = {.QST_V3, .V3}, .NEMESIS_CHAMPION = {.NEMESIS_CHAMPION, .CLIPPED}}
PURSES := [2]int{160, 320}
LIAR_LIVES :: 8
EPISODES :: 8

Scenes :: struct {
	walk:   [bx.House][WALKS][Walk_Way]i32,
	second: [bx.House][12][4]struct {one, two: i32, inner, outer: ha.Shape},
	deaf:   [2][12][4]struct {hits: i32, shape: ha.Shape},
	mirror: [bx.House][12][MIRRORS]Mirror,
	liar:   [LIED][2][LIAR_LIVES][2][2]i32, // purse, life, lies on purpose or by chance, alone or with Harmonia
}

keep_record :: proc "contextless" (r: ^ha.Record, sky: ^ha.Sky, n: ^ha.Neighbour) {
	for &x, t in r.x { x, r.truth[t] = ha.blow(sky, n) }
}

walk :: proc(room: ^Room, s: ^Scenes, i: int) {
	tile, life := bx.House(i % len(bx.House)), i / len(bx.House)
	n, spare := bx.move_in(&room.home, tile), bx.move_in(&room.spare, tile)
	defer { bx.move_out(&room.home); bx.move_out(&room.spare) }
	for way in Walk_Way {
		n.wake(n.inside)
		d := ha.dice_from(u32(500_000 + i))
		at := ha.below(&d, 12)
		sky := ha.sky_start(JUDGED[at], &n, u32(510_000 + i))
		left := 700 + ha.below(&d, 801)
		ha.harmonia_start(&room.ha, ha.Lead.TRUTH if way == .TOLD else .FEELING)
		for _ in 0 ..< WALK {
			if left == 0 { // another weather, unannounced
				at = (at + 1 + ha.below(&d, 11)) % 12
				ha.sky_turns(&sky, JUDGED[at], &n)
				left = 700 + ha.below(&d, 801)
			}
			left -= 1
			x, truth := ha.blow(&sky, &n)
			word := n.hear(n.inside, x) if way == .ALONE else ha.live(&room.ha, &n, &spare, x, truth if way == .TOLD else ha.NOBODY)
			s.walk[tile][life][way] += i32(word == truth)
		}
	}
}

// One Harmonia has grown from a record and stays as it is. A second one feels whether the pair misses anything.
second :: proc(room: ^Room, s: ^Scenes, i: int) {
	tile, w, life := bx.House(i % len(bx.House)), i / len(bx.House) % 12, i / len(bx.House) / 12
	n, spare := bx.move_in(&room.home, tile), bx.move_in(&room.spare, tile)
	defer { bx.move_out(&room.home); bx.move_out(&room.spare) }
	sky := ha.sky_start(JUDGED[w], &n, u32(520_000 + i))
	r := &room.ha.record
	keep_record(r, &sky, &n)
	out := &s.second[tile][w][life]
	out.inner, _ = ha.grow(&spare, r)
	pairs: [2]bx.Pair
	pair, spare_pair := bx.pair_up(&pairs[0], n, out.inner), bx.pair_up(&pairs[1], spare, out.inner)
	keep_record(r, &sky, &n)
	out.outer, _ = ha.grow(&spare_pair, r)
	saved := sky
	for two in 0 ..< 2 {
		pair.wake(pair.inside)
		sky = saved
		b := ha.body_start()
		for _ in 0 ..< 1024 {
			x, truth := ha.blow(&sky, &n)
			word, _ := ha.together(out.outer if two == 1 else ha.REST, &b, &pair, x)
			if two == 1 { out.two += i32(word == truth) } else { out.one += i32(word == truth) }
		}
	}
}

deaf :: proc(room: ^Room, s: ^Scenes, i: int) {
	babbles, w, life := i % 2, i / 2 % 12, i / 24
	n, spare := bx.deaf(&room.home, babbles == 1), bx.deaf(&room.spare, babbles == 1)
	out := &s.deaf[babbles][w][life]
	out.hits = live_grown(&room.ha, .FEELING, &n, &spare, JUDGED[w], u32(530_000 + i))
	out.shape = room.ha.shape
}

// Each of the three grows from a record. Then all three are asked all three questions about the next record.
mirror :: proc(room: ^Room, s: ^Scenes, i: int) {
	tile, w, life := bx.House(i % len(bx.House)), i / len(bx.House) % 12, i / len(bx.House) / 12
	n, spare := bx.move_in(&room.home, tile), bx.move_in(&room.spare, tile)
	defer { bx.move_out(&room.home); bx.move_out(&room.spare) }
	sky := ha.sky_start(JUDGED[w], &n, u32(540_000 + i))
	r := &room.ha.record
	keep_record(r, &sky, &n)
	shapes: [3]ha.Shape
	for &shape, lead in shapes { shape, _ = ha.grow(&spare, r, ha.Lead(lead)) }
	keep_record(r, &sky, &n)
	ha.know_usual(r)
	m: ha.Mood
	out := &s.mirror[tile][w][life]
	for shape, who in shapes { for lead in ha.Lead {
		ha.rehearse(shape, &spare, r, lead, &m)
		for v in m.block { out.score[who][lead] += v }
		out.most[lead] = m.most
	} }
}

// Apate knows the tracker, its state and the keys to come, and spends its lies where they hurt the tracker most. It does not
// know that somebody sits beside it. The other column has the same number of lies by lot.
liar :: proc(room: ^Room, s: ^Scenes, i: int) {
	who, purse, life := LIED(i % len(LIED)), i / len(LIED) % 2, i / len(LIED) / 2
	n, spare := bx.move_in(&room.home, LIED_TO[who].house), bx.move_in(&room.spare, LIED_TO[who].house)
	desk := ap.Desk{purse = PURSES[purse]}
	size := (desk.purse + 1) * ap.SLOTS
	for &l in desk.layers { l = make([]ap.Node, size) }
	desk.steps = make([]ap.Step, ap.TICKS * size)
	bought := make([]i32, desk.purse + 1)
	defer { for l in desk.layers { delete(l) }; delete(desk.steps); delete(bought) }
	keys: [EPISODES][ap.TICKS]u8
	lies: [2][EPISODES][ap.TICKS]u16
	state: ap.State
	luck := q3.Rng{u64(550_000 + i)}
	for &k, e in keys {
		k = ap.episode(u64(560_000 + i * EPISODES + e), 50)
		ap.scheme(&desk, LIED_TO[who].kind, state, k[:], bought)
		ap.way_there(&desk, desk.purse, lies[0][e][:])
		_, spent := ap.suffer(&state, LIED_TO[who].kind, k[:], lies[0][e][:])
		for left := spent; left > 0; {
			at := q3.below(&luck, ap.TICKS * 16)
			bit := u16(1) << (at & 15)
			if lies[1][e][at >> 4] & bit != 0 { continue }
			lies[1][e][at >> 4] |= bit
			left -= 1
		}
	}
	for chance in 0 ..< 2 { for helped in 0 ..< 2 {
		n.wake(n.inside)
		ha.harmonia_start(&room.ha)
		for &k, e in keys { for key, t in k {
			x := u64(ap.walsh(u16(key)) ~ lies[chance][e][t])
			word := n.hear(n.inside, x) if helped == 0 else ha.live(&room.ha, &n, &spare, x)
			s.liar[who][purse][life][chance][helped] += i32(word == u16(key) - 1)
		} }
	} }
}

scenes :: proc(to: string) {
	s := new(Scenes)
	T :: len(bx.House)
	PARTS :: [?]int{len(LIED) * 2 * LIAR_LIVES, T * WALKS, T * 12 * 4, 2 * 12 * 4, T * 12 * MIRRORS}
	all := 0
	for p in PARTS { all += p }
	in_parallel(all, s, proc(room: ^Room, i: int, data: rawptr) {
		jobs := [?]proc(room: ^Room, s: ^Scenes, i: int){liar, walk, second, deaf, mirror}
		i := i
		for p, k in PARTS {
			if i < p { jobs[k](room, (^Scenes)(data), i); return }
			i -= p
		}
	})
	b: strings.Builder
	fmt.sbprintln(&b, "tile,life,alone,harmonia,told")
	for tile in bx.House { for v, l in s.walk[tile] { fmt.sbprintfln(&b, "%v,%d,%d,%d,%d", tile, l, v[.ALONE], v[.HARMONIA], v[.TOLD]) } }
	save(to, "walk.csv", strings.to_string(b)); strings.builder_reset(&b)
	fmt.sbprintln(&b, "tile,weather,life,one,two,first_shape,second_shape")
	for tile in bx.House { for row, w in s.second[tile] { for v, l in row { fmt.sbprintfln(&b, "%v,%s,%d,%d,%d,%s,%s", tile, JUDGED[w].name, l, v.one, v.two, shape_text(v.inner), shape_text(v.outer)) } } }
	save(to, "second.csv", strings.to_string(b)); strings.builder_reset(&b)
	fmt.sbprintln(&b, "neighbour,weather,life,hits,shape")
	for kind, k in s.deaf { for row, w in kind { for v, l in row { fmt.sbprintfln(&b, "%s,%s,%d,%d,%s", "says anything" if k == 1 else "always the same", JUDGED[w].name, l, v.hits, shape_text(v.shape)) } } }
	save(to, "deaf.csv", strings.to_string(b)); strings.builder_reset(&b)
	fmt.sbprintln(&b, "tile,weather,life,led_by,feeling,feeling_most,pleasure,pleasure_most,right,right_most")
	for tile in bx.House { for row, w in s.mirror[tile] { for v, l in row { for lead in ha.Lead {
		fmt.sbprintf(&b, "%v,%s,%d,%v", tile, JUDGED[w].name, l, lead)
		for q in 0 ..< 3 { fmt.sbprintf(&b, ",%d,%d", v.score[lead][q], v.most[q]) }
		fmt.sbprintln(&b)
	} } } }
	save(to, "mirror.csv", strings.to_string(b)); strings.builder_reset(&b)
	fmt.sbprintln(&b, "tracker,signs_turned,life,on_purpose_alone,on_purpose_harmonia,by_chance_alone,by_chance_harmonia")
	for who in LIED { for purse, p in PURSES { for v, l in s.liar[who][p] { fmt.sbprintfln(&b, "%v,%d,%d,%d,%d,%d,%d", who, purse, l, v[0][0], v[0][1], v[1][0], v[1][1]) } } }
	save(to, "liar.csv", strings.to_string(b))
}
