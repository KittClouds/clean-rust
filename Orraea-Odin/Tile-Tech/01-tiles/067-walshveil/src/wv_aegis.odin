package walshveil

// ---- energy ----

// sum of squares over all channels = 2^m * sum of squares over all responses. An identity of the transform, checked on
// the unnormalized numbers. It says nothing about the operator beyond this one input.
parseval_holds :: proc "contextless" (v: ^Wv_Spectral_View, response_energy: u128) -> bool {
	if v.first_log != v.shift || response_energy >> (128 - v.shift - 1) != 0 { return false }
	total := u128(0)
	for delta in 0 ..< v.channels { total += energy(channel(v, delta)) }
	return total == response_energy << v.shift
}

// ---- frames with an identity ----

// Labels one stored response with the evaluation it came from.
frame_seal :: proc "contextless" (identity: ^Wv_Epoch_Slot, probe: u32, payload: []i64) -> (f: Wv_Epoch_Slot) {
	f = identity^
	f.probe = probe
	f.payload_digest = digest_i64(0, payload)
	f.slot_digest = slot_digest(&f)
	return
}

Frame_Set :: struct {
	seen:       [128]u64,
	have, want: u32,
	duplicates: u32,
}

// Accepts frames in any order. Refuses damage, strangers and conflicting copies; an identical second copy is counted
// and ignored, so sending a frame again is always safe.
frame_accept :: proc "contextless" (set: ^Frame_Set, identity, f: ^Wv_Epoch_Slot, payload, store: []i64) -> Wv_Status {
	if f.slot_digest != slot_digest(f) || f.payload_digest != digest_i64(0, payload) || f.arithmetic != ARITH_I64 { return .REFUSED_CORRUPTION }
	if f.op_epoch != identity.op_epoch || f.input_digest != identity.input_digest || f.sched_digest != identity.sched_digest || f.contract_digest != identity.contract_digest {
		return .REFUSED_EPOCH_MISMATCH
	}
	if f.probe >= set.want || set.want > 1 << MAX_LOG || len(store) != int(set.want) * len(payload) { return .REFUSED_CAPACITY }
	row := store[int(f.probe) * len(payload):][:len(payload)]
	if set.seen[f.probe >> 6] >> (f.probe & 63) & 1 == 1 {
		set.duplicates += 1
		for v, j in payload { if row[j] != v { return .REFUSED_CORRUPTION } }
		return .CERTIFIED_EXACT
	}
	copy(row, payload)
	set.seen[f.probe >> 6] |= 1 << (f.probe & 63)
	set.have += 1
	return .CERTIFIED_EXACT
}

frame_missing :: proc "contextless" (set: ^Frame_Set) -> (first: u32, count: u32) {
	first = set.want
	for z in 0 ..< set.want {
		if set.seen[z >> 6] >> (z & 63) & 1 == 0 {
			if count == 0 { first = z }
			count += 1
		}
	}
	return
}

// ---- recovery, only where the contract promises empty channels ----
// A full square transform has nothing to spare: any set of frames is the transform of something. If some channels are
// known to be empty (unused labels, for example), they act as checks. empty lists them.

// Rebuilds one lost row from the first empty channel and verifies it with the others. One empty channel is enough to
// rebuild but not to verify, so the result is then only conditional.
recover_lost_row :: proc "contextless" (rows: []i64, dim: int, m: uint, lost: u32, empty: []u16) -> Wv_Status {
	if len(rows) != dim << m || lost >= 1 << m || m > MAX_LOG { return .REFUSED_CAPACITY }
	if len(empty) == 0 { return .REFUSED_UNSUPPORTED }
	for e in empty { if e >> m != 0 { return .REFUSED_CAPACITY } }
	target := rows[int(lost) * dim:][:dim]
	for &t in target { t = 0 }
	if !fwht_fits(rows, m) { return .REFUSED_OVERFLOW }
	for j in 0 ..< dim {
		sum := empty_sum(rows, dim, m, u32(empty[0]), j)
		target[j] = -sum * walsh_sign(u32(empty[0]), lost)
	}
	for e in empty[1:] {
		for j in 0 ..< dim { if empty_sum(rows, dim, m, u32(e), j) != 0 { return .REFUSED_CORRUPTION } }
	}
	return .CERTIFIED_EXACT if len(empty) > 1 else .CERTIFIED_CONDITIONAL
}

// Finds and repairs one damaged row whose position is unknown. The empty channels must point at a single row; if they
// fit several, nothing is changed. Assumes at most one row is damaged.
repair_one_row :: proc "contextless" (rows: []i64, dim: int, m: uint, empty: []u16) -> (row: int, status: Wv_Status) {
	if len(rows) != dim << m || m > MAX_LOG { return -1, .REFUSED_CAPACITY }
	if len(empty) == 0 { return -1, .REFUSED_UNSUPPORTED }
	if !fwht_fits(rows, m) { return -1, .REFUSED_OVERFLOW }
	fits: [128]u64
	candidates := 1 << m
	for &w in fits { w = max(u64) }
	damaged := false
	for j in 0 ..< dim {
		lead := empty_sum(rows, dim, m, u32(empty[0]), j)
		damaged ||= lead != 0
		for e in empty[1:] {
			s := empty_sum(rows, dim, m, u32(e), j)
			damaged ||= s != 0
			// a row z explains both sums only if they agree up to its two signs
			for z in 0 ..< candidates {
				if s != lead * walsh_sign(u32(empty[0]) ~ u32(e), u32(z)) { fits[z >> 6] &= ~(u64(1) << uint(z & 63)) }
			}
		}
	}
	if !damaged { return -1, .CERTIFIED_EXACT }
	row = -1
	for z in 0 ..< candidates {
		if fits[z >> 6] >> uint(z & 63) & 1 == 0 { continue }
		if row >= 0 { return -1, .UNRESOLVED_ALIAS }
		row = z
	}
	if row < 0 { return -1, .REFUSED_CORRUPTION }
	for j in 0 ..< dim { rows[row * dim + j] -= empty_sum(rows, dim, m, u32(empty[0]), j) * walsh_sign(u32(empty[0]), u32(row)) }
	return row, .CERTIFIED_CONDITIONAL
}

@(private)
empty_sum :: proc "contextless" (rows: []i64, dim: int, m: uint, delta: u32, j: int) -> (sum: i64) {
	for z in 0 ..< 1 << m { sum += rows[z * dim + j] * walsh_sign(delta, u32(z)) }
	return
}
