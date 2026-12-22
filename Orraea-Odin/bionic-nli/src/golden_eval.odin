package bionic_nli

import "core:math"
import "core:os"

Golden_Fixture :: struct {
	id:       string,
	premise:  string,
	hyp:      string,
	ids:      []i32,
	lg_fp32:  [3]f32,
	lg_arm_a: [3]f32,
	lg_arm_b: [3]f32,
	jina_sim: f32,
	is_probe: bool,
}

Golden_Set :: struct {
	raw:    []u8,
	evals:  []Golden_Fixture,
	probes: []Golden_Fixture,
}

@(private = "file")
ld_u32 :: #force_inline proc "contextless" (b: []u8, off: int) -> u32 {
	return u32(b[off]) | (u32(b[off + 1]) << 8) | (u32(b[off + 2]) << 16) | (u32(b[off + 3]) << 24)
}

@(private = "file")
ld_f32 :: #force_inline proc "contextless" (b: []u8, off: int) -> f32 {
	return transmute(f32)ld_u32(b, off)
}

golden_load_file :: proc(path: string, allocator := context.allocator) -> (gs: Golden_Set, ok: bool) {
	raw, err := os.read_entire_file_from_path(path, allocator)
	if err != nil || len(raw) < 16 do return {}, false
	if string(raw[0:8]) != "BNLIGLD1" { delete(raw, allocator); return {}, false }
	n_ev := int(ld_u32(raw, 8))
	n_pr := int(ld_u32(raw, 12))
	pos := 16
	evals := make([]Golden_Fixture, n_ev, allocator)
	probes := make([]Golden_Fixture, n_pr, allocator)

	for i in 0 ..< n_ev {
		if pos + 12 > len(raw) { delete(evals, allocator); delete(probes, allocator); delete(raw, allocator); return {}, false }
		pl := int(ld_u32(raw, pos)); hl := int(ld_u32(raw, pos + 4)); ni := int(ld_u32(raw, pos + 8)); pos += 12
		need := pl + hl + ni * 4 + 36
		if pos + need > len(raw) { delete(evals, allocator); delete(probes, allocator); delete(raw, allocator); return {}, false }
		p := string(raw[pos : pos + pl]); pos += pl
		h := string(raw[pos : pos + hl]); pos += hl
		ids := (cast([^]i32)&raw[pos])[:ni]; pos += ni * 4
		lf := [3]f32{ld_f32(raw, pos), ld_f32(raw, pos + 4), ld_f32(raw, pos + 8)}; pos += 12
		la := [3]f32{ld_f32(raw, pos), ld_f32(raw, pos + 4), ld_f32(raw, pos + 8)}; pos += 12
		lb := [3]f32{ld_f32(raw, pos), ld_f32(raw, pos + 4), ld_f32(raw, pos + 8)}; pos += 12
		evals[i] = Golden_Fixture{premise = p, hyp = h, ids = ids, lg_fp32 = lf, lg_arm_a = la, lg_arm_b = lb}
	}
	for i in 0 ..< n_pr {
		if pos + 20 > len(raw) { delete(evals, allocator); delete(probes, allocator); delete(raw, allocator); return {}, false }
		ql := int(ld_u32(raw, pos)); pl := int(ld_u32(raw, pos + 4)); hl := int(ld_u32(raw, pos + 8)); ni := int(ld_u32(raw, pos + 12))
		js := ld_f32(raw, pos + 16); pos += 20
		need := ql + pl + hl + ni * 4 + 36
		if pos + need > len(raw) { delete(evals, allocator); delete(probes, allocator); delete(raw, allocator); return {}, false }
		q := string(raw[pos : pos + ql]); pos += ql
		p := string(raw[pos : pos + pl]); pos += pl
		h := string(raw[pos : pos + hl]); pos += hl
		ids := (cast([^]i32)&raw[pos])[:ni]; pos += ni * 4
		lf := [3]f32{ld_f32(raw, pos), ld_f32(raw, pos + 4), ld_f32(raw, pos + 8)}; pos += 12
		la := [3]f32{ld_f32(raw, pos), ld_f32(raw, pos + 4), ld_f32(raw, pos + 8)}; pos += 12
		lb := [3]f32{ld_f32(raw, pos), ld_f32(raw, pos + 4), ld_f32(raw, pos + 8)}; pos += 12
		probes[i] = Golden_Fixture{id = q, premise = p, hyp = h, ids = ids, lg_fp32 = lf, lg_arm_a = la, lg_arm_b = lb, jina_sim = js, is_probe = true}
	}
	return Golden_Set{raw = raw, evals = evals, probes = probes}, true
}

golden_destroy :: proc(gs: ^Golden_Set, allocator := context.allocator) {
	if len(gs.evals) > 0  do delete(gs.evals, allocator)
	if len(gs.probes) > 0 do delete(gs.probes, allocator)
	if len(gs.raw) > 0    do delete(gs.raw, allocator)
	gs^ = {}
}

softmax3 :: proc "contextless" (lg: [3]f32) -> [3]f32 {
	m := max(lg[0], max(lg[1], lg[2]))
	e0 := math.exp(lg[0] - m)
	e1 := math.exp(lg[1] - m)
	e2 := math.exp(lg[2] - m)
	inv := 1.0 / (e0 + e1 + e2)
	return [3]f32{e0 * inv, e1 * inv, e2 * inv}
}
