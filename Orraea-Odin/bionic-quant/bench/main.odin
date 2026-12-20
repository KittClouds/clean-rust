package bionic_quant_bench

import "core:fmt"
import "core:math"
import "core:time"
import bq "../src"

BENCH_ROWS      :: #config(BQ_BENCH_ROWS, 16_384)
QUERY_COUNT     :: #config(BQ_BENCH_QUERIES, 100)
ROTATED_REPS    :: 5
TIMED_QUERIES   :: 20
SCALAR_TIMED_Q  :: 3
SCALAR_REPS     :: 7
RUST_TQ4_BYTES  :: bq.DIMENSION / 2

main :: proc() {
	row_count := BENCH_ROWS
	if row_count < bq.TOP_CANDIDATES do row_count = bq.TOP_CANDIDATES
	slab_count := (row_count + bq.SLAB_ROWS - 1) / bq.SLAB_ROWS

	exact := make([]f32, row_count*bq.DIMENSION)
	scales := make([]f32, row_count)
	rust_codes := make([]u8, row_count*RUST_TQ4_BYTES)
	symbols := make([]u64, row_count)
	norms := make([]f32, row_count)
	slabs := make([]bq.Slab_32, slab_count)
	planes := make([]bq.Sign_Plane_32, slab_count)
	defer delete(exact)
	defer delete(scales)
	defer delete(rust_codes)
	defer delete(symbols)
	defer delete(norms)
	defer delete(slabs)
	defer delete(planes)

	space_id: bq.Space_ID
	for i in 0..<len(space_id) { space_id[i] = u8(i*17 + 5) }
	transform_plan := bq.hadamard_plan_init(space_id)
	rng: u64 = 0x8c3c_010c_b475_4c91

	queries := make([][bq.DIMENSION]f32, QUERY_COUNT)
	defer delete(queries)
	for qi in 0..<QUERY_COUNT {
		for d in 0..<bq.DIMENSION {
			rng = xorshift64(rng)
			unit := f32((rng >> 40) & 0x00ff_ffff) / 16_777_216
			queries[qi][d] = unit*2 - 1
		}
		apply_outlier_channels(queries[qi][:])
		norm := vector_norm(queries[qi][:])
		for d in 0..<bq.DIMENSION { queries[qi][d] /= norm }
	}

	vector: [bq.DIMENSION]f32
	noise: [bq.DIMENSION]f32
	transform: [bq.DIMENSION]f32
	decoded: [bq.DIMENSION]f32
	quantized: bq.Quantized_Vector
	centroids := bq.GAUSSIAN_CENTROIDS

	had_rot_sq_err: f64
	uni_rot_sq_err: f64
	had_orig_sq_err: f64
	uni_orig_sq_err: f64

	planted_per_q := 80 if row_count >= QUERY_COUNT * 80 else 20
	planted_limit := min(row_count, QUERY_COUNT * planted_per_q)
	build_start := time.tick_now()
	for row in 0..<row_count {
		if row < planted_limit {
			qi := row / planted_per_q
			m := row % planted_per_q
			alpha := f32(0.48) + f32(m) * f32(0.16) / f32(max(1, planted_per_q - 1))
			for d in 0..<bq.DIMENSION {
				rng = xorshift64(rng)
				unit := f32((rng >> 40) & 0x00ff_ffff) / 16_777_216
				noise[d] = unit*2 - 1
			}
			n_norm := vector_norm(noise[:])
			if n_norm <= 0 do n_norm = 1
			for d in 0..<bq.DIMENSION {
				vector[d] = queries[qi][d] + alpha*(noise[d]/n_norm)
			}
		} else {
			for d in 0..<bq.DIMENSION {
				rng = xorshift64(rng)
				unit := f32((rng >> 40) & 0x00ff_ffff) / 16_777_216
				vector[d] = unit*2 - 1
			}
			apply_outlier_channels(vector[:])
			if row % 97 == 0 { vector[(row*37)%bq.DIMENSION] *= 8 }
		}

		norm := vector_norm(vector[:])
		if norm <= 0 do norm = 1
		row_exact := exact[row*bq.DIMENSION : (row+1)*bq.DIMENSION]
		for d in 0..<bq.DIMENSION {
			row_exact[d] = vector[d] / norm
		}
		norms[row] = 1
		symbols[row] = u64(1_000_000 + row)

		if !bq.quantize_vector_with_plan(row_exact, transform_plan, &quantized, transform[:]) {
			fmt.eprintf("Had-TQ4 quantization failed at row %d\n", row)
			return
		}
		if !bq.decode_vector_with_plan(quantized, transform_plan, decoded[:], transform[:]) {
			fmt.eprintf("Had-TQ4 decode failed at row %d\n", row)
			return
		}
		// Recompute rotated values for MSE comparison since decode overwrote transform[:].
		_, _ = bq.transform_unit_vector_with_plan(row_exact, transform_plan, transform[:])

		rotated_max: f32
		for value in transform[:] { rotated_max = max(rotated_max, abs(value)) }
		uniform_rot_scale := f32(1) if rotated_max <= 1e-12 else rotated_max / 7

		row_codes := rust_codes[row*RUST_TQ4_BYTES : (row+1)*RUST_TQ4_BYTES]
		scales[row] = rust_tq4_quantize(row_exact, row_codes)
		uni_scale := scales[row]

		for d in 0..<bq.DIMENSION {
			code := quantized.codes[d>>1] & 0x0f if (d & 1) == 0 else quantized.codes[d>>1] >> 4
			had_err := f64(transform[d] - centroids[code])
			uni_rot_code := clamp(math.round(transform[d] / uniform_rot_scale), f32(-7), f32(7))
			uni_rot_err := f64(transform[d] - uni_rot_code*uniform_rot_scale)
			had_rot_sq_err += had_err * had_err
			uni_rot_sq_err += uni_rot_err * uni_rot_err

			had_orig_err := f64(row_exact[d] - decoded[d])
			packed_uni := row_codes[d>>1]
			q_uni := i8(packed_uni & 0x0f if (d & 1) == 0 else packed_uni >> 4) - 8
			uni_orig_err := f64(row_exact[d] - f32(q_uni)*uni_scale)
			had_orig_sq_err += had_orig_err * had_orig_err
			uni_orig_sq_err += uni_orig_err * uni_orig_err
		}

		slab_i := row / bq.SLAB_ROWS
		slabs[slab_i].header.file_id = u32(row / 1024)
		slabs[slab_i].header.generation = 1
		acl := u64(1) if (row % 100) == 0 else u64(2)
		if !bq.slab_append(&slabs[slab_i], quantized, bq.Row_Metadata{
			symbol_id = symbols[row], row_id = u32(row), acl_mask = acl, norm = 1,
		}) {
			fmt.eprintf("slab append failed at row %d\n", row)
			return
		}
	}
	for s_idx in 0..<slab_count {
		_ = bq.sign_plane_build(&slabs[s_idx], &planes[s_idx])
	}
	build_ms := time.duration_milliseconds(time.tick_since(build_start))

	index := bq.Index_View{
		slabs       = slabs,
		sign_planes = planes,
		exact_rows  = exact,
		exact_norms = norms,
		symbol_ids  = symbols,
		row_count   = u32(row_count),
		space_id    = space_id,
	}

	// 1. Evaluate Recall@10 across all QUERY_COUNT queries (100% ACL via query_acl = 3).
	scratch: bq.Search_Scratch
	had_recall_sum: f64
	bq1_512_recall_sum: f64
	bq1_1024_recall_sum: f64
	rust_recall_sum: f64
	margin_gap_sum: f64
	last_stats_full: bq.Search_Stats

	for qi in 0..<QUERY_COUNT {
		defer free_all(context.temp_allocator)
		query := queries[qi][:]
		truth, rank11_score := exact_top10_with_margin(exact, norms, row_count, query)
		if truth.count >= 10 {
			margin_gap_sum += f64(truth.results[9].score - rank11_score)
		}

		st, ok := bq.search_top64_exact10(index, query, bq.Search_Options{query_acl = 3, result_k = 10}, &scratch)
		if !ok { fmt.eprintf("Had-TQ4 search failed q=%d\n", qi); return }
		last_stats_full = st
		had_recall_sum += recall10(truth, scratch.results[:scratch.result_len])

		_, ok_b512 := bq.search_bq1_funnel_top64_exact10(index, query, bq.Search_Options{query_acl = 3, result_k = 10, bq1_shortlist = 512}, &scratch)
		if !ok_b512 { fmt.eprintf("BQ1-512 search failed q=%d\n", qi); return }
		bq1_512_recall_sum += recall10(truth, scratch.results[:scratch.result_len])

		_, ok_b1024 := bq.search_bq1_funnel_top64_exact10(index, query, bq.Search_Options{query_acl = 3, result_k = 10, bq1_shortlist = 1024}, &scratch)
		if !ok_b1024 { fmt.eprintf("BQ1-1024 search failed q=%d\n", qi); return }
		bq1_1024_recall_sum += recall10(truth, scratch.results[:scratch.result_len])

		rt := rust_tq4_top64_rerank(exact, norms, symbols, rust_codes, scales, row_count, query)
		rust_recall_sum += recall10(truth, rt.results[:rt.count])
	}

	// Verify 1%-restricted ACL stats.
	acl1_stats, acl1_ok := bq.search_top64_exact10(index, queries[0][:], bq.Search_Options{query_acl = 1, result_k = 10}, &scratch)
	if !acl1_ok { fmt.eprintf("1%% ACL search failed\n"); return }

	// 2. Warmup and paired timing across ROTATED_REPS x TIMED_QUERIES (100 samples each).
	timed_q := min(TIMED_QUERIES, QUERY_COUNT)
	for qi in 0..<timed_q {
		defer free_all(context.temp_allocator)
		q := queries[qi][:]
		_, _ = bq.search_top64_exact10(index, q, bq.Search_Options{query_acl = 3, result_k = 10}, &scratch)
		_, _ = bq.search_top64_exact10(index, q, bq.Search_Options{query_acl = 1, result_k = 10}, &scratch)
		_, _ = bq.search_bq1_funnel_top64_exact10(index, q, bq.Search_Options{query_acl = 3, result_k = 10, bq1_shortlist = 512}, &scratch)
		_, _ = bq.search_bq1_funnel_top64_exact10(index, q, bq.Search_Options{query_acl = 1, result_k = 10, bq1_shortlist = 512}, &scratch)
	}

	total_fast_samples := ROTATED_REPS * timed_q
	had_acl100_ns := make([]f64, total_fast_samples)
	had_acl1_ns   := make([]f64, total_fast_samples)
	bq1_acl100_ns := make([]f64, total_fast_samples)
	bq1_acl1_ns   := make([]f64, total_fast_samples)
	defer delete(had_acl100_ns)
	defer delete(had_acl1_ns)
	defer delete(bq1_acl100_ns)
	defer delete(bq1_acl1_ns)

	for rep in 0..<ROTATED_REPS {
		for qi in 0..<timed_q {
			defer free_all(context.temp_allocator)
			q := queries[qi][:]
			idx := rep*timed_q + qi
			order := (rep + qi) & 3
			for step in 0..<4 {
				which := (order + step) & 3
				switch which {
				case 0:
					t0 := time.tick_now()
					_, _ = bq.search_top64_exact10(index, q, bq.Search_Options{query_acl = 3, result_k = 10}, &scratch)
					had_acl100_ns[idx] = f64(time.duration_nanoseconds(time.tick_since(t0)))
				case 1:
					t0 := time.tick_now()
					_, _ = bq.search_top64_exact10(index, q, bq.Search_Options{query_acl = 1, result_k = 10}, &scratch)
					had_acl1_ns[idx] = f64(time.duration_nanoseconds(time.tick_since(t0)))
				case 2:
					t0 := time.tick_now()
					_, _ = bq.search_bq1_funnel_top64_exact10(index, q, bq.Search_Options{query_acl = 3, result_k = 10, bq1_shortlist = 512}, &scratch)
					bq1_acl100_ns[idx] = f64(time.duration_nanoseconds(time.tick_since(t0)))
				case 3:
					t0 := time.tick_now()
					_, _ = bq.search_bq1_funnel_top64_exact10(index, q, bq.Search_Options{query_acl = 1, result_k = 10, bq1_shortlist = 512}, &scratch)
					bq1_acl1_ns[idx] = f64(time.duration_nanoseconds(time.tick_since(t0)))
				}
			}
		}
	}

	scalar_q := min(SCALAR_TIMED_Q, QUERY_COUNT)
	rust_ns := make([]f64, SCALAR_REPS * scalar_q)
	defer delete(rust_ns)
	for rep in 0..<SCALAR_REPS {
		for qi in 0..<scalar_q {
			t0 := time.tick_now()
			_ = rust_tq4_top64_rerank(exact, norms, symbols, rust_codes, scales, row_count, queries[qi][:])
			rust_ns[rep*scalar_q + qi] = f64(time.duration_nanoseconds(time.tick_since(t0)))
		}
	}

	sort_f64(had_acl100_ns)
	sort_f64(had_acl1_ns)
	sort_f64(bq1_acl100_ns)
	sort_f64(bq1_acl1_ns)
	sort_f64(rust_ns)

	p50 :: proc(s: []f64) -> f64 { return s[len(s)/2] / 1000.0 }
	p99 :: proc(s: []f64) -> f64 { return s[(len(s)*99)/100] / 1000.0 }

	total_dims := f64(row_count * bq.DIMENSION)
	fmt.printf("BionicQuant Heavy-Tailed Outlier + Tight-Margin Stress Benchmark (Odin dev-2026-12, -microarch:native)\n")
	fmt.printf("rows=%d dim=%d queries=%d mean_rank10_to_11_cos_gap=%.5f fixture_build_ms=%.2f\n",
		row_count, bq.DIMENSION, QUERY_COUNT, margin_gap_sum/f64(QUERY_COUNT), build_ms)
	fmt.printf("Had-TQ4 (100%% ACL): mean Recall@10=%.4f p50_us=%.2f p99_us=%.2f\n",
		had_recall_sum/f64(QUERY_COUNT), p50(had_acl100_ns), p99(had_acl100_ns))
	fmt.printf("Had-TQ4 (1%% ACL):   rows_scored=%d slabs_acl_skipped=%d p50_us=%.2f p99_us=%.2f\n",
		acl1_stats.rows_scored, acl1_stats.slabs_acl_skipped, p50(had_acl1_ns), p99(had_acl1_ns))
	fmt.printf("BQ1-Funnel-512 (100%% ACL):  mean Recall@10=%.4f p50_us=%.2f p99_us=%.2f\n",
		bq1_512_recall_sum/f64(QUERY_COUNT), p50(bq1_acl100_ns), p99(bq1_acl100_ns))
	fmt.printf("BQ1-Funnel-1024 (100%% ACL): mean Recall@10=%.4f\n",
		bq1_1024_recall_sum/f64(QUERY_COUNT))
	fmt.printf("BQ1-Funnel-512 (1%% ACL):    p50_us=%.2f p99_us=%.2f\n",
		p50(bq1_acl1_ns), p99(bq1_acl1_ns))
	fmt.printf("Scalar Odin TQ4 (unrotated max/7): mean Recall@10=%.4f p50_us=%.2f\n",
		rust_recall_sum/f64(QUERY_COUNT), p50(rust_ns))
	fmt.printf("mse_rotated_domain had_tq4=%.9f uniform_max7=%.9f ratio=%.3f\n",
		had_rot_sq_err/total_dims, uni_rot_sq_err/total_dims, uni_rot_sq_err/had_rot_sq_err)
	fmt.printf("mse_original_space had_tq4=%.9f unrotated_tq4=%.9f ratio=%.3f\n",
		had_orig_sq_err/total_dims, uni_orig_sq_err/total_dims, uni_orig_sq_err/had_orig_sq_err)
	fmt.printf("fast_scan_candidates=%d rows_scored_full=%d slabs_acl_skipped_full=%d\n",
		last_stats_full.candidates_kept, last_stats_full.rows_scored, last_stats_full.slabs_acl_skipped)
}

