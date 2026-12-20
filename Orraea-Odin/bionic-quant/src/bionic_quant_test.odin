package bionic_quant

import "core:math"
import "core:mem"
import "core:sync"
import "core:testing"

@(test)
test_transform_is_isometric_and_invertible :: proc(t: ^testing.T) {
	sid: Space_ID
	for i in 0..<len(sid) { sid[i] = u8(i * 13 + 7) }
	input: [DIMENSION]f32
	input[137] = 1
	input[511] = -2
	input[700] = 0.5
	rotated: [DIMENSION]f32
	recovered: [DIMENSION]f32
	norm, ok := transform_unit_vector(input[:], sid, rotated[:])
	testing.expect(t, ok, "transform accepted finite non-zero input")
	testing.expect(t, abs(norm - f32(math.sqrt(f64(5.25)))) < 1e-6, "original norm retained")
	plan := hadamard_plan_init(sid)
	planned: [DIMENSION]f32
	planned_norm, planned_ok := transform_unit_vector_with_plan(input[:], plan, planned[:])
	testing.expect(t, planned_ok && planned_norm == norm, "reusable plan transform succeeds")
	for i in 0..<DIMENSION {
		testing.expect(t, planned[i] == rotated[i], "reusable plan matches convenience path")
	}
	rotated_norm := vector_norm(rotated[:])
	testing.expect(t, abs(rotated_norm - 1) < 2e-6, "FWHT preserves unit norm")
	testing.expect(t, inverse_unit_transform(rotated[:], sid, recovered[:]), "inverse transform succeeds")
	for i in 0..<DIMENSION {
		expected := input[i] / norm
		testing.expectf(t, abs(recovered[i] - expected) < 2e-6, "roundtrip mismatch at %d: got=%f want=%f", i, recovered[i], expected)
	}
}

@(test)
test_invalid_transform_input :: proc(t: ^testing.T) {
	sid: Space_ID
	input: [DIMENSION]f32
	output: [DIMENSION]f32
	_, ok := transform_unit_vector(input[:], sid, output[:])
	testing.expect(t, !ok, "zero vector has no unit transform")
	input[3] = transmute(f32)u32(0x7fc00000)
	_, ok = transform_unit_vector(input[:], sid, output[:])
	testing.expect(t, !ok, "NaN vector rejected")
}

@(test)
test_codebook_order_symmetry_and_roundtrip :: proc(t: ^testing.T) {
	centroids := GAUSSIAN_CENTROIDS
	for i in 0..<CODE_COUNT {
		testing.expect(t, centroids[i] < centroids[i+1] if i+1 < CODE_COUNT else true, "centroids sorted")
		testing.expect(t, abs(centroids[i] + centroids[CODE_COUNT-1-i]) < 1e-7, "centroids symmetric")
	}
	for i in 0..<len(GAUSSIAN_THRESHOLDS) {
		thresholds := GAUSSIAN_THRESHOLDS
		left := centroid_index(thresholds[i] - 1e-7)
		right := centroid_index(thresholds[i] + 1e-7)
		testing.expect(t, right == left+1, "threshold divides neighboring codewords")
	}
}

@(test)
test_quantizer_spreads_single_outlier :: proc(t: ^testing.T) {
	sid: Space_ID
	for i in 0..<len(sid) { sid[i] = u8(i * 5 + 1) }
	input: [DIMENSION]f32
	for i in 0..<DIMENSION { input[i] = 1 }
	input[17] = 9
	q: Quantized_Vector
	work: [DIMENSION]f32
	testing.expect(t, quantize_vector(input[:], sid, &q, work[:]), "quantize succeeded")
	seen: [CODE_COUNT]bool
	for i in 0..<DIMENSION {
		packed := q.codes[i >> 1]
		code := packed & 0x0f if (i & 1) == 0 else packed >> 4
		seen[code] = true
	}
	unique := 0
	for value in seen { if value do unique += 1 }
	testing.expect(t, unique >= 6, "FWHT mix avoids global-scale collapse")
	decoded: [DIMENSION]f32
	testing.expect(t, decode_vector(q, sid, decoded[:], work[:]), "decode succeeded")
	for value in decoded { testing.expect(t, value == value, "decoded values finite") }
}

