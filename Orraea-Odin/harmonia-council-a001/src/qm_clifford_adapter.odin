package harmonia_council

// Pure integer Clifford & Stabilizer Tableau adapter mirroring
// Orraea-Odin/orraea-eyes/quantum_mind_ocellus/v2/quantum_mind_v2.odin
// (lines 16-160). Used solely because orraea-eyes/quantum_mind_ocellus/src
// imports vendored wave2_bedrock/{cbwa-v2,dragonfly-spanner,kitsune-trace,
// mnemosyne-bc01}, which collide in Odin package namespace with the top-level
// cbwa-v2/dragonfly-spanner/kitsune-trace/mnemosyne-bc01 imported live by
// prismatic/src. Donor files remain untouched.

QM_Weyl_Pauli :: struct {
	x:     u64,
	z:     u64,
	phase: u8,
}

QM_Clifford_Gate_Kind :: enum u8 {H, S, CNOT, CZ}
QM_Clifford_Gate :: struct {kind: QM_Clifford_Gate_Kind, a, b: u8}

qm_clifford_h :: #force_inline proc "contextless" (w: QM_Weyl_Pauli, q: u32) -> QM_Weyl_Pauli {
	bit := u64(1) << q
	xq := (w.x >> q) & 1
	zq := (w.z >> q) & 1
	nx := (w.x & ~bit) | (zq << q)
	nz := (w.z & ~bit) | (xq << q)
	np := (u32(w.phase) + 2 * u32(xq & zq)) & 3
	return QM_Weyl_Pauli{x = nx, z = nz, phase = u8(np)}
}

qm_clifford_s :: #force_inline proc "contextless" (w: QM_Weyl_Pauli, q: u32) -> QM_Weyl_Pauli {
	xq := (w.x >> q) & 1
	nz := w.z ~ (xq << q)
	np := (u32(w.phase) + u32(xq)) & 3
	return QM_Weyl_Pauli{x = w.x, z = nz, phase = u8(np)}
}

qm_clifford_cnot :: #force_inline proc "contextless" (w: QM_Weyl_Pauli, ctrl, targ: u32) -> QM_Weyl_Pauli {
	if ctrl == targ { return w }
	xc := (w.x >> ctrl) & 1
	zt := (w.z >> targ) & 1
	return QM_Weyl_Pauli{x = w.x ~ (xc << targ), z = w.z ~ (zt << ctrl), phase = w.phase}
}

qm_clifford_cz :: #force_inline proc "contextless" (w: QM_Weyl_Pauli, a, b: u32) -> QM_Weyl_Pauli {
	return qm_clifford_h(qm_clifford_cnot(qm_clifford_h(w, b), a, b), b)
}

qm_apply_clifford_circuit :: proc "contextless" (w: QM_Weyl_Pauli, circuit: []QM_Clifford_Gate) -> QM_Weyl_Pauli {
	cur := w
	for g in circuit {
		switch g.kind {
		case .H:    cur = qm_clifford_h(cur, u32(g.a))
		case .S:    cur = qm_clifford_s(cur, u32(g.a))
		case .CNOT: cur = qm_clifford_cnot(cur, u32(g.a), u32(g.b))
		case .CZ:   cur = qm_clifford_cz(cur, u32(g.a), u32(g.b))
		}
	}
	return cur
}

QM_MAX_TAB_QUBITS :: 8
QM_Stabilizer_Tableau :: struct {
	n: u8,
	x: [2 * QM_MAX_TAB_QUBITS]u8,
	z: [2 * QM_MAX_TAB_QUBITS]u8,
	r: [2 * QM_MAX_TAB_QUBITS]u8,
}

qm_tableau_init_zero :: proc "contextless" (n: int) -> (t: QM_Stabilizer_Tableau) {
	if n <= 0 || n > QM_MAX_TAB_QUBITS { return }
	t.n = u8(n)
	for i in 0 ..< n {
		t.x[i] = u8(1 << uint(i))
		t.z[n + i] = u8(1 << uint(i))
	}
	return
}

qm_tableau_h :: proc "contextless" (t: ^QM_Stabilizer_Tableau, q: u32) {
	n := int(t.n)
	bit := u8(1 << q)
	for i in 0 ..< 2 * n {
		xq := (t.x[i] >> q) & 1
		zq := (t.z[i] >> q) & 1
		t.r[i] ~= (xq & zq)
		t.x[i] = (t.x[i] & ~bit) | (zq << q)
		t.z[i] = (t.z[i] & ~bit) | (xq << q)
	}
}
