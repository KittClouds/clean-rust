// Command line for HOLOTHECA L00.
//   holotheca trace <folder> <trace file> [name=value ...]   runs an operation trace (fixtures/SEMANTICS.md)
//   holotheca damage <work folder>                           cuts and flips the bytes of real files and checks what recovery does
package holotheca_cli

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import chronicle "../src/chronicle"

main :: proc() {
	args := os.args[1:]
	code := 2
	if len(args) >= 3 && args[0] == "trace" {
		if options, report, ok := parse_options(args[3:]); ok { code = trace_run(args[1], args[2], options, report) }
	} else if len(args) == 2 && args[0] == "damage" {
		code = damage_run(args[1])
	}
	if code == 2 { fmt.eprintln("usage: holotheca trace <folder> <trace file> [name=value ...] | holotheca damage <work folder>") }
	os.exit(code)
}

parse_options :: proc(args: []string) -> (o: chronicle.Options, report, ok: bool) {
	o = chronicle.DEFAULT_OPTIONS
	for a in args {
		eq := strings.index_byte(a, '=')
		if eq < 0 { return o, false, false }
		v := strconv.parse_u64_of_base(a[eq + 1:], 10) or_return
		switch a[:eq] {
		case "max_records": o.config.max_records = v
		case "max_triples": o.config.max_triples = v
		case "max_ids": o.config.max_ids = u32(min(v, u64(max(u32))))
		case "max_pages": o.config.max_pages = u32(min(v, u64(max(u32))))
		case "hash_bits": o.config.key_hash_mask = v >= 64 ? ~u64(0) : u64(1) << v - 1
		case "sync": o.sync = v == 0 ? .Write : .Flush
		case "create": o.create = v != 0
		case "report": report = v != 0 // what recovery found, on the error stream
		case "salvage": o.salvage = v != 0
		case "stop":
			if v > u64(max(chronicle.Stop)) { return o, false, false }
			o.stop = chronicle.Stop(v)
		case: return o, false, false
		}
	}
	return o, report, true
}

upper_name :: proc(v: $T, b: ^strings.Builder) {
	name, _ := fmt.enum_value_to_string(v)
	for c in transmute([]u8)name { strings.write_byte(b, c >= 'a' && c <= 'z' ? c - 32 : c) }
}