@(test)
test_transposed_simd_slab_and_acl :: proc(t: ^testing.T) {
	sid: Space_ID
	for i in 0..<len(sid) { sid[i] = u8(i * 19 + 3) }
	slab: Slab_32
	slab.header.generation = 41
	query: [DIMENSION]f32
	query[21] = 1
	query_rotated: [DIMENSION]f32
	query_scratch: Search_Scratch
	testing.expect(t, prepare_query(query[:], sid, &query_scratch), "query prepared")
	copy(query_rotated[:], query_scratch.query[:])
	for row in 0..<SLAB_ROWS {
		vector: [DIMENSION]f32
		vector[(row * 23) % DIMENSION] = 1
		quantized: Quantized_Vector
		work: [DIMENSION]f32
		testing.expect(t, quantize_vector(vector[:], sid, &quantized, work[:]), "row quantized")
		mask := u64(1) if row != 3 else u64(2)
		metadata := Row_Metadata{symbol_id = u64(500+row), row_id = u32(row), acl_mask = mask, norm = 1}
		testing.expect(t, slab_append(&slab, quantized, metadata), "row appended")
	}
	stats := score_slab(&slab, u64(1), &query_scratch)
	testing.expect_value(t, stats, u64(31))
	testing.expect(t, (slab.header.live_mask & (u32(1) << 3)) != 0, "restricted row remains live in storage")
	testing.expect(t, !row_is_authorized(&slab, 3, 1), "restricted row denied before candidate admission")

	for lane in 0..<SLAB_ROWS {
		if lane == 3 do continue
		raw_dot: f64
		for d in 0..<DIMENSION {
			packed := slab.codes[(d >> 1)*SLAB_ROWS+lane]
			code := packed & 0x0f if (d & 1) == 0 else packed >> 4
			centroids := GAUSSIAN_CENTROIDS
			raw_dot += f64(query_rotated[d]) * f64(centroids[code])
		}
		expected := query_dot_integer(query_scratch.query[:], slab, lane)
		testing.expectf(t, scratch_score_matches(expected, query_scratch.accumulators[lane]), "SIMD LUT score mismatch lane=%d", lane)
		_ = raw_dot
	}
}

@(test)
test_end_to_end_top64_exact10 :: proc(t: ^testing.T) {
	row_count := 80
	sid: Space_ID
	for i in 0..<len(sid) { sid[i] = u8(i * 7 + 9) }
	slabs := make([]Slab_32, (row_count + SLAB_ROWS - 1) / SLAB_ROWS)
	exact := make([]f32, row_count * DIMENSION)
	norms := make([]f32, row_count)
	symbols := make([]u64, row_count)
	defer delete(slabs)
	defer delete(exact)
	defer delete(norms)
	defer delete(symbols)
	for row in 0..<row_count {
		exact[row*DIMENSION + row] = 1
		norms[row] = 1
		symbols[row] = u64(10_000+row)
		work: [DIMENSION]f32
		q: Quantized_Vector
		testing.expect(t, quantize_vector(exact[row*DIMENSION:(row+1)*DIMENSION], sid, &q, work[:]), "candidate quantized")
		acl := u64(1) if row != 79 else u64(2)
		slab_index := row / SLAB_ROWS
		slabs[slab_index].header.file_id = u32(slab_index)
		testing.expect(t, slab_append(&slabs[slab_index], q, Row_Metadata{
			symbol_id = symbols[row], row_id = u32(row), acl_mask = acl, norm = 1,
		}), "candidate stored")
	}
	index := Index_View{
		slabs = slabs,
		exact_rows = exact,
		exact_norms = norms,
		symbol_ids = symbols,
		row_count = u32(row_count),
		space_id = sid,
	}
	query: [DIMENSION]f32
	query[17] = 1
	scratch: Search_Scratch
	stats, ok := search_top64_exact10(index, query[:], Search_Options{query_acl = 1, result_k = 10}, &scratch)
	testing.expect(t, ok, "full search succeeds")
	testing.expect_value(t, stats.candidates_kept, u32(TOP_CANDIDATES))
	testing.expect_value(t, stats.slabs_acl_skipped, u32(0))
	testing.expect_value(t, stats.rows_scored, u64(79))
	testing.expect_value(t, scratch.result_len, 10)
	testing.expect_value(t, scratch.results[0].row_id, u32(17))
	testing.expect_value(t, scratch.results[0].symbol_id, u64(10_017))
	testing.expect(t, scratch.results[0].score > 0.99999, "full precision rerank selects exact match")
	for i in 0..<scratch.result_len {
		testing.expect(t, scratch.results[i].row_id != 79, "unauthorized row excluded from rerank")
	}
}

