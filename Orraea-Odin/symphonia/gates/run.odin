package symphonia_gates

import "core:fmt"
import "core:strings"

// Runs every in-program gate and returns the results as JSON. G00, G01, G29, G30 and G31 are decided by the
// build script from sources, compiled code, timings and manifests.
run_gates :: proc(h: Cold_Hooks, only: string) -> (text: string, failed: int) {
	all := make([dynamic]^Gate)
	on :: proc(only, id: string) -> bool { return only == "" || strings.contains(only, id) }
	Single :: struct { id: string, run: proc() -> ^Gate }
	for s in ([?]Single{{"G02", g02}, {"G03", g03}, {"G04", g04}, {"G05", g05}, {"G06", g06}, {"G07", g07}, {"G08", g08}, {"G09", g09}, {"G10", g10}}) { if on(only, s.id) { append(&all, s.run()); show(all[len(all) - 1]) } }
	if on(only, "G11") || on(only, "G12") { a, b := g11_g12(); append(&all, a, b); show(a); show(b) }
	for s in ([?]Single{{"G13", g13}, {"G14", g14}, {"G15", g15}, {"G16", g16}, {"G17", g17}, {"G18", g18}}) { if on(only, s.id) { append(&all, s.run()); show(all[len(all) - 1]) } }
	if on(only, "G19") || on(only, "G20") || on(only, "G21") { a, b, c := g19_21(); append(&all, a, b, c); show(a); show(b); show(c) }
	for s in ([?]Single{{"G22", g22}, {"G23", g23}, {"G24", g24}, {"G25", g25}, {"G26", g26}}) { if on(only, s.id) { append(&all, s.run()); show(all[len(all) - 1]) } }
	if on(only, "G27") || on(only, "G28") { a, b := g27_g28(h); append(&all, a, b); show(a); show(b) }
	if on(only, "S8") { append(&all, g_rent()); show(all[len(all) - 1]) }
	b := strings.builder_make()
	fmt.sbprintf(&b, "{{\"evaluation_seed_base\": %d, \"gates\": [", E)
	for g, i in all {
		if g.verdict == .FAIL { failed += 1 }
		fmt.sbprintf(&b, "%s\n {{\"gate\": %q, \"name\": %q, \"verdict\": \"%v\",\n  \"notes\": [", "" if i == 0 else ",", g.id, g.name, g.verdict)
		for w, j in g.why { fmt.sbprintf(&b, "%s%q", "" if j == 0 else ", ", w) }
		fmt.sbprintf(&b, "],\n  \"measured\": {{\n   %s}}}}", strings.to_string(g.body))
	}
	fmt.sbprint(&b, "\n]}\n")
	return strings.to_string(b), failed
}

show :: proc(g: ^Gate) {
	fmt.eprintf("%s %v %s\n", g.id, g.verdict, g.name)
	for w in g.why { fmt.eprintf("     ! %s\n", w) }
}
