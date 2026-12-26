package ak

// Two stabilizer codes on exact state vectors. A logical state is (|0_L> + zeta^r |1_L>) over sqrt(2), r = 0 to 7.
// The syndrome is read by applying each stabilizer to the vector and comparing, which leaves the state as it is.

// 5-qubit perfect code: which basis states carry an amplitude, and which of those are negative. 16 bytes.
CODE5_SUPP0 :: u32(0x69969669)
CODE5_NEG0  :: u32(0x69829048)
CODE5_SUPP1 :: u32(0x96696996)
CODE5_NEG1  :: u32(0x12094196)
CODE5_SDE   :: i32(4)

@(rodata)
STAB5 := [4]string{"XZZXI", "IXZZX", "XIXZZ", "ZXIXZ"}
@(rodata)
STAB5_MASK := [4]Pauli{{0b01001, 0b00110}, {0b10010, 0b01100}, {0b00101, 0b11000}, {0b01010, 0b10001}}

// Syndrome to the single fault that causes it. Bit k of the syndrome belongs to STAB5[k].
@(rodata)
SYND5_LUT := [16]Pauli{
	{}, {2, 0}, {0, 16}, {4, 0}, {0, 4}, {0, 1}, {8, 0}, {4, 4},
	{1, 0}, {0, 8}, {0, 2}, {2, 2}, {16, 0}, {1, 1}, {16, 16}, {8, 8},
}

@(rodata)
STAB3_MASK := [2]Pauli{{0b011, 0}, {0b110, 0}} // XXI, IXX
@(rodata)
SYND3_LUT := [4]Pauli{{}, {0, 1}, {0, 4}, {0, 2}}

// Fault 0 is none, fault 1 + 3*q + k is X, Y or Z (k = 0, 1, 2) on qubit q.
fault_pauli :: proc "contextless" (fault, qubits: int) -> (p: Pauli, ok: bool) {
	if fault == 0 { return {}, true }
	for q in 0..<qubits {
		k := fault - 1 - (q << 1 + q)
		if k < 0 || k > 2 { continue }
		bit := u8(1) << uint(q)
		return {bit if k != 2 else 0, bit if k != 0 else 0}, true
	}
	return {}, false
}

// +1 or -1 when the state is an eigenvector of the stabilizer, 0 when it is not.
stabilizer_sign :: proc "contextless" (st: ^State, g: Pauli) -> (sign: int, status: Status) {
	moved := st^
	if e := pauli_apply(&moved, g); e != .OK_EXACT { return 0, e }
	plus, minus := true, true
	for i in 0..<1 << uint(st.n) {
		plus &= moved.amp[i] == st.amp[i]
		minus &= moved.amp[i] == -st.amp[i]
	}
	return 1 if plus else -1 if minus else 0, .OK_EXACT
}

@(private)
syndrome_of :: proc "contextless" (st: ^State, gens: []Pauli, q0: int) -> (syn: int, status: Status) {
	if e := check_state_admissible(st); e != .OK_EXACT { return 0, e }
	if q0 < 0 || q0 > 2 { return 0, .REFUSED_OVERFLOW }
	for g, k in gens {
		s, e := stabilizer_sign(st, {g.x << uint(q0), g.z << uint(q0)})
		if e != .OK_EXACT { return 0, e }
		if s == 0 { return 0, .REFUSED_CORRUPTED }
		syn |= (1 if s < 0 else 0) << uint(k)
	}
	return syn, .OK_EXACT
}

phase3_encode :: proc "contextless" (st: ^State, r: int) -> Status {
	_ = state_init(st, 3)
	if e := apply_H(st, 0); e != .OK_EXACT { return e }
	if e := apply_phase(st, 0, r); e != .OK_EXACT { return e }
	if e := apply_CNOT(st, 0, 1); e != .OK_EXACT { return e }
	if e := apply_CNOT(st, 0, 2); e != .OK_EXACT { return e }
	for q in 0..<3 {
		if e := apply_H(st, q); e != .OK_EXACT { return e }
	}
	return .OK_EXACT
}

phase3_repair :: proc "contextless" (st: ^State) -> (syn: int, status: Status) {
	if st.n != 3 { return 0, .REFUSED_OVERFLOW }
	syn, status = syndrome_of(st, STAB3_MASK[:], 0)
	if status != .OK_EXACT || syn == 0 { return syn, status }
	status = pauli_apply(st, SYND3_LUT[syn])
	return syn, .OK_REPAIRED if status == .OK_EXACT else status
}

code5_encode :: proc "contextless" (st: ^State, r: int) -> Status {
	st^ = {}
	st.n, st.sde = 5, CODE5_SDE + 1
	one := ONE
	for _ in 0..<r & 7 { one = oct_mul_z(one) }
	for x in 0..<uint(32) {
		if CODE5_SUPP0 >> x & 1 != 0 { st.amp[x] = -ONE if CODE5_NEG0 >> x & 1 != 0 else ONE }
		if CODE5_SUPP1 >> x & 1 != 0 { st.amp[x] = -one if CODE5_NEG1 >> x & 1 != 0 else one }
	}
	return check_state_admissible(st)
}

// The code sits on qubits q0 to q0 + 4. Other qubits are not touched.
code5_syndrome :: proc "contextless" (st: ^State, q0: int = 0) -> (syn: int, status: Status) {
	if q0 < 0 || q0 + 5 > int(st.n) { return 0, .REFUSED_OVERFLOW }
	return syndrome_of(st, STAB5_MASK[:], q0)
}

code5_repair :: proc "contextless" (st: ^State, q0: int = 0) -> (syn: int, status: Status) {
	syn, status = code5_syndrome(st, q0)
	if status != .OK_EXACT || syn == 0 { return syn, status }
	p := SYND5_LUT[syn]
	status = pauli_apply(st, {p.x << uint(q0), p.z << uint(q0)})
	return syn, .OK_REPAIRED if status == .OK_EXACT else status
}

Ecc_Report :: struct {
	syndrome: int,
	matching: int, // amplitudes equal to those of the state that was encoded
	size:     int,
	status:   Status, // REFUSED_CORRUPTED when the repaired state is not the encoded one
}

@(private)
ecc_compare :: proc "contextless" (rep: ^Ecc_Report, got, want: ^State) {
	rep.size = 1 << uint(want.n)
	for i in 0..<rep.size { rep.matching += 1 if got.amp[i] == want.amp[i] else 0 }
	if !refused(rep.status) && !state_equal(got, want) { rep.status = .REFUSED_CORRUPTED }
}

phase3_trial :: proc "contextless" (r: int, fault: Pauli) -> (rep: Ecc_Report) {
	st: State
	if rep.status = phase3_encode(&st, r); rep.status != .OK_EXACT { return rep }
	want := st
	if rep.status = pauli_apply(&st, fault); rep.status != .OK_EXACT { return rep }
	rep.syndrome, rep.status = phase3_repair(&st)
	ecc_compare(&rep, &st, &want)
	return rep
}

code5_trial :: proc "contextless" (r: int, fault: Pauli) -> (rep: Ecc_Report) {
	st: State
	if rep.status = code5_encode(&st, r); rep.status != .OK_EXACT { return rep }
	want := st
	if rep.status = pauli_apply(&st, fault); rep.status != .OK_EXACT { return rep }
	rep.syndrome, rep.status = code5_repair(&st)
	ecc_compare(&rep, &st, &want)
	return rep
}
