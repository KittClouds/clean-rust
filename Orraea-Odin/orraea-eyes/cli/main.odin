package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import ar "../eye_arith"
import cc "../chiasma_core"

MAX_ROW_DIM :: 768

parse_u32_field :: proc (text: string, base: int) -> (u32, bool) {
	value, ok := strconv.parse_uint(text, base)
	if !ok || u64(value) > u64(0xffff_ffff) {
		return 0, false
	}
	return u32(value), true
}

parse_int_field :: proc (text: string) -> (int, bool) {
	return strconv.parse_int(text, 10)
}

parse_bits_list :: proc (text: string, out: []u32) -> (int, bool) {
	if len(text) == 0 {
		return 0, true
	}
	count := 0
	remaining := text
	for token in strings.split_iterator(&remaining, ",") {
		if count >= len(out) {
			return 0, false
		}
		value, ok := parse_u32_field(token, 16)
		if !ok {
			return 0, false
		}
		out[count] = value
		count += 1
	}
	return count, true
}

split_pair :: proc "contextless" (text: string) -> (string, string, bool) {
	for i := 0; i < len(text); i += 1 {
		if text[i] == ':' {
			return text[:i], text[i+1:], true
		}
	}
	return "", "", false
}

apply_fixture_edits :: proc (text: string, base: []u32, output: []u32) -> (int, bool) {
	for i := 0; i < len(base); i += 1 {
		output[i] = base[i]
	}
	if len(text) == 0 {
		return 0, true
	}
	count := 0
	previous := -1
	remaining := text
	for pair in strings.split_iterator(&remaining, ",") {
		index_text, value_text, ok := split_pair(pair)
		if !ok {
			return 0, false
		}
		index, index_ok := parse_int_field(index_text)
		value, value_ok := parse_u32_field(value_text, 16)
		if !index_ok || !value_ok || index <= previous || index < 0 || index >= len(base) || count >= len(base) {
			return 0, false
		}
		if base[index] == value {
			return 0, false
		}
		output[index] = value
		previous = index
		count += 1
	}
	return count, true
}

append_row :: proc (builder: ^strings.Builder, population: string, case_id, dimension: int, before, after: ar.Fixed_640) {
	before_hex := ar.fixed_hex(before)
	after_hex := ar.fixed_hex(after)
	defer delete(before_hex)
	defer delete(after_hex)
	fmt.sbprintf(builder, "E0_ROW\t%s\t%d\t%d\t%s\t%08x\t%s\t%08x\n",
		population, case_id, dimension, before_hex, ar.round_to_f32_bits(before), after_hex, ar.round_to_f32_bits(after))
}

write_i64_csv :: proc (builder: ^strings.Builder, values: []i64, count: int) {
	for value, index in values[:count] {
		if index > 0 {
			strings.write_byte(builder, ',')
		}
		fmt.sbprintf(builder, "%d", value)
	}
}

write_f64_csv :: proc (builder: ^strings.Builder, values: []f64, count: int) {
	for value, index in values[:count] {
		if index > 0 {
			strings.write_byte(builder, ',')
		}
		fmt.sbprintf(builder, "%.17g", value)
	}
}

write_bool :: proc (builder: ^strings.Builder, value: bool) {
	if value {
		strings.write_byte(builder, '1')
	} else {
		strings.write_byte(builder, '0')
	}
}

write_core_evidence :: proc (output_path: string) -> bool {
	builder: strings.Builder
	strings.builder_init(&builder)
	defer strings.builder_destroy(&builder)
	dimensions := [5]int{2, 4, 8, 16, 32}
	for dimension in dimensions {
		z := cc.Micro_Zonotope{count = u8(dimension)}
		for i := 0; i < dimension; i += 1 {
			z.generators[i] = f64(int((i*17+dimension*3)%31)-15) / 64
		}
		bound, bound_err := cc.zonotope_gap_lower_batch4(z)
		if bound_err != .None {
			return false
		}
		fmt.sbprintf(&builder, "ZONOTOPE\t%d\t", dimension)
		write_f64_csv(&builder, z.generators[:], dimension)
		fmt.sbprintf(&builder, "\t%.17g\n", bound)
		coefficients: [cc.MAX_OBSERVATIONS]f64
		radii: [cc.MAX_OBSERVATIONS]f64
		for i := 0; i < dimension; i += 1 {
			coefficients[i] = f64(int(i%9)-4) / 8
			radii[i] = f64((i%5)+1) / 16
		}
		support, support_err := cc.rectangular_support_radius(coefficients[:dimension], radii[:dimension])
		if support_err != .None {
			return false
		}
		fmt.sbprintf(&builder, "SUPPORT\t%d\t", dimension)
		write_f64_csv(&builder, coefficients[:], dimension)
		strings.write_byte(&builder, '\t')
		write_f64_csv(&builder, radii[:], dimension)
		fmt.sbprintf(&builder, "\t%.17g\n", support)
	}
	r := cc.run_e0_core_gate()
	fmt.sbprintf(&builder, "CORE\t")
	write_bool(&builder, r.pass)
	fmt.sbprintf(&builder, "\t%d\t%d\t", r.endpoint_cases, r.endpoint_violations)
	write_bool(&builder, r.oscillation_exact); strings.write_byte(&builder, '\t')
	write_bool(&builder, r.missing_anchor_refused); strings.write_byte(&builder, '\t')
	write_bool(&builder, r.revoked_anchor_refused); strings.write_byte(&builder, '\t')
	write_bool(&builder, r.fresh_suffix_zero); strings.write_byte(&builder, '\t')
	write_bool(&builder, r.opposing_sensitivity_not_cancelled)
	fmt.sbprintf(&builder, "\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t", r.corner_cases, r.corner_violations,
		r.boundary_violations, r.farkas_cases, r.farkas_valid, r.corruptions, r.corruptions_refused)
	write_bool(&builder, r.disjoint_hull_refused)
	fmt.sbprintf(&builder, "\t%d\t%d\t%d\t%d\n", r.lens_guard_cases, r.lens_guard_refused,
		r.lens_collapse_cases, r.lens_collapse_refused)
	output := strings.to_string(builder)
	write_err := os.write_entire_file(output_path, output)
	return write_err == nil && r.pass
}