@(test)
test_wire_binding_and_digest :: proc(t: ^testing.T) {
	slab: Slab_32
	slab.header.row_count = 1
	slab.header.live_mask = 1
	slab.header.acl_mask_or = 1
	slab.metadata[0] = Row_Metadata{symbol_id = 77, row_id = 0, acl_mask = 1, norm = 1}
	slabs := make([]Slab_32, 1)
	defer delete(slabs)
	slabs[0] = slab
	locators := []Exact_Locator{{revision_id = 5, pack_id = 1, pack_offset = 64, byte_length = EXACT_VECTOR_BYTES}}
	index := Index_View{slabs = slabs, exact_locators = locators, row_count = 1}
	binding: Wire_Binding
	binding.bc1_commit_id = 91
	binding.vault_epoch = 12
	for i in 0..<32 {
		binding.space_id[i] = u8(i * 11)
		binding.config_sha256[i] = u8(i * 3 + 1)
		binding.generation[i] = u8(i * 7 + 2)
	}
	wire_size := wire_required_bytes(1, 1)
	wire_storage := make([]u8, wire_size + WIRE_ALIGNMENT - 1)
	defer delete(wire_storage)
	base := uintptr(raw_data(wire_storage))
	align_offset := int((uintptr(WIRE_ALIGNMENT) - (base & uintptr(WIRE_ALIGNMENT-1))) & uintptr(WIRE_ALIGNMENT-1))
	wire := wire_storage[align_offset:align_offset+wire_size]
	misaligned_wire := wire_storage[align_offset+1:align_offset+1+wire_size]
	_, misaligned_err := wire_encode(index, binding, misaligned_wire)
	testing.expect_value(t, misaligned_err, Wire_Error.Buffer_Not_Aligned)
	written, err := wire_encode(index, binding, wire)
	testing.expect_value(t, err, Wire_Error.None)
	testing.expect_value(t, written, len(wire))
	header, wire_err := wire_validate(wire, binding)
	testing.expect_value(t, wire_err, Wire_Error.None)
	testing.expect_value(t, header.row_count, u64(1))
	view, open_err := wire_open(wire, binding)
	testing.expect_value(t, open_err, Wire_Error.None)
	testing.expect_value(t, len(view.slabs), 1)
	testing.expect_value(t, len(view.exact_locators), 1)
	testing.expect_value(t, view.slabs[0].metadata[0].symbol_id, u64(77))
	testing.expect(t, mem.is_aligned(raw_data(view.slabs), WIRE_ALIGNMENT), "wire slabs zero-copy aligned")
	query: [DIMENSION]f32
	query[0] = 1
	scratch: Search_Scratch
	stats, search_ok := search_coarse_top64(view, query[:], Search_Options{query_acl = 1}, &scratch)
	testing.expect(t, search_ok, "zero-copy wire view searches")
	testing.expect_value(t, stats.candidates_kept, u32(1))
	testing.expect_value(t, scratch.heap[0].symbol_id, u64(77))

	wrong_binding := binding
	wrong_binding.vault_epoch += 1
	_, wire_err = wire_validate(wire, wrong_binding)
	testing.expect_value(t, wire_err, Wire_Error.Binding_Mismatch)

	wire[WIRE_HEADER_BYTES + 64] = wire[WIRE_HEADER_BYTES + 64] + 1
	_, wire_err = wire_validate(wire, binding)
	testing.expect_value(t, wire_err, Wire_Error.Digest_Mismatch)
	_, open_err = wire_open(wire, binding)
	testing.expect_value(t, open_err, Wire_Error.Digest_Mismatch)
}

