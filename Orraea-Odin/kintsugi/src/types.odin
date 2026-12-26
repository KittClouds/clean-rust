package kintsugi

Receipt_32 :: struct {
	epoch:       u64,
	root:        u64,
	magic:       u32,
	w, h:        u8,
	x, y:        u8, // the seed
	states:      [3]u8, // clay, gold, frame
	hole, wrong: u8, // the promise: square holes and wrong patches of this side heal
	spare:       [3]u8, // must be zero
}

Blueprint :: struct {
	receipt: Receipt_32,
	cells:   [SIDE * SIDE]u8, // rows of w, one after the other; the rest zero
	unused:  [16]u8, // must be zero
}

#assert(size_of(Receipt_32) == 32)
#assert(size_of(Blueprint) == 448)

Chain :: struct {
	epoch, root: u64,
}

MAGIC :: u32(0x3147_534B) // "KSG1"

mix :: proc "contextless" (h, v: u64) -> u64 {
	x := (h ~ v) * 0x9E37_79B9_7F4A_7C15
	x ~= x >> 32
	x *= 0xD6E8_FEB8_6659_FD93
	return x ~ (x >> 29)
}

write_down :: proc "contextless" (d: ^Design, hole, wrong: int) -> (b: Blueprint) {
	p := &d.picture
	b.receipt = {magic = MAGIC, w = u8(p.w), h = u8(p.h), x = u8(d.seed % WIDE - 1), y = u8(d.seed / WIDE - 1), hole = u8(hole), wrong = u8(wrong)}
	for &n, c in b.receipt.states { n = u8(d.many[c + 1]) }
	for y in 0 ..< p.h { for x in 0 ..< p.w { b.cells[y * p.w + x] = p.cells[at(x, y)] } }
	return
}

// The design in a blueprint, or false if it makes no sense.
read_back :: proc "contextless" (d: ^Design, b: ^Blueprint) -> bool {
	r := b.receipt
	w, h := int(r.w), int(r.h)
	if r.magic != MAGIC || w == 0 || h == 0 || w > SIDE || h > SIDE || r.x >= r.w || r.y >= r.h || r.spare != {} || b.unused != {} { return false }
	if int(r.hole) > min(w, h) || r.wrong > 2 { return false }
	d^ = {seed = at(int(r.x), int(r.y)), frame = 3 if r.states[2] > 0 else 0}
	next := 1
	for n, c in r.states { d.first[c + 1] = next; d.many[c + 1] = int(n); next += int(n) }
	if next < 2 || next > 256 { return false }
	d.picture = {w = w, h = h, states = next - 1}
	for v, n in b.cells {
		if v == 0 { continue }
		if n >= w * h || int(v) >= next { return false }
		i := at(n % w, n / w)
		d.picture.cells[i] = v
		d.kind[i] = 1 if int(v) < d.first[2] else 2 if int(v) < d.first[3] else 3
		d.places[d.count] = u16(i)
		d.count += 1
	}
	map_out(&d.atlas, &d.picture)
	return d.picture.cells[d.seed] != 0
}

// Does the design do what its blueprint says? Everything is played with the cells themselves.
keeps :: proc "contextless" (d: ^Design, hole, wrong: int) -> bool {
	p := &d.picture
	w: World
	w[d.seed / WIDE * SPAN + d.seed % WIDE + (MARGIN - 1) * (SPAN + 1)] = p.cells[d.seed]
	if end, _ := heal(&d.atlas, p, &w, .FIT, 200); end != .WHOLE { return false }
	if hole > 0 {
		for y in 0 ..= p.h - hole {
			for x in 0 ..= p.w - hole {
				lay_out(p, &w)
				smear(&w, x, y, hole, p.states, 0)
				if end, _ := heal(&d.atlas, p, &w, .FIT, 200); end != .WHOLE { return false }
			}
		}
	}
	for size in 1 ..= wrong { if wrong_left(d, size, 0) != 0 { return false } }
	return true
}

// Adds a blueprint to the chain if the design keeps its promise.
seal :: proc "contextless" (b: ^Blueprint, chain: ^Chain, scratch: ^Design) -> bool {
	r := &b.receipt
	if !read_back(scratch, b) || !keeps(scratch, int(r.hole), int(r.wrong)) { return false }
	chain^ = add_to(b, chain^)
	r.epoch, r.root = chain.epoch, chain.root
	return true
}

add_to :: proc "contextless" (b: ^Blueprint, chain: Chain) -> Chain {
	r := b.receipt
	h := mix(chain.root, chain.epoch + 1)
	for v in ([12]u8{r.w, r.h, r.x, r.y, r.states[0], r.states[1], r.states[2], r.hole, r.wrong, r.spare[0], r.spare[1], r.spare[2]}) { h = mix(h, u64(v)) }
	h = mix(h, u64(r.magic))
	for v in b.cells { h = mix(h, u64(v)) }
	for v in b.unused { h = mix(h, u64(v)) }
	return {chain.epoch + 1, h}
}
