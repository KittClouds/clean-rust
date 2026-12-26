package walshveil

// k items of the same length, sent as 2^m sums with label-coded signs. items and frames are row-major.

// Damage can turn one valid set of frames into another, so a result is only called exact if the caller says the frames
// were checked on arrival (custody: every frame went through frame_accept). Otherwise it is conditional on that.
@(private)
holo_status :: proc "contextless" (left: uint, custody: bool) -> Wv_Status {
	if left != 0 { return .REFUSED_CORRUPTION } // whole items always divide evenly
	return .CERTIFIED_EXACT if custody else .CERTIFIED_CONDITIONAL
}

// One frame. Items whose row index is not in present are skipped.
holo_frame :: proc "contextless" (s: ^Wv_Label_Schedule, items: []i64, dim: int, present: Block_Set, z: u32, frame: []i64) {
	for &f in frame { f = 0 }
	neg := negated_blocks(s, z)
	for i in 0 ..< s.k {
		if !set_has(present, i) { continue }
		m := -i64(neg[i >> 6] >> uint(i & 63) & 1)
		item := items[i * dim:][:dim]
		for &f, j in frame { f += (item[j] ~ m) - m }
	}
}

// Checks everything a set of frames relies on. Repeated labels cannot be told apart again.
holo_admit :: proc "contextless" (s: ^Wv_Label_Schedule, items: []i64, dim: int, item_bits: uint) -> Wv_Status {
	if dim < 1 || dim > MAX_DIM || len(items) != s.k * dim { return .REFUSED_CAPACITY }
	if !s.injective { return .UNRESOLVED_ALIAS }
	if bits_of_all(items) > item_bits || item_bits + next_log(s.k) + s.m > MAX_BITS { return .REFUSED_OVERFLOW }
	return .CERTIFIED_EXACT
}

// Recovers one item: k need not be a power of two and the other items cost nothing.
holo_pick :: proc "contextless" (s: ^Wv_Label_Schedule, frames: []i64, dim, item: int, custody: bool, out: []i64) -> (left: uint, status: Wv_Status) {
	if item < 0 || item >= s.k || len(out) != dim || len(frames) != dim << s.m { return 0, .REFUSED_CAPACITY }
	if !fwht_fits(frames, s.m) { return 0, .REFUSED_OVERFLOW }
	for &o in out { o = 0 }
	label := u32(s.label[item])
	for z in 0 ..< 1 << s.m {
		m := -i64(parity(label & u32(z)))
		frame := frames[z * dim:][:dim]
		for &o, j in out { o += (frame[j] ~ m) - m }
	}
	left = normalize(out, s.m)
	return left, holo_status(left, custody)
}

// Recovers every item in place: afterwards the row numbered by an item's label holds that item. Rows whose number is
// no item's label must come back zero, which exposes most damage when there are spare rows.
holo_unpack :: proc "contextless" (s: ^Wv_Label_Schedule, frames: []i64, dim: int, custody: bool) -> (view: Wv_Spectral_View, status: Wv_Status) {
	v, _, st := spectral_forward(frames, dim, s.m)
	if st != .CERTIFIED_EXACT { return v, st }
	used: [128]u64
	for l in s.label[:s.k] { used[l >> 6] |= 1 << (l & 63) }
	for delta in 0 ..< v.channels {
		if used[delta >> 6] >> uint(delta & 63) & 1 == 1 { continue }
		for x in channel(&v, delta) { if x != 0 { return v, .REFUSED_CORRUPTION } }
	}
	v.shift = normalize(v.numerators, s.m)
	return v, holo_status(v.shift, custody)
}