write_farkas_dataset :: proc (output_path: string) -> bool {
	builder: strings.Builder
	strings.builder_init(&builder)
	defer strings.builder_destroy(&builder)
	rows := 0
	valid_certificates := 0
	corruptions := 0
	corruptions_refused := 0
	for case_id := 0; case_id < 256; case_id += 1 {
		dimension := 2
		if (case_id & 1) != 0 {
			dimension = 4
		}
		left_poly, left_empty, left_empty_cert,
			right_poly, right_empty, right_empty_cert,
			left_support, right_support := cc.make_union_case(case_id, dimension)
			objective := left_support.objective
			left_lo: [cc.FARKAS_MAX_DIMENSIONS]i64
			left_hi: [cc.FARKAS_MAX_DIMENSIONS]i64
			right_lo: [cc.FARKAS_MAX_DIMENSIONS]i64
			right_hi: [cc.FARKAS_MAX_DIMENSIONS]i64
			for j := 0; j < dimension; j += 1 {
				left_lo[j] = -left_empty.b[2*j+1]
				left_hi[j] = left_empty.b[2*j]
				right_lo[j] = -right_empty.b[2*j+1]
				right_hi[j] = right_empty.b[2*j]
			}
			valid := [4]bool{
				cc.farkas_verify(left_empty, left_empty_cert) == .None,
				cc.farkas_verify(right_empty, right_empty_cert) == .None,
				cc.farkas_verify(left_poly, left_support) == .None,
				cc.farkas_verify(right_poly, right_support) == .None,
			}
			for accepted in valid {
				if accepted {
					valid_certificates += 1
				}
			}
			bad := left_support
			bad.multipliers[0] = -1
			refused: [5]bool
			refused[0] = cc.farkas_verify(left_poly, bad) != .None
			bad = left_support
			bad.objective[0] += 1
			refused[1] = cc.farkas_verify(left_poly, bad) != .None
			bad = left_support
			bad.bound -= 1
			refused[2] = cc.farkas_verify(left_poly, bad) != .None
			bad = left_support
			bad.kind = .Empty
			refused[3] = cc.farkas_verify(left_poly, bad) != .None
			bad = left_support
			for i := 0; i < int(bad.constraint_count); i += 1 {
				bad.multipliers[i] = 0
			}
			refused[4] = cc.farkas_verify(left_poly, bad) != .None
			for rejected in refused {
				if rejected {
					corruptions_refused += 1
				}
			}
			corruptions += len(refused)
			fmt.sbprintf(&builder, "FARKAS_ROW\t%d\t%d\t", case_id, dimension)
			write_i64_csv(&builder, left_lo[:], dimension); strings.write_byte(&builder, '\t')
			write_i64_csv(&builder, left_hi[:], dimension); strings.write_byte(&builder, '\t')
			write_i64_csv(&builder, right_lo[:], dimension); strings.write_byte(&builder, '\t')
			write_i64_csv(&builder, right_hi[:], dimension); strings.write_byte(&builder, '\t')
			write_i64_csv(&builder, objective[:], dimension); strings.write_byte(&builder, '\t')
			write_i64_csv(&builder, left_empty_cert.multipliers[:], int(left_empty_cert.constraint_count)); strings.write_byte(&builder, '\t')
			fmt.sbprintf(&builder, "%d\t", left_empty_cert.bound)
			write_i64_csv(&builder, right_empty_cert.multipliers[:], int(right_empty_cert.constraint_count)); strings.write_byte(&builder, '\t')
			fmt.sbprintf(&builder, "%d\t", right_empty_cert.bound)
			write_i64_csv(&builder, left_support.multipliers[:], int(left_support.constraint_count)); strings.write_byte(&builder, '\t')
			fmt.sbprintf(&builder, "%d\t", left_support.bound)
			write_i64_csv(&builder, right_support.multipliers[:], int(right_support.constraint_count)); strings.write_byte(&builder, '\t')
			fmt.sbprintf(&builder, "%d\t", right_support.bound)
			for rejected, index in refused {
				if index > 0 {
					strings.write_byte(&builder, ',')
				}
				strings.write_byte(&builder, rejected ? '1' : '0')
			}
			strings.write_byte(&builder, '\n')
			rows += 1
	}
	fmt.sbprintf(&builder, "FARKAS_END\t%d\t%d\t%d\t%d\n", rows, valid_certificates, corruptions, corruptions_refused)
	output := strings.to_string(builder)
	write_err := os.write_entire_file(output_path, output)
	return write_err == nil && rows == 256 && valid_certificates == 1_024 && corruptions == 1_280 && corruptions_refused == 1_280
}

