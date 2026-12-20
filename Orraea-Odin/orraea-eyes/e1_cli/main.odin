package main

import "core:fmt"
import "core:os"
import de "../dynamic_eye"
import eb "../eye_bus"

main :: proc() {
	if len(os.args) != 3 {
		fmt.eprintln("usage: e1-candidate --cut|--cooperation|--constellation|--search <output-path>")
		os.exit(2)
	}
	switch os.args[1] {
	case "--cut":
		ok, cases := de.write_cut_corpus_candidate(os.args[2])
		if !ok { fmt.eprintln("cut corpus failed at or before case", cases); os.exit(1) }
		fmt.println("cut_cases", cases)
	case "--cooperation":
		ok, accepted := eb.write_cooperation_candidate(os.args[2])
		if !ok { fmt.eprintln("cooperation corpus failed; accepted", accepted); os.exit(1) }
		fmt.println("cooperation_joint_accepts", accepted)
	case "--constellation":
		ok, cases := de.write_constellation_candidate(os.args[2])
		if !ok { fmt.eprintln("constellation output failed"); os.exit(1) }
		fmt.println("constellation_cases", cases)
	case "--search":
		ok, scanned := de.write_search_candidate(os.args[2])
		if !ok { fmt.eprintln("search corpus failed; scanned", scanned); os.exit(1) }
		fmt.println("search_items_scanned", scanned)
	case:
		fmt.eprintln("unknown E1 corpus command:", os.args[1])
		os.exit(2)
	}
}
