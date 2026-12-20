package f1_gauntlet

import "core:fmt"
import "core:os"
import "core:strings"
import ad "../src"

main :: proc() {
	ad.lex_init()
	traps: [dynamic]ad.Trap
	append(&traps, ad.trap_t1())
	append(&traps, ad.trap_t2())
	append(&traps, ad.trap_t3())
	append(&traps, ad.trap_t4())
	append(&traps, ad.trap_t5())
	append(&traps, ad.trap_t6())
	append(&traps, ad.trap_t7())
	append(&traps, ad.trap_t8())
	all := true
	sb: strings.Builder
	strings.builder_init(&sb)
	fmt.sbprintf(&sb, "{\n  \"gate\": \"F1\",\n  \"traps\": [\n")
	for &t, idx in traps {
		ok := ad.trap_passed(&t)
		if !ok {all = false}
		fmt.printfln("%s %-4s checks=%-5d fails=%-3d  %s", "PASS" if ok else "FAIL", t.id, t.checks, t.fails, t.title)
		for dtl in t.details {fmt.printfln("      - %s", dtl)}
		for n in t.notes {fmt.printfln("      . %s", n)}
		fmt.sbprintf(&sb, "    {\"id\": \"%s\", \"pass\": %v, \"checks\": %d, \"fails\": %d, \"title\": \"%s\"}%s\n", t.id, ok, t.checks, t.fails, t.title, "," if idx + 1 < len(traps) else "")
	}
	fmt.sbprintf(&sb, "  ],\n  \"all_pass\": %v\n}\n", all)
	fmt.printfln("F1 (T1..T8): %s", "ALL PASS" if all else "FAILURES")
	if len(os.args) > 1 {
		_ = os.write_entire_file(os.args[1], sb.buf[:])
	}
}
