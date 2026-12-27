package main
exact_multihead_key_score :: proc "contextless" (
	q_heads: []i32, // [H * D]
	w_heads: []i32, // [H]
	kv: []i32,      // [D]
	H, D: int,
) -> (tot: i64, amask: u32) {
	for h in 0 ..< H {
		qoff := h * D
		dot: i64 = 0
		for d in 0 ..< D {
			dot += i64(q_heads[qoff + d]) * i64(kv[d])
		}
		if dot > 0 {
			amask |= u32(1) << uint(h)
			tot += i64(w_heads[h]) * dot
		}
	}
	return tot, amask
}


topk_insert :: proc "contextless" (scores: []i64, ids: []int, k: int, sc: i64, id: int) {
	if ids[k - 1] >= 0 && (sc < scores[k - 1] || (sc == scores[k - 1] && id >= ids[k - 1])) {
		return
	}
	pos := k - 1
	for pos > 0 {
		ps := scores[pos - 1]
		pi := ids[pos - 1]
		if pi >= 0 && (ps > sc || (ps == sc && pi < id)) { break }
		scores[pos] = ps
		ids[pos] = pi
		pos -= 1
	}
	scores[pos] = sc
	ids[pos] = id
}