apply_outlier_channels :: #force_inline proc(v: []f32) {
	v[19]  *= 18
	v[147] *= 18
	v[389] *= 18
	v[613] *= 18
}

rust_tq4_quantize :: proc(vector: []f32, output: []u8) -> f32 {
	max_abs: f32
	for value in vector { max_abs = max(max_abs, abs(value)) }
	scale := f32(1) if max_abs <= 1e-12 else max_abs / 7
	inv := 1.0 / scale
	#no_bounds_check for pair in 0..<len(output) {
		i := pair*2
		q0 := i8(clamp(math.round(vector[i] * inv), f32(-7), f32(7))) + 8
		q1: i8 = 8
		if i+1 < len(vector) {
			q1 = i8(clamp(math.round(vector[i+1] * inv), f32(-7), f32(7))) + 8
		}
		output[pair] = u8(q0) | (u8(q1) << 4)
	}
	return scale
}

rust_tq4_score :: proc(query: []f32, packed: []u8, scale: f32) -> f32 {
	acc: f32
	idx := 0
	#no_bounds_check for b in packed {
		if idx >= len(query) do break
		q0 := f32(i8(b & 0x0f) - 8)
		acc += query[idx] * q0
		idx += 1
		if idx < len(query) {
			q1 := f32(i8((b >> 4) & 0x0f) - 8)
			acc += query[idx] * q1
			idx += 1
		}
	}
	return acc * scale
}

