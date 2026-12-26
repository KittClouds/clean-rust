package holotheca_cli

import "core:encoding/hex"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import chronicle "../src/chronicle"
import crystal "../src/crystal"
import witness "../src/witness"

Runner :: struct {
	db:      chronicle.Database,
	folder:  string,
	options: chronicle.Options,
	out:     strings.Builder,
	fields:  []string,
	bad:     bool, // a field was missing or not a number
	ids:     [dynamic]crystal.Id,
	scratch: [dynamic]crystal.Id,
}

@(private = "file")
number :: proc(r: ^Runner, i: int) -> u64 {
	if i >= len(r.fields) { r.bad = true; return 0 }
	v, ok := strconv.parse_u64_of_base(r.fields[i], 10)
	if !ok { r.bad = true }
	return v
}

// IDs past 32 bits were never issued, and stay that way when they are cut to the largest value.
@(private = "file")
id :: proc(r: ^Runner, i: int) -> crystal.Id { return crystal.Id(min(number(r, i), u64(max(u32)))) }

@(private = "file")
bytes :: proc(r: ^Runner, i: int) -> []u8 {
	if i >= len(r.fields) { r.bad = true; return nil }
	if r.fields[i] == "-" { return nil }
	b, err := hex.decode(transmute([]u8)r.fields[i], context.temp_allocator)
	if err != nil { r.bad = true }
	return b
}

@(private = "file")
kind :: proc(r: ^Runner, i: int) -> crystal.Kind { v := number(r, i); return v > 2 ? .None : crystal.Kind(v) }

@(private = "file")
say :: proc(r: ^Runner, status: $T, numbers: ..u64) {
	strings.write_byte(&r.out, ' ')
	upper_name(status, &r.out)
	for n in numbers { strings.write_byte(&r.out, ' '); strings.write_u64(&r.out, n) }
}

@(private = "file")
say_bytes :: proc(r: ^Runner, b: []u8) {
	strings.write_byte(&r.out, ' ')
	if len(b) == 0 { strings.write_byte(&r.out, '-'); return }
	HEX := "0123456789abcdef"
	for c in b { strings.write_byte(&r.out, HEX[c >> 4]); strings.write_byte(&r.out, HEX[c & 15]) }
}

@(private = "file")
Lister :: #type proc "contextless" (s: ^crystal.Store, a, b: crystal.Id, out: []crystal.Id) -> (u64, crystal.Status)

@(private = "file")
say_list :: proc(r: ^Runner, lister: Lister) {
	a, b := id(r, 1), id(r, 2)
	total, status := lister(&r.db.store, a, b, r.ids[:])
	if status == .Too_Large {
		resize(&r.ids, int(total))
		total, status = lister(&r.db.store, a, b, r.ids[:])
	}
	if status != .Ok { say(r, status); return }
	say(r, status, total)
	for v in r.ids[:total] { strings.write_byte(&r.out, ' '); strings.write_u64(&r.out, u64(v)) }
}

trace_run :: proc(folder, file: string, options: chronicle.Options, report: bool) -> int {
	text, err := os.read_entire_file(file, context.allocator)
	if err != nil { fmt.eprintln("cannot read", file); return 2 }
	r: Runner
	r.folder, r.options = folder, options
	if status := chronicle.open(&r.db, folder, options); status != .Ok {
		strings.write_string(&r.out, "0")
		say(&r, status)
		strings.write_byte(&r.out, '\n')
		send(&r)
		if report { fmt.eprintln("recovery", r.db.recovery) }
		return 3
	}
	if report { fmt.eprintln("recovery", r.db.recovery) }
	defer chronicle.close(&r.db)
	rest := string(text)
	line_number := 0
	for line in strings.split_lines_iterator(&rest) {
		line_number += 1
		if len(line) == 0 || line[0] == '#' { continue }
		free_all(context.temp_allocator)
		r.fields = strings.split(line, " ", context.temp_allocator)
		r.bad = false
		start := len(r.out.buf)
		strings.write_int(&r.out, line_number)
		stop := run_one(&r)
		if r.bad {
			resize(&r.out.buf, start)
			strings.write_int(&r.out, line_number)
			strings.write_string(&r.out, " MALFORMED\n")
			send(&r)
			return 2
		}
		strings.write_byte(&r.out, '\n')
		if len(r.out.buf) > 1 << 16 || r.fields[0] == "COMMIT" { send(&r) }
		if stop { send(&r); return 3 }
	}
	send(&r)
	return 0
}

@(private = "file")
send :: proc(r: ^Runner) {
	os.write(os.stdout, r.out.buf[:])
	clear(&r.out.buf)
}

