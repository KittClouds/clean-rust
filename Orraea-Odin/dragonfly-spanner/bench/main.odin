package dragonfly_spanner_bench

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:time"
import ds "../src"

Prng :: struct {
	state: u64,
}

prng_next :: proc(p: ^Prng) -> u64 {
	p.state += 0x9e3779b97f4a7c15
	z := p.state
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

prng_range :: proc(p: ^Prng, n: u32) -> u32 {
	return u32(prng_next(p) % u64(n))
}

fnv_mix_u64 :: #force_inline proc "contextless" (h: ^u64, v: u64) {
	h^ ~= v
	h^ *= 0x100000001b3
}

matches_checksum :: proc(m: ^ds.Matches) -> u64 {
	h: u64 = 0xcbf29ce484222325
	n := ds.matches_len(m)
	fnv_mix_u64(&h, u64(n))
	for i in 0 ..< n {
		mv := ds.matches_get(m, i)
		fnv_mix_u64(&h, u64(mv.rule))
		fnv_mix_u64(&h, u64(mv.region))
		fnv_mix_u64(&h, u64(mv.token_start))
		fnv_mix_u64(&h, u64(mv.token_end))
		fnv_mix_u64(&h, u64(mv.byte_start))
		fnv_mix_u64(&h, u64(mv.byte_end))
		fnv_mix_u64(&h, u64(len(mv.captures)))
		for c in mv.captures {
			if !c.has_value {
				fnv_mix_u64(&h, 0)
			} else {
				fnv_mix_u64(&h, 1)
				fnv_mix_u64(&h, u64(c.token_start))
				fnv_mix_u64(&h, u64(c.token_end))
				fnv_mix_u64(&h, u64(c.byte_start))
				fnv_mix_u64(&h, u64(c.byte_end))
			}
		}
	}
	return h
}

build_regions :: proc(n: int) -> []ds.Region {
	regs := make([]ds.Region, 20)
	step := n / 20
	for i in 0 ..< 20 {
		first := u32(i * step)
		end := u32(n) if i == 19 else u32((i + 1) * step)
		regs[i] = ds.Region{first = first, end = end}
	}
	return regs
}

gen_w1_sparse :: proc(arena: ^ds.Pattern_Arena) -> ([]ds.Rule, []ds.Token, []ds.Region, ds.Scope_Config) {
	rules := make([]ds.Rule, 64)
	for r in u32(0) ..< 64 {
		pat: ds.Pat_Id
		if r % 2 == 0 {
			pat = ds.pat_seq(arena, []ds.Pat_Id{
				ds.pat_class(arena, u8(r % 16)),
				ds.pat_gap(arena, 0, 2),
				ds.pat_literal(arena, 1000 + r),
				ds.pat_class(arena, u8((r + 1) % 16)),
			})
		} else {
			pat = ds.pat_seq(arena, []ds.Pat_Id{
				ds.pat_capture(arena, 0, ds.pat_repeat(arena, ds.pat_class(arena, u8(r % 16)), 1, 2)),
				ds.pat_literal(arena, 2000 + r),
				ds.pat_capture(arena, 1, ds.pat_repeat(arena, ds.pat_class(arena, u8((r + 3) % 16)), 1, 2)),
			})
		}
		rules[r] = ds.Rule{id = r, pattern = pat}
	}

	n := 200_000
	rng := Prng{state = 0xa008000100000001}
	tokens := make([]ds.Token, n)
	cursor: u32 = 0
	for i in 0 ..< n {
		w := 2 + prng_range(&rng, 6)
		id := prng_range(&rng, 500)
		classes := (u64(1) << prng_range(&rng, 16)) | (u64(1) << prng_range(&rng, 16))
		if i % 200 == 100 {
			r := u32((i / 200) % 64)
			id = 1000 + r if r % 2 == 0 else 2000 + r
			classes = u64(1) << (r % 16)
		}
		tokens[i] = ds.Token{id = id, start = cursor, end = cursor + w, classes = classes}
		cursor += w + 1
	}
	return rules, tokens, build_regions(n), {}
}