@(test)
test_snapshot_retirement_waits_for_reader :: proc(t: ^testing.T) {
	initial := Index_View{row_count = 11}
	store := snapshot_store_init(initial)
	defer {
		for i in 0..<MAX_SNAPSHOT_READERS {
			if store.readers[i].pinned_epoch != 0 {
				sync.atomic_store_explicit(&store.readers[i].pinned_epoch, 0, .Release)
			}
		}
		_ = snapshot_store_destroy(&store)
	}
	old, ok := snapshot_acquire(&store, 0)
	testing.expect(t, ok, "snapshot acquired")
	testing.expect_value(t, old.root.view.row_count, u32(11))
	next := Index_View{row_count = 22}
	testing.expect(t, snapshot_publish(&store, next), "new immutable root published")
	testing.expect_value(t, snapshot_try_reclaim(&store), 0)
	testing.expect_value(t, old.root.view.row_count, u32(11))
	snapshot_release(&store, old)
	testing.expect_value(t, snapshot_try_reclaim(&store), 1)
	current, current_ok := snapshot_acquire(&store, 1)
	testing.expect(t, current_ok, "new snapshot acquired")
	testing.expect_value(t, current.root.view.row_count, u32(22))
	snapshot_release(&store, current)
}

@(test)
test_tombstone_compaction_and_sign_plane :: proc(t: ^testing.T) {
	slab: Slab_32
	slab.header.file_id = 7
	slab.header.generation = 10
	for row in 0..<8 {
		q: Quantized_Vector
		fill_byte := u8(0x00) if (row & 1) == 0 else u8(0x88)
		for pair in 0..<PACKED_BYTES { q.codes[pair] = fill_byte }
		metadata := Row_Metadata{symbol_id = u64(300+row), row_id = u32(row), acl_mask = 1, norm = 1}
		testing.expect(t, slab_append(&slab, q, metadata), "row appended")
	}
	plane: Sign_Plane_32
	testing.expect(t, sign_plane_build(&slab, &plane), "optional sign plane built")
	query: [DIMENSION]f32
	for i in 0..<DIMENSION { query[i] = -1 }
	rotated_bits: [SIGN_PLANE_BYTES]u8
	testing.expect(t, sign_query_build(query[:], rotated_bits[:]), "query sign plane built")
	hamming: [SLAB_ROWS]u16
	testing.expect(t, sign_plane_hamming(rotated_bits[:], &plane, &hamming), "sign plane scanned")
	testing.expect_value(t, hamming[0], u16(0))
	testing.expect_value(t, hamming[1], u16(DIMENSION))

	for lane := 1; lane < 8; lane += 2 {
		testing.expect(t, slab_tombstone(&slab, lane), "live row tombstoned")
	}
	testing.expect(t, !slab_tombstone(&slab, 1), "duplicate tombstone is rejected")
	compacted: [1]Slab_32
	source := [1]Slab_32{slab}
	slab_count, row_count, err := slab_compact_file(source[:], compacted[:])
	testing.expect_value(t, err, Compact_Error.None)
	testing.expect_value(t, slab_count, 1)
	testing.expect_value(t, row_count, 4)
	testing.expect_value(t, compacted[0].header.file_id, u32(7))
	testing.expect_value(t, compacted[0].header.live_mask, u32(0x0f))
	testing.expect_value(t, compacted[0].metadata[3].symbol_id, u64(306))
}

@(test)
test_first_breath_key_and_bc0_exact_roundtrip :: proc(t: ^testing.T) {
	key := vector_cache_key("fn sample() {}", "cfg-sha", "space-hex", 768, "E0_raw_source", "document")
	testing.expect(t, key == vector_cache_key("fn sample() {}", "cfg-sha", "space-hex", 768, "E0_raw_source", "document"), "passport deterministic")
	testing.expect(t, key != vector_cache_key("fn sample() { changed }", "cfg-sha", "space-hex", 768, "E0_raw_source", "document"), "text bound into passport")
	testing.expect(t, key != vector_cache_key("fn sample() {}", "other", "space-hex", 768, "E0_raw_source", "document"), "config bound into passport")
	name: [len(VECTOR_KEY_PREFIX)+64]u8
	testing.expect(t, exact_key_resource_name(key, name[:]), "resource key formatted")
	testing.expect(t, string(name[:len(VECTOR_KEY_PREFIX)]) == VECTOR_KEY_PREFIX, "passport prefix retained")
	vector: [DIMENSION]f32
	for i in 0..<DIMENSION { vector[i] = f32(i - 384) / 768 }
	payload: [EXACT_VECTOR_BYTES]u8
	testing.expect(t, exact_payload_encode(vector[:], payload[:]), "exact payload encoded")
	decoded: [DIMENSION]f32
	testing.expect(t, exact_payload_decode(payload[:], decoded[:]), "exact payload decoded")
	for i in 0..<DIMENSION {
		testing.expectf(t, decoded[i] == vector[i], "exact f32 mismatch at %d", i)
	}
}

