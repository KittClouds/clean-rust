package palindromia_a002

// Palindromia V3 Module 2: True Sparse-Block Counterfactual Light-Cone Surgery ("Edit the Past Locally on 32x32")!
// Because Margolus block automata obey a strict finite speed of light (c = 1 block/tick):
//   1. Compute exact forward light cone `final_cone` of mutation `delta_t0` over `steps` ticks (max 16).
//   2. Compute exact backward causal dependency masks `dep[0..steps]` from `final_cone` back to `t0`.
//   3. Execute the local 2x2 Margolus rule STRICTLY ONLY on blocks inside `dep[i]` (ZERO full-grid calls,
//      ZERO clean trajectory re-evolution — iterates ONLY set bits of active cone blocks!).
//   4. Splice `cur_mut` into `clean_end` on `final_cone`: bit-for-bit identical to full-grid re-simulation!
// Zero floats, zero heap, zero division, zero `do`.

import "core:math/bits"

MAX_PATCH_STEPS :: 16

// Spread a 32x32 causal light cone by 1 Margolus block step at phase `phase` (0=even, 1=odd).
cone32_step :: proc "contextless" (m: Planes32, phase: int) -> (out: Planes32) {
	if phase == 0 {
		for s in 0 ..< 4 {
			u := m[0][s] | m[1][s] | m[2][s] | m[3][s]
			out[0][s], out[1][s], out[2][s], out[3][s] = u, u, u, u
		}
		return out
	}
	ia := m[3]
	ib := row_rot_r1_s32(m[2])
	ic := col_rot_d1_s32(m[1])
	id := row_rot_r1_s32(col_rot_d1_s32(m[0]))
	u: [4]u64
	for s in 0 ..< 4 {
		u[s] = ia[s] | ib[s] | ic[s] | id[s]
	}
	out[0] = col_rot_u1_s32(row_rot_l1_s32(u))
	out[1] = col_rot_u1_s32(u)
	out[2] = row_rot_l1_s32(u)
	out[3] = u
	return out
}

// Sparse single-block update on 32x32 for ONLY the active blocks in `act_blocks` (zero untouched blocks computed!).
@(private)
step32_sparse_blocks :: proc "contextless" (p: Planes32, act_blocks: [4]u64, mode: Rule_Mode_V3, phase: int) -> (out: Planes32, count: u32) {
	out = p
	for s in 0 ..< 4 {
		w := act_blocks[s]
		for w != 0 {
			bit := int(bits.count_trailing_zeros(w))
			w &= w - 1
			count += 1
			br := (s << 2) | (bit >> 4)
			bc := bit & 15
			r0 := ((br << 1) + phase) & 31
			r1 := (r0 + 1) & 31
			c0 := ((bc << 1) + phase) & 31
			c1 := (c0 + 1) & 31
			// Read 4 cells of this single active 2x2 block
			p0, s0, b0 := cell_locate32(r0, c0)
			p1, s1, b1 := cell_locate32(r0, c1)
			p2, s2, b2 := cell_locate32(r1, c0)
			p3, s3, b3 := cell_locate32(r1, c1)
			in4 := [4]u8{
				u8((p[p0][s0] >> b0) & 1),
				u8((p[p1][s1] >> b1) & 1),
				u8((p[p2][s2] >> b2) & 1),
				u8((p[p3][s3] >> b3) & 1),
			}
			res4 := scalar_block_v3(mode, in4)
			// Write back ONLY these 4 cells
			if res4[0] != 0 { out[p0][s0] |= u64(1) << b0 } else { out[p0][s0] &= ~(u64(1) << b0) }
			if res4[1] != 0 { out[p1][s1] |= u64(1) << b1 } else { out[p1][s1] &= ~(u64(1) << b1) }
			if res4[2] != 0 { out[p2][s2] |= u64(1) << b2 } else { out[p2][s2] &= ~(u64(1) << b2) }
			if res4[3] != 0 { out[p3][s3] |= u64(1) << b3 } else { out[p3][s3] &= ~(u64(1) << b3) }
		}
	}
	return out, count
}

Patch32_Result :: struct {
	patched_end:    Planes32,
	final_cone:     Planes32, // exact mask of cells at tick T that could possibly have changed
	actual_diff:    Planes32, // exact cells at tick T that actually changed (always subset of final_cone!)
	blocks_touched: u32,      // exact sparse 2x2 blocks actually evaluated across t0..T
	blocks_full:    u32,      // 256 * steps full-grid reference work
	cells_diverged: u16,
	ok:             bool,
}

// True sparse-block counterfactual past-edit on 32x32:
// Propagates mutation `delta_t0` from tick `t0` to `t0 + steps` by evaluating ONLY blocks inside the
// exact causal dependency envelope `dep[i]` (ZERO full-grid evolution!), then splicing into `clean_end`.
lightcone_counterfactual_patch32 :: proc "contextless" (
	clean_at_t0: Planes32,
	clean_end:   Planes32,
	delta_t0:    Planes32,
	mode:        Rule_Mode_V3,
	t0:          u64,
	steps:       u32,
) -> (res: Patch32_Result) {
	if steps == 0 {
		res.patched_end = planes32_xor(clean_end, delta_t0)
		res.final_cone = delta_t0
		res.actual_diff = delta_t0
		res.cells_diverged = u16(popcount32(delta_t0))
		res.ok = true
		return res
	}
	if steps > MAX_PATCH_STEPS {
		return res
	}
	res.blocks_full = 256 * steps

	// 1. Forward light cone from tick t0 to t0 + steps (exact mask of cells at tick T that can diverge!)
	fcone := delta_t0
	for i in u32(0) ..< steps {
		fcone = cone32_step(fcone, int((t0 + u64(i)) & 1))
	}
	res.final_cone = fcone

	// 2. Exact backward dependency masks: dep[i+1] are the cells needed after step i!
	// Active blocks at step i are strictly those blocks intersecting dep[i+1]!
	dep: [MAX_PATCH_STEPS + 1]Planes32
	dep[steps] = fcone
	for k := steps; k > 0; k -= 1 {
		dep[k - 1] = cone32_step(dep[k], int((t0 + u64(k - 1)) & 1))
	}

	// 3. Execute ONLY the active causal blocks on `cur_mut` (ZERO clean re-simulation, ZERO untouched blocks!)
	cur_mut := planes32_xor(clean_at_t0, delta_t0)
	for i in u32(0) ..< steps {
		phase := int((t0 + u64(i)) & 1)
		need := dep[i + 1]
		act: [4]u64
		if phase == 0 {
			for s in 0 ..< 4 {
				act[s] = need[0][s] | need[1][s] | need[2][s] | need[3][s]
			}
		} else {
			ia := need[3]
			ib := row_rot_r1_s32(need[2])
			ic := col_rot_d1_s32(need[1])
			id := row_rot_r1_s32(col_rot_d1_s32(need[0]))
			for s in 0 ..< 4 {
				act[s] = ia[s] | ib[s] | ic[s] | id[s]
			}
		}
		cnt: u32
		cur_mut, cnt = step32_sparse_blocks(cur_mut, act, mode, phase)
		res.blocks_touched += cnt
	}

	// 4. Splice locally computed cone directly onto `clean_end`!
	res.patched_end = planes32_or(planes32_andnot(clean_end, fcone), planes32_and(cur_mut, fcone))
	res.actual_diff = planes32_xor(res.patched_end, clean_end)
	res.cells_diverged = u16(popcount32(res.actual_diff))
	res.ok = true
	return res
}