rust_tq4_top64_rerank :: proc(
	exact: []f32,
	norms: []f32,
	symbols: []u64,
	codes: []u8,
	scales: []f32,
	row_count: int,
	query: []f32,
) -> (result: Bench_Results) {
	q_norm := f64(vector_norm(query))
	#no_bounds_check for row in 0..<row_count {
		qscore := rust_tq4_score(query, codes[row*RUST_TQ4_BYTES:(row+1)*RUST_TQ4_BYTES], scales[row])
		bench_heap_offer(&result, Bench_Candidate{row_id = u32(row), score = qscore})
	}
	#no_bounds_check for i in 0..<result.heap_len {
		row := result.heap[i].row_id
		vector := exact[int(row)*bq.DIMENSION : (int(row)+1)*bq.DIMENSION]
		dot := bq.dot_product_f64(query, vector)
		score := f32(dot / (q_norm * f64(norms[row])))
		bench_result_insert(&result, bq.Search_Result{row_id = row, symbol_id = symbols[row], score = score})
	}
	return
}

Bench_Candidate :: struct { row_id: u32, score: f32 }
Bench_Results :: struct {
	heap: [bq.TOP_CANDIDATES]Bench_Candidate,
	heap_len: int,
	results: [bq.RERANK_RESULTS]bq.Search_Result,
	count: int,
}

