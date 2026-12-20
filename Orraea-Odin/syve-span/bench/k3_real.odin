package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:slice"
import ph "../../pharos-substrate/src"
import sp "../src"

Long_Section :: struct {
	section_id: string,
	text: string,
}

Long_Sections :: struct {
	sections: []Long_Section,
}

whitespace_words :: proc(text: string) -> int {
	count := 0
	in_word := false
	for b in text {
		space := b == ' ' || b == '\t' || b == '\r' || b == '\n'
		if !space && !in_word do count += 1
		in_word = !space
	}
	return count
}

main :: proc() {
	path := "C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\fob-v4\\bench-dev\\LONGPROSE_DEV_V01_SECTIONS.json"
	bytes, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		fmt.eprintln("read_failed: ", err)
		os.exit(2)
	}
	defer delete(bytes)
	data: Long_Sections
	if json.unmarshal(bytes, &data) != nil {
		fmt.eprintln("json_unmarshal_failed")
		os.exit(3)
	}
	defer delete(data.sections)

	st := ph.source_table_init()
	defer ph.source_table_destroy(&st)
	sc := ph.substrate_scratch_init()
	defer ph.substrate_scratch_destroy(&sc)
	sub := ph.structural_substrate_init()
	defer ph.structural_substrate_destroy(&sub)
	word_counts := make([dynamic]int, 0, len(data.sections))
	defer delete(word_counts)
	long_quantum_sections := 0
	quantum_histogram: [sp.MAX_QUANTA + 1]int
	for section, i in data.sections {
		append(&word_counts, whitespace_words(section.text))
		rev, _, ok := ph.source_put_revision(&st, ph.Source_Id(i + 1), transmute([]u8)section.text)
		if !ok {
			fmt.eprintln("source_insert_failed: ", section.section_id)
			os.exit(4)
		}
		h := ph.Text_Handle{rev_id = rev, start_byte = 0, end_byte = u32(len(section.text))}
		bounds, status := sp.build_local_quanta(&st, h, &sc, &sub, sp.MAX_QUANTA)
		if status != .Ok {
			delete(bounds)
			fmt.eprintln("quantum_build_failed: ", section.section_id, " status=", status)
			os.exit(5)
		}
		q := min(len(bounds), sp.MAX_QUANTA)
		quantum_histogram[q] += 1
		if q >= 3 do long_quantum_sections += 1
		delete(bounds)
	}
	slice.sort(word_counts[:])
	n := len(word_counts)
	median := 0 if n == 0 else word_counts[n/2]
	p90 := 0 if n == 0 else word_counts[(9*n+9)/10-1]
	minimum := 0 if n == 0 else word_counts[0]
	maximum := 0 if n == 0 else word_counts[n-1]
	fraction := f64(long_quantum_sections) / f64(max(1, n))
	fmt.print("{\"source\":\"LONGPROSE_DEV_V01_SECTIONS.json\",\"sections\":", n)
	fmt.print(",\"whitespace_words_min\":", minimum)
	fmt.print(",\"whitespace_words_median\":", median)
	fmt.print(",\"whitespace_words_p90\":", p90)
	fmt.print(",\"whitespace_words_max\":", maximum)
	fmt.print(",\"pharos_q_ge_3\":", long_quantum_sections)
	fmt.print(",\"pharos_q_ge_3_fraction\":", fraction)
	fmt.print(",\"quantum_histogram\":[")
	for count, q in quantum_histogram {
		if q > 0 do fmt.print(",")
		fmt.print(count)
	}
	fmt.println("]}")
}
