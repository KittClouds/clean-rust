package main

import "core:fmt"
import "core:mem"
import "core:strings"
import "core:time"
import ing "pharos_ingest:."
import eye "../../pharos-eyes/src"
import grp "../../pharos-graph/src"
import df2 "../../dragonfly-spanner/src"

NUM_DOCS    :: 1000
LEX_SURFS   :: 200_000
ALPH_SPACE  :: u64(208_827_064_576) // 26^8
MULT_BIJ    :: u64(131_542_391_107)

Counting_State :: struct {
	backing:  mem.Allocator,
	allocs:   u64,
	reallocs: u64,
	bytes:    u64,
}

bench_counting_proc :: proc(
	allocator_data: rawptr,
	mode:           mem.Allocator_Mode,
	size:           int,
	alignment:      int,
	old_memory:     rawptr,
	old_size:       int,
	location := #caller_location,
) -> ([]byte, mem.Allocator_Error) {
	st := (^Counting_State)(allocator_data)
	switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		st.allocs += 1
		st.bytes += u64(size)
	case .Resize, .Resize_Non_Zeroed:
		st.reallocs += 1
		st.bytes += u64(size)
	case .Free, .Free_All, .Query_Features, .Query_Info:
	}
	return st.backing.procedure(st.backing.data, mode, size, alignment, old_memory, old_size, location)
}

gen_8char :: proc(idx: int, seed: u64, buf: ^[8]u8) -> string {
	v := ((u64(idx) * MULT_BIJ) + seed) % ALPH_SPACE
	for i in 0 ..< 8 {
		buf[i] = u8('a' + (v % 26))
		v /= 26
	}
	return string(buf[:])
}

build_16kb_doc :: proc(doc_idx: int, exact_sample: string, empty_mode: bool, wake_word: string) -> string {
	sb := strings.builder_make(0, 16_800)
	if empty_mode {
		fmt.sbprintf(&sb, "## Chapter %d\n\nSilent chronicle record featuring %s inside vault sector.\n\n", doc_idx, wake_word)
		for strings.builder_len(sb) < 16_000 {
			strings.write_string(&sb, "Neutral quiet prose filler without admitted entities or structural triggers.\n")
		}
	} else {
		fmt.sbprintf(&sb, "## Chapter %d\n\n", doc_idx)
		iter := 0
		for strings.builder_len(sb) < 16_000 {
			if iter % 8 == 0 {
				fmt.sbprintf(&sb, "%s reported steady sector relay at harbor tower.\n", exact_sample)
			} else {
				strings.write_string(&sb, "Routine telemetry logged clear horizon across outpost decks without anomalies.\n")
			}
			iter += 1
		}
	}
	return strings.to_string(sb)
}