gen_w2_capture_heavy :: proc(arena: ^ds.Pattern_Arena) -> ([]ds.Rule, []ds.Token, []ds.Region, ds.Scope_Config) {
	rules := make([]ds.Rule, 8)
	for r in u32(0) ..< 8 {
		pat := ds.pat_seq(arena, []ds.Pat_Id{
			ds.pat_capture(arena, 0, ds.pat_repeat(arena, ds.pat_class(arena, u8(r)), 1, 4)),
			ds.pat_literal(arena, 500 + r),
			ds.pat_capture(arena, 1, ds.pat_repeat(arena, ds.pat_class(arena, u8(r + 8)), 1, 4)),
		})
		rules[r] = ds.Rule{id = r, pattern = pat}
	}

	n := 200_000
	rng := Prng{state = 0xa008000200000002}
	tokens := make([]ds.Token, n)
	cursor: u32 = 0
	for i in 0 ..< n {
		w := 2 + prng_range(&rng, 5)
		phase := i % 10
		cluster := u32((i / 10) % 8)
		id: u32
		classes: u64
		switch phase {
		case 1, 2:
			id = 10 + cluster
			classes = u64(1) << cluster
		case 3:
			id = 500 + cluster
			classes = 0
		case 4, 5:
			id = 20 + cluster
			classes = u64(1) << (cluster + 8)
		case:
			id = prng_range(&rng, 400)
			classes = u64(1) << (20 + prng_range(&rng, 12))
		}
		tokens[i] = ds.Token{id = id, start = cursor, end = cursor + w, classes = classes}
		cursor += w + 1
	}
	return rules, tokens, build_regions(n), {}
}

gen_w3_capture_free :: proc(arena: ^ds.Pattern_Arena) -> ([]ds.Rule, []ds.Token, []ds.Region, ds.Scope_Config) {
	rules := make([]ds.Rule, 32)
	for r in u32(0) ..< 32 {
		pat: ds.Pat_Id
		if r < 16 {
			pat = ds.pat_seq(arena, []ds.Pat_Id{
				ds.pat_class(arena, u8(r % 16)),
				ds.pat_gap(arena, 0, 3),
				ds.pat_literal(arena, 3000 + r),
				ds.pat_optional(arena, ds.pat_class(arena, u8((r + 2) % 16))),
			})
		} else {
			pat = ds.pat_seq(arena, []ds.Pat_Id{
				ds.pat_class(arena, u8(16 + (r % 16))),
				ds.pat_gap(arena, 1, 3),
				ds.pat_class(arena, u8(32 + (r % 16))),
			})
		}
		rules[r] = ds.Rule{id = r, pattern = pat}
	}

	n := 200_000
	rng := Prng{state = 0xa008000300000003}
	tokens := make([]ds.Token, n)
	cursor: u32 = 0
	for i in 0 ..< n {
		w := 2 + prng_range(&rng, 5)
		id := prng_range(&rng, 500)
		classes := u64(1) << prng_range(&rng, 16)
		if i % 25 == 5 {
			r := u32((i / 25) % 16)
			id = 3000 + r
		} else if i % 25 == 12 {
			r := u32((i / 25) % 16)
			classes |= u64(1) << (16 + r)
		} else if i % 25 == 14 {
			r := u32((i / 25) % 16)
			classes |= u64(1) << (32 + r)
		}
		tokens[i] = ds.Token{id = id, start = cursor, end = cursor + w, classes = classes}
		cursor += w + 1
	}
	return rules, tokens, build_regions(n), {}
}

