package main

import "core:fmt"
import "core:strings"
import "core:time"
import eyes "pharos_eyes:."
import sub  "../../pharos-substrate/src"
import df2  "../../dragonfly-spanner/src"

NUM_ENTITIES :: 200_000
ALPH_SPACE   :: u64(208_827_064_576) // 26^8
MULT_BIJ     :: u64(131_542_391_107)

gen_8char_key :: proc(idx: int, seed: u64, buf: ^[8]u8) -> string {
	v := ((u64(idx) * MULT_BIJ) + seed) % ALPH_SPACE
	for i in 0 ..< 8 {
		buf[i] = u8('a' + (v % 26))
		v /= 26
	}
	return string(buf[:])
}

mutate_one_char :: proc(s: string, pos: int, buf: ^[8]u8) -> string {
	copy(buf[:], s)
	buf[pos] = 'a' if buf[pos] == 'z' else buf[pos] + 1
	return string(buf[:])
}

mutate_two_chars :: proc(s: string, pos1, pos2: int, buf: ^[8]u8) -> string {
	copy(buf[:], s)
	buf[pos1] = 'a' if buf[pos1] == 'z' else buf[pos1] + 1
	buf[pos2] = 'b' if buf[pos2] == 'a' else buf[pos2] - 1
	return string(buf[:])
}

build_doc :: proc(target_bytes: int, exact_keys, approx_keys: []string) -> string {
	sb := strings.builder_make(0, target_bytes + 512)
	idx := 0
	m_buf: [8]u8
	for strings.builder_len(sb) < target_bytes {
		e1 := exact_keys[(idx * 4) % 400]
		e2 := exact_keys[(idx * 4 + 1) % 400]
		f1 := mutate_one_char(approx_keys[(idx * 7) % 1000], 3, &m_buf)
		switch idx % 4 {
		case 0:
			strings.write_string(&sb, "At the ")
			strings.write_string(&sb, f1)
			strings.write_string(&sb, ", ")
			strings.write_string(&sb, e1)
			strings.write_string(&sb, " quiet reported from sector one near ")
			strings.write_string(&sb, e2)
			strings.write_string(&sb, ". ")
		case 1:
			strings.write_string(&sb, "In this sector alpha ")
			strings.write_string(&sb, e2)
			strings.write_string(&sb, " was seen by ")
			strings.write_string(&sb, e1)
			strings.write_string(&sb, " before nightfall. ")
		case 2:
			strings.write_string(&sb, "The log noted ")
			strings.write_string(&sb, e1)
			strings.write_string(&sb, " swiftly arrived at ")
			strings.write_string(&sb, e2)
			strings.write_string(&sb, " for review. ")
		case:
			strings.write_string(&sb, "Watch crews checked valves and gauges near ")
			strings.write_string(&sb, f1)
			strings.write_string(&sb, " with steady calm. ")
		}
		idx += 1
	}
	return strings.to_string(sb)
}

exact_spans_hash :: proc "contextless" (b: ^eyes.Evidence_Batch) -> u64 {
	h: u64 = 14695981039346656037
	for r in b.records {
		if r.engine == .Exact_Aho {
			h ~= u64(r.raw_start)
			h *= 1099511628211
			h ~= u64(r.raw_end)
			h *= 1099511628211
		}
	}
	return h
}

