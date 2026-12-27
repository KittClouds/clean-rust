package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import pc "../../perfect-cell-a001/src"
import bl "../../blastema-a002/src"
import nm "../../nemesis/src"
import party "../src"

SEEDS :: 32

// Same plain-number format as blastema-a002/cli/genome.odin (genome_read), copied so that the genome loads identically.
genome_read :: proc(text: string) -> (g: bl.Genome, ok: bool) {
	words := strings.fields(text, context.temp_allocator)
	at := 0
	take :: proc(words: []string, at: ^int) -> int {
		if at^ >= len(words) { at^ += 1; return -1 }
		v, fine := strconv.parse_int(words[at^], 10)
		at^ += 1
		return v if fine else -1
	}
	g.n = take(words, &at)
	g.slow = uint(max(take(words, &at), 0))
	third := take(words, &at)
	if third < 0 || third > int(max(bl.Third)) { return {}, false }
	g.third = bl.Third(third)
	g.news_slow = uint(max(take(words, &at), 0))
	if g.n < 1 || g.n > bl.MAX_JOBS { return {}, false }
	for &v in g.taste { v = i32(take(words, &at)) }
	for &v in g.trust { v = i32(take(words, &at)) }
	for &v in g.news { v = i32(take(words, &at)) }
	for &plane in g.fate { for &row in plane { for &f in row { f = u8(take(words, &at) & 255) } } }
	for &j in g.jobs[:g.n] {
		j.n = take(words, &at)
		if j.n < 1 || j.n > bl.MAX_STEPS { return {}, false }
		for i in 0 ..< j.n {
			op, a, b := take(words, &at), take(words, &at), take(words, &at)
			if op < 0 || op > int(max(nm.Op)) || a < 0 || b < 0 { return {}, false }
			j.steps[i] = {nm.Op(op), u8(min(a, 255)), u8(min(b, 255))}
		}
	}
	return g, at == len(words) && bl.genome_valid(&g)
}

sel_name :: proc(s: party.Selector) -> string {
	switch s { case .PLAIN: return "PLAIN"; case .BLASTEMA: return "BLASTEMA"; case .BLASTEMA_TIE: return "BLAST_TIE"; case .DIE: return "APATE_DIE" }
	return "?"
}
reg_name :: proc(r: pc.Regime_Kind) -> string {
	#partial switch r {
	case .R0_CLEAN: return "R0_CLEAN"
	case .R6_BYZ_POISON: return "R6_POISON"
	case .R7_FAST_SHIFT: return "R7_SHIFT"
	case .R8_SWAP_DECOY: return "R8_SWAP"
	case .R9_JOINT_XOR: return "R9_JNTXOR"
	case .R11_B02_WALL: return "R11_WALL"
	case .R12_NULL: return "R12_NULL"
	}
	return "?"
}

main :: proc() {
	genome_dir := "C:/code land/clean-rust/Orraea-Odin/blastema-a002/genomes"
	name := "stemmoved"
	if len(os.args) > 1 { genome_dir = os.args[1] }
	if len(os.args) > 2 { name = os.args[2] }
	text, err := os.read_entire_file(fmt.tprintf("%s/%s.txt", genome_dir, name), context.allocator)
	if err != nil { fmt.eprintln("cannot read genome"); os.exit(2) }
	g, ok := genome_read(string(text))
	if !ok { fmt.eprintln("genome invalid"); os.exit(2) }

	sels  := [?]party.Selector{.PLAIN, .BLASTEMA, .BLASTEMA_TIE, .DIE}
	liars := [?]party.Liar{.NONE, .TIE}

	table: [len(party.REGIMES)][len(sels)][len(liars)]party.Row
	for r, ri in party.REGIMES { for s, si in sels { for l, li in liars {
		table[ri][si][li] = party.run_cell(s, l, r, SEEDS, &g)
	} } }

	fmt.printfln("PERFECT_CELL_PARTY_A001 seeds=%d ticks=%d genome=%s", SEEDS, party.TICKS, name)
	fmt.println("accuracy per mille after tick 32 (clean / lied-to), worst single life in brackets")
	fmt.printfln("%-10s | %-17s | %-17s | %-17s | %-17s | ref", "regime", "PLAIN", "BLASTEMA", "BLAST_TIE", "APATE_DIE")
	for r, ri in party.REGIMES {
		ops: u64
		ref := pc.eval_cell_game(.PERFECT_CELL, .FULL_PERFECT, r, &ops)
		line := strings.builder_make(context.temp_allocator)
		for _, si in sels {
			a := table[ri][si][0]; b := table[ri][si][1]
			fmt.sbprintf(&line, "%4d / %4d [%3d] | ", pc.pc_permille(a.hits, a.tot), pc.pc_permille(b.hits, b.tot), b.worst_seed_pm)
		}
		fmt.printfln("%-10s | %s%d", reg_name(r), strings.to_string(line), ref.acc_pm)
	}

	// Lie damage = clean minus lied-to, summed over regimes where something can be learned (not the null).
	fmt.println("\nlie damage (clean - lied-to, per mille, mean over R0 R6 R7 R8 R9 R11) and switches per life")
	for s, si in sels {
		dh, dt, lh, lt: u64
		sw, open: u64
		lies: u64
		for r, ri in party.REGIMES {
			if r == .R12_NULL { continue }
			a := table[ri][si][0]; b := table[ri][si][1]
			dh += a.hits; dt += a.tot; lh += b.hits; lt += b.tot
			sw += b.switches; open += b.open_sum; lies += b.lies
		}
		clean := pc.pc_permille(dh, dt); lied := pc.pc_permille(lh, lt)
		fmt.printfln("%-10s clean=%d lied=%d damage=%d  lies=%d  switches=%d  open_x100=%d", sel_name(s), clean, lied, int(clean) - int(lied), lies, sw, pc.pc_permille(open, lt) / 10)
	}

	// Determinism: the same table again, bit for bit.
	again := party.run_cell(.BLASTEMA, .TIE, .R9_JOINT_XOR, SEEDS, &g)
	first := table[4][1][1]
	fmt.printfln("\ndeterministic: %v", again == first)
	fmt.printfln("null control R12 (should sit near 250): PLAIN=%d BLASTEMA=%d DIE=%d",
		pc.pc_permille(table[6][0][0].hits, table[6][0][0].tot), pc.pc_permille(table[6][1][0].hits, table[6][1][0].tot), pc.pc_permille(table[6][3][0].hits, table[6][3][0].tot))
}