gen_w4_layer2_showcase :: proc(arena: ^ds.Pattern_Arena) -> ([]ds.Rule, []ds.Token, []ds.Region, ds.Scope_Config) {
	OPEN_CLS :: u8(60)
	CLOSE_CLS :: u8(61)
	SEMI_CLS :: u8(62)
	scope_cfg := ds.Scope_Config{enabled = true, open_class = OPEN_CLS, close_class = CLOSE_CLS}

	rules := make([]ds.Rule, 8)
	// Mix VPA Balanced_Skip, Same_Scope, Gap_Without, Unordered, Not_Contains, Bind/Eq
	rules[0] = ds.Rule{id = 0, pattern = ds.pat_seq(arena, []ds.Pat_Id{ds.pat_literal(arena, 801), ds.pat_balanced_skip(arena, 0, 12), ds.pat_literal(arena, 802)})}
	rules[1] = ds.Rule{id = 1, pattern = ds.pat_same_scope(arena, ds.pat_seq(arena, []ds.Pat_Id{ds.pat_literal(arena, 803), ds.pat_gap(arena, 1, 6), ds.pat_literal(arena, 804)}))}
	rules[2] = ds.Rule{id = 2, pattern = ds.pat_seq(arena, []ds.Pat_Id{ds.pat_literal(arena, 805), ds.pat_gap_without(arena, 1, 6, u64(1) << SEMI_CLS), ds.pat_literal(arena, 806)})}
	rules[3] = ds.Rule{id = 3, pattern = ds.pat_unordered(arena, ds.pat_literal(arena, 807), ds.pat_literal(arena, 808), 4, u64(1) << SEMI_CLS)}
	rules[4] = ds.Rule{id = 4, pattern = ds.pat_not_contains(arena, ds.pat_seq(arena, []ds.Pat_Id{ds.pat_literal(arena, 809), ds.pat_gap(arena, 1, 5), ds.pat_literal(arena, 810)}), ds.pat_literal(arena, 899))}
	rules[5] = ds.Rule{id = 5, pattern = ds.pat_seq(arena, []ds.Pat_Id{ds.pat_bind(arena, 0, ds.pat_class(arena, 5)), ds.pat_gap(arena, 1, 3), ds.pat_eq(arena, 0)})}
	rules[6] = ds.Rule{id = 6, pattern = ds.pat_seq(arena, []ds.Pat_Id{ds.pat_bind(arena, 0, ds.pat_class(arena, 6)), ds.pat_gap(arena, 1, 3), ds.pat_neq(arena, 0)})}
	rules[7] = ds.Rule{id = 7, pattern = ds.pat_seq(arena, []ds.Pat_Id{ds.pat_literal(arena, 811), ds.pat_balanced_skip(arena, 1, 8), ds.pat_class(arena, 7)})}

	n := 200_000
	rng := Prng{state = 0xa008000400000004}
	tokens := make([]ds.Token, n)
	cursor: u32 = 0
	for i in 0 ..< n {
		w := 2 + prng_range(&rng, 4)
		id := prng_range(&rng, 300)
		cls := u64(1) << prng_range(&rng, 10)
		switch i % 80 {
		case 0:
			id = 801
		case 1, 3:
			cls |= u64(1) << OPEN_CLS
		case 4, 6:
			cls |= u64(1) << CLOSE_CLS
		case 7:
			id = 802
		case 12:
			id = 803
		case 16:
			id = 804
		case 24:
			id = 805
		case 27:
			id = 806
		case 32:
			id = 807
		case 35:
			id = 808
		case 40:
			id = 809
		case 43:
			id = 810
		case 50:
			id = 777; cls = u64(1) << 5
		case 52:
			id = 777
		case 60:
			id = 778; cls = u64(1) << 6
		case 62:
			id = 779
		case 70:
			id = 811
		case 71:
			cls |= u64(1) << OPEN_CLS
		case 74:
			cls |= u64(1) << CLOSE_CLS
		case 75:
			cls |= u64(1) << 7
		}
		tokens[i] = ds.Token{id = id, start = cursor, end = cursor + w, classes = cls}
		cursor += w + 1
	}
	return rules, tokens, build_regions(n), scope_cfg
}