// True when the trace cannot go on.
@(private = "file")
run_one :: proc(r: ^Runner) -> (stop: bool) {
	db := &r.db
	s := &db.store
	switch r.fields[0] {
	case "BEGIN": say(r, chronicle.begin(db))
	case "INSERT_RECORD":
		k, key, payload := kind(r, 1), bytes(r, 2), bytes(r, 3)
		if r.bad { return }
		new_id, status := crystal.insert_record(s, k, key, payload)
		if status == .Ok || status == .Exists { say(r, status, u64(new_id)) } else { say(r, status) }
	case "UPDATE_RECORD":
		a, expected, payload := id(r, 1), number(r, 2), bytes(r, 3)
		if r.bad { return }
		say(r, crystal.update_record(s, a, payload, expected))
	case "DELETE_RECORD":
		a, expected := id(r, 1), number(r, 2)
		if r.bad { return }
		say(r, crystal.delete_record(s, a, expected))
	case "UPSERT_RECORD":
		k, key, payload := kind(r, 1), bytes(r, 2), bytes(r, 3)
		if r.bad { return }
		new_id, inserted, status := crystal.upsert_record(s, k, key, payload)
		#partial switch status {
		case .Ok: say(r, status, u64(new_id), inserted ? 1 : 0)
		case .Unchanged: say(r, status, u64(new_id))
		case: say(r, status)
		}
	case "INSERT_TRIPLE", "DELETE_TRIPLE", "HAS_TRIPLE":
		t := crystal.Triple{id(r, 1), id(r, 2), id(r, 3)}
		if r.bad { return }
		switch r.fields[0][0] {
		case 'I': say(r, crystal.insert_triple(s, t))
		case 'D': say(r, crystal.delete_triple(s, t))
		case:
			born, status := crystal.has_triple(s, t)
			if status == .Ok { say(r, status, born) } else { say(r, status) }
		}
	case "GET_RECORD":
		rec, status := crystal.get_record(s, id(r, 1))
		if status != .Ok { say(r, status); return }
		say(r, status, u64(rec.kind), rec.revision)
		say_bytes(r, rec.key)
		say_bytes(r, rec.payload)
	case "FIND_RECORD":
		found, status := crystal.find_record(s, bytes(r, 1))
		if status == .Ok { say(r, status, u64(found)) } else { say(r, status) }
	case "FORWARD": say_list(r, crystal.forward)
	case "REVERSE": say_list(r, crystal.reverse)
	case "COMMIT":
		revision, status := chronicle.commit(db)
		if status == .No_Transaction { say(r, status) } else { say(r, status, revision) }
	case "ROLLBACK":
		status := chronicle.rollback(db)
		if status == .Ok { say(r, status, s.committed.revision) } else { say(r, status) }
	case "CHECKPOINT":
		revision, status := chronicle.checkpoint(db)
		if status == .Ok { say(r, status, revision) } else { say(r, status); return status != .Transaction_Open }
	case "REOPEN":
		chronicle.close(db)
		status := chronicle.open(db, r.folder, r.options)
		if status != .Ok { say(r, status); return true }
		say(r, status, s.committed.revision)
	case "STATE_DIGEST":
		d := crystal.state_digest(s, &s.committed)
		say(r, crystal.Status.Ok, s.committed.revision)
		say_bytes(r, d[:])
	case "VERIFY":
		a := witness.audit_committed(s)
		same, status := chronicle.verify_disk(db)
		if a.fault == .None && status == .Ok && same { say(r, crystal.Status.Ok, s.committed.revision); return }
		say(r, crystal.Status.Corrupt)
		fmt.eprintln("audit", a, "disk", status, same)
	case "VERIFY_RECORD", "VERIFY_TRIPLE", "VERIFY_ANSWER":
		snap, _ := crystal.pin(s)
		defer crystal.unpin(s, &snap)
		switch r.fields[0][7] {
		case 'R':
			outcome, revision := witness.verify_record(s, &snap, id(r, 1), number(r, 2))
			if outcome == .Verified_Member { say(r, outcome, revision) } else { say(r, outcome) }
		case 'T':
			outcome, born := witness.verify_triple(s, &snap, {id(r, 1), id(r, 2), id(r, 3)}, number(r, 4))
			if outcome == .Verified_Member { say(r, outcome, born) } else { say(r, outcome) }
		case:
			n := max(len(r.fields) - 3, 0)
			resize(&r.ids, max(len(r.ids), n))
			resize(&r.scratch, max(len(r.scratch), n))
			for i in 0 ..< n { r.ids[i] = id(r, i + 3) }
			a := witness.verify_answer(s, &snap, id(r, 1), id(r, 2), r.ids[:n], r.scratch[:n])
			if a.outcome != .Verified_Member { say(r, a.outcome); return }
			say(r, a.completeness, a.members, a.wrong, a.repeated, a.missing)
		}
	case: r.bad = true
	}
	return
}
