package main

import bl "../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"

USAGE :: `usage: blastema ROUND grow KIND TRIES SEED OUT_FILE [START_FILE]
                                              let one contender climb on the training lives
       blastema ROUND judge GENOME_DIR OUT_DIR      play all grown contenders once on lives none has met
       blastema ROUND senses GENOME_DIR OUT_FILE    look inside the stem cells in worlds that stay as they are
       blastema 2 beat GENOME_DIR OUT_FILE         one world after another, with a beat and without
       blastema ROUND hear GENOME_DIR OUT_DIR       what the third feeling says in such worlds, and how much of the pace each feeling explains`

pct :: proc(h, herds: int) -> f64 { return 100 * f64(h) / f64(herds * bl.SIDE * bl.LIFE) }

main :: proc() {
	code := 2
	args := os.args[min(2, len(os.args)):]
	r := ROUNDS[int(len(os.args) > 1 && os.args[1] == "2")]
	switch {
	case len(os.args) < 3 || os.args[1] != "1" && os.args[1] != "2":
		fmt.eprintln(USAGE)
	case (len(args) == 5 || len(args) == 6) && args[0] == "grow":
		code = grow(r, args[1], args[2], args[3], args[4], args[5] if len(args) == 6 else "")
	case len(args) == 3 && args[0] == "judge":
		code = judge(r, args[1], args[2])
	case len(args) == 3 && args[0] == "senses":
		code = senses(r, args[1], args[2])
	case len(args) == 3 && args[0] == "beat":
		code = beat(r, args[1], args[2])
	case len(args) == 3 && args[0] == "hear":
		code = hear(r, args[1], args[2])
	case:
		fmt.eprintln(USAGE)
	}
	os.exit(code)
}

grow :: proc(r: Round, name, tries, seed, path, start: string) -> int {
	t0 := time.tick_now()
	n, ok := strconv.parse_int(tries, 10)
	s, fine := strconv.parse_int(seed, 10)
	if !ok || !fine || n < 1 || s < 0 { return 2 }
	hs := training_habitats(r)
	train, choice := make_herds(make_lives(256, r.seeds + TRAIN, hs)), make_herds(make_lives(2048, r.seeds + CHOICE, hs))
	kind := kind_of(name)
	g := new(bl.Genome)
	newborn(g, kind)
	if start != "" {
		text, err := os.read_entire_file(start, context.allocator)
		good: bool
		if err == nil { g^, good = genome_read(string(text)) }
		if !good || g.n != kind.jobs { fmt.eprintln("bad start"); return 1 }
		if g.third == .NONE { g.third, g.news, g.news_slow = kind.climb.third, news_steps(kind.climb.third), news_slow(kind.climb.third) } // without a say as yet
		if g.third != kind.climb.third { fmt.eprintln("start has another third feeling"); return 1 }
	}
	first := pct(hits(g, choice), len(choice))
	best, top := climb(g, train, kind.climb, n, 1000 + u64(s))
	fmt.printfln("%s,%s,%.2f,%d,%d,%.0f", name, seed, first, top, hits(&best, choice), time.duration_seconds(time.tick_since(t0)))
	return 0 if os.write_entire_file(path, transmute([]u8)genome_text(&best)) == nil else 1
}

judge :: proc(r: Round, from, to: string) -> int {
	hs := final_habitats(r)
	lives := make_lives(FINAL_LIVES, r.seeds + FINAL, hs[:])
	herds := make_herds(lives)
	players: [dynamic]Player
	genomes: [dynamic]bl.Genome
	grown: [dynamic]string
	nemesis := bl.Genome{n = 1, slow = 5}
	nemesis.jobs[0] = from_nemesis(ALL_ROUNDER)
	append(&genomes, nemesis)
	append(&players, play_genome("nemesis", &nemesis, herds))
	jobs: [dynamic]bl.Job
	append(&jobs, nemesis.jobs[0], from_nemesis(QUICK))
	first, fine := genome_file(from, "first")
	if !fine { fmt.eprintln("the first Blastema is missing"); return 1 }
	append(&genomes, first)
	append(&players, play_genome("first", &first, herds))
	append(&grown, "first")
	if dancer, here := genome_file(from, "dancer"); here { // round one's `stemmoved`, which learned the beat
		append(&genomes, dancer)
		append(&players, play_genome("dancer", &dancer, herds))
		append(&grown, "dancer")
	}
	for c in CONTENDERS {
		if !os.exists(fmt.tprintf("%s/%s.txt", from, c.name)) { fmt.println("not grown in this round:", c.name); continue }
		append(&grown, c.name)
		g, ok := genome_file(from, c.name)
		if !ok || g.third != c.climb.third { fmt.eprintln("no good genome for", c.name); return 1 }
		append(&genomes, g)
		append(&players, play_genome(c.name, &g, herds))
		if !c.climb.moody { for j in g.jobs[:g.n] { append(&jobs, j) } }
	}
	for code in SPECIALISTS { append(&jobs, from_nemesis(code)) }
	append(&players, play_tiles("tiles qst-v2 + reservoir", .QST_V2, .RESERVOIR, lives, hs[:]))
	append(&players, play_tiles("tiles fading sum + two strikes", .FADING_SUM, .TWO_STRIKES, lives, hs[:]))
	append(&players, play_told("cheat told the habitat", jobs[:], lives, hs[:], r))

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
	find :: proc(ps: []Player, name: string) -> ^Player { for &p in ps { if p.name == name { return &p } }; return nil }
	for pair in ([?][2]string {
		{"stem", "first"}, {"stemmoved", "dancer"}, {"dancer", "stem"}, {"stem", "plain"}, {"moody", "plain"}, {"stem", "moody"},
		{"stemmoved", "stem"}, {"stemmoved", "stemnews"}, {"stemmoved", "stemfake"}, {"stemnews", "stem"}, {"stemnews", "stemfake"}, {"stemfake", "stem"},
		{"stemtold", "stem"}, {"stemtold", "stemmoved"},
		{"moodymoved", "moody"}, {"moodynews", "moody"}, {"moodyfake", "moody"}, {"moodytold", "moodymoved"},
		{"stemmoved", "moodymoved"}, {"stemmoved", "moodytold"}, {"stemmoved", "plain"}, {"stemmoved", "nemesis"},
		{"leanmoved", "leanstem"}, {"leanmoved", "leanfake"}, {"leannews", "leanstem"}, {"leanfake", "leanstem"}, {"stemmoved", "leanmoved"},
	}) {
		ours, theirs := find(players[:], pair[0]), find(players[:], pair[1])
		if ours != nil && theirs != nil { fmt.sbprintln(&b, versus(ours, theirs)) }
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
	for name in grown { fmt.sbprintf(&b, ",%s", name) }
	fmt.sbprintln(&b)
	for h, i in hs {
		home := make_herds(make_lives(64, (r.seeds + HOMES) << 8 | u64(i), {h}))
		defer delete(home)
		fmt.sbprintf(&b, "%v,%d,%d", h.prey, h.noise, h.dwell)
		for &g in genomes { fmt.sbprintf(&b, ",%d", hits(&g, home)) }
		fmt.sbprintln(&b)
	}
	_ = os.write_entire_file(fmt.tprintf("%s/homes.csv", to), transmute([]u8)strings.to_string(b))
	return 0
}