process_fixture :: proc (raw: []byte, builder: ^strings.Builder) -> (int, int) {
	text := transmute(string)raw
	rows := 0
	malformed := 0
	for line in strings.split_iterator(&text, "\n") {
		if len(line) == 0 {
			continue
		}
		fields: [7]string
		field_count := 0
		line_remaining := line
		for field in strings.split_iterator(&line_remaining, "|") {
			if field_count >= len(fields) {
				field_count += 1
				break
			}
			fields[field_count] = field
			field_count += 1
		}
		if field_count != 7 {
			malformed += 1
			continue
		}
		case_id, case_ok := parse_int_field(fields[1])
		dimension, dim_ok := parse_int_field(fields[2])
		if !case_ok || !dim_ok || dimension < 1 || dimension > MAX_ROW_DIM {
			malformed += 1
			continue
		}
		q: [MAX_ROW_DIM]u32
		x: [MAX_ROW_DIM]u32
		q_after: [MAX_ROW_DIM]u32
		x_after: [MAX_ROW_DIM]u32
		q_count, q_ok := parse_bits_list(fields[3], q[:dimension])
		x_count, x_ok := parse_bits_list(fields[4], x[:dimension])
		if !q_ok || !x_ok || q_count != dimension || x_count != dimension {
			malformed += 1
			continue
		}
		_, qe_ok := apply_fixture_edits(fields[5], q[:dimension], q_after[:dimension])
		_, xe_ok := apply_fixture_edits(fields[6], x[:dimension], x_after[:dimension])
		if !qe_ok || !xe_ok {
			malformed += 1
			continue
		}
		before, before_err := ar.dot_f32_bits(q[:dimension], x[:dimension])
		after, after_err := ar.dot_f32_bits(q_after[:dimension], x_after[:dimension])
		if before_err != .None || after_err != .None {
			malformed += 1
			continue
		}
		append_row(builder, fields[0], case_id, dimension, before, after)
		rows += 1
	}
	return rows, malformed
}

main :: proc() {
	if len(os.args) == 3 && os.args[1] == "--core" {
		if !write_core_evidence(os.args[2]) {
			fmt.eprintln("E0 core evidence generation failed")
			os.exit(1)
		}
		fmt.println("E0 core evidence generated")
		return
	}
	if len(os.args) == 3 && os.args[1] == "--farkas" {
		if !write_farkas_dataset(os.args[2]) {
			fmt.eprintln("Farkas dataset generation or candidate verification failed")
			os.exit(1)
		}
		fmt.println("Farkas rows, certificates, and corruption controls passed")
		return
	}
	if len(os.args) != 3 {
		fmt.eprintln("usage: e0-candidate <fixture.tsv> <output.tsv>")
		os.exit(2)
	}
	raw, read_err := os.read_entire_file(os.args[1], context.allocator)
	if read_err != nil {
		fmt.eprintln("fixture read failed: %v", read_err)
		os.exit(2)
	}
	defer delete(raw)
	builder: strings.Builder
	strings.builder_init(&builder)
	defer strings.builder_destroy(&builder)
	rows, malformed := process_fixture(raw, &builder)
	if malformed != 0 || rows != 48 {
		fmt.eprintln("fixture shape refused: rows=%d malformed=%d", rows, malformed)
		os.exit(1)
	}
	output := strings.to_string(builder)
	write_err := os.write_entire_file(os.args[2], output)
	if write_err != nil {
		fmt.eprintln("result write failed: %v", write_err)
		os.exit(2)
	}
	fmt.println("rows", rows, "malformed", malformed)
}
