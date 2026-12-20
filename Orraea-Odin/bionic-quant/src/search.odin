package bionic_quant

import "core:math"
import "core:math/bits"
import "core:mem"
import "core:simd"
import x86 "core:simd/x86"

import kit "../../kitsune-vault/src"

SIMD_LANES :: 32
LUT_LIMIT  :: 120
TOTAL_LUT_BIAS :: DIMENSION * LUT_LIMIT

prepare_query :: proc(
	query: []f32,
	space_id: Space_ID,
	scratch: ^Search_Scratch,
) -> bool {
	if scratch == nil || len(query) != DIMENSION do return false
	if !scratch.has_cached_plan || scratch.cached_plan.space_id != space_id {
		scratch.cached_plan = hadamard_plan_init(space_id)
		scratch.has_cached_plan = true
	}
	_, ok := transform_unit_vector_with_plan(query, scratch.cached_plan, scratch.query[:])
	if !ok do return false
	prepare_query_lut(scratch)
	return true
}

prepare_query_lut :: proc(scratch: ^Search_Scratch) {
	centroids := GAUSSIAN_CENTROIDS
	max_contribution: f32
	#no_bounds_check {
		// Maximum centroid magnitude is symmetric at index 15 (-centroids[0] == centroids[15]).
		max_centroid := centroids[CODE_COUNT - 1]
		max_q: f32
		for dim in 0..<DIMENSION {
			max_q = max(max_q, abs(scratch.query[dim]))
		}
		max_contribution = max_q * max_centroid
		step := max_contribution / f32(LUT_LIMIT)
		if step <= 0 do step = 1
		inv_step := 1.0 / step

		for pair in 0..<DIMENSION/2 {
			for which in 0..<2 {
				dim := pair * 2 + which
				q_scaled := scratch.query[dim] * inv_step
				for code in 0..<CODE_COUNT {
					q := q_scaled * centroids[code]
					v := i32(clamp(math.round(q), f32(-LUT_LIMIT), f32(LUT_LIMIT)))
					// Bias into [0, 2*LUT_LIMIT] so 256 dims accumulate in u16 without overflow.
					b := u8(v + LUT_LIMIT)
					scratch.query_lut[pair][which][code] = b
					scratch.query_lut[pair][which][code+16] = b
				}
			}
		}
	}
}

slab_append :: proc(slab: ^Slab_32, quantized: Quantized_Vector, metadata: Row_Metadata) -> bool {
	if slab == nil || slab.header.row_count >= SLAB_ROWS do return false
	lane := int(slab.header.row_count)
	#no_bounds_check for pair in 0..<PACKED_BYTES {
		// A row's adjacent dimension codes are already packed into one byte.
		slab.codes[pair*SLAB_ROWS + lane] = quantized.codes[pair]
	}
	slab.metadata[lane] = metadata
	slab.header.acl_mask_or |= metadata.acl_mask
	slab.header.live_mask |= u32(1) << u32(lane)
	slab.header.row_count += 1
	return true
}

search_top64_exact10 :: proc(
	index: Index_View,
	query: []f32,
	options: Search_Options,
	scratch: ^Search_Scratch,
) -> (stats: Search_Stats, ok: bool) {
	stats, ok = search_coarse_top64(index, query, options, scratch)
	if !ok do return stats, false
	if len(index.exact_rows) < int(index.row_count)*DIMENSION ||
		len(index.exact_norms) < int(index.row_count) ||
		len(index.symbol_ids) < int(index.row_count) {
		return stats, false
	}
	rerank_exact(index, query, options.result_k, scratch)
	return stats, true
}

