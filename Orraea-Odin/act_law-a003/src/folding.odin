// Gated multi-head scores, their one-vector fold, and screening of a key set for a group of four queries.
package act_law

DIM :: 8
HEADS :: 16
KEYS :: 512
QUERIES :: 4
SEEDS :: 32 // keys 0 ..< SEEDS are the seed set S
SCREEN :: 24 // candidates one screen may add (C_max)
TOP :: 16

SAFE_FOLD_VEC_CEIL :: i64(1 << 20)

Heads :: struct {
	q: [HEADS][DIM]i32,
	w: [HEADS]i32,
}
Key :: [DIM]i32
Set :: [KEYS >> 6]u64

set_add :: #force_inline proc "contextless" (s: ^Set, i: int) {s[i >> 6] |= 1 << u64(i & 63)}
set_has :: #force_inline proc "contextless" (s: Set, i: int) -> bool {return s[i >> 6] >> u64(i & 63) & 1 == 1}
set_or :: proc "contextless" (a, b: Set) -> (s: Set) {
	for i in 0 ..< len(s) {s[i] = a[i] | b[i]}
	return
}

dot :: #force_inline proc "contextless" (a, b: [DIM]i32) -> (s: i64) {
	for d in 0 ..< DIM {s += i64(a[d]) * i64(b[d])}
	return
}

// Sum over heads of w_h max(0, q_h . k).
exact_multihead_gated_score :: proc "contextless" (h: ^Heads, k: Key) -> (s: i64) {
	for n in 0 ..< HEADS {
		d := dot(h.q[n], k)
		if d > 0 {s += i64(h.w[n]) * d}
	}
	return
}

// Q = sum of w_h count(seed keys on which head h is on) q_h. Refuses, rather than returns, what could overflow.
fold_query_checked :: proc "contextless" (h: ^Heads, seed: []Key) -> (fold: [DIM]i64, status: Status) {
	for n in 0 ..< HEADS {
		if abs(i64(h.w[n])) > SAFE_FOLD_VEC_CEIL || len(seed) > KEYS {return {}, .REFUSED_OVERFLOW}
		for d in 0 ..< DIM {
			if abs(i64(h.q[n][d])) > SAFE_FOLD_VEC_CEIL {return {}, .REFUSED_OVERFLOW}
		}
	}
	for n in 0 ..< HEADS {
		count := i64(0)
		for k in seed {count += i64(dot(h.q[n], k) > 0)}
		scale := i64(h.w[n]) * count // at most 2^29
		for d in 0 ..< DIM {
			fold[d] += scale * i64(h.q[n][d]) // each term at most 2^49
		}
	}
	for d in 0 ..< DIM {
		if abs(fold[d]) > SAFE_FOLD_VEC_CEIL {return {}, .REFUSED_OVERFLOW}
	}
	return fold, .OK_EXACT
}

fold_score :: #force_inline proc "contextless" (fold: ^[DIM]i64, k: Key) -> (s: i64) {
	for d in 0 ..< DIM {s += fold[d] * i64(k[d])}
	return
}

// Proposition 1, both sides, for M = HEADS vectors g_j with Q their sum:
// sum |M g_j - M V|^2 = sum |M g_j - Q|^2 + M |Q - M V|^2
verify_prop1_integer :: proc "contextless" (g: ^[HEADS][DIM]i64, v: [DIM]i64) -> (lhs, rhs: i64) {
	M :: i64(HEADS)
	q: [DIM]i64
	for j in 0 ..< HEADS {
		for d in 0 ..< DIM {q[d] += g[j][d]}
	}
	for j in 0 ..< HEADS {
		for d in 0 ..< DIM {
			a, b := M * g[j][d] - M * v[d], M * g[j][d] - q[d]
			lhs += a * a
			rhs += b * b
		}
	}
	for d in 0 ..< DIM {
		c := q[d] - M * v[d]
		rhs += M * c * c
	}
	return
}

// The k best members by score; ties go to the lower index.
top_k :: proc "contextless" (score: ^[KEYS]i64, among: Set, want: int) -> (out: Set, worst: i64, count: int) {
	best: [SCREEN]int
	k := min(want, SCREEN)
	for i in 0 ..< KEYS {
		if !set_has(among, i) {continue}
		if count == k && score[i] <= score[best[k - 1]] {continue}
		j := count if count < k else k - 1
		for j > 0 && score[best[j - 1]] < score[i] {
			best[j] = best[j - 1]
			j -= 1
		}
		best[j] = i
		count = min(count + 1, k)
	}
	for j in 0 ..< count {set_add(&out, best[j])}
	worst = score[best[count - 1]] if count > 0 else min(i64)
	return
}

seed_set :: proc "contextless" () -> (s: Set) {
	for i in 0 ..< SEEDS {set_add(&s, i)}
	return
}
rest_set :: proc "contextless" () -> (s: Set) {
	for i in SEEDS ..< KEYS {set_add(&s, i)}
	return
}

// Local screen of one query: its own fold over the seeds, the best SCREEN keys outside the seeds.
screen_local :: proc "contextless" (fold: ^[DIM]i64, keys: ^[KEYS]Key) -> Set {
	score: [KEYS]i64
	for i in 0 ..< KEYS {score[i] = fold_score(fold, keys[i])}
	out, _, _ := top_k(&score, rest_set(), SCREEN)
	return out
}

// Global screen, the same for every query: the keys outside the seeds with the largest squared length.
screen_global :: proc "contextless" (keys: ^[KEYS]Key) -> Set {
	score: [KEYS]i64
	for i in 0 ..< KEYS {score[i] = dot(keys[i], keys[i])}
	out, _, _ := top_k(&score, rest_set(), SCREEN)
	return out
}

// A schedule names, per query, whether it runs its own screen (bit set: L) or only reads (bit clear: G).
// The shared pool starts as seeds + global screen. Causal: query r sees the screens of queries 0 ..= r.
pools :: proc "contextless" (local: ^[QUERIES]Set, global: Set, schedule: u8, causal: bool) -> (p: [QUERIES]Set) {
	acc := set_or(seed_set(), global)
	for r in 0 ..< QUERIES {
		if schedule >> u8(r) & 1 == 1 {acc = set_or(acc, local[r])}
		p[r] = acc
	}
	if !causal {
		for r in 0 ..< QUERIES {p[r] = acc}
	}
	return
}

// tau_r = the worst score among the best TOP seeds. A candidate below it cannot enter the top.
pruned_pool :: proc "contextless" (score: ^[KEYS]i64, pool: Set) -> (kept: Set, written, dropped: int) {
	best_seed, tau, _ := top_k(score, seed_set(), TOP)
	kept = best_seed
	seeds := seed_set()
	for i in 0 ..< KEYS {
		if !set_has(pool, i) || set_has(seeds, i) {continue}
		if score[i] >= tau {
			set_add(&kept, i)
			written += 1
		} else {
			dropped += 1
		}
	}
	return
}

// ---- public operations ----

// A fold with its receipt. A refused fold comes back zero and says so.
fold_query_sealed :: proc "contextless" (h: ^Heads, seed: []Key, l: ^Ledger) -> (fold: [DIM]i64, r: Act_Law_Receipt_64) {
	status: Status
	fold, status = fold_query_checked(h, seed)
	r.organ, r.status = .FOLD_SCREEN, status
	for v in fold {r.result_u64 = mix64(r.result_u64 ~ u64(v))}
	r.aux_u64 = u64(len(seed))
	r.ops_u32 = u32(len(seed) * HEADS)
	seal(l, &r)
	return
}