bench_heap_offer :: proc(result: ^Bench_Results, candidate: Bench_Candidate) {
	if result.heap_len < bq.TOP_CANDIDATES {
		pos := result.heap_len
		result.heap[pos] = candidate
		result.heap_len += 1
		for pos > 0 {
			parent := (pos-1)>>1
			if result.heap[pos].score >= result.heap[parent].score do break
			tmp := result.heap[pos]; result.heap[pos] = result.heap[parent]; result.heap[parent] = tmp
			pos = parent
		}
		return
	}
	if candidate.score <= result.heap[0].score do return
	result.heap[0] = candidate
	pos := 0
	for {
		left := pos*2+1
		if left >= result.heap_len do break
		right := left+1
		worst := left
		if right < result.heap_len && result.heap[right].score < result.heap[left].score do worst = right
		if result.heap[worst].score >= result.heap[pos].score do break
		tmp := result.heap[pos]; result.heap[pos] = result.heap[worst]; result.heap[worst] = tmp
		pos = worst
	}
}

bench_result_insert :: proc(result: ^Bench_Results, candidate: bq.Search_Result) {
	pos := 0
	for pos < result.count && result.results[pos].score >= candidate.score { pos += 1 }
	if pos >= bq.RERANK_RESULTS do return
	last := min(result.count, bq.RERANK_RESULTS-1)
	for i := last; i > pos; i -= 1 { result.results[i] = result.results[i-1] }
	result.results[pos] = candidate
	result.count = min(result.count+1, bq.RERANK_RESULTS)
}