main :: proc() {
	// 1. Build 32 Eye II Structural Rules
	arena := df2.pat_arena_init(); defer df2.pat_arena_destroy(&arena)
	rules := make([]df2.Rule, 32); defer delete(rules)
	c1 := df2.pat_class(&arena, 1)
	l_rep := df2.pat_literal(&arena, eye.fnv1a_32_bytes(transmute([]u8)string("reported")))
	l_sec := df2.pat_literal(&arena, eye.fnv1a_32_bytes(transmute([]u8)string("sector")))
	g1 := df2.pat_gap(&arena, 0, 3)
	for ri in 0 ..< 32 {
		if ri % 2 == 0 {
			items := [3]df2.Pat_Id{c1, g1, l_rep}
			rules[ri] = df2.Rule{id = u32(ri + 1), pattern = df2.pat_seq(&arena, items[:])}
		} else {
			l_tok := df2.pat_literal(&arena, u32(1000 + ri))
			items := [3]df2.Pat_Id{l_sec, g1, l_tok}
			rules[ri] = df2.Rule{id = u32(ri + 1), pattern = df2.pat_seq(&arena, items[:])}
		}
	}

	coord := ing.ingest_init(.Alex_Surface_V1, rules, &arena)
	defer ing.ingest_destroy(coord)

	// Populate 200,000-surface lexicon directly on coord.registry (200k entities)
	kbuf: [8]u8
	lex_arena := make([]u8, LEX_SURFS * 8); defer delete(lex_arena)
	lex_keys  := make([]string, LEX_SURFS); defer delete(lex_keys)
	for i in 0 ..< LEX_SURFS {
		s := gen_8char(i, 1_000_003, &kbuf)
		copy(lex_arena[i*8 : i*8+8], s)
		lex_keys[i] = string(lex_arena[i*8 : i*8+8])
		slot := eye.registry_add_entity(&coord.registry, eye.Entity_Handle{
			authority_ns = 1, entity_id = u64(i + 1), acl_mask = 0x1,
			kind = .Character, class_bit = 1 if i < 200 else eye.NO_CLASS_BIT,
		})
		_ = eye.registry_admit_surface(&coord.registry, slot, lex_keys[i], .Alex_Surface_V1)
	}
	next_gen, _, ok_e := eye.eyes_compile_or_reuse(&coord.registry, coord.profile, coord.rules[:], &coord.rule_arena, coord.scope_cfg, nil, 1)
	if !ok_e { fmt.eprintln("eyes compile failed"); return }
	eye.generation_destroy(&coord.eyes_gen)
	coord.eyes_gen = next_gen
	coord.has_eyes_gen = true

	// Build 1,000 documents (~16 MiB total); docs 993..1000 start empty of matches for alias wakeup
	docs := make([]string, NUM_DOCS)
	defer { for d in docs do delete(d); delete(docs) }
	wake_words := [5]string{"zephyrusgate", "lunarchrono", "obsidianspear", "solarisbeacon", "crimsonforge"}
	exp_bufs := make([]string, NUM_DOCS); defer { for e in exp_bufs do delete(e); delete(exp_bufs) }
	muts := make([]ing.Source_Mutation, NUM_DOCS); defer delete(muts)
	exp_slices := make([][1]string, NUM_DOCS); defer delete(exp_slices)
	tgt_slices := make([][1]u32, NUM_DOCS); defer delete(tgt_slices)

	total_raw_bytes: u64 = 0
	for i in 0 ..< NUM_DOCS {
		pid := u32(i + 1)
		is_empty := pid > 992
		ww := wake_words[i % 5]
		docs[i] = build_16kb_doc(int(pid), lex_keys[i % 100], is_empty, ww)
		total_raw_bytes += u64(len(docs[i]))
		exp_bufs[i] = fmt.aprintf("mod_%d::entry", pid)
		exp_slices[i][0] = exp_bufs[i]
		tgt_slices[i][0] = u32((i + 1) % 992 + 1)
		muts[i] = ing.Source_Mutation{
			part_id = pid, source_id = ing.Source_Mutation{}.source_id + auto_cast pid,
			raw_bytes = transmute([]u8)docs[i], domain = .Code_Symbol, acl_mask = 0x1,
			export_names = exp_slices[i][:] if !is_empty else nil,
			call_targets = tgt_slices[i][:] if !is_empty else nil,
		}
	}

	// ── I1: Cold End-to-End Ingest (1,000 docs / ~16 MiB + 200k lexicon + 32 rules + PHGX01) ──
	t1 := time.tick_now()
	_, err1 := ing.ingest_apply_mutations(coord, muts)
	v_i1, _ := ing.acquire_reader_cohort(coord, .Latest_Coherent)
	phgx_wire := grp.phgx_to_bytes(&v_i1.graph, v_i1.meta.manifest_blake3)
	ing.release_reader_cohort(v_i1)
	i1_cold_ms := time.duration_milliseconds(time.tick_since(t1))
	phgx_len := len(phgx_wire)
	delete(phgx_wire)
	if err1 != .Ok { fmt.eprintln("i1 err"); return }

	// ── I2: Incremental 12-Doc Edit (mixed whitespace, body-local, export/cross-doc) ──
	edit12 := make([]ing.Source_Mutation, 12); defer delete(edit12)
	e12_strs := make([]string, 12); defer { for s in e12_strs do delete(s); delete(e12_strs) }
	for j in 0 ..< 12 {
		pid := u32(j * 40 + 5)
		orig := docs[pid - 1]
		if j < 4 {
			e12_strs[j] = fmt.aprintf("   %s", orig) // Whitespace_Offset_Only
		} else {
			e12_strs[j] = fmt.aprintf("## Edited %d\n\n%s", j, orig[15:]) // Body_Local with edit hint!
		}
		edit12[j] = ing.Source_Mutation{
			part_id = pid, source_id = auto_cast pid,
			raw_bytes = transmute([]u8)e12_strs[j], domain = .Code_Symbol, acl_mask = 0x1,
			export_names = exp_slices[pid - 1][:],
			call_targets = tgt_slices[pid - 1][:],
			has_edit_hint = j >= 4,
			edit_start = 0, edit_old_end = 15, edit_new_len = u32(12),
		}
	}
	t2 := time.tick_now()
	pl2, err2 := ing.ingest_apply_mutations(coord, edit12)
	i2_inc_ms := time.duration_milliseconds(time.tick_since(t2))
	if err2 != .Ok || pl2.untouched_partitions != 988 {
		fmt.eprintf("i2 unexpected untouched=%d err=%v\n", pl2.untouched_partitions, err2)
		return
	}

	// ── I3: Empty-Doc Alias Wakeup (5 new aliases waking 8 empty docs inside 1k corpus) ──
	amuts: [5]ing.Alias_Mutation
	for k in 0 ..< 5 {
		amuts[k] = ing.Alias_Mutation{slot = eye.Entity_Slot(k), surface = wake_words[k]}
	}
	t3 := time.tick_now()
	pl3, err3 := ing.ingest_apply_mutations(coord, nil, amuts[:])
	i3_wakeup_ms := time.duration_milliseconds(time.tick_since(t3))
	if err3 != .Ok || pl3.empty_doc_alias_wakeups != 8 {
		fmt.eprintf("i3 wakeups=%d err=%v\n", pl3.empty_doc_alias_wakeups, err3)
		return
	}

	// ── I4: Whitespace/Offset-Only Edit on 12 Documents (0 downstream invalidations) ──
	ws12 := make([]ing.Source_Mutation, 12); defer delete(ws12)
	ws_strs := make([]string, 12); defer { for s in ws_strs do delete(s); delete(ws_strs) }
	for j in 0 ..< 12 {
		pid := u32(j * 40 + 5)
		ws_strs[j] = fmt.aprintf("  %s", e12_strs[j])
		ws12[j] = ing.Source_Mutation{
			part_id = pid, source_id = auto_cast pid,
			raw_bytes = transmute([]u8)ws_strs[j], domain = .Code_Symbol, acl_mask = 0x1,
			export_names = exp_slices[pid - 1][:],
			call_targets = tgt_slices[pid - 1][:],
		}
	}
	t4 := time.tick_now()
	pl4, _ := ing.ingest_apply_mutations(coord, ws12)
	i4_ws_ms := time.duration_milliseconds(time.tick_since(t4))
	if pl4.positive_propagations != 0 || pl4.negative_propagations != 0 {
		fmt.eprintln("i4 had unexpected propagations")
		return
	}

	// ── I5: No-Op Steady State (0 allocs, sub-millisecond short-circuit) ──
	// Warm once on same ws12 unchanged batch, then count allocations!
	_, _ = ing.ingest_apply_mutations(coord, ws12)
	cstate := Counting_State{backing = context.allocator}
	old_alloc := context.allocator
	context.allocator = mem.Allocator{procedure = bench_counting_proc, data = &cstate}
	t5 := time.tick_now()
	pl5, _ := ing.ingest_apply_mutations(coord, ws12)
	i5_noop_ms := time.duration_milliseconds(time.tick_since(t5))
	context.allocator = old_alloc

	fmt.printf(
		"{{\"docs\":%d,\"raw_bytes\":%d,\"lexicon\":%d,\"phgx_bytes\":%d,\"i1_cold_ms\":%.3f,\"i2_inc_ms\":%.3f,\"i2_untouched\":%d,\"i3_wakeup_ms\":%.3f,\"i3_wakeups\":%d,\"i4_ws_ms\":%.3f,\"i4_ws_skipped\":%d,\"i5_noop_ms\":%.3f,\"i5_noop_allocs\":%d,\"i5_noop_bytes\":%d,\"i5_noop_skipped\":%d}}\n",
		NUM_DOCS, total_raw_bytes, LEX_SURFS, phgx_len,
		i1_cold_ms,
		i2_inc_ms, pl2.untouched_partitions,
		i3_wakeup_ms, pl3.empty_doc_alias_wakeups,
		i4_ws_ms, pl4.whitespace_only_skipped,
		i5_noop_ms, cstate.allocs + cstate.reallocs, cstate.bytes, pl5.noop_skipped,
	)
}