main :: proc() {
	workload := "W1_sparse"
	if len(os.args) >= 2 do workload = os.args[1]
	iters := 5
	if len(os.args) >= 3 {
		v, ok := strconv.parse_int(os.args[2])
		if ok && v > 0 do iters = v
	}

	arena := ds.pat_arena_init()
	defer ds.pat_arena_destroy(&arena)

	rules: []ds.Rule
	tokens: []ds.Token
	regions: []ds.Region
	scope_cfg: ds.Scope_Config

	switch workload {
	case "W1_sparse":
		rules, tokens, regions, scope_cfg = gen_w1_sparse(&arena)
	case "W2_capture_heavy":
		rules, tokens, regions, scope_cfg = gen_w2_capture_heavy(&arena)
	case "W3_capture_free":
		rules, tokens, regions, scope_cfg = gen_w3_capture_free(&arena)
	case "W4_layer2_showcase":
		rules, tokens, regions, scope_cfg = gen_w4_layer2_showcase(&arena)
	case:
		fmt.eprintfln("Unknown workload: %s", workload)
		os.exit(2)
	}
	defer delete(rules)
	defer delete(tokens)
	defer delete(regions)

	t0 := time.tick_now()
	prog, cerr := ds.compile_program(rules, &arena, ds.DEFAULT_COMPILE_LIMITS, scope_cfg)
	compile_ms := time.duration_milliseconds(time.tick_since(t0))
	if cerr.status != .Ok {
		fmt.eprintfln("Compile error: %v", cerr)
		os.exit(1)
	}
	defer ds.program_destroy(&prog)

	inp := ds.Prepared_Input{
		tokens        = tokens,
		regions       = regions,
		normalization = 1,
		generation    = 1,
	}
	sc := ds.scratch_init()
	defer ds.scratch_destroy(&sc)
	matches := ds.matches_init()
	defer ds.matches_destroy(&matches)

	tw0 := time.tick_now()
	serr := ds.scan(&prog, &inp, &sc, &matches)
	warmup_ms := time.duration_milliseconds(time.tick_since(tw0))
	if serr.status != .Ok {
		fmt.eprintfln("Warmup scan error: %v", serr)
		os.exit(1)
	}
	count := ds.matches_len(&matches)
	csum := matches_checksum(&matches)
	if len(os.args) >= 4 && os.args[3] == "--dump" {
		for idx in 0 ..< min(5, count) {
			mv := ds.matches_get(&matches, idx)
			fmt.eprintfln("ODIN M[%d]: (%d, %d, %d, %d, %d, %d, %d)", idx, mv.rule, mv.region, mv.token_start, mv.token_end, mv.byte_start, mv.byte_end, len(mv.captures))
		}
	}

	samples := make([]f64, iters)
	defer delete(samples)
	for i in 0 ..< iters {
		ts := time.tick_now()
		serr = ds.scan(&prog, &inp, &sc, &matches)
		ms := time.duration_milliseconds(time.tick_since(ts))
		assert(serr.status == .Ok)
		assert(ds.matches_len(&matches) == count)
		assert(matches_checksum(&matches) == csum)
		samples[i] = ms
	}

	sorted := make([]f64, iters)
	defer delete(sorted)
	copy(sorted, samples)
	slice.sort(sorted)
	median_ms := sorted[iters / 2]

	fmt.print("{")
	fmt.printf("\"engine\":\"odin_dragonfly_spanner\",\"workload\":\"%s\",\"tokens\":%d,\"rules\":%d,\"compile_ms\":%.6f,\"warmup_ms\":%.6f,\"median_ms\":%.6f,\"samples_ms\":[",
		workload, len(tokens), len(rules), compile_ms, warmup_ms, median_ms)
	for s, idx in samples {
		if idx > 0 do fmt.print(",")
		fmt.printf("%.6f", s)
	}
	fmt.printf("],\"matches\":%d,\"checksum\":\"%016x\"", count, csum)
	fmt.println("}")
}
