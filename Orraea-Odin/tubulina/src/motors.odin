package tb

// Motors on the tube, at most one per cell (p, z). Within a tick they move one after the other in the order they were
// added, so the result never depends on chance. Kinesin walks up and avoids Tau; Dynein walks down through Tau.
// Protofilaments are neighbours at equal height here; the seam shift of the lattice is not applied to motors.

MAX_MOTORS :: 32

Motor_Kind :: enum u8 {
	KINESIN,
	DYNEIN,
}

Motor_State :: enum u8 {
	ACTIVE,
	CARGO_DELIVERED,
	CARGO_DETACHED,
}

Motor :: struct {
	p, z:  u8,
	kind:  Motor_Kind,
	state: Motor_State,
}

Track :: struct {
	occupied:  Lattice, // one bit for each active motor
	tau:       Lattice,
	motor:     [MAX_MOTORS]Motor,
	count:     int,
	tip_len:   int, // cells 0 to tip_len - 1 exist
	tick:      int,
	sidesteps: int,
	moves:     int,
}

track_init :: proc "contextless" (tip_len: int) -> (t: Track, ok: bool) {
	if tip_len < 1 || tip_len > 64 { return {}, false }
	t.tip_len = tip_len
	return t, true
}

// False when the cell is taken, does not exist, or has Tau in the way of a Kinesin.
motor_add :: proc "contextless" (t: ^Track, kind: Motor_Kind, p, z: int) -> bool {
	if t.count >= MAX_MOTORS || p < 0 || p >= N_PROTO || z < 0 || z >= t.tip_len { return false }
	bit := u64(1) << uint(z)
	if t.occupied[p] & bit != 0 || (kind == .KINESIN && t.tau[p] & bit != 0) { return false }
	t.occupied[p] |= bit
	t.motor[t.count] = {u8(p), u8(z), kind, .ACTIVE}
	t.count += 1
	return true
}

@(private)
leave :: proc "contextless" (t: ^Track, m: ^Motor, how: Motor_State) {
	t.occupied[m.p] &~= 1 << m.z
	m.state = how
}

@(private)
move :: proc "contextless" (t: ^Track, m: ^Motor, p, z: u8) {
	t.occupied[m.p] &~= 1 << m.z
	t.occupied[p] |= 1 << z
	m.p, m.z = p, z
	t.moves += 1
}

// A new tip position. Motors that stand on lost cells fall off.
track_set_tip :: proc "contextless" (t: ^Track, tip_len: int) -> bool {
	if tip_len < 1 || tip_len > 64 { return false }
	t.tip_len = tip_len
	for &m in t.motor[:t.count] {
		if m.state == .ACTIVE && int(m.z) >= tip_len { leave(t, &m, .CARGO_DETACHED) }
	}
	return true
}

motor_step_steric_tasep :: proc "contextless" (t: ^Track) {
	for &m in t.motor[:t.count] {
		if m.state != .ACTIVE { continue }
		if m.kind == .DYNEIN {
			if m.z == 0 {
				leave(t, &m, .CARGO_DELIVERED)
			} else if t.occupied[m.p] & (1 << (m.z - 1)) == 0 {
				move(t, &m, m.p, m.z - 1)
			}
			continue
		}
		up := m.z + 1
		right, left := NEXT_P[m.p], PREV_P[m.p]
		if int(up) >= t.tip_len || t.tau[m.p] & t.tau[right] & t.tau[left] & (1 << up) != 0 {
			leave(t, &m, .CARGO_DELIVERED) // the last free cell below the tip or below a barricade
			continue
		}
		for p, k in ([3]u8{m.p, right, left}) {
			if (t.occupied[p] | t.tau[p]) & (1 << up) == 0 {
				t.sidesteps += 1 if k > 0 else 0
				move(t, &m, p, up)
				break
			}
		}
	}
	t.tick += 1
}

Tally :: struct {
	active, delivered, detached: int,
}

track_tally :: proc "contextless" (t: ^Track) -> (c: Tally) {
	for m in t.motor[:t.count] {
		switch m.state {
		case .ACTIVE:          c.active += 1
		case .CARGO_DELIVERED: c.delivered += 1
		case .CARGO_DETACHED:  c.detached += 1
		}
	}
	return c
}

// Runs until no motor is left or `ticks` have passed.
track_run :: proc "contextless" (t: ^Track, ticks: int) {
	for _ in 0..<ticks {
		if track_tally(t).active == 0 { return }
		motor_step_steric_tasep(t)
	}
}

// Rebuilds the occupancy from the motor list. collisions: two active motors on one cell. torn: the bitboard differs.
track_audit :: proc "contextless" (t: ^Track) -> (collisions: int, torn: bool) {
	seen: Lattice
	for m in t.motor[:t.count] {
		if m.state != .ACTIVE { continue }
		bit := u64(1) << m.z
		collisions += 1 if seen[m.p] & bit != 0 else 0
		seen[m.p] |= bit
	}
	return collisions, seen != t.occupied
}
