package tb2

import "core:math/bits"
import tb "../../tubulina/src"

// Motors on the track of a001, with two changes. A sidestep across the seam follows the helix, so it also moves 3
// dimers up or down. And motors look ahead: each takes the lane with the longest free run, not just the next free cell.

Policy :: struct {
	kinesin_look: int, // how many cells ahead a motor looks, at least 1
	dynein_look:  int, // 0: a Dynein never changes its lane, as in a001
}

POLICY_A001 :: Policy{1, 0}
POLICY_BEST :: Policy{2, 1} // least total time on 400 random tracks among 272 pairs, see trials/traffic

@(private)
free_run :: proc "contextless" (blocked: u64, z, look: int, up: bool, tip_len: int) -> int {
	if z < 0 || z >= tip_len { return 0 }
	x := blocked >> uint(z) if up else bits.reverse_bits(blocked) >> uint(63 - z)
	return min(int(bits.count_trailing_zeros(x)), look, tip_len - z if up else z + 1) // cells beyond the ends are no track
}

@(private)
go :: proc "contextless" (t: ^tb.Track, m: ^tb.Motor, p, z: int) {
	t.occupied[m.p] &~= 1 << m.z
	t.occupied[p] |= 1 << uint(z)
	m.p, m.z = u8(p), u8(z)
	t.moves += 1
}

traffic_step :: proc "contextless" (t: ^tb.Track, policy: Policy) {
	for &m in t.motor[:t.count] {
		if m.state != .ACTIVE { continue }
		p, z := int(m.p), int(m.z)
		right, left := int(tb.NEXT_P[p]), int(tb.PREV_P[p])
		shift_r := tb.SEAM_SHIFT if p == tb.N_PROTO - 1 else 0
		shift_l := tb.SEAM_SHIFT if p == 0 else 0
		up := m.kind == .KINESIN
		look := policy.kinesin_look if up else policy.dynein_look
		ahead := z + 1 if up else z - 1
		done := ahead < 0 || ahead >= t.tip_len
		if up && !done {
			// Tau, or no dimer at all because the seam leads below the ground or past the tip
			closed :: proc "contextless" (w: u64, z, tip_len: int) -> bool { return z < 0 || z >= tip_len || w >> uint(z) & 1 != 0 }
			done = closed(t.tau[p], ahead, t.tip_len) && closed(t.tau[right], ahead + shift_r, t.tip_len) && closed(t.tau[left], ahead - shift_l, t.tip_len)
		}
		if done {
			t.occupied[p] &~= 1 << m.z
			m.state = .CARGO_DELIVERED
			continue
		}
		lanes := [3][2]int{{p, ahead}, {right, ahead + shift_r}, {left, ahead - shift_l}}
		best, run := 0, 0
		for lane, k in lanes[:3 if look > 0 else 1] {
			n := free_run(t.occupied[lane[0]] | (t.tau[lane[0]] if up else 0), lane[1], max(look, 1), up, t.tip_len)
			if n > run { best, run = k, n }
		}
		if run == 0 { continue }
		t.sidesteps += 1 if best > 0 else 0
		go(t, &m, lanes[best][0], lanes[best][1])
	}
	t.tick += 1
}

// Runs until nobody is left. waiting: motor ticks spent without a step; stuck: motors left after `limit` ticks.
traffic_run :: proc "contextless" (t: ^tb.Track, policy: Policy, limit: int) -> (waiting, stuck: int) {
	for _ in 0..<limit {
		c := tb.track_tally(t)
		if c.active == 0 { return waiting, 0 }
		moves := t.moves
		traffic_step(t, policy)
		waiting += tb.track_tally(t).active - (t.moves - moves)
	}
	return waiting, tb.track_tally(t).active
}
