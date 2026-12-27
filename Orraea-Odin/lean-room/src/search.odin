// Looks up Lean's and Mathlib's declarations by words, in the list that lean/Index.lean made.
package lean_room

import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:slice"
import "core:strconv"
import "core:strings"

WORDS_MAX :: 12
QUERY_MAX :: 400
SHOWN_DEFAULT :: 10
SHOWN_MAX :: 40

Found :: struct {
	name:      string,
	needs:     string `json:"import"`, // the module; Init needs no import
	line:      int,
	statement: string `json:"statement,omitempty"`,
	made_from: string `json:"made_from,omitempty"`, // instead of the statement, for a generated name
	about:     string `json:"about,omitempty"`,
	note:      string `json:"note,omitempty"`,
}

Findings :: struct {
	results:   []Found,
	matches:   int,
	all_words: bool,
	advice:    string `json:"advice,omitempty"`,
	mathlib:   string,
}

Hit :: struct {
	row:    string,
	name:   string,
	words:  int,
	points: int,
}

lower :: proc(b: u8) -> u8 {
	return b + 32 if b >= 'A' && b <= 'Z' else b
}

letter :: proc(b: u8) -> bool {
	return b >= 'a' && b <= 'z' || b >= 'A' && b <= 'Z' || b >= 0x80
}

// 0: not there, 1: inside another word, 2: a word of its own, as in exists_infinite_prime or isClosed.
// `word` is already in lower case. Letters outside ASCII match exactly.
holds :: proc(text, word: string) -> (how: int) {
	if len(word) > len(text) do return 0
	first := word[0]
	last_start := len(text) - len(word)
	outer: for i in 0 ..= last_start {
		if lower(text[i]) != first do continue
		for j in 1 ..< len(word) do if lower(text[i + j]) != word[j] do continue outer
		how = 1
		starts := i == 0 || !letter(text[i - 1]) || (text[i] >= 'A' && text[i] <= 'Z')
		end := i + len(word)
		if end < len(text) && text[end] == 's' do end += 1
		if starts && (end >= len(text) || !(text[end] >= 'a' && text[end] <= 'z')) do return 2
	}
	return how
}

next_field :: proc(rest: ^string) -> string {
	end := strings.index_byte(rest^, '\t')
	if end < 0 {
		field := rest^
		rest^ = ""
		return field
	}
	field := rest[:end]
	rest^ = rest[end + 1:]
	return field
}

words_of :: proc(query: string) -> []string {
	words: [dynamic]string
	for raw in strings.fields(strings.to_lower(query)) {
		w := strings.trim(raw, "`\"',;?")
		if w == "" || slice.contains(words[:], w) || len(words) == WORDS_MAX do continue
		append(&words, w)
	}
	return words[:]
}

better :: proc(a, b: Hit) -> bool {
	if a.words != b.words do return a.words > b.words
	if a.points != b.points do return a.points > b.points
	if len(a.name) != len(b.name) do return len(a.name) < len(b.name)
	return a.name < b.name
}

rate :: proc(row, phrase: string, words, singular: []string) -> (hit: Hit) {
	hit.row = row
	rest := row
	hit.name = next_field(&rest)
	_, _ = next_field(&rest), next_field(&rest)
	flags := next_field(&rest)
	statement := next_field(&rest)
	about := rest
	last := hit.name[strings.last_index_byte(hit.name, '.') + 1:]
	for w, i in words {
		s := singular[i]
		points := 0
		if len(w) > 2 || len(words) == 1 {
			if len(hit.name) == len(w) && holds(hit.name, w) > 0 do points = 60
			else if len(last) == len(w) && holds(last, w) > 0 do points = 9
			else do points = holds(hit.name, s) * 4
		}
		points += holds(statement, s) + holds(about, s)
		if points > 0 do hit.words += 1
		hit.points += points
	}
	if len(words) > 1 && holds(statement, phrase) > 0 do hit.points += 40
	if strings.contains_rune(flags, 'd') do hit.points -= 12
	return hit
}

search :: proc(room: ^Room, args: json.Object) -> (answer: Findings, err: Err) {
	for key in args do if key != "query" && key != "limit" do return answer, fmt.aprintf("INVALID: unknown argument %q", key)
	query, _ := args["query"].(json.String)
	if len(query) > QUERY_MAX do return answer, "INVALID: the query is longer than 400 bytes"
	words := words_of(query)
	if len(words) == 0 do return answer, "INVALID: query needs at least one word"
	limit := SHOWN_DEFAULT
	#partial switch v in args["limit"] {
	case nil, json.Null:
	case json.Integer:
		limit = int(v)
	case json.Float:
		limit = int(v) if v == f64(int(v)) else 0
	case:
		limit = 0
	}
	if limit < 1 || limit > SHOWN_MAX do return answer, fmt.aprintf("INVALID: limit must be a whole number from 1 to %d", SHOWN_MAX)
	phrase := strings.join(strings.fields(strings.to_lower(query)), " ") // a formula, spaced as in the list
	// "primes" should also find `prime`.
	singular := make([]string, len(words))
	for w, i in words do singular[i] = w[:len(w) - 1] if len(w) > 3 && w[len(w) - 1] == 's' && w[len(w) - 2] != 's' else w

	list, map_err := virtual.map_file(path_of(room, "room\\names.tsv"), {.Read})
	if map_err != nil do return answer, "SANDBOX: the list of names could not be opened"
	defer virtual.unmap_file(list)
	best: [dynamic]Hit // the best few so far, best first
	most := 1
	rows := string(list)
	for len(rows) > 0 {
		end := strings.index_byte(rows, '\n')
		if end < 0 do break
		row := rows[:end]
		rows = rows[end + 1:]
		hit := rate(row, phrase, words, singular)
		if hit.words < most do continue
		if hit.words > most {
			most = hit.words
			answer.matches = 0
			clear(&best)
		}
		answer.matches += 1
		if len(best) == limit && !better(hit, best[limit - 1]) do continue
		if len(best) == limit do pop(&best)
		at := len(best)
		for at > 0 && better(hit, best[at - 1]) do at -= 1
		inject_at(&best, at, hit)
	}
	answer.results = make([]Found, len(best))
	for hit, i in best {
		rest := strings.clone(hit.row) // the list is let go below
		f := &answer.results[i]
		f.name = next_field(&rest)
		f.needs = next_field(&rest)
		f.line, _ = strconv.parse_int(next_field(&rest))
		flags := next_field(&rest)
		if strings.contains_rune(flags, 'g') do f.made_from = next_field(&rest)
		else do f.statement = next_field(&rest)
		f.about = rest
		if strings.contains_rune(flags, 'd') do f.note = "deprecated: a newer name exists"
	}
	answer.all_words = most == len(words)
	answer.mathlib = MATHLIB_VERSION
	if len(best) == 0 do answer.advice = "Nothing matches. Try fewer or shorter words, such as parts of a Lean name."
	else if !answer.all_words do answer.advice = "Nothing holds every word. These hold the most of them."
	return answer, nil
}
