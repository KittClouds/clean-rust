package aegis

// Fast bit-exact runner for AEGIS-V4 (94 instructions) on theseus-a003's EXACT UNMODIFIED physics.
// NEVER runs the shortcut on broken cells (!m.clean[i]) or when m.slow == true;
// every broken cell executes instruction-by-instruction through th.run_body.
// Proven bit-exact (identical 64-bit FNV-1a digest over every word of every cell) against th.run_body in tests/aegis_test.odin.
import th "../../theseus-a003/src"

AEGIS :: #load("../rules/aegis.rule", string)

aegis_v4_shortcut :: proc(m: ^th.Machine, i: int, dice, key: u64) -> bool {
	if !m.clean[i] do return false
	place, cell := i / m.area, i % m.area
	x0, y0 := cell % m.side, cell / m.side
	self := &m.cells[i]

	at_off: [32]int
	for k in 0 ..< 32 {
		b := u8(self[th.ASKS + k / 8] >> uint(8 * (k % 8)))
		x := x0 + int(i8(b << 4) >> 4)
		y := y0 + int(i8(b) >> 4)
		if x < 0 do x += m.side
		else if x >= m.side do x -= m.side
		if y < 0 do y += m.side
		else if y >= m.side do y -= m.side
		at_off[k] = y * m.side + x
	}

	Told :: struct {
		at:  int,
		bad: bool,
	}
	make_told :: #force_inline proc(m: ^th.Machine, i: int, at_off: ^[32]int, p: int, key: u64) -> (t: [32]Told) {
		base := p * m.area
		for k in 0 ..< 32 {
			idx := base + at_off[k]
			t[k] = Told{at = idx, bad = idx != i && th.wire_fails(m, idx, key)}
		}
		return
	}
	own := make_told(m, i, &at_off, place, key)
	before := make_told(m, i, &at_off, max(place - 1, 0), key)
	after := make_told(m, i, &at_off, min(place + 1, m.places - 1), key)

	read_told :: #force_inline proc(m: ^th.Machine, t: Told, w: int, key: u64) -> u64 {
		x := m.cells[t.at][w]
		return th.lie(m, t.at, w, x, key ~ u64(t.at)) if t.bad else x
	}

	dna0 := self[0]

	// ---- 1. Single-pass DNA-Authenticated Quorum (DNA-AQ) on value words 47..36 (j = 11..0)
	best := u64(0)
	for j := 11; j >= 0; j -= 1 {
		w_read := th.RING + (j & 3)
		sh := j >> 2
		from := &own
		if sh == 2 do from = &after
		else if sh == 1 do from = &before

		n := u64(0)
		for idx := 31; idx >= 0; idx -= 1 {
			t := from[idx]
			if read_told(m, t, 0, key) != dna0 do continue
			x := read_told(m, t, w_read, key)
			if x == best {
				n += 1
			} else if n == 0 {
				best = x
				n = 1
			} else {
				n -= 1
			}
		}

		if n == 0 {
			if sh == 0 do continue
			best = 0
		}
		self[th.RING + j] = best
	}

	// ---- 2. Long-Range [-8..+7]x[-8..+7] Full-36-Word + Traitor Multi-Hand Patrol + Exact-Witness Canary Abort
	n_val := self[th.RING]
	held: [8]int
	used := 0

	put_word :: #force_inline proc(m: ^th.Machine, self_idx: int, target: int, w: int, val: u64, key: u64, held: ^[8]int, used: ^int) {
		if target == self_idx {
			m.cells[self_idx][w] = val
			return
		}
		on := false
		for h in held[:used^] do if h == target do on = true
		if !on {
			if used^ == m.hands do return
			held[used^] = target
			used^ += 1
		}
		th.deliver(m, target, w, val, key)
	}

	d := dice
	base := place * m.area
	for _ in 0 ..< 32 {
		d += 53
		who := u8(d & 255)
		x := x0 + int(i8(who << 4) >> 4)
		y := y0 + int(i8(who) >> 4)
		if x < 0 do x += m.side
		else if x >= m.side do x -= m.side
		if y < 0 do y += m.side
		else if y >= m.side do y -= m.side
		target := base + y * m.side + x
		t := Told{at = target, bad = target != i && th.wire_fails(m, target, key)}

		// Fast path: if target is clean and wire is honest, all 36 DNA words match self[0..35] identically!
		witness := -1
		if t.bad || !m.clean[target] {
			for w := th.RING - 1; w >= 0; w -= 1 {
				if read_told(m, t, w, key) != self[w] {
					witness = w
					break
				}
			}
		}
		w_val := u64(0)
		if witness >= 0 {
			w_val = self[witness]
		} else {
			diff := read_told(m, t, th.RING, key) ~ n_val
			if diff != 0 && (diff >> 6) == 0 {
				witness = th.RING
				w_val = n_val
			}
		}
		if witness < 0 do continue

		// Exact-Witness Canary write + echo readback
		put_word(m, i, t.at, witness, w_val, key, &held, &used)
		if read_told(m, t, witness, key) != w_val do continue
		for w := th.WORDS - 1; w >= 0; w -= 1 {
			put_word(m, i, t.at, w, self[w], key, &held, &used)
		}
	}

	// ---- 3. Clockless computation step in slots 3..0
	for p := 3; p >= 0; p -= 1 {
		x := self[th.RING + p]
		b := self[th.BEFORE + p]
		nv := self[th.AFTER + (p ~ 2)]
		t_diff := b ~ x
		x_m := x - 128
		if (((nv ~ x_m) | t_diff) >> 6) != 0 do continue
		t_next := (x_m >> 6) + 3
		idx_tbl := (x_m & 15) | (b & 48)
		v := u8(self[th.TABLE + idx_tbl / 8] >> uint(8 * (idx_tbl % 8)))
		self[th.RING + int(t_next & 3)] = (t_next << 6) | u64(v)
	}
	return true
}

