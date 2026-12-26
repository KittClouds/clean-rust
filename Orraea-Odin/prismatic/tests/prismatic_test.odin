package prismatic_tests

import "core:mem"
import "core:testing"
import lab "../gates"
import pr "../src"

// Small checks beside the gates: edge sizes, refusals of bad input, no allocation, and hostile saved states.

@(test)
sixty_four_unknowns_work :: proc(t: ^testing.T) {
	o: pr.Observer
	testing.expect(t, pr.observer_init(&o, 64) == .RESOLVED && pr.observer_init(&o, 65) == .CAPACITY_EXCEEDED && pr.observer_init(&o, 0) == .CAPACITY_EXCEEDED)
	_ = pr.observer_init(&o, 64)
	for i in 0..<64 { a, _ := pr.observe(&o, {mask = max(u64) << uint(i), parity = u8(i & 1), domain = u8(i)}); testing.expect(t, a == .INDEPENDENT) }
	a, _ := pr.observe(&o, {mask = 1})
	testing.expect(t, a == .REFUSED_CAPACITY)
	for i in 0..<64 { d := pr.target_query(&o, 1 << uint(i)); testing.expect(t, d.outcome == .RESOLVED && pr.verify_support(&o, 1 << uint(i), d.support, d.value)) }
}

@(test)
bad_input_is_refused :: proc(t: ^testing.T) {
	o: pr.Observer
	_ = pr.observer_init(&o, 4)
	for x in ([3]pr.Obs{{mask = 16}, {mask = 1, parity = 2}, {mask = 1, domain = 64}}) { a, _ := pr.observe(&o, x); testing.expect(t, a == .REFUSED_INPUT) }
	testing.expect(t, o.count == 0 && pr.target_query(&o, 16).outcome == .UNSUPPORTED && !pr.observer_retire(&o, 0, .RETIRED))
	p := new(pr.Plan_Scratch); defer free(p)
	testing.expect(t, pr.budget_plan(&o, 1, {{mask = 1, cost = 0, flags = 3}}, 9, p, 1 << 20).outcome == .UNSUPPORTED)
	bad := pr.Program{count = 1, inputs = 3}
	bad.line[0] = {op = .NOT, a = 0} // names itself
	f := new(pr.Population); defer free(f)
	testing.expect(t, pr.program_table(&bad, f) == .UNSUPPORTED)
}

@(test)
an_empty_belief_never_certifies :: proc(t: ^testing.T) {
	m: [1]pr.Machine
	m[0] = {states = 2, inputs = 1}
	w: pr.Weather
	j := pr.judge(m[:], {}, {steps = 1, authorized = 1}, {goal = 3, limit = 9}, &w)
	testing.expect(t, j.ruling == .UNRESOLVED && j.outcome == .MODEL_MISMATCH)
}

@(private)
asked: int
// A counting allocator that also refuses: the core must run without it ever being asked.
@(private)
refuse :: proc(data: rawptr, mode: mem.Allocator_Mode, size, align: int, old: rawptr, old_size: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
	asked += 1
	return nil, .Out_Of_Memory
}

@(test)
the_loop_never_allocates :: proc(t: ^testing.T) {
	p, m := new(lab.Pipe), new(pr.Prismatic)
	defer { free(p); free(m) }
	saved := context
	context.allocator = {refuse, nil}
	context.temp_allocator = {refuse, nil}
	probe, _ := mem.alloc(8) // the trap itself works
	commits := u32(0)
	for w in 0..<30 {
		lab.pipe_make(p, 77 + u64(w))
		_ = pr.pr_init(m, &p.c, &lab.W.bench)
		for e in 0..<6 { for step := 0; !lab.pipe_step(p, m) && step < 400; step += 1 {}; lab.pipe_change(p, m, 1 if e == 1 else 0) }
		commits += m.n.commits
	}
	context = saved
	testing.expect(t, commits > 20 && probe == nil)
	testing.expect_value(t, asked, 1)
}

// Damaged states under correct checksums: the decoder may refuse or accept, but an accepted state must run on
// without leaving its bounds (that would stop the test program), and a refusal must not touch the target.
@(test)
resealed_garbage_never_escapes :: proc(t: ^testing.T) {
	p, q := new(lab.Pipe), new(lab.Pipe)
	m, bad, room, back := new(pr.Prismatic), new(pr.Prismatic), new(pr.Prismatic), new(pr.Prismatic)
	defer { free(p); free(q); free(m); free(bad); free(room); free(back) }
	r := pr.rng_make(77)
	image := make([]u8, pr.STATE_BYTES); defer delete(image)
	took, refused := 0, 0
	for k in 0..<1500 {
		if k % 100 == 0 {
			lab.pipe_make(p, 900 + u64(k))
			_ = pr.pr_init(m, &p.c, &lab.W.bench)
			for _ in 0..<k / 25 { if lab.pipe_step(p, m) { lab.pipe_change(p, m, 1) } }
		}
		bad^ = m^
		raw := mem.byte_slice(bad, size_of(bad^))
		// aim half of the damage at the part behind the mechanism tables, where the indices live
		from := size_of(bad.model) if k % 2 == 0 else 0
		for _ in 0..=pr.rng_below(&r, 4) { raw[from + pr.rng_below(&r, len(raw) - from)] = u8(pr.rng_u64(&r)) }
		_ = pr.state_encode(bad, &p.c, image)
		back^ = m^
		if pr.state_decode(image, &p.c, room, back) == .NONE {
			took += 1
			q^ = p^
			for _ in 0..<40 { if lab.pipe_step(q, back) { lab.pipe_change(q, back, 0) } }
		} else {
			refused += 1
			testing.expect(t, mem.compare(mem.byte_slice(back, size_of(back^)), mem.byte_slice(m, size_of(m^))) == 0)
		}
	}
	testing.expect(t, took > 0 && refused > 0)
}
