package catbox

// Atom 0, Cat 1, Friend 2, Phone 3.
@(private)
friend_box :: proc "contextless" (s: ^State, leak: bool) {
	state_zero(s, 4)
	apply_H(s, 0)
	apply_CNOT(s, 0, 1)
	apply_CNOT(s, 1, 2)
	if leak { apply_CNOT(s, 2, 3) }
}

// value = <XXX> on atom, cat and friend; result = chance that friend and cat agree, numerator | shift << 32.
friend_sealed :: proc "contextless" (leak: bool) -> Outcome {
	s: State
	friend_box(&s, leak)
	agree := parity_z(&s, 0b110)
	whole := i64(1) << uint(agree.shift)
	seen := pack((whole + agree.u) >> 1, 0, agree.shift)
	e := global_x_parity_expectation(&s, 3)
	return finish(&s, e, seen, .OK_DECOHERED if leak else .OK_COHERENT)
}

// Runs the box backwards. value = chance that the atom is back at zero; result = 1 if the whole state is |0000> again.
friend_reversed :: proc "contextless" (leak: bool) -> Outcome {
	s: State
	friend_box(&s, leak)
	apply_CNOT(&s, 1, 2)
	apply_CNOT(&s, 0, 1)
	apply_H(&s, 0)
	start: State
	state_zero(&start, 4)
	back := s.amp == start.amp && s.sde == 0
	return finish(&s, probability(&s, 0, 0), u64(back), .OK_REVERSED if back else .OK_DECOHERED)
}

// Particles 0 and 2 in the singlet, their friends 1 and 3, the leak 4.
@(private)
singlet :: proc "contextless" (s: ^State) {
	state_zero(s, 5)
	apply_X(s, 0)
	apply_X(s, 2)
	apply_H(s, 0)
	apply_CNOT(s, 0, 2)
}

// CHSH of the two outer Wigners, who undo both friends in all four settings and then measure in the XY plane.
// value = E(4,1) + E(4,7) + E(6,1) - E(6,7); result = chance that each friend's record matches, both numerators | shift.
chsh_undo_all :: proc "contextless" (leak: bool) -> Outcome {
	SETTINGS := [4][2]u32{{4, 1}, {4, 7}, {6, 1}, {6, 7}}
	box, s: State
	singlet(&box)
	apply_CNOT(&box, 0, 1)
	apply_CNOT(&box, 2, 3)
	if leak { apply_CNOT(&box, 1, 4) }
	a, b := parity_z(&box, 0b00011), parity_z(&box, 0b01100)
	whole := i64(1) << uint(box.sde)
	seen := pack((whole + a.u) >> 1, (whole + b.u) >> 1, box.sde)
	total: Exact
	ops := box.ops
	for w, i in SETTINGS {
		s = box
		apply_CNOT(&s, 0, 1)
		apply_CNOT(&s, 2, 3)
		apply_Rz_octant(&s, 0, -w[0])
		apply_H(&s, 0)
		apply_Rz_octant(&s, 2, -w[1])
		apply_H(&s, 2)
		e := parity_z(&s, 0b00101)
		total = exact_add(total, exact_neg(e) if i == 3 else e)
		ops += s.ops - box.ops
	}
	s.ops = ops
	return finish(&s, total, seen, chsh_verdict(total))
}

// The form that Local Friendliness is about: in one setting on each side the friend is simply asked for the record, in
// the other the friend is undone and the particle measured along another axis. Bob's friend looks along an axis turned
// by 45 degrees. value = the CHSH sum with its sign chosen positive.
chsh_ask_friend :: proc "contextless" (leak: bool) -> Outcome {
	box, s: State
	singlet(&box)
	apply_M1_rot45(&box, 2)
	apply_CNOT(&box, 0, 1)
	apply_CNOT(&box, 2, 3)
	if leak { apply_CNOT(&box, 1, 4) }
	total: Exact
	ops := box.ops
	for setting in 0 ..< 4 {
		s = box
		mask := uint(0)
		if setting & 1 == 0 {
			mask |= 1 << 1 // ask Alice's friend
		} else {
			apply_CNOT(&s, 0, 1)
			apply_rot_x(&s, 0, 2) // a quarter turn: the axis perpendicular to the friend's
			mask |= 1 << 0
		}
		if setting & 2 == 0 {
			mask |= 1 << 3 // ask Bob's friend
		} else {
			apply_CNOT(&s, 2, 3)
			apply_rot_x(&s, 2, 6)
			mask |= 1 << 2
		}
		e := parity_z(&s, mask)
		total = exact_add(total, e if setting == 3 else exact_neg(e))
		ops += s.ops - box.ops
	}
	s.ops = ops
	return finish(&s, total, 0, chsh_verdict(total))
}

@(private)
chsh_verdict :: proc "contextless" (total: Exact) -> Catbox_Status {
	return .OK_VIOLATION_EXACT if exact_cmp(total, 2) > 0 || exact_cmp(total, -2) < 0 else .OK_BOUND_HELD
}