query_dot_integer :: proc(query: []f32, slab: Slab_32, lane: int) -> i32 {
	max_contribution: f32
	centroids := GAUSSIAN_CENTROIDS
	for dim in 0..<DIMENSION {
		for centroid in centroids {
			max_contribution = max(max_contribution, abs(query[dim] * centroid))
		}
	}
	step := max_contribution / f32(LUT_LIMIT)
	total: i32
	for dim in 0..<DIMENSION {
		packed := slab.codes[(dim >> 1)*SLAB_ROWS+lane]
		code := packed & 0x0f if (dim & 1) == 0 else packed >> 4
		v := i8(clamp(math.round(query[dim] * centroids[code] / step), f32(-LUT_LIMIT), f32(LUT_LIMIT)))
		total += i32(v)
	}
	return total
}

scratch_score_matches :: proc(a, b: i32) -> bool {
	return a == b
}

@(test)
test_bq1_funnel_search :: proc(t: ^testing.T) {
	row_count := 128
	sid: Space_ID
	for i in 0..<len(sid) { sid[i] = u8(i * 11 + 3) }
	slab_count := (row_count + SLAB_ROWS - 1) / SLAB_ROWS
	slabs := make([]Slab_32, slab_count)
	planes := make([]Sign_Plane_32, slab_count)
	exact := make([]f32, row_count * DIMENSION)
	norms := make([]f32, row_count)
	symbols := make([]u64, row_count)
	defer delete(slabs)
	defer delete(planes)
	defer delete(exact)
	defer delete(norms)
	defer delete(symbols)

	plan := hadamard_plan_init(sid)
	for row in 0..<row_count {
		exact[row*DIMENSION + (row % DIMENSION)] = 1
		if row == 42 { exact[row*DIMENSION + 1] = 0.5 }
		n := vector_norm(exact[row*DIMENSION : (row+1)*DIMENSION])
		for d in 0..<DIMENSION { exact[row*DIMENSION + d] /= n }
		norms[row] = 1
		symbols[row] = u64(20_000 + row)
		work: [DIMENSION]f32
		q: Quantized_Vector
		testing.expect(t, quantize_vector_with_plan(exact[row*DIMENSION:(row+1)*DIMENSION], plan, &q, work[:]), "quantize")
		acl := u64(1) if row != 42 else u64(2)
		s_idx := row / SLAB_ROWS
		slabs[s_idx].header.file_id = u32(s_idx)
		testing.expect(t, slab_append(&slabs[s_idx], q, Row_Metadata{
			symbol_id = symbols[row], row_id = u32(row), acl_mask = acl, norm = 1,
		}), "append")
	}
	for s_idx in 0..<slab_count {
		testing.expect(t, sign_plane_build(&slabs[s_idx], &planes[s_idx]), "sign plane build")
	}

	index := Index_View{
		slabs       = slabs,
		sign_planes = planes,
		exact_rows  = exact,
		exact_norms = norms,
		symbol_ids  = symbols,
		row_count   = u32(row_count),
		space_id    = sid,
	}
	query: [DIMENSION]f32
	query[17] = 1
	scratch: Search_Scratch
	stats, ok := search_bq1_funnel_top64_exact10(index, query[:], Search_Options{query_acl = 1, result_k = 10, bq1_shortlist = 80}, &scratch)
	testing.expect(t, ok, "bq1 funnel search succeeds")
	testing.expect_value(t, scratch.results[0].row_id, u32(17))
	testing.expect_value(t, stats.candidates_kept, u32(TOP_CANDIDATES))
	for i in 0..<scratch.result_len {
		testing.expect(t, scratch.results[i].row_id != 42, "unauthorized row excluded in bq1 funnel")
	}
}