@(private)
slab_eligible_mask :: #force_inline proc(slab: ^Slab_32, query_acl: u64) -> (eligible: u32, live_count: u64) {
	live := slab.header.live_mask
	if live == 0 do return 0, 0
	row_count := int(slab.header.row_count)
	if row_count < SLAB_ROWS {
		live &= (u32(1) << u32(row_count)) - 1
	}
	live_count = u64(bits.count_ones(live))
	if live == 0 do return 0, 0
	if query_acl == 0 do return live, live_count
	if (slab.header.acl_mask_or & query_acl) == 0 do return 0, live_count

	eligible = live
	m := live
	#no_bounds_check for m != 0 {
		lane := bits.trailing_zeros(m)
		bit := u32(1) << lane
		m &= m - 1
		if (slab.metadata[lane].acl_mask & query_acl) == 0 {
			eligible &~= bit
		}
	}
	return eligible, live_count
}

@(private)
admit_slab_beats :: #force_inline proc(
	slab: ^Slab_32,
	beat_mask: u32,
	scores: ^[SLAB_ROWS]i32,
	row_limit: u32,
	scratch: ^Search_Scratch,
) {
	m := beat_mask
	#no_bounds_check for m != 0 {
		lane := bits.trailing_zeros(m)
		m &= m - 1
		sc := scores[lane]
		if scratch.heap_len == TOP_CANDIDATES && sc < scratch.heap[0].score do continue
		metadata := slab.metadata[lane]
		row_id := metadata.row_id
		if row_id >= row_limit do continue
		heap_offer(scratch, Candidate{
			row_id    = row_id,
			score     = sc,
			symbol_id = metadata.symbol_id,
			norm      = metadata.norm,
		})
	}
}

@(enable_target_feature="avx2,sse")
search_coarse_top64 :: proc(
	index: Index_View,
	query: []f32,
	options: Search_Options,
	scratch: ^Search_Scratch,
) -> (stats: Search_Stats, ok: bool) {
	if scratch == nil || len(query) != DIMENSION do return {}, false
	if !prepare_query(query, index.space_id, scratch) do return {}, false

	scratch.heap_len = 0
	scratch.result_len = 0

	slabs := index.slabs
	n := len(slabs)
	scores1: [SLAB_ROWS]i32
	i := 0
	#no_bounds_check for i + 1 < n {
		s0 := &slabs[i]
		s1 := &slabs[i+1]
		stats.slabs_seen += 2

		if i + 2 < n {
			x86._mm_prefetch(rawptr(&slabs[i+2].codes[0]), 3)
			x86._mm_prefetch(rawptr(&slabs[i+2].codes[64]), 3)
		}

		elig0, live0 := slab_eligible_mask(s0, options.query_acl)
		elig1, live1 := slab_eligible_mask(s1, options.query_acl)
		if options.query_acl != 0 {
			if (s0.header.acl_mask_or & options.query_acl) == 0 do stats.slabs_acl_skipped += 1
			if (s1.header.acl_mask_or & options.query_acl) == 0 do stats.slabs_acl_skipped += 1
		}

		n_elig0 := u64(bits.count_ones(elig0))
		n_elig1 := u64(bits.count_ones(elig1))
		stats.rows_scored += n_elig0 + n_elig1
		stats.rows_acl_skipped += (live0 - n_elig0) + (live1 - n_elig1)

		min_score := scratch.heap[0].score - 1 if scratch.heap_len == TOP_CANDIDATES else min(i32)
		if elig0 != 0 && elig1 != 0 {
			beat0, beat1 := score_two_slabs_threshold(s0, s1, elig0, elig1, min_score, &scratch.accumulators, &scores1, scratch)
			if beat0 != 0 do admit_slab_beats(s0, beat0, &scratch.accumulators, index.row_count, scratch)
			if beat1 != 0 do admit_slab_beats(s1, beat1, &scores1, index.row_count, scratch)
		} else if elig0 != 0 {
			beat0 := score_slab_threshold(s0, elig0, min_score, &scratch.accumulators, scratch)
			if beat0 != 0 do admit_slab_beats(s0, beat0, &scratch.accumulators, index.row_count, scratch)
		} else if elig1 != 0 {
			beat1 := score_slab_threshold(s1, elig1, min_score, &scratch.accumulators, scratch)
			if beat1 != 0 do admit_slab_beats(s1, beat1, &scratch.accumulators, index.row_count, scratch)
		}
		i += 2
	}

	if i < n {
		s0 := &slabs[i]
		stats.slabs_seen += 1
		if options.query_acl != 0 && (s0.header.acl_mask_or & options.query_acl) == 0 {
			stats.slabs_acl_skipped += 1
		} else {
			elig0, live0 := slab_eligible_mask(s0, options.query_acl)
			n_elig0 := u64(bits.count_ones(elig0))
			stats.rows_scored += n_elig0
			stats.rows_acl_skipped += live0 - n_elig0
			if elig0 != 0 {
				min_score := scratch.heap[0].score - 1 if scratch.heap_len == TOP_CANDIDATES else min(i32)
				beat0 := score_slab_threshold(s0, elig0, min_score, &scratch.accumulators, scratch)
				if beat0 != 0 do admit_slab_beats(s0, beat0, &scratch.accumulators, index.row_count, scratch)
			}
		}
	}

	stats.candidates_kept = u32(scratch.heap_len)
	return stats, true
}

