package main

import "core:fmt"
import "core:os"
import pe "../physical_eye"

main :: proc() {
	if len(os.args) != 3 || os.args[1] != "--physical" {
		fmt.eprintln("usage: e2-candidate --physical <output-path>")
		os.exit(2)
	}
	ok, coalesce_cases, merkle_cases := pe.write_e2_candidate(os.args[2])
	if !ok {
		fmt.eprintln("E2 candidate generation failed", coalesce_cases, merkle_cases)
		os.exit(1)
	}
	fmt.println("coalesce_cases",coalesce_cases)
	fmt.println("merkle_cases",merkle_cases)
}
