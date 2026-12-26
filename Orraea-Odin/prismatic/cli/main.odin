package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import cold "../cold"
import lab "../gates"

main :: proc() {
	mode := os.args[1] if len(os.args) > 1 else ""
	out := os.args[2] if len(os.args) > 2 else "."
	switch mode {
	case "tune":
		if len(os.args) > 2 { v, ok := strconv.parse_u64(os.args[2]); if !ok { os.exit(2) }; lab.E = v }
		fmt.print(lab.tune_all(os.args[3] if len(os.args) > 3 else ""))
	case "timing": fmt.print(lab.timing())
	case "fixtures": fmt.print(lab.fixtures())
	case "gates":
		if len(os.args) > 4 { v, ok := strconv.parse_u64(os.args[4]); if !ok { os.exit(2) }; lab.E = v }
		h := lab.Cold_Hooks{cold.store, cold.load, cold.IMAGE_NAME, cold.MANIFEST_NAME, cold.read, cold.write, fmt.aprintf("%s/cold", out)}
		text, failed := lab.run_gates(h, os.args[3] if len(os.args) > 3 && os.args[3] != "all" else "")
		path := strings.concatenate({out, "/gates.json"})
		if os.write_entire_file(path, transmute([]u8)text) != nil { os.exit(3) }
		if failed > 0 { os.exit(1) }
	case: fmt.eprintln("usage: prismatic tune | timing | fixtures | gates <dir> [gate|all] [seed]"); os.exit(2)
	}
}
