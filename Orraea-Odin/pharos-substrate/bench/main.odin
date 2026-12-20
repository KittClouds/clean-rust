package pharos_substrate_bench

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import ps "../src"

build_fixture :: proc(chapters, paras_per_ch: int) -> string {
	sb := strings.builder_make(0, chapters * paras_per_ch * 220)
	for ch in 0 ..< chapters {
		fmt.sbprintf(&sb, "## Chapter %d: Harbor Elan\n\n", ch + 1)
		for p in 0 ..< paras_per_ch {
			fmt.sbprintf(&sb,
				"Paragraph %d in cafe section. \"Aella, wait,\" Dr. Kai trusted Rowan before dawn because the treaty held [%d]. Meanwhile the guild carried a crystal elixir across the district in 2026. She is member of the silver order and arrived at the harbor.\n\n",
				p, (p % 9) + 1,
			)
		}
	}
	return strings.to_string(sb)
}

build_mentions_from_text :: proc(bytes: []u8) -> ([]ps.External_Mention, []ps.External_Hint) {
	mentions := make([dynamic]ps.External_Mention, 0, 256)
	hints := make([dynamic]ps.External_Hint, 0, 256)
	target := transmute([]u8)string("Aella")
	id: u64 = 1
	i := 0
	sent_est: u32 = 0
	for i + len(target) <= len(bytes) {
		eq := true
		for k in 0 ..< len(target) {
			if bytes[i + k] != target[k] { eq = false; break }
		}
		if eq {
			append(&mentions, ps.External_Mention{
				mention_id     = id,
				start_byte     = u32(i),
				end_byte       = u32(i + len(target)),
				sentence_index = sent_est,
				kind           = 0,
			})
			append(&hints, ps.External_Hint{
				hint_id        = u32(id),
				kind           = .Entity_Pair,
				start_byte     = u32(i),
				end_byte       = u32(i + len(target)),
				sentence_start = sent_est,
				sentence_end   = sent_est + 1,
			})
			id += 1
			i += len(target)
		} else {
			if bytes[i] == '.' || bytes[i] == '!' do sent_est += 1
			i += 1
		}
	}
	return mentions[:], hints[:]
}

median_f64 :: proc(v: []f64) -> f64 {
	c := make([]f64, len(v), context.temp_allocator)
	copy(c, v)
	slice.sort(c)
	return c[len(c) / 2]
}

main :: proc() {
	workload := "P1_narrative_64kb"
	if len(os.args) >= 2 do workload = os.args[1]
	iters := 5
	if len(os.args) >= 3 {
		if v, ok := strconv.parse_int(os.args[2]); ok && v > 0 do iters = v
	}

	text: string
	switch workload {
	case "P1_narrative_64kb":
		text = build_fixture(8, 36)
	case "P2_heavy_256kb":
		text = build_fixture(16, 65)
	case:
		fmt.eprintfln("Unknown workload: %s", workload)
		os.exit(2)
	}
	defer delete(text)

	bytes := transmute([]u8)text
	mentions, hints := build_mentions_from_text(bytes)
	defer delete(mentions)
	defer delete(hints)

	st := ps.source_table_init(); defer ps.source_table_destroy(&st)
	rev, _, ok := ps.source_put_revision(&st, 1, bytes)
	assert(ok)

	sc := ps.substrate_scratch_init(); defer ps.substrate_scratch_destroy(&sc)
	sub := ps.structural_substrate_init(); defer ps.structural_substrate_destroy(&sub)
	part_set := ps.partition_set_init(); defer ps.partition_set_destroy(&part_set)
	ov := ps.overlay_init(); defer ps.overlay_destroy(&ov)
	dfa := ps.lens_automaton_init(); defer ps.lens_automaton_destroy(&dfa)
	lres := ps.lens_result_init(); defer ps.lens_result_destroy(&lres)

	// Warmup
	ps.parse_structural_substrate(&st, rev, ps.DEFAULT_CHUNKER_CONFIG, &sc, &sub)
	ps.partition_document_core_halo(&st, rev, &sub, ps.DEFAULT_PARTITION_CONFIG, &part_set)
	ps.build_lens_chunks(&dfa, &st, &sub, mentions, nil, hints, nil, ps.DEFAULT_LENS_CONFIG, &sc, &lres)
	ps.overlay_build(&sub, &ov, &part_set, &lres)

	struct_ms := make([]f64, iters); defer delete(struct_ms)
	lens_ms := make([]f64, iters); defer delete(lens_ms)
	part_ms := make([]f64, iters); defer delete(part_ms)
	total_ms := make([]f64, iters); defer delete(total_ms)

	for i in 0 ..< iters {
		t0 := time.tick_now()
		ps.parse_structural_substrate(&st, rev, ps.DEFAULT_CHUNKER_CONFIG, &sc, &sub)
		t1 := time.tick_now()
		ps.partition_document_core_halo(&st, rev, &sub, ps.DEFAULT_PARTITION_CONFIG, &part_set)
		t2 := time.tick_now()
		ps.build_lens_chunks(&dfa, &st, &sub, mentions, nil, hints, nil, ps.DEFAULT_LENS_CONFIG, &sc, &lres)
		ps.overlay_build(&sub, &ov, &part_set, &lres)
		t3 := time.tick_now()

		struct_ms[i] = time.duration_milliseconds(time.tick_diff(t0, t1))
		part_ms[i] = time.duration_milliseconds(time.tick_diff(t1, t2))
		lens_ms[i] = time.duration_milliseconds(time.tick_diff(t2, t3))
		total_ms[i] = time.duration_milliseconds(time.tick_diff(t0, t3))
	}

	fmt.print("{")
	fmt.printf("\"engine\":\"odin_pharos_substrate\",\"workload\":\"%s\",\"bytes\":%d,\"sentences\":%d,\"paragraphs\":%d,\"chapters\":%d,\"base_chunks\":%d,\"partitions\":%d,\"part_uncovered_bytes\":%d,\"lens_chunks\":%d,\"struct_median_ms\":%.6f,\"part_median_ms\":%.6f,\"lens_median_ms\":%.6f,\"total_median_ms\":%.6f",
		workload,
		len(bytes),
		len(sub.sentences),
		len(sub.paragraphs),
		len(sub.chapters),
		len(sub.base_chunks),
		len(part_set.partitions),
		part_set.uncovered_bytes,
		len(lres.chunks),
		median_f64(struct_ms),
		median_f64(part_ms),
		median_f64(lens_ms),
		median_f64(total_ms),
	)
	fmt.println("}")
}
