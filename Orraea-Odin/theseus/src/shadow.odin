// The shadow of a sheaf: only which cells are wrong, in the worst case. A cell's vote is wrong only if a majority of those it
// asked are wrong; its answer is wrong only if one of the votes it used is wrong, or it fails. Real wrong cells are always
// inside the shadow (a wrong vote may still give a right answer), so what the shadow survives, any program survives.
package theseus

Shadow :: struct {
	w, h, places, uses: int, // uses: how many votes one answer needs, its own place first
	mask:                      u64,
	vote:                      Vote,
	wrong, voted:              []u64, // place * h + row; the places form a ring
}

make_shadow :: proc(places, w, h, uses: int, vote: Vote) -> Shadow {
	assert(1 <= w && w <= 64 && 1 <= h && h <= MAX_H && 1 <= uses && uses <= 3)
	return Shadow{w, h, places, uses, ~u64(0) if w == 64 else (u64(1) << uint(w)) - 1, vote, make([]u64, places * h), make([]u64, places * h)}
}

free_shadow :: proc(s: ^Shadow) {
	delete(s.wrong)
	delete(s.voted)
}

shadow_vote :: proc(s: ^Shadow) {
	for x in 0 ..< s.places do vote_plane(s.vote, s.w, s.mask, s.wrong[x * s.h:][:s.h], s.voted[x * s.h:][:s.h])
}

// Computing uses the votes of the own place, the place before, and with three uses the place after.
shadow_compute :: proc(s: ^Shadow) {
	n := s.places
	for x in 0 ..< n do for y in 0 ..< s.h {
		v := s.voted[x * s.h + y]
		if s.uses > 1 do v |= s.voted[(x + n - 1) % n * s.h + y]
		if s.uses > 2 do v |= s.voted[(x + 1) % n * s.h + y]
		s.wrong[x * s.h + y] = v
	}
}

shadow_harm :: proc(s: ^Shadow, r: ^Rng, p: u32) { for &c in s.wrong do c |= chance(r, p) & s.mask }

shadow_step :: proc(s: ^Shadow, r: ^Rng, p: u32) {
	shadow_vote(s)
	shadow_compute(s)
	shadow_harm(s, r, p)
}

shadow_count :: proc(s: ^Shadow) -> (n: int) {
	for c in s.wrong do n += int(popcount(c))
	return
}

// The most wrong cells in any one sheet.
shadow_worst :: proc(s: ^Shadow) -> (most: int) {
	for x in 0 ..< s.places {
		n := 0
		for y in 0 ..< s.h do n += int(popcount(s.wrong[x * s.h + y]))
		most = max(most, n)
	}
	return
}
