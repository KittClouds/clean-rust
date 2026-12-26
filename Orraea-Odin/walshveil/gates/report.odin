package walshveil_gates

import "core:fmt"
import "core:strings"

GATES :: 35

// Gates decided outside this program (custody, hygiene, timing, documents, sealing) stay EXTERNAL here; the build
// script fills them in from its own evidence.
Gate :: struct {
	checks, failures: int,
	first:            string, // the first check that failed
	partial:          string, // why a passing gate is still only PARTIAL
	external:         bool,
	facts:            [dynamic]string, // "name": value
}

Report :: struct {
	gate:  [GATES]Gate,
	cases: strings.Builder, // one JSON object per line, for the independent checker
}

GATE_NAMES := [GATES]string {
	"build, ABI and donor custody", "hygiene and zero allocation", "Walsh orthogonality and labels", "linear pinching parity",
	"non-power-of-two and unequal blocks", "masking and isolation comparisons", "sign-invariant gain", "gain-corrected isolation and LayerNorm",
	"full XOR-channel parity", "inverse transform", "integer and dyadic outputs", "Parseval", "overflow and negation", "chromatic parity",
	"undeclared same-colour leak", "independent audit schedule", "unresolved audit and cancellation", "standard and odd label bounds",
	"EBCH16 supports", "EBCH64 table and distance", "sharpness witnesses", "nonlinear polynomial parity", "repeated factors and output characters",
	"HOLO parity", "HOLO collisions and storage", "selective channel parity", "missing and corrupted frames", "epoch consistency",
	"RENT dispatch and fallback", "integrated run", "Cold-H continuation", "corruption and atomic restore", "latency and memory",
	"negative results kept", "sealing and registration",
}

check :: proc(r: ^Report, g: int, ok: bool, what: string, args: ..any) {
	r.gate[g].checks += 1
	if ok { return }
	r.gate[g].failures += 1
	if r.gate[g].first == "" { r.gate[g].first = fmt.aprintf(what, ..args) }
}

fact :: proc(r: ^Report, g: int, name: string, value: any) {
	append(&r.gate[g].facts, fmt.aprintf("\"%s\": %v", name, value))
}

verdict :: proc(g: ^Gate) -> string {
	switch {
	case g.external:
		return "EXTERNAL"
	case g.checks == 0:
		return "NOT_EXECUTED"
	case g.failures != 0:
		return "FAIL"
	case g.partial != "":
		return "PARTIAL"
	}
	return "PASS"
}

render :: proc(r: ^Report, b: ^strings.Builder) {
	fmt.sbprintln(b, "{\n \"package\": \"walshveil\",\n \"gates\": [")
	for &g, i in r.gate {
		fmt.sbprintf(b, "  {{\"id\": \"WV-G%02d\", \"name\": \"%s\", \"verdict\": \"%s\", \"checks\": %d, \"failures\": %d, \"first_failure\": %q, \"note\": %q, \"measured\": {{", i, GATE_NAMES[i], verdict(&g), g.checks, g.failures, g.first, g.partial)
		for f, j in g.facts { fmt.sbprintf(b, "%s%s", ", " if j != 0 else "", f) }
		fmt.sbprintln(b, "}}" if i == GATES - 1 else "}},")
	}
	fmt.sbprintln(b, " ]\n}")
}

// ---- case lines ----

case_open :: proc(r: ^Report, kind: string) { fmt.sbprintf(&r.cases, "{{\"kind\": \"%s\"", kind) }
case_close :: proc(r: ^Report) { fmt.sbprintln(&r.cases, "}") }

case_put :: proc(r: ^Report, name: string, v: $T) {
	fmt.sbprintf(&r.cases, ", \"%s\": ", name)
	when T == string || T == bool {
		fmt.sbprintf(&r.cases, "%q" if T == string else "%v", v)
	} else {
		fmt.sbprintf(&r.cases, "%d", v)
	}
}

case_list :: proc(r: ^Report, name: string, v: []$T) {
	fmt.sbprintf(&r.cases, ", \"%s\": [", name)
	for x, i in v {
		if i != 0 { strings.write_byte(&r.cases, ',') }
		strings.write_i64(&r.cases, i64(x))
	}
	strings.write_byte(&r.cases, ']')
}