exact_top10_with_margin :: proc(exact, norms: []f32, row_count: int, query: []f32) -> (result: Bench_Results, rank11_score: f32) {
	q_norm := f64(vector_norm(query))
	rank11_score = -2
	#no_bounds_check for row in 0..<row_count {
		vector := exact[row*bq.DIMENSION : (row+1)*bq.DIMENSION]
		dot := bq.dot_product_f64(query, vector)
		score := f32(dot / (q_norm * f64(norms[row])))
		if result.count == bq.RERANK_RESULTS && score < result.results[bq.RERANK_RESULTS-1].score {
			if score > rank11_score do rank11_score = score
			continue
		}
		if result.count == bq.RERANK_RESULTS {
			displaced := result.results[bq.RERANK_RESULTS-1].score
			if displaced > rank11_score do rank11_score = displaced
		}
		bench_result_insert(&result, bq.Search_Result{row_id = u32(row), score = score})
	}
	return
}

recall10 :: proc(truth: Bench_Results, got: []bq.Search_Result) -> f64 {
	hits := 0
	for i in 0..<truth.count {
		for candidate in got {
			if truth.results[i].row_id == candidate.row_id { hits += 1; break }
		}
	}
	return f64(hits) / f64(max(1, truth.count))
}

vector_norm :: proc(vector: []f32) -> f32 {
	return bq.vector_norm(vector)
}

xorshift64 :: #force_inline proc(state: u64) -> u64 {
	x := state
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	return x
}

sort_f64 :: proc(values: []f64) {
	for i in 1..<len(values) {
		value := values[i]
		j := i
		for j > 0 && values[j-1] > value {
			values[j] = values[j-1]
			j -= 1
		}
		values[j] = value
	}
}
