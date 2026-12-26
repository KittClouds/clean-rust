// Runs a script against a database with banks and prints what every bank says after every line. l01/oracles/check_tidemark.py
// writes the scripts and knows the right answers.
//   tidemark <folder> <script> <feed_bytes> <max_held> <max_tries>
package holotheca_l01_cli

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import chronicle "../../src/chronicle"
import crystal "../../src/crystal"
import standin "../standin"
import tidemark "../tidemark"

Id :: crystal.Id

main :: proc() {
	a := os.args[1:]
	if len(a) != 5 { fmt.eprintln("usage: tidemark <folder> <script> <feed_bytes> <max_held> <max_tries>"); os.exit(2) }
	number :: proc(s: string) -> u64 { v, ok := strconv.parse_u64_of_base(s, 10); if !ok { fmt.eprintln("not a number:", s); os.exit(2) }; return v }
	text, err := os.read_entire_file(a[1], context.allocator)
	if err != nil { fmt.eprintln("cannot read", a[1]); os.exit(2) }
	options := tidemark.Options{int(number(a[2])), number(a[3]), int(number(a[4]))}
	db: chronicle.Database
	layer: tidemark.Layer
	database := chronicle.Options{config = crystal.DEFAULT_CONFIG, sync = .Write, create = true}
	if s := chronicle.open(&db, a[0], database); s != .Ok { fmt.eprintln(s); os.exit(1) }
	if s := tidemark.open(&layer, &db, options); s != .Ok { fmt.eprintln(s); os.exit(1) }
	tallies: [dynamic]^standin.Tally
	most: [dynamic]u64
	banks: [dynamic]tidemark.Handle
	out: strings.Builder
	lines := string(text)
	for line in strings.split_lines_iterator(&lines) {
		f := strings.fields(line)
		if len(f) == 0 { continue }
		n: [3]u64
		if f[0] != "E" && f[0] != "L" { for word, i in f[1:] { n[i] = number(word) } }
		status: string
		say :: proc(v: $V) -> string { return fmt.tprint(v) }
		switch f[0] {
		case "BANK":
			append(&tallies, new_clone(standin.Tally{uint(n[0]), Id(n[1])}))
			append(&most, n[2])
			h, s := tidemark.add(&layer, standin.maker(tallies[len(tallies) - 1], n[2]))
			append(&banks, h)
			status = say(s)
		case "B": status = say(chronicle.begin(&db))
		case "C": _, s := tidemark.commit(&layer); status = say(s)
		case "X": _, s := chronicle.commit(&db); status = say(s) // past the layer
		case "R": status = say(chronicle.rollback(&db))
		case "K": _, s := chronicle.checkpoint(&db); status = say(s)
		case "P": status = say(tidemark.pump(&layer, int(n[0])))
		case "S":
			for tidemark.pump(&layer, 100) == .Working { }
			status = "Ok"
		case "V": status = say(tidemark.recheck(&layer, banks[n[0]]))
		case "T": status = say(tidemark.retry(&layer, banks[n[0]]))
		case "E", "L": _, s := crystal.insert_record(&db.store, f[0] == "E" ? .Entity : .Relation, transmute([]u8)f[1], nil); status = say(s)
		case "D": status = say(crystal.delete_record(&db.store, Id(n[0])))
		case "+": status = say(crystal.insert_triple(&db.store, {Id(n[0]), Id(n[1]), Id(n[2])}))
		case "-": status = say(crystal.delete_triple(&db.store, {Id(n[0]), Id(n[1]), Id(n[2])}))
		case "O": // everything is closed and opened again; banks live in memory only
			tidemark.close(&layer)
			chronicle.close(&db)
			status = say(chronicle.open(&db, a[0], database))
			tidemark.open(&layer, &db, options)
			for &h, i in banks { h, _ = tidemark.add(&layer, standin.maker(tallies[i], most[i])) }
		case: fmt.eprintln("unknown line:", line); os.exit(2)
		}
		short :: proc(d: chronicle.Digest) -> string { d := d; return fmt.tprintf("%02x%02x%02x%02x%02x%02x%02x%02x", d[0], d[1], d[2], d[3], d[4], d[5], d[6], d[7]) }
		now := tidemark.now(&db)
		fmt.sbprintf(&out, "%s %d %s", status, now.revision, short(now.chain))
		for h in banks {
			r, _ := tidemark.report(&layer, h)
			c, current := tidemark.read_current(&layer, h)
			v, stated := tidemark.read_stated(&layer, h)
			fmt.sbprintf(&out, " | %v %v %v %d", r.phase, current, stated, r.links)
			if stated == .Ok { fmt.sbprintf(&out, " %d %s %d %s %s", v.at.revision, short(v.at.chain), v.checked.revision, short(v.checked.chain), short(chronicle.sha256(v.bytes))) }
			if current == .Ok && (raw_data(c.bytes) != raw_data(v.bytes) || c.at != v.at) { fmt.sbprint(&out, " two answers") }
		}
		fmt.sbprintln(&out)
		free_all(context.temp_allocator)
	}
	os.write_string(os.stdout, strings.to_string(out))
	tidemark.close(&layer)
	chronicle.close(&db)
}
