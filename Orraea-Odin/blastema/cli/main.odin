package main

import bl "../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"

USAGE :: `usage: blastema grow KIND TRIES SEED OUT_FILE [START_FILE]
                                              let one contender climb on the training lives
       blastema judge GENOME_DIR OUT_DIR      play all grown contenders once on lives none has met
       blastema senses GENOME_DIR OUT_FILE    look inside the stem cell in worlds that stay as they are
       blastema hunt                          find Nemesis' best all-rounder for the training lives`

pct :: proc(h, herds: int) -> f64 { return 100 * f64(h) / f64(herds * bl.SIDE * bl.LIFE) }

main :: proc() {
	code := 2
	switch {
	case (len(os.args) == 6 || len(os.args) == 7) && os.args[1] == "grow":
		code = grow(os.args[2], os.args[3], os.args[4], os.args[5], os.args[6] if len(os.args) == 7 else "")
	case len(os.args) == 4 && os.args[1] == "judge":
		code = judge(os.args[2], os.args[3])
	case len(os.args) == 4 && os.args[1] == "senses":
		code = senses(os.args[2], os.args[3])
	case len(os.args) == 2 && os.args[1] == "hunt":
		code = hunt()
	case:
		fmt.eprintln(USAGE)
	}
	os.exit(code)
}

grow :: proc(name, tries, seed, path, start: string) -> int {
	t0 := time.tick_now()
	n, ok := strconv.parse_int(tries, 10)
	s, fine := strconv.parse_int(seed, 10)
	if !ok || !fine || n < 1 || s < 0 { return 2 }
	hs := training_habitats()
	train, choice := make_herds(make_lives(256, SEED_TRAIN, hs[:])), make_herds(make_lives(2048, SEED_CHOICE, hs[:]))
	kind := kind_of(name)
	g := new(bl.Genome)
	newborn(g, kind)
	if start != "" {
		text, err := os.read_entire_file(start, context.allocator)
		good: bool
		if err == nil { g^, good = genome_read(string(text)) }
		if !good || g.n != kind.jobs { fmt.eprintln("bad start"); return 1 }
	}
	first := pct(hits(g, choice), len(choice))
	best, top := climb(g, train, kind.climb, n, 1000 + u64(s))
	fmt.printfln("%s,%s,%.2f,%d,%d,%.0f", name, seed, first, top, hits(&best, choice), time.duration_seconds(time.tick_since(t0)))
	return 0 if os.write_entire_file(path, transmute([]u8)genome_text(&best)) == nil else 1
}

hunt :: proc() -> int {
	hs := training_habitats()
	train, choice := make_herds(make_lives(256, SEED_TRAIN, hs[:])), make_herds(make_lives(2048, SEED_CHOICE, hs[:]))
	codes := take_census(4)
	best := Scored{-1, 0}
	for s in best_of(codes, train) {
		g := bl.Genome{n = 1, slow = 5}
		g.jobs[0] = from_nemesis(s.code)
		if v := (Scored{hits(&g, choice), s.code}); better(v, best) { best = v }
	}
	fmt.printfln("machines %d, all-rounder %d, choice %.2f", len(codes), best.code, pct(best.hits, len(choice)))
	return 0 if best.code == ALL_ROUNDER else 1
}