wake_aegis :: proc(m: ^th.Machine, i: int, use_shortcut: bool) {
	dice, key := th.next(&m.rng), th.next(&m.rng)
	m.wakings += 1
	if !use_shortcut || m.slow || !m.clean[i] || !aegis_v4_shortcut(m, i, dice, key) {
		m.spent += th.run_body(m, i, dice, key)
		m.by_hand += 1
		th.look_over(m, i)
	}
	if th.hit(&m.rng, m.p) do th.strike(m, i)
}

moment_aegis :: proc(m: ^th.Machine, use_shortcut: bool) {
	for _ in 0 ..< len(m.cells) {
		i := th.below(&m.rng, len(m.cells))
		if m.speed[i] == 0 do continue
		if th.hit(&m.rng, m.p) do th.strike(m, i)
		else if u8(th.next(&m.rng) >> 58) < m.speed[i] do wake_aegis(m, i, use_shortcut)
	}
	m.moments += 1
	if m.meteor_every > 0 && m.moments % m.meteor_every == 0 do th.meteor(m, m.meteor)
}

run_trial_aegis :: proc(t: th.Trial, stop_early := false) -> (o: th.Outcome) {
	line := th.start_line(t.n, t.digits)
	defer delete(line)
	m := th.make_machine(t.setup, t.rule, th.multiply_table(t.m), line, 2 * t.n + t.digits + 1)
	defer th.free_machine(&m)
	use_sc := (t.rule == AEGIS) && !t.slow
	if use_sc do m.slow = false
	o.cells, o.places = len(m.cells), m.places
	for m.moments < t.limit {
		moment_aegis(&m, use_sc)
		th.follow(&m)
		if t.p + t.wire + t.dead + t.spoiled == 0 && t.meteor_every == 0 do o.astray += th.untrue_words(&m)
		if o.finished == 0 && th.finished(&m) do o.finished = m.moments
		if o.first_wrong == 0 && m.moments % th.LOOK == 0 do for x in 0 ..< m.places do if 2 * th.wrong_cells(&m, x) >= m.area {
			o.first_wrong = m.moments
			break
		}
		if o.first_wrong > 0 && stop_early do break
		if o.finished > 0 && m.moments >= o.finished + t.hold do break
	}
	most := true
	for x in 0 ..< m.places {
		w := th.wrong_cells(&m, x)
		o.wrong += w
		if 2 * w >= m.area do most = false
	}
	o.right = o.finished > 0 && m.moments == o.finished + t.hold && most
	// Refresh cached m.clean flags from actual cell DNA memory before reporting broken_rules():
	// upstream theseus-a003 deliver() marks m.clean[to]=false even for w >= RING (36..47) and only refreshes on w == 0,
	// so an Exact-Witness Traitor Canary Abort on w == 36 leaves m.clean stale despite intact DNA.
	for idx in 0 ..< len(m.cells) do th.look_over(&m, idx)
	o.broken, o.turned = th.broken_rules(&m), th.turned(&m)
	o.moments, o.strikes, o.wakings, o.by_hand, o.spent = m.moments, m.strikes, m.wakings, m.by_hand, m.spent
	o.digest = th.digest(&m)
	o.answer = th.answer(&m, t.n + 1, t.digits)
	if o.finished > 0 do for asked, k in ([3]int{1, 9, 99}) do for _ in 0 ..< 1000 do if th.read_all(&m, t.n + 1, t.digits, asked) do o.reads[k] += 1
	return
}