@(private)
Bq1_Candidate :: struct {
	slab_idx: u32,
	lane:     u8,
	hamming:  u16,
}

@(private)
bq1_heap_offer :: #force_inline proc(heap: []Bq1_Candidate, heap_len: ^int, max_len: int, cand: Bq1_Candidate) {
	if heap_len^ < max_len {
		pos := heap_len^
		heap[pos] = cand
		heap_len^ += 1
		for pos > 0 {
			parent := (pos - 1) >> 1
			// Max-heap by hamming distance so heap[0] is the worst (largest hamming).
			if heap[pos].hamming <= heap[parent].hamming do break
			tmp := heap[pos]; heap[pos] = heap[parent]; heap[parent] = tmp
			pos = parent
		}
		return
	}
	if cand.hamming >= heap[0].hamming do return
	heap[0] = cand
	pos := 0
	for {
		left := pos*2 + 1
		if left >= max_len do break
		right := left + 1
		worst := left
		if right < max_len && heap[right].hamming > heap[left].hamming {
			worst = right
		}
		if heap[worst].hamming <= heap[pos].hamming do break
		tmp := heap[pos]; heap[pos] = heap[worst]; heap[worst] = tmp
		pos = worst
	}
}

score_slab_lane :: #force_inline proc(slab: ^Slab_32, lane: int, scratch: ^Search_Scratch) -> i32 {
	total := i32(0)
	#no_bounds_check for pair in 0..<PACKED_BYTES {
		packed := slab.codes[pair*SLAB_ROWS + lane]
		total += i32(scratch.query_lut[pair][0][packed & 0x0f]) + i32(scratch.query_lut[pair][1][packed >> 4])
	}
	return total - i32(TOTAL_LUT_BIAS)
}

