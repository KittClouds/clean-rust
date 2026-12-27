package main

import "core:fmt"
import "core:os"

main :: proc() {
	switch {
	case len(os.args) == 4 && os.args[1] == "--survey": survey(number(os.args[2]), number(os.args[3]))
	case len(os.args) == 2: os.exit(hunt(os.args[1]))
	case:
		fmt.eprintln("usage: hunt OUT_DIR | hunt --survey FUNCTION LEVEL")
		os.exit(2)
	}
}
