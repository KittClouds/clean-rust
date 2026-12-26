package walshveil

// Audits a schedule whose blocks share labels. For each bit b of the block number it repeats the schedule with an
// extra label bit equal to b, which moves every leak between blocks differing in b out of the zero channel. Two
// blocks always differ somewhere, so every shared label is separated at least once.
//
// A single source of leakage per row is located exactly: the set of b that react is (row block) XOR (source block).
// One or two undeclared sources per row always show, because their numbers differ from each other somewhere. Three can
// be arranged to hide from every bit and still leak; only distinct labels exclude that. And two equal sources can
// imitate one at a third block, so a located edge is a suspicion until a schedule that separates it agrees.
//
// Costs 2^m calls per bit. base is the unnormalized zero channel of the shared schedule, and is corrected in place on
// the rows where the source was identified. shadow, sx, y and rows are scratch; rows holds one number per bit and row.
audit_shared_labels :: proc "contextless" (op: ^Wv_Operator, p: ^Wv_Partition, s: ^Wv_Label_Schedule, x, base, shadow, sx, y, rows: []i64, epoch: u64, budget: u32, a: ^Wv_Audit_State) -> Wv_Status {
	a^ = {}
	if st := admit(op, p, x); st != .CERTIFIED_EXACT { return st }
	if .LINEAR not_in op.contract.caps && .SIGN_INVARIANT_GAIN not_in op.contract.caps { return .REFUSED_OPERATOR_CONTRACT }
	bits_needed := next_log(p.k)
	d := len(x)
	if s.k != p.k || len(rows) != d * int(bits_needed) { return .REFUSED_CAPACITY }
	if uint(op.contract.out_bits) + s.m + 1 > MAX_BITS { return .REFUSED_OVERFLOW }
	if u64(bits_needed) << s.m > u64(budget) { return .REFUSED_BUDGET }

	live: Block_Set // blocks with a nonzero input
	for i in 0 ..< p.k {
		for v in x[p.start[i]:p.start[i + 1]] { if v != 0 { set_put(&live, i); break } }
	}
	for i in 0 ..< p.k {
		for j in 0 ..< p.k {
			if i == j || s.label[i] != s.label[j] { continue }
			a.pairs += 1
			a.excited += u32(set_has(live, j))
		}
	}

	for b in 0 ..< bits_needed {
		plane: Block_Set
		for i in 0 ..< p.k { if i >> b & 1 == 1 { set_put(&plane, i) } }
		for &v in shadow { v = 0 }
		neg := plane // the extra bit is set in every probe of this half
		for z in u32(0) ..< 1 << s.m {
			if z != 0 { negated_step(s, &neg, z) }
			modulate(p, neg, x, sx)
			a.calls += 1
			if st := call_checked(op, epoch, sx, y); st != .CERTIFIED_EXACT { return st }
			accumulate(p, neg, y, shadow)
		}
		// base - shadow = 2 * 2^m * (leaks between blocks that differ in bit b)
		for &v, r in rows[int(b) * d:][:d] {
			v = base[r] - shadow[r]
			if v & 1 != 0 { return .REFUSED_OPERATOR_CONTRACT }
			v >>= 1
		}
	}

	for i in 0 ..< p.k {
		for r in p.start[i] ..< p.start[i + 1] {
			value, difference := i64(0), 0
			single := true
			for b in 0 ..< bits_needed {
				v := rows[int(b) * d + int(r)]
				if v == 0 { continue }
				if difference != 0 && v != value { single = false }
				value = v
				difference |= 1 << b
			}
			if difference == 0 { continue }
			j := i ~ difference
			// One source must be a real block sharing this block's label.
			if !single || j >= p.k || s.label[j] != s.label[i] || !set_has(live, j) {
				a.ambiguous_rows += 1
				continue
			}
			base[r] -= value
			known := false
			for e in a.edge[:a.noted] { if int(e[0]) == i && int(e[1]) == j { known = true; break } }
			if known { continue }
			a.edges += 1
			if int(a.noted) < len(a.edge) {
				a.edge[a.noted] = {u16(i), u16(j)}
				a.noted += 1
			}
		}
	}
	switch {
	case a.ambiguous_rows != 0:
		return .UNRESOLVED_ALIAS
	case a.edges != 0:
		return .REFUSED_GRAPH_MISMATCH
	case a.excited != a.pairs:
		return .UNRESOLVED_AUDIT // some shared-label pairs were never put to the test
	}
	return .CERTIFIED_CONDITIONAL // nothing seen with this input, which is not proof that nothing is there
}

audit_coverage :: proc "contextless" (a: ^Wv_Audit_State) -> u8 {
	if a.pairs == 0 { return 255 }
	share := u8(0)
	for share < 255 && u64(share + 1) * u64(a.pairs) <= u64(a.excited) * 255 { share += 1 }
	return share
}

// Gives one block a label of its own, to test a suspicion about it. Uses a spare label or doubles the schedule.
relabel_apart :: proc "contextless" (s: ^Wv_Label_Schedule, block: int, out: ^Wv_Label_Schedule) -> Wv_Status {
	if block < 0 || block >= s.k { return .REFUSED_CAPACITY }
	out^ = s^
	used: [128]u64
	for l in s.label[:s.k] { used[l >> 6] |= 1 << (l & 63) }
	fresh := 0
	for fresh < 1 << s.m && used[fresh >> 6] >> uint(fresh & 63) & 1 == 1 { fresh += 1 }
	if fresh == 1 << s.m { out.m += 1 }
	out.label[block] = u16(fresh)
	return labels_finish(out)
}