@(test)
test_cow_directory_lifecycle_and_ebr :: proc(t: ^testing.T) {
	sid: Space_ID
	for i in 0..<len(sid) { sid[i] = u8(i * 3 + 5) }
	dir := cow_directory_init(sid, true, 20)
	defer {
		_ = cow_directory_destroy(&dir)
	}

	v0: [DIMENSION]f32; v0[0] = 1
	v1: [DIMENSION]f32; v1[1] = 1
	v2: [DIMENSION]f32; v2[2] = 1
	v3: [DIMENSION]f32; v3[3] = 1
	v4: [DIMENSION]f32; v4[4] = 1

	f1_rows := []Directory_Row_Input{
		{symbol_id = 101, acl_mask = 1, vector = v0[:]},
		{symbol_id = 102, acl_mask = 1, vector = v1[:]},
	}
	compacted, ok := cow_upsert_file(&dir, 1, f1_rows)
	testing.expect(t, ok && !compacted, "file 1 inserted without compaction")

	f2_rows := []Directory_Row_Input{
		{symbol_id = 201, acl_mask = 1, vector = v2[:]},
		{symbol_id = 202, acl_mask = 1, vector = v3[:]},
		{symbol_id = 203, acl_mask = 1, vector = v4[:]},
	}
	compacted, ok = cow_upsert_file(&dir, 2, f2_rows)
	testing.expect(t, ok && !compacted, "file 2 inserted without compaction")

	// Pin an EBR reader before mutating file 1.
	pinned, acq_ok := cow_acquire(&dir, 0)
	testing.expect(t, acq_ok, "reader acquired snapshot")
	testing.expect_value(t, pinned.root.view.row_count, u32(5))

	// Update file 1 (2 dead slots out of 7 = 28.5% > 20% -> auto-compaction triggers).
	v1_new: [DIMENSION]f32; v1_new[10] = 1
	f1_updated := []Directory_Row_Input{
		{symbol_id = 103, acl_mask = 1, vector = v1_new[:]},
	}
	compacted, ok = cow_upsert_file(&dir, 1, f1_updated)
	testing.expect(t, ok && compacted, "auto-compaction triggered above 20% dead slots")

	st := cow_stats(&dir)
	testing.expect_value(t, st.live_slots, u64(4))
	testing.expect_value(t, st.dead_slots, u64(0))
	testing.expect_value(t, st.compaction_runs, u64(1))
	testing.expect(t, st.generations_live >= 2, "retired generation preserved while reader pinned")

	// Verify pinned reader still sees old snapshot safely (symbol 101 still reachable).
	scratch: Search_Scratch
	_, search_old_ok := search_top64_exact10(pinned.root.view, v0[:], Search_Options{query_acl = 1, result_k = 5}, &scratch)
	testing.expect(t, search_old_ok, "pinned old snapshot search succeeds")
	testing.expect_value(t, scratch.results[0].symbol_id, u64(101))

	// Release old reader and reclaim retired generations.
	cow_release(&dir, pinned)
	reclaimed := cow_try_reclaim(&dir)
	testing.expect(t, reclaimed >= 1, "retired generation reclaimed after reader release")

	// Acquire latest snapshot and verify updated file 1 + untouched file 2.
	latest, lat_ok := cow_acquire(&dir, 1)
	testing.expect(t, lat_ok, "latest snapshot acquired")
	defer cow_release(&dir, latest)
	_, search_new_ok := search_top64_exact10(latest.root.view, v1_new[:], Search_Options{query_acl = 1, result_k = 5}, &scratch)
	testing.expect(t, search_new_ok, "latest snapshot search succeeds")
	testing.expect_value(t, scratch.results[0].symbol_id, u64(103))

	slots, has_slots := cow_file_slots(&dir, 1)
	defer if has_slots do delete(slots)
	testing.expect(t, has_slots && len(slots) == 1, "file 1 owns exactly 1 slot after update & compaction")
}