// BQ1 coarse funnel: scans compact 96-byte sign planes first to shortlist the
// top-M lowest-Hamming rows, rescores only those candidates with Had-TQ4 to
// select top-64, then performs exact f32 top-10 reranking.
@(enable_target_feature="sse")
search_bq1_funnel_top64_exact10 :: proc(
	index: Index_View,
	query: []f32,
	options: Search_Options,
	scratch: ^Search_Scratch,
) -> (stats: Search_Stats, ok: bool) {
	if scratch == nil || len(query) != DIMENSION do return {}, false
	if len(index.sign_planes) < len(index.slabs) do return {}, false
	if len(index.exact_rows) < int(index.row_count)*DIMENSION ||
		len(index.exact_norms) < int(index.row_count) ||
		len(index.symbol_ids) < int(index.row_count) {
		return {}, false
	}
	if !prepare_query(query, index.space_id, scratch) do return {}, false
	if !sign_query_build(scratch.query[:], scratch.query_sign_bits[:]) do return {}, false

	qw: [SIGN_PLANE_BYTES / 8]u64
	mem.copy(&qw[0], &scratch.query_sign_bits[0], SIGN_PLANE_BYTES)

	shortlist_cap := options.bq1_shortlist
	if shortlist_cap <= 0 do shortlist_cap = BQ1_SHORTLIST
	if shortlist_cap < TOP_CANDIDATES do shortlist_cap = TOP_CANDIDATES

	bq1_heap := make([]Bq1_Candidate, shortlist_cap, context.temp_allocator)
	bq1_len := 0
	slabs := index.slabs
	planes := index.sign_planes

	#no_bounds_check for s_idx in 0..<len(slabs) {
		slab := &slabs[s_idx]
		stats.slabs_seen += 1
		if options.query_acl != 0 && (slab.header.acl_mask_or & options.query_acl) == 0 {
			stats.slabs_acl_skipped += 1
			continue
		}
		elig, live := slab_eligible_mask(slab, options.query_acl)
		n_elig := u64(bits.count_ones(elig))
		stats.rows_acl_skipped += live - n_elig
		if elig == 0 do continue

		plane := &planes[s_idx]
		if s_idx + 1 < len(planes) {
			x86._mm_prefetch(rawptr(&planes[s_idx+1].bits[0][0]), 3)
		}
		m := elig
		for m != 0 {
			lane := int(bits.trailing_zeros(m))
			m &= m - 1
			h := sign_row_hamming(qw, &plane.bits[lane])
			if bq1_len < shortlist_cap || h < bq1_heap[0].hamming {
				bq1_heap_offer(bq1_heap, &bq1_len, shortlist_cap, Bq1_Candidate{
					slab_idx = u32(s_idx),
					lane     = u8(lane),
					hamming  = h,
				})
			}
		}
	}

	scratch.heap_len = 0
	scratch.result_len = 0
	#no_bounds_check for i in 0..<bq1_len {
		c := bq1_heap[i]
		slab := &slabs[c.slab_idx]
		lane := int(c.lane)
		metadata := slab.metadata[lane]
		if metadata.row_id >= index.row_count do continue
		qscore := score_slab_lane(slab, lane, scratch)
		stats.rows_scored += 1
		heap_offer(scratch, Candidate{
			row_id    = metadata.row_id,
			score     = qscore,
			symbol_id = metadata.symbol_id,
			norm      = metadata.norm,
		})
	}
	stats.candidates_kept = u32(scratch.heap_len)
	rerank_exact(index, query, options.result_k, scratch)
	return stats, true
}

// BC0-backed PHXQ1 path. Each exact vector is an independent 3,088-byte raw
// frame, so at most 64 positional reads are issued after coarse selection.
// The caller should reuse a Read_Session to avoid per-read event setup.
search_top64_vault_exact10 :: proc(
	index: Index_View,
	query: []f32,
	options: Search_Options,
	v: ^kit.Vault,
	session: ^kit.Read_Session,
	scratch: ^Search_Scratch,
) -> (stats: Search_Stats, err: Search_Error) {
	coarse_stats, ok := search_coarse_top64(index, query, options, scratch)
	if !ok do return coarse_stats, .Invalid_Query
	if v == nil || len(index.exact_locators) < int(index.row_count) {
		return coarse_stats, .Incomplete_Exact_Map
	}
	q_norm := vector_norm(query)
	if q_norm <= 0 do return coarse_stats, .Invalid_Query
	scratch.result_len = 0
	exact: [DIMENSION]f32
	for i in 0..<scratch.heap_len {
		candidate := scratch.heap[i]
		row_id := candidate.row_id
		if row_id >= index.row_count do continue
		if candidate.norm <= 0 do return coarse_stats, .Invalid_Vector_Norm
		status := vault_read_exact_locator_into(v, index.exact_locators[row_id], exact[:], session)
		if status != .Ok {
			scratch.result_len = 0
			return coarse_stats, .Exact_Read_Failed
		}
		dot := dot_product_f64(query, exact[:])
		score := f32(dot / (f64(q_norm) * f64(candidate.norm)))
		insert_result(scratch, Search_Result{
			row_id    = row_id,
			symbol_id = candidate.symbol_id,
			score     = score,
		}, options.result_k)
	}
	return coarse_stats, .None
}