main :: proc() {
	reg := eyes.registry_init(); defer eyes.registry_destroy(&reg)

	exact_arena := make([]u8, NUM_ENTITIES * 8); defer delete(exact_arena)
	approx_arena := make([]u8, NUM_ENTITIES * 8); defer delete(approx_arena)
	exact_keys := make([]string, NUM_ENTITIES); defer delete(exact_keys)
	approx_keys := make([]string, NUM_ENTITIES); defer delete(approx_keys)

	kbuf: [8]u8
	for i in 0 ..< NUM_ENTITIES {
		ek := gen_8char_key(i, 1_000_003, &kbuf)
		copy(exact_arena[i*8 : i*8+8], ek)
		exact_keys[i] = string(exact_arena[i*8 : i*8+8])

		ak := gen_8char_key(i, 77_000_029, &kbuf)
		copy(approx_arena[i*8 : i*8+8], ak)
		approx_keys[i] = string(approx_arena[i*8 : i*8+8])

		cb := eyes.NO_CLASS_BIT
		if i < 400 {
			switch i % 4 {
			case 0: cb = 1
			case 1: cb = 2
			case:   cb = 3
			}
		}
		slot := eyes.registry_add_entity(&reg, eyes.Entity_Handle{
			authority_ns = 1,
			scope_id     = 0,
			entity_id    = u64(i),
			acl_mask     = 1,
			kind         = .Character if cb == 1 else (.Location if cb == 2 else .Unknown),
			class_bit    = cb,
		})
		_ = eyes.registry_admit_surface(&reg, slot, exact_keys[i], .Alex_Surface_V1)
		_ = eyes.registry_add_approx_anchor(&reg, slot, approx_keys[i], .Alex_Surface_V1)
	}

	arena := df2.pat_arena_init(); defer df2.pat_arena_destroy(&arena)
	c1  := df2.pat_class(&arena, 1)
	c2  := df2.pat_class(&arena, 2)
	g04 := df2.pat_gap(&arena, 0, 4)
	g03 := df2.pat_gap(&arena, 0, 3)
	g13 := df2.pat_gap(&arena, 1, 3)
	lq  := df2.pat_literal(&arena, eyes.fnv1a_32_bytes(transmute([]u8)string("quiet")))
	lr  := df2.pat_literal(&arena, eyes.fnv1a_32_bytes(transmute([]u8)string("reported")))
	ls  := df2.pat_literal(&arena, eyes.fnv1a_32_bytes(transmute([]u8)string("sector")))
	la  := df2.pat_literal(&arena, eyes.fnv1a_32_bytes(transmute([]u8)string("arrived")))

	s1 := [4]df2.Pat_Id{c1, g04, df2.pat_capture(&arena, 0, df2.pat_optional(&arena, lq)), lr}
	s2 := [3]df2.Pat_Id{c1, g03, c2}
	s3 := [3]df2.Pat_Id{ls, df2.pat_any(&arena), c2}
	s4 := [3]df2.Pat_Id{c1, df2.pat_capture(&arena, 0, g13), la}
	rules := [4]df2.Rule{
		{id = 1, pattern = df2.pat_seq(&arena, s1[:])},
		{id = 2, pattern = df2.pat_seq(&arena, s2[:])},
		{id = 3, pattern = df2.pat_seq(&arena, s3[:])},
		{id = 4, pattern = df2.pat_seq(&arena, s4[:])},
	}

	t_comp := time.tick_now()
	gen, _, comp_ok := eyes.eyes_compile_or_reuse(&reg, .Alex_Surface_V1, rules[:], &arena, {}, nil, 1)
	if !comp_ok {
		fmt.eprintln("compile failed")
		return
	}
	compile_all_ms := time.duration_milliseconds(time.tick_since(t_comp))
	defer eyes.generation_destroy(&gen)

	doc_64k  := build_doc(65_536, exact_keys, approx_keys); defer delete(doc_64k)
	doc_256k := build_doc(262_144, exact_keys, approx_keys); defer delete(doc_256k)

	// 200 approx queries matching Rust E4 identically
	q_sb := strings.builder_make(0, 2048); defer strings.builder_destroy(&q_sb)
	for q in 0 ..< 100 {
		if q > 0 do strings.write_byte(&q_sb, ' ')
		if q % 2 == 0 {
			strings.write_string(&q_sb, mutate_one_char(approx_keys[q * 997], 4, &kbuf))
		} else {
			strings.write_string(&q_sb, mutate_two_chars(approx_keys[q * 997], 2, 5, &kbuf))
		}
	}
	for q in 0 ..< 100 {
		strings.write_byte(&q_sb, ' ')
		fmt.sbprintf(&q_sb, "zzzzq%03d", q)
	}
	doc_q200 := strings.to_string(q_sb)

	// Substrate preparation for 256 KiB revision
	st := sub.source_table_init(); defer sub.source_table_destroy(&st)
	rev_256, _, _ := sub.source_put_revision(&st, 1, transmute([]u8)doc_256k)
	sub_sc := sub.substrate_scratch_init(); defer sub.substrate_scratch_destroy(&sub_sc)
	struct_sub := sub.structural_substrate_init(); defer sub.structural_substrate_destroy(&struct_sub)
	_ = sub.parse_structural_substrate(&st, rev_256, sub.DEFAULT_CHUNKER_CONFIG, &sub_sc, &struct_sub)
	ps := sub.partition_set_init(); defer sub.partition_set_destroy(&ps)
	_ = sub.partition_document_core_halo(&st, rev_256, &struct_sub, sub.DEFAULT_PARTITION_CONFIG, &ps)

	sc := eyes.eyes_scratch_init(); defer eyes.eyes_scratch_destroy(&sc)
	batch := eyes.evidence_batch_init(); defer eyes.evidence_batch_destroy(&batch)

	pol_e1 := eyes.DEFAULT_EYES_POLICY
	pol_e1.mode = .Exact_Only

	pol_e2 := eyes.DEFAULT_EYES_POLICY
	pol_e2.mode = .Compose
	pol_e2.approx_radius = 1

	pol_e4 := eyes.DEFAULT_EYES_POLICY
	pol_e4.mode = .Approx_Only
	pol_e4.approx_radius = 2

	// Warmup
	eyes.eyes_scan_slice(&gen, transmute([]u8)doc_64k, 0, 1, pol_e1, &sc, &batch)
	eyes.eyes_scan_slice(&gen, transmute([]u8)doc_64k, 0, 1, pol_e2, &sc, &batch)

	// S1: E1_exact_200k_64kb
	t1 := time.tick_now()
	eyes.eyes_scan_slice(&gen, transmute([]u8)doc_64k, 0, 1, pol_e1, &sc, &batch)
	e1_ms := time.duration_milliseconds(time.tick_since(t1))
	e1_hits := batch.diag.exact_hits_emitted
	e1_hash := exact_spans_hash(&batch)

	// S2: E2_compose_three_eyes_64kb
	t2 := time.tick_now()
	eyes.eyes_scan_slice(&gen, transmute([]u8)doc_64k, 0, 1, pol_e2, &sc, &batch)
	e2_ms := time.duration_milliseconds(time.tick_since(t2))
	e2_exact  := batch.diag.exact_hits_emitted
	e2_struct := batch.diag.struct_hits_emitted
	e2_approx := batch.diag.approx_hits_emitted
	e2_hash   := exact_spans_hash(&batch)

	// S3: E3_heavy_256kb_partitioned
	t3 := time.tick_now()
	_ = eyes.eyes_scan_document(&gen, &st, rev_256, pol_e2, &sc, &batch, &struct_sub, &ps, .Require_Current, false, 65_536)
	e3_ms := time.duration_milliseconds(time.tick_since(t3))
	e3_exact  := batch.diag.exact_hits_emitted
	e3_struct := batch.diag.struct_hits_emitted
	e3_approx := batch.diag.approx_hits_emitted
	e3_parts  := batch.diag.partitions_scanned
	e3_hash   := exact_spans_hash(&batch)

	// S4: E4_selective_approx_200k
	eyes.eyes_scan_slice(&gen, transmute([]u8)doc_q200, 0, 1, pol_e4, &sc, &batch) // warm
	t4 := time.tick_now()
	eyes.eyes_scan_slice(&gen, transmute([]u8)doc_q200, 0, 1, pol_e4, &sc, &batch)
	e4_ms := time.duration_milliseconds(time.tick_since(t4))
	e4_hits := batch.diag.approx_hits_emitted

	fmt.printf(
		"{{\"compile_all_ms\":%.3f,\"e1_ms\":%.3f,\"e1_hits\":%d,\"e1_hash\":%d,\"e2_ms\":%.3f,\"e2_exact\":%d,\"e2_struct\":%d,\"e2_approx\":%d,\"e2_hash\":%d,\"e3_ms\":%.3f,\"e3_exact\":%d,\"e3_struct\":%d,\"e3_approx\":%d,\"e3_parts\":%d,\"e3_hash\":%d,\"e4_ms\":%.3f,\"e4_hits\":%d,\"doc64_bytes\":%d,\"doc256_bytes\":%d}}\n",
		compile_all_ms,
		e1_ms, e1_hits, e1_hash,
		e2_ms, e2_exact, e2_struct, e2_approx, e2_hash,
		e3_ms, e3_exact, e3_struct, e3_approx, e3_parts, e3_hash,
		e4_ms, e4_hits,
		len(doc_64k), len(doc_256k),
	)
}
