package prismatic_gates

// Worlds, references and reporting. Outside the admitted core: may allocate, divide and know the truth. The core
// only ever gets the readings. References are written the plain way, by listing everything.

import "core:fmt"
import "core:strings"
import pr "../src"

E := u64(1) // seed block; the final run passes one never drawn before

seed :: proc(gate: int, i := 0) -> pr.Rng { return pr.rng_make(E * 1_000_003 + u64(gate) * 7_919 + u64(i) * 104_729) }

BIG :: max(int)
Verdict :: enum { PASS, PARTIAL, FAIL, NOT_EXECUTED }

Gate :: struct {
	id, name: string,
	verdict:  Verdict,
	body:     strings.Builder,
	why:      [dynamic]string,
}

gate_make :: proc(id, name: string) -> ^Gate {
	g := new(Gate)
	g.id, g.name = id, name
	return g
}

num :: proc(g: ^Gate, key: string, v: $T) {
	if strings.builder_len(g.body) > 0 { strings.write_string(&g.body, ",\n   ") }
	when T == string { fmt.sbprintf(&g.body, "%q: %q", key, v) } else { fmt.sbprintf(&g.body, "%q: %v", key, v) }
}

// Integer list as JSON.
row :: proc(g: ^Gate, key: string, v: []int) {
	if strings.builder_len(g.body) > 0 { strings.write_string(&g.body, ",\n   ") }
	fmt.sbprintf(&g.body, "%q: [", key)
	for x, i in v { fmt.sbprintf(&g.body, "%s%d", ", " if i > 0 else "", x) }
	strings.write_string(&g.body, "]")
}

must :: proc(g: ^Gate, ok: bool, what: string) {
	if !ok { g.verdict = .FAIL; append(&g.why, what) }
}

// A claim that is allowed to miss: the gate then reads PARTIAL and says which claim missed.
want :: proc(g: ^Gate, ok: bool, what: string) {
	if !ok { if g.verdict == .PASS { g.verdict = .PARTIAL }; append(&g.why, what) }
}


// a / b in thousandths
milli :: proc(a, b: int) -> int { return a * 1000 / max(b, 1) }

chance :: proc(r: ^pr.Rng, k, n: int) -> bool { return pr.rng_below(r, n) < k }
pick_bits :: proc(r: ^pr.Rng, n: int) -> u64 { return pr.rng_u64(r) & pr.ones(n) }
nonzero :: proc(r: ^pr.Rng, n: int) -> u64 { for { v := pick_bits(r, n); if v != 0 { return v } } }

// All scratch areas, shared by the gates.
W: struct {
	plan: pr.Plan_Scratch, fault: pr.Fault_Scratch, fort: pr.Fort, lazy: pr.Lazy_Scratch, wave: pr.Wave, bdd: pr.Bdd,
	cmp: pr.Compare, stat: pr.Static_Scratch, lab: pr.Lab, space: pr.Circuit_Space, mach: pr.Machine_Search, bench: pr.Bench,
	s, f, d, t: pr.Population, cloud: pr.Cloud,
}
