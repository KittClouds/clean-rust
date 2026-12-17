package main

import "core:fmt"
import "core:os"
import arena "../src"

main :: proc() {
	args := os.args
	command := "all"
	if len(args) > 1 && len(args[1]) > 0 && args[1][0] != '-' do command = args[1]
	no_gpu := false
	out_arg := ""
	for i in 1..<len(args) {
		if args[i] == "--no-gpu" do no_gpu = true
		if args[i] == "--out" && i + 1 < len(args) do out_arg = args[i + 1]
		if args[i] == "--crystal" {
			fmt.eprintln("--crystal is unavailable under the zero-mmap runtime contract; use --no-gpu for the supported headless run.")
			os.exit(2)
		}
	}
	if !no_gpu {
		fmt.eprintln("This build requires --no-gpu: the frozen model loader uses memory mapping, excluded by the arena's zero-mmap contract.")
		os.exit(2)
	}
	switch command {
	case "tours":
		out := out_arg if len(out_arg) > 0 else "C:\\orraea-arena-target\\ORRAEA-INTEGRATED-TOURS-RECEIPT.json"
		r := arena.run_integrated_tours(nil)
		ok := arena.integrated_tours_receipt_write(out, r)
		passed := r.all_passed
		fmt.printf("Integrated Tours: passed=%t tours=%d/7 out=%s\n", passed, count_tours_passed(r), out)
		arena.integrated_tours_receipt_destroy(&r)
		if !ok do os.exit(3)
		if !passed do os.exit(1)
	case "living-mind":
		out := out_arg if len(out_arg) > 0 else "C:\\orraea-arena-target\\ORRAEA-LIVING-MIND-ARENA-RECEIPT.json"
		r := arena.run_living_mind_arena(nil)
		ok := arena.living_mind_receipt_write(out, r)
		fmt.printf("Living Mind Arena: passed=%t scenarios=%d/11 workloads=%d/8 external_model_calls=%d out=%s\n", r.all_passed, count_scenarios_passed(r), count_workloads_passed(r), r.computational_economics.external_model_calls, out)
		passed := r.all_passed
		arena.living_mind_receipt_destroy(&r)
		if !ok do os.exit(3)
		if !passed do os.exit(1)
	case "all":
		tour_path := "C:\\orraea-arena-target\\ORRAEA-INTEGRATED-TOURS-RECEIPT.json"
		living_path := "C:\\orraea-arena-target\\ORRAEA-LIVING-MIND-ARENA-RECEIPT.json"
		tours := arena.run_integrated_tours(nil)
		living := arena.run_living_mind_arena(nil)
		tour_ok := arena.integrated_tours_receipt_write(tour_path, tours)
		living_ok := arena.living_mind_receipt_write(living_path, living)
		all_ok := tours.all_passed && living.all_passed && tour_ok && living_ok
		fmt.printf("Arena: passed=%t tours=%d/7 scenarios=%d/11 workloads=%d/8 model_calls=%d\n", all_ok, count_tours_passed(tours), count_scenarios_passed(living), count_workloads_passed(living), living.computational_economics.external_model_calls)
		fmt.printf("Receipts: %s ; %s\n", tour_path, living_path)
		arena.integrated_tours_receipt_destroy(&tours)
		arena.living_mind_receipt_destroy(&living)
		if !all_ok do os.exit(1)
	case "-h", "--help", "help":
		fmt.println("orraea-arena <tours|living-mind|all|compare-rust> --no-gpu")
		fmt.println("Runs native ORRAEA memory/recall in-process and writes JSON plus SHA-256 receipts under C:\\orraea-arena-target.")
	case "compare-rust":
		fmt.eprintln("Rust comparison is blocked: the frozen snapshot has source files but no Cargo workspace manifest. The arena never launches subprocesses.")
		os.exit(4)
	case:
		fmt.eprintln("Unknown command. Use tours, living-mind, all, or --help.")
		os.exit(2)
	}
}

count_tours_passed :: proc(r: arena.Integrated_Tours_Receipt) -> int {
	n := 0
	for t in r.tours do if t.passed do n += 1
	return n
}

count_scenarios_passed :: proc(r: arena.Living_Mind_Arena_Receipt) -> int {
	n := 0
	for s in r.scenarios do if s.passed do n += 1
	return n
}

count_workloads_passed :: proc(r: arena.Living_Mind_Arena_Receipt) -> int {
	n := 0
	for w in r.focused_workloads do if w.passed do n += 1
	return n
}