judge :: proc(from, to: string) -> int {
	hs := final_habitats()
	lives := make_lives(FINAL_LIVES, SEED_FINAL, hs[:])
	herds := make_herds(lives)
	players: [dynamic]Player
	genomes: [dynamic]bl.Genome
	nemesis := bl.Genome{n = 1, slow = 5}
	nemesis.jobs[0] = from_nemesis(ALL_ROUNDER)
	append(&genomes, nemesis)
	append(&players, play_genome("nemesis", &nemesis, herds))
	jobs: [dynamic]bl.Job
	append(&jobs, nemesis.jobs[0], from_nemesis(QUICK))
	stem: bl.Genome
	for c in CONTENDERS {
		text, err := os.read_entire_file(fmt.tprintf("%s/%s.txt", from, c.name), context.allocator)
		if err != nil { fmt.eprintln("no genome for", c.name); return 1 }
		g, ok := genome_read(string(text))
		if !ok { fmt.eprintln("bad genome", c.name); return 1 }
		append(&genomes, g)
		append(&players, play_genome(c.name, &g, herds))
		if !c.climb.moody { for j in g.jobs[:g.n] { append(&jobs, j) } }
		if c.name == "stem" { stem = g }
	}
	for code in SPECIALISTS { append(&jobs, from_nemesis(code)) }
	append(&players, play_crowd("stem jobs all at once", &stem, lives))
	append(&players, play_tiles("tiles qst-v2 + reservoir", .QST_V2, .RESERVOIR, lives, hs[:]))
	append(&players, play_tiles("tiles fading sum + two strikes", .FADING_SUM, .TWO_STRIKES, lives, hs[:]))
	append(&players, play_told("cheat told the habitat", jobs[:], lives, hs[:]))

	b: strings.Builder
	fmt.sbprintln(&b, "player,right,ticks,percent")
	for &p in players { csv(&b, &p) }
	fmt.print(strings.to_string(b))
	_ = os.write_entire_file(fmt.tprintf("%s/final.csv", to), transmute([]u8)strings.to_string(b))

	strings.builder_reset(&b)
	fmt.sbprintln(&b, "genome,jobs,steps_carried,steps_run,changes_per_100_ticks")
	for &g, i in genomes {
		all := 0
		for j in g.jobs[:g.n] { all += j.n }
		steps, changes := habits(&g, lives[:64])
		fmt.sbprintfln(&b, "%s,%d,%d,%.2f,%.2f", players[i].name, g.n, all, steps, changes)
	}
	fmt.print(strings.to_string(b))
	_ = os.write_entire_file(fmt.tprintf("%s/size.csv", to), transmute([]u8)strings.to_string(b))

	strings.builder_reset(&b)
	fmt.sbprintln(&b, "ours,theirs,mean_difference_points,standard_error,more_than_three_errors")
	find :: proc(ps: []Player, name: string) -> ^Player { for &p in ps { if p.name == name { return &p } }; panic("no such player") }
	for pair in ([?][2]string{{"stem", "nemesis"}, {"stem", "plain"}, {"moody", "plain"}, {"moody", "stem"}, {"moodystem", "moody"}, {"moodystem", "stem"}, {"stem3", "stem"}, {"stem", "taster"}, {"stem", "truster"}, {"stem", "forgetful"}, {"stem", "stem jobs all at once"}, {"moodystem", "plain"}, {"moodystem", "nemesis"}, {"leanmoody", "leanplain"}, {"leanstem", "leanplain"}, {"leanstem", "leanmoody"}, {"leanstem4", "leanstem"}, {"leanstem4", "leanmoody"}, {"leanstem4", "moody"}}) {
		fmt.sbprintln(&b, versus(find(players[:], pair[0]), find(players[:], pair[1])))
	}
	fmt.print(strings.to_string(b))
	_ = os.write_entire_file(fmt.tprintf("%s/versus.csv", to), transmute([]u8)strings.to_string(b))

	strings.builder_reset(&b)
	fmt.sbprint(&b, "life")
	for p in players { fmt.sbprintf(&b, ",\"%s\"", p.name) }
	fmt.sbprintln(&b)
	for i in 0 ..< len(lives) {
		fmt.sbprint(&b, i)
		for p in players { fmt.sbprintf(&b, ",%d", p.each[i]) }
		fmt.sbprintln(&b)
	}
	_ = os.write_entire_file(fmt.tprintf("%s/lives.csv", to), transmute([]u8)strings.to_string(b))

	// at home: whole lives in one habitat
	strings.builder_reset(&b)
	fmt.sbprint(&b, "prey,noise,stay,nemesis")
	for c in CONTENDERS { fmt.sbprintf(&b, ",%s", c.name) }
	fmt.sbprintln(&b)
	for h, i in hs {
		home := make_herds(make_lives(64, SEED_HOMES << 8 | u64(i), {h}))
		defer delete(home)
		fmt.sbprintf(&b, "%v,%d,%d", h.prey, h.noise, h.dwell)
		for &g in genomes { fmt.sbprintf(&b, ",%d", hits(&g, home)) }
		fmt.sbprintln(&b)
	}
	_ = os.write_entire_file(fmt.tprintf("%s/homes.csv", to), transmute([]u8)strings.to_string(b))
	return 0
}