@(enable_target_feature="avx2")
score_slab :: proc(slab: ^Slab_32, query_acl: u64, scratch: ^Search_Scratch) -> u64 {
	elig, _ := slab_eligible_mask(slab, query_acl)
	if elig == 0 {
		for lane in 0..<SLAB_ROWS {
			scratch.accumulators[lane] = 0
		}
		return 0
	}
	_ = score_slab_threshold(slab, elig, min(i32), &scratch.accumulators, scratch)
	// Clear unauthorized/dead lanes to preserve deterministic accumulator state for callers.
	inactive := ~elig
	#no_bounds_check for inactive != 0 {
		lane := bits.trailing_zeros(inactive)
		inactive &= inactive - 1
		scratch.accumulators[lane] = 0
	}
	return u64(bits.count_ones(elig))
}

@(enable_target_feature="avx2")
score_slab_threshold :: #force_inline proc(
	slab: ^Slab_32,
	eligible_mask: u32,
	min_score: i32,
	out_scores: ^[SLAB_ROWS]i32,
	scratch: ^Search_Scratch,
) -> u32 {
	zero := x86.__m256i(0)
	mask_0f := (#simd[32]u8)(0x0f)
	acc32_0 := x86.__m256i(0)
	acc32_1 := x86.__m256i(0)
	acc32_2 := x86.__m256i(0)
	acc32_3 := x86.__m256i(0)

	PAIR_PER_BLOCK :: BLOCK_DIM / 2
	#no_bounds_check for block in 0..<BLOCK_COUNT {
		acc16_lo := x86.__m256i(0)
		acc16_hi := x86.__m256i(0)
		pair_base := block * PAIR_PER_BLOCK
		for p in 0..<PAIR_PER_BLOCK {
			pair := pair_base + p
			codes := load_u8x32(&slab.codes[pair*SLAB_ROWS])
			low := codes & mask_0f
			high := transmute(#simd[32]u8)x86._mm256_srli_epi16(transmute(x86.__m256i)codes, 4) & mask_0f
			lut_low := load_u8x32(&scratch.query_lut[pair][0][0])
			lut_high := load_u8x32(&scratch.query_lut[pair][1][0])
			c_lo := transmute(x86.__m256i)simd.runtime_swizzle(lut_low, low)
			c_hi := transmute(x86.__m256i)simd.runtime_swizzle(lut_high, high)
			acc16_lo = x86._mm256_add_epi16(acc16_lo, x86._mm256_unpacklo_epi8(c_lo, zero))
			acc16_hi = x86._mm256_add_epi16(acc16_hi, x86._mm256_unpackhi_epi8(c_lo, zero))
			acc16_lo = x86._mm256_add_epi16(acc16_lo, x86._mm256_unpacklo_epi8(c_hi, zero))
			acc16_hi = x86._mm256_add_epi16(acc16_hi, x86._mm256_unpackhi_epi8(c_hi, zero))
		}
		acc32_0 = x86._mm256_add_epi32(acc32_0, x86._mm256_unpacklo_epi16(acc16_lo, zero))
		acc32_1 = x86._mm256_add_epi32(acc32_1, x86._mm256_unpackhi_epi16(acc16_lo, zero))
		acc32_2 = x86._mm256_add_epi32(acc32_2, x86._mm256_unpacklo_epi16(acc16_hi, zero))
		acc32_3 = x86._mm256_add_epi32(acc32_3, x86._mm256_unpackhi_epi16(acc16_hi, zero))
	}

	bias := transmute(x86.__m256i)(#simd[8]i32)(TOTAL_LUT_BIAS)
	v0_7   := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(acc32_0, acc32_1, 0x20), bias)
	v8_15  := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(acc32_2, acc32_3, 0x20), bias)
	v16_23 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(acc32_0, acc32_1, 0x31), bias)
	v24_31 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(acc32_2, acc32_3, 0x31), bias)

	mem.copy(&out_scores[0],  &v0_7,   32)
	mem.copy(&out_scores[8],  &v8_15,  32)
	mem.copy(&out_scores[16], &v16_23, 32)
	mem.copy(&out_scores[24], &v24_31, 32)

	if min_score == min(i32) do return eligible_mask
	thresh := (#simd[8]i32)(min_score)
	m0 := u32(transmute(u8)simd.extract_msbs(simd.lanes_gt(transmute(#simd[8]i32)v0_7,   thresh)))
	m1 := u32(transmute(u8)simd.extract_msbs(simd.lanes_gt(transmute(#simd[8]i32)v8_15,  thresh)))
	m2 := u32(transmute(u8)simd.extract_msbs(simd.lanes_gt(transmute(#simd[8]i32)v16_23, thresh)))
	m3 := u32(transmute(u8)simd.extract_msbs(simd.lanes_gt(transmute(#simd[8]i32)v24_31, thresh)))
	return (m0 | (m1 << 8) | (m2 << 16) | (m3 << 24)) & eligible_mask
}

@(enable_target_feature="avx2")
score_two_slabs_threshold :: #force_inline proc(
	s0, s1: ^Slab_32,
	elig0, elig1: u32,
	min_score: i32,
	out0, out1: ^[SLAB_ROWS]i32,
	scratch: ^Search_Scratch,
) -> (beat0: u32, beat1: u32) {
	zero := x86.__m256i(0)
	mask_0f := (#simd[32]u8)(0x0f)

	a32_0, a32_1, a32_2, a32_3: x86.__m256i
	b32_0, b32_1, b32_2, b32_3: x86.__m256i

	PAIR_PER_BLOCK :: BLOCK_DIM / 2
	#no_bounds_check for block in 0..<BLOCK_COUNT {
		a16_lo, a16_hi: x86.__m256i
		b16_lo, b16_hi: x86.__m256i
		pair_base := block * PAIR_PER_BLOCK
		for p in 0..<PAIR_PER_BLOCK {
			pair := pair_base + p
			lut_low := load_u8x32(&scratch.query_lut[pair][0][0])
			lut_high := load_u8x32(&scratch.query_lut[pair][1][0])

			codes0 := load_u8x32(&s0.codes[pair*SLAB_ROWS])
			low0 := codes0 & mask_0f
			high0 := transmute(#simd[32]u8)x86._mm256_srli_epi16(transmute(x86.__m256i)codes0, 4) & mask_0f
			c0_lo := transmute(x86.__m256i)simd.runtime_swizzle(lut_low, low0)
			c0_hi := transmute(x86.__m256i)simd.runtime_swizzle(lut_high, high0)

			codes1 := load_u8x32(&s1.codes[pair*SLAB_ROWS])
			low1 := codes1 & mask_0f
			high1 := transmute(#simd[32]u8)x86._mm256_srli_epi16(transmute(x86.__m256i)codes1, 4) & mask_0f
			c1_lo := transmute(x86.__m256i)simd.runtime_swizzle(lut_low, low1)
			c1_hi := transmute(x86.__m256i)simd.runtime_swizzle(lut_high, high1)

			a16_lo = x86._mm256_add_epi16(a16_lo, x86._mm256_unpacklo_epi8(c0_lo, zero))
			a16_hi = x86._mm256_add_epi16(a16_hi, x86._mm256_unpackhi_epi8(c0_lo, zero))
			a16_lo = x86._mm256_add_epi16(a16_lo, x86._mm256_unpacklo_epi8(c0_hi, zero))
			a16_hi = x86._mm256_add_epi16(a16_hi, x86._mm256_unpackhi_epi8(c0_hi, zero))

			b16_lo = x86._mm256_add_epi16(b16_lo, x86._mm256_unpacklo_epi8(c1_lo, zero))
			b16_hi = x86._mm256_add_epi16(b16_hi, x86._mm256_unpackhi_epi8(c1_lo, zero))
			b16_lo = x86._mm256_add_epi16(b16_lo, x86._mm256_unpacklo_epi8(c1_hi, zero))
			b16_hi = x86._mm256_add_epi16(b16_hi, x86._mm256_unpackhi_epi8(c1_hi, zero))
		}
		a32_0 = x86._mm256_add_epi32(a32_0, x86._mm256_unpacklo_epi16(a16_lo, zero))
		a32_1 = x86._mm256_add_epi32(a32_1, x86._mm256_unpackhi_epi16(a16_lo, zero))
		a32_2 = x86._mm256_add_epi32(a32_2, x86._mm256_unpacklo_epi16(a16_hi, zero))
		a32_3 = x86._mm256_add_epi32(a32_3, x86._mm256_unpackhi_epi16(a16_hi, zero))

		b32_0 = x86._mm256_add_epi32(b32_0, x86._mm256_unpacklo_epi16(b16_lo, zero))
		b32_1 = x86._mm256_add_epi32(b32_1, x86._mm256_unpackhi_epi16(b16_lo, zero))
		b32_2 = x86._mm256_add_epi32(b32_2, x86._mm256_unpacklo_epi16(b16_hi, zero))
		b32_3 = x86._mm256_add_epi32(b32_3, x86._mm256_unpackhi_epi16(b16_hi, zero))
	}

	bias := transmute(x86.__m256i)(#simd[8]i32)(TOTAL_LUT_BIAS)
	va0 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(a32_0, a32_1, 0x20), bias)
	va1 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(a32_2, a32_3, 0x20), bias)
	va2 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(a32_0, a32_1, 0x31), bias)
	va3 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(a32_2, a32_3, 0x31), bias)
	mem.copy(&out0[0],  &va0, 32)
	mem.copy(&out0[8],  &va1, 32)
	mem.copy(&out0[16], &va2, 32)
	mem.copy(&out0[24], &va3, 32)

	vb0 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(b32_0, b32_1, 0x20), bias)
	vb1 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(b32_2, b32_3, 0x20), bias)
	vb2 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(b32_0, b32_1, 0x31), bias)
	vb3 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(b32_2, b32_3, 0x31), bias)
	mem.copy(&out1[0],  &vb0, 32)
	mem.copy(&out1[8],  &vb1, 32)
	mem.copy(&out1[16], &vb2, 32)
	mem.copy(&out1[24], &vb3, 32)

	if min_score == min(i32) {
		return elig0, elig1
	}
	thresh := (#simd[8]i32)(min_score)
	ma := u32(transmute(u8)simd.extract_msbs(simd.lanes_gt(transmute(#simd[8]i32)va0, thresh))) |
	     (u32(transmute(u8)simd.extract_msbs(simd.lanes_gt(transmute(#simd[8]i32)va1, thresh))) << 8) |
	     (u32(transmute(u8)simd.extract_msbs(simd.lanes_gt(transmute(#simd[8]i32)va2, thresh))) << 16) |
	     (u32(transmute(u8)simd.extract_msbs(simd.lanes_gt(transmute(#simd[8]i32)va3, thresh))) << 24)
	mb := u32(transmute(u8)simd.extract_msbs(simd.lanes_gt(transmute(#simd[8]i32)vb0, thresh))) |
	     (u32(transmute(u8)simd.extract_msbs(simd.lanes_gt(transmute(#simd[8]i32)vb1, thresh))) << 8) |
	     (u32(transmute(u8)simd.extract_msbs(simd.lanes_gt(transmute(#simd[8]i32)vb2, thresh))) << 16) |
	     (u32(transmute(u8)simd.extract_msbs(simd.lanes_gt(transmute(#simd[8]i32)vb3, thresh))) << 24)
	return ma & elig0, mb & elig1
}

dot_product_f64 :: #force_inline proc "contextless" (a, b: []f32) -> f64 {
	n := min(len(a), len(b))
	#no_bounds_check {
		acc0 := (#simd[4]f64)(0)
		acc1 := (#simd[4]f64)(0)
		i := 0
		for i + 8 <= n {
			a0 := cast(#simd[4]f64)load_f32x4(&a[i])
			b0 := cast(#simd[4]f64)load_f32x4(&b[i])
			a1 := cast(#simd[4]f64)load_f32x4(&a[i+4])
			b1 := cast(#simd[4]f64)load_f32x4(&b[i+4])
			acc0 += a0 * b0
			acc1 += a1 * b1
			i += 8
		}
		sum := simd.reduce_add_ordered(acc0 + acc1)
		for i < n {
			sum += f64(a[i]) * f64(b[i])
			i += 1
		}
		return sum
	}
}

rerank_exact :: proc(index: Index_View, query: []f32, requested_k: int, scratch: ^Search_Scratch) {
	k := clamp(requested_k, 0, RERANK_RESULTS)
	if k == 0 do k = RERANK_RESULTS
	q_norm := vector_norm(query)
	if q_norm == 0 do return
	inv_q_norm := 1.0 / f64(q_norm)
	#no_bounds_check for i in 0..<scratch.heap_len {
		row_id := scratch.heap[i].row_id
		if row_id >= index.row_count do continue
		row := index.exact_rows[int(row_id)*DIMENSION : int(row_id)*DIMENSION + DIMENSION]
		dot := dot_product_f64(query, row)
		score := f32(dot * inv_q_norm / f64(index.exact_norms[row_id]))
		insert_result(scratch, Search_Result{
			row_id    = row_id,
			symbol_id = index.symbol_ids[row_id],
			score     = score,
		}, k)
	}
}

insert_result :: proc(scratch: ^Search_Scratch, candidate: Search_Result, k: int) {
	pos := 0
	for pos < scratch.result_len && scratch.results[pos].score >= candidate.score {
		pos += 1
	}
	if pos >= k do return
	last := min(scratch.result_len, k-1)
	for i := last; i > pos; i -= 1 {
		scratch.results[i] = scratch.results[i-1]
	}
	scratch.results[pos] = candidate
	scratch.result_len = min(scratch.result_len+1, k)
}

heap_offer :: proc(scratch: ^Search_Scratch, candidate: Candidate) {
	if scratch.heap_len < TOP_CANDIDATES {
		pos := scratch.heap_len
		scratch.heap[pos] = candidate
		scratch.heap_len += 1
		for pos > 0 {
			parent := (pos - 1) >> 1
			if !candidate_worse(scratch.heap[pos], scratch.heap[parent]) do break
			swap(&scratch.heap[pos], &scratch.heap[parent])
			pos = parent
		}
		return
	}
	if !candidate_better(candidate, scratch.heap[0]) do return
	scratch.heap[0] = candidate
	pos := 0
	for {
		left := pos*2 + 1
		if left >= scratch.heap_len do break
		right := left + 1
		worst := left
		if right < scratch.heap_len && candidate_worse(scratch.heap[right], scratch.heap[left]) {
			worst = right
		}
		if !candidate_worse(scratch.heap[worst], scratch.heap[pos]) do break
		swap(&scratch.heap[worst], &scratch.heap[pos])
		pos = worst
	}
}

candidate_better :: #force_inline proc(a, b: Candidate) -> bool {
	return a.score > b.score || (a.score == b.score && a.row_id < b.row_id)
}

candidate_worse :: #force_inline proc(a, b: Candidate) -> bool {
	return candidate_better(b, a)
}

row_is_authorized :: #force_inline proc(slab: ^Slab_32, lane: int, query_acl: u64) -> bool {
	if lane >= int(slab.header.row_count) || (slab.header.live_mask & (u32(1) << u32(lane))) == 0 {
		return false
	}
	return query_acl == 0 || (slab.metadata[lane].acl_mask & query_acl) != 0
}

count_live_rows :: proc(slab: ^Slab_32) -> int {
	return int(count_set_bits(slab.header.live_mask))
}

count_set_bits :: #force_inline proc(value: u32) -> u32 {
	return u32(bits.count_ones(value))
}

vector_norm :: proc(values: []f32) -> f32 {
	return f32(math.sqrt(dot_sum_sq_f64(values)))
}

load_u8x32 :: #force_inline proc(p: ^u8) -> #simd[32]u8 {
	value: #simd[32]u8
	mem.copy(&value, p, 32)
	return value
}

swap :: #force_inline proc(a, b: ^Candidate) {
	tmp := a^
	a^ = b^
	b^ = tmp
}
