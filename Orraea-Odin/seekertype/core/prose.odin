package seeker_core

// Prose analytics: Prose Health, Rhythm Map / Sentence Variation and the editing lenses.
// Text math only, no models. 1:1 port of the Angular app's
// src/app/lib/analytics/text-analytics.ts and writing-lenses.ts; offsets are UTF-8 bytes.
// Everything a report holds is allocated from the allocator passed in, so a caller can
// drop a whole report by resetting one arena.

import "base:runtime"
import "core:math"
import "core:slice"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

Severity :: enum u8 {Low, Medium, High}

Sentence_Bucket :: enum u8 {One, B2_6, B7_15, B16_25, B26_39, B40}
SENTENCE_BUCKET_TEXT := [Sentence_Bucket]string{.One = "1", .B2_6 = "2-6", .B7_15 = "7-15", .B16_25 = "16-25", .B26_39 = "26-39", .B40 = "40+"}
SENTENCE_BUCKET_LABEL := [Sentence_Bucket]string{.One = "1 word", .B2_6 = "2-6 words", .B7_15 = "7-15 words", .B16_25 = "16-25 words", .B26_39 = "26-39 words", .B40 = "40+ words"}

Text_Range :: struct {
	from, to: int,
}

Cadence_Sentence :: struct {
	from, to:  int,
	paragraph: int,
	words:     int,
	bucket:    Sentence_Bucket,
}

Lens :: enum u8 {Keyword, Repetition, Proximity, Cadence, Negation, Ornament, Distance, Diction}
LENS_LABEL := [Lens]string{
	.Keyword = "Echo", .Repetition = "Phrases", .Proximity = "Proximity", .Cadence = "Cadence",
	.Negation = "Negation", .Ornament = "Ornament", .Distance = "Distance", .Diction = "Diction",
}
LENS_DESCRIPTION := [Lens]string{
	.Keyword = "repeated words and local pressure", .Repetition = "repeated multi-word phrases",
	.Proximity = "nearby repeated roots", .Cadence = "sentence rhythm hotspots",
	.Negation = "no / not / never / without frames", .Ornament = "lush or overloaded prose",
	.Distance = "felt / seemed / noticed filters", .Diction = "register shifts and texture bands",
}

Lens_Item :: struct {
	label:    string,
	detail:   string,
	count:    int,
	severity: Severity,
	ranges:   []Text_Range,
}

Lens_Summary :: struct {
	count:    int,
	severity: Severity,
}

Keyword :: struct {
	word:    string,
	count:   int,
	percent: f32,
}

Overview_Tone :: enum u8 {Good, Low, Medium, High}
Overview_Chip :: struct {
	label, value: string,
	tone:         Overview_Tone,
}

Prose_Report :: struct {
	words, characters, characters_no_spaces: int,
	sentences, paragraphs:                    int,
	reading_level:                            string,
	reading_seconds, speaking_seconds:        int,
	average_sentence:                         f32,
	sentence_sd:                              f32,
	flow_score:                               int,
	distribution:                             [Sentence_Bucket]int,
	consecutive_patterns:                     int,
	dominant:                                 Sentence_Bucket,
	variety:                                  int,
	monotony:                                 bool,
	keywords:                                 []Keyword,
	cadence:                                  []Cadence_Sentence,
	lenses:                                   [Lens][]Lens_Item,
	summary:                                  [Lens]Lens_Summary,
	overview:                                 [5]Overview_Chip,
}

is_stop_word :: proc "contextless" (w: string) -> bool {
	switch w {
	case "the", "a", "an", "and", "or", "but", "in", "on", "at", "to", "for", "of",
	     "with", "by", "from", "as", "is", "was", "are", "were", "been", "be", "have", "has",
	     "had", "do", "does", "did", "will", "would", "could", "should", "may", "might", "must", "shall",
	     "can", "need", "dare", "ought", "used", "it", "its", "this", "that", "these", "those", "i",
	     "you", "he", "she", "we", "they", "me", "him", "her", "us", "them", "my", "your",
	     "his", "our", "their", "mine", "yours", "hers", "ours", "theirs", "what", "which", "who", "whom",
	     "whose", "where", "when", "why", "how", "all", "each", "every", "both", "few", "more", "most",
	     "other", "some", "such", "no", "nor", "not", "only", "own", "same", "so", "than", "too",
	     "very", "just", "also", "now", "here", "there", "then", "once", "if", "into", "through", "during",
	     "before", "after", "above", "below", "up", "down", "out", "off", "over", "under", "again", "further",
	     "any", "about":
		return true
	}
	return false
}

distance_word :: proc "contextless" (w: string) -> (string, bool) {
	switch w {
	case "felt", "feel":
		return "interior filter", true
	case "seemed", "seem":
		return "uncertainty filter", true
	case "noticed", "notice", "saw", "heard":
		return "perception filter", true
	case "realized", "realize", "thought", "wondered":
		return "interiority filter", true
	case "began", "started":
		return "delay verb", true
	case "managed", "tried":
		return "effort filter", true
	}
	return "", false
}

is_abstract_noun :: proc "contextless" (w: string) -> bool {
	switch w {
	case "truth", "shape", "weight", "silence", "memory", "world", "light", "darkness", "fear", "hope", "grief", "power",
	     "presence", "absence", "motion", "time", "space", "meaning", "certainty", "attention", "concern", "effort", "exhaustion":
		return true
	}
	return false
}

Diction_Band :: struct {
	label, detail: string,
	words:         []string,
}
DICTION_BANDS := [4]Diction_Band{
	{"technical", "system or mechanism diction", {"system", "operator", "claim", "signal", "protocol", "module", "architecture"}},
	{"poetic", "abstract lyrical diction", {"truth", "silence", "memory", "light", "shadow", "shape", "weight"}},
	{"physical", "body or material diction", {"hand", "hands", "lungs", "breath", "bones", "skin", "grass", "stone"}},
	{"violent", "impact or rupture diction", {"break", "tore", "rip", "wrenched", "shard", "deadly", "brutal"}},
}

// ------------------------------------------------------------------ tokens

Prose_Token :: struct {
	from, to: int,
	norm:     string, // normalizeLexeme
	low:      string, // lowercase text without apostrophes (writing-lenses tokenize)
	root:     string, // stemWord
	runes:    int,    // length of norm in code points
}

@(private = "file")
is_word_rune :: proc(r: rune) -> bool {
	return unicode.is_letter(r) || unicode.is_digit(r)
}

// [\p{L}\p{N}]+(?:['’-][\p{L}\p{N}]+)*
prose_next_word :: proc(text: string, i: int) -> (from, to: int, ok: bool) {
	j := i
	for j < len(text) {
		r, w := utf8.decode_rune_in_string(text[j:])
		if is_word_rune(r) do break
		j += w
	}
	if j >= len(text) do return 0, 0, false
	from = j
	for j < len(text) {
		r, w := utf8.decode_rune_in_string(text[j:])
		if is_word_rune(r) {
			j += w
			continue
		}
		if (r == '\'' || r == 0x2019 || r == '-') && j + w < len(text) {
			r2, _ := utf8.decode_rune_in_string(text[j + w:])
			if is_word_rune(r2) {
				j += w
				continue
			}
		}
		break
	}
	return from, j, true
}

// normalizeLexeme: fold Latin marks, lowercase, keep letters/digits/'/-, trim edge '-.
@(private = "file")
normalize_lexeme :: proc(word: string, allocator: runtime.Allocator) -> (string, int) {
	sb := strings.builder_make(0, len(word), allocator)
	for r in word {
		f := r
		if f < 0x250 || f == 0x2019 do f = fold_latin(f)
		f = unicode.to_lower(f)
		if is_word_rune(f) || f == '\'' || f == '-' do strings.write_rune(&sb, f)
	}
	s := strings.to_string(sb)
	lo, hi := 0, len(s)
	for lo < hi && (s[lo] == '\'' || s[lo] == '-') do lo += 1
	for hi > lo && (s[hi - 1] == '\'' || s[hi - 1] == '-') do hi -= 1
	s = s[lo:hi]
	return s, utf8.rune_count_in_string(s)
}


STEM_SUFFIXES := [?]string{"ingly", "edly", "ingly", "ment", "ness", "tion", "sion", "able", "ible", "less", "ously", "edly", "ing", "ers", "ies", "ied", "est", "ism", "ist", "ous", "ive", "ful", "ly", "ed", "es", "er", "s"}

@(private = "file")
stem_word :: proc(norm: string, allocator: runtime.Allocator) -> string {
	b := make([dynamic]u8, 0, len(norm) + 1, allocator)
	for i in 0 ..< len(norm) do if norm[i] != '\'' && norm[i] != '-' do append(&b, norm[i])
	if utf8.rune_count(b[:]) <= 4 do return string(b[:])
	for suf in STEM_SUFFIXES {
		if strings.has_suffix(string(b[:]), suf) && utf8.rune_count(b[:]) - len(suf) >= 3 {
			resize(&b, len(b) - len(suf))
			break
		}
	}
	n := len(b)
	if n > 3 && b[n - 1] == 'i' do b[n - 1] = 'y'
	n = len(b)
	if n >= 3 && b[n - 1] == b[n - 2] && strings.index_byte("bcdfghjklmnpqrstvwxyz", b[n - 1]) >= 0 do resize(&b, n - 1)
	return string(b[:])
}

// countSyllables (text-analytics variant: vowel pairs, no exception tables)
@(private = "file")
prose_syllables :: proc(norm: string) -> int {
	buf: [256]u8
	n := 0
	for i in 0 ..< len(norm) do if norm[i] != '\'' && norm[i] != '-' && n < len(buf) {
		buf[n] = norm[i]
		n += 1
	}
	v := string(buf[:n])
	if utf8.rune_count_in_string(v) <= 3 do return 1
	isv :: proc(c: u8) -> bool {return c == 'a' || c == 'e' || c == 'i' || c == 'o' || c == 'u' || c == 'y'}
	m := len(v)
	if m >= 3 && v[m - 2] == 'e' && v[m - 1] == 's' && !(v[m - 3] == 'l' || isv(v[m - 3])) do v = v[:m - 3]
	else if m >= 2 && v[m - 2] == 'e' && v[m - 1] == 'd' do v = v[:m - 2]
	else if m >= 2 && v[m - 1] == 'e' && !(v[m - 2] == 'l' || isv(v[m - 2])) do v = v[:m - 2]
	if len(v) > 0 && v[0] == 'y' do v = v[1:]
	count, run := 0, 0
	for i in 0 ..= len(v) {
		if i < len(v) && isv(v[i]) {
			run += 1
		} else if run > 0 {
			count += (run + 1) / 2 // [aeiouy]{1,2}
			run = 0
		}
	}
	return max(count, 1)
}

@(private = "file")
bucket_of :: proc(n: int) -> Sentence_Bucket {
	switch {
	case n <= 1:  return .One
	case n <= 6:  return .B2_6
	case n <= 15: return .B7_15
	case n <= 25: return .B16_25
	case n <= 39: return .B26_39
	}
	return .B40
}

@(private = "file")
severity_score :: proc(score: int) -> Severity {
	if score >= 4 do return .High
	if score >= 2 do return .Medium
	return .Low
}

@(private = "file")
severity_count :: proc(count, medium, high: int) -> Severity {
	if count >= high do return .High
	if count >= medium do return .Medium
	return .Low
}

@(private = "file")
count_words :: proc(s: string) -> (n: int) {
	i := 0
	for {
		_, to, ok := prose_next_word(s, i)
		if !ok do return
		n += 1
		i = to
	}
}

@(private = "file")
is_space_byte :: proc(c: u8) -> bool {
	return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' || c == '\v'
}

// ------------------------------------------------------------------ analysis

prose_analyze :: proc(text: string, allocator := context.allocator) -> (r: Prose_Report) {
	context.allocator = allocator
	// tokens
	toks := make([dynamic]Prose_Token, 0, len(text) / 5 + 8)
	{
		i := 0
		for {
			from, to, ok := prose_next_word(text, i)
			if !ok do break
			norm, runes := normalize_lexeme(text[from:to], allocator)
			low := strings.to_lower(text[from:to])
			if strings.contains_any(low, "'’") {
				low, _ = strings.remove_all(low, "'")
				low, _ = strings.remove_all(low, "’")
			}
			append(&toks, Prose_Token{from = from, to = to, norm = norm, low = low, root = stem_word(norm, allocator), runes = runes})
			i = to
		}
	}
	r.words = len(toks)
	for c in text do if c != '\n' && c != '\r' do r.characters += 1
	for c in text do if !unicode.is_space(c) do r.characters_no_spaces += 1

	// getSentences: split on [.!?]+ (trimmed, non-empty)
	sent_lengths := make([dynamic]int, 0, 64)
	{
		start := 0
		for i := 0; i <= len(text); i += 1 {
			if i < len(text) && text[i] != '.' && text[i] != '!' && text[i] != '?' do continue
			seg := strings.trim_space(text[start:i])
			if seg != "" do append(&sent_lengths, count_words(seg))
			for i + 1 < len(text) && (text[i + 1] == '.' || text[i + 1] == '!' || text[i + 1] == '?') do i += 1
			start = i + 1
		}
	}
	r.sentences = len(sent_lengths)
	// getParagraphs: split on \n\n+
	{
		start := 0
		i := 0
		for i <= len(text) {
			if i < len(text) && !(text[i] == '\n' && i + 1 < len(text) && text[i + 1] == '\n') {
				i += 1
				continue
			}
			if strings.trim_space(text[start:min(i, len(text))]) != "" do r.paragraphs += 1
			for i < len(text) && text[i] == '\n' do i += 1
			start = i
			if i >= len(text) do break
		}
	}
	// reading level
	syl := 0
	for t in toks do syl += prose_syllables(t.norm)
	r.reading_level = "N/A"
	if r.words > 0 && r.sentences > 0 {
		grade := 0.39 * f64(r.words) / f64(r.sentences) + 11.8 * f64(syl) / f64(r.words) - 15.59
		switch {
		case grade < 1:  r.reading_level = "Kindergarten"
		case grade < 6:  r.reading_level = "1st-5th Grade"
		case grade < 9:  r.reading_level = "6th-8th Grade"
		case grade < 13: r.reading_level = "9th-12th Grade"
		case grade < 17: r.reading_level = "College Level"
		case:            r.reading_level = "Graduate Level"
		}
	}
	r.reading_seconds = int(math.ceil(f64(r.words) / 225 * 60))
	r.speaking_seconds = int(math.ceil(f64(r.words) / 150 * 60))
	if r.sentences > 0 do r.average_sentence = f32(math.round(f64(r.words) / f64(r.sentences) * 10) / 10)
	if r.sentences > 0 {
		mean := 0.0
		for n in sent_lengths do mean += f64(n)
		mean /= f64(len(sent_lengths))
		v := 0.0
		for n in sent_lengths do v += (f64(n) - mean) * (f64(n) - mean)
		r.sentence_sd = f32(math.sqrt(v / f64(len(sent_lengths))))
	}
	for n in sent_lengths do r.distribution[bucket_of(n)] += 1
	// flow insights
	{
		run, best := 1, 1
		for i in 1 ..< max(len(sent_lengths), 1) {
			if abs(sent_lengths[i] - sent_lengths[i - 1]) <= 3 {
				run += 1
				if run >= 3 do r.consecutive_patterns += 1
				best = max(best, run)
			} else {
				run = 1
			}
		}
		r.monotony = best >= 5
		total := 0
		for c in r.distribution do total += c
		if total > 0 {
			ent := 0.0
			nonzero := 0
			for c in r.distribution do if c > 0 {
				p := f64(c) / f64(total)
				ent -= p * math.log2(p)
				nonzero += 1
			}
			if nonzero > 1 do r.variety = int(math.round(ent / math.log2(f64(nonzero)) * 100))
		}
		r.dominant = .B7_15
		top := -1
		for c, b in r.distribution do if c > top {
			top = c
			r.dominant = b
		}
	}
	if r.sentences > 0 {
		r.flow_score = int(math.round(min(100, f64(r.sentence_sd) / 8 * 100) * 0.6 + f64(r.variety) * 0.4))
	}

	r.keywords = prose_keywords(toks[:], r.words)
	r.cadence = prose_cadence(text)
	r.lenses[.Keyword] = lens_keyword(r.keywords, toks[:])
	r.lenses[.Repetition] = lens_repetition(text, toks[:])
	r.lenses[.Proximity] = lens_proximity(toks[:])
	r.lenses[.Cadence] = lens_cadence(r.cadence)
	r.lenses[.Negation] = lens_negation(text)
	r.lenses[.Ornament] = lens_ornament(text)
	r.lenses[.Distance] = lens_distance(toks[:])
	r.lenses[.Diction] = lens_diction(toks[:])
	for items, l in r.lenses {
		for it in items {
			r.summary[l].count += it.count
			r.summary[l].severity = max(r.summary[l].severity, it.severity)
		}
	}
	// overview chips
	tone :: proc(s: Severity) -> Overview_Tone {return Overview_Tone(int(s) + 1)}
	echo := r.summary[.Keyword].count
	neg := r.summary[.Negation].count
	orn := r.summary[.Ornament].severity
	orn_label := orn == .High ? "overgrown" : (orn == .Medium ? "lush" : (len(r.lenses[.Ornament]) > 0 ? "clean" : "quiet"))
	r.overview = {
		{"Flow", strings.concatenate({itoa(r.flow_score), "%"}), r.flow_score >= 80 ? .Good : .Medium},
		{"Rhythm", r.monotony ? "monotony" : "varied", r.monotony ? .Medium : .Good},
		{"Echo", itoa(echo), tone(severity_count(echo, 18, 32))},
		{"Negation", itoa(neg), tone(severity_count(neg, 8, 16))},
		{"Ornament", orn_label, tone(orn)},
	}
	return
}

@(private = "file")
itoa :: proc(n: int) -> string {
	buf: [24]u8
	i := len(buf)
	v := abs(n)
	for {
		i -= 1
		buf[i] = u8('0' + v % 10)
		v /= 10
		if v == 0 do break
	}
	if n < 0 {
		i -= 1
		buf[i] = '-'
	}
	return strings.clone(string(buf[i:]))
}

@(private = "file")
has_digit :: proc(s: string) -> bool {
	for r in s do if unicode.is_digit(r) do return true
	return false
}

@(private = "file")
prose_keywords :: proc(toks: []Prose_Token, words: int) -> []Keyword {
	freq := make(map[string]int)
	order := make([dynamic]string)
	for t in toks {
		if t.runes < 4 || is_stop_word(t.norm) || has_digit(t.norm) do continue
		if t.norm not_in freq do append(&order, t.norm)
		freq[t.norm] += 1
	}
	out := make([dynamic]Keyword, 0, len(order))
	for w in order do append(&out, Keyword{word = w, count = freq[w]})
	slice.sort_by(out[:], proc(a, b: Keyword) -> bool {
		return a.count > b.count || (a.count == b.count && a.word < b.word)
	})
	if len(out) > 100 do resize(&out, 100)
	for &k in out do k.percent = f32(math.round(f64(k.count) / f64(max(words, 1)) * 1000) / 10)
	return out[:]
}

// extractSentenceMatches: sentences end at a run of . ! ?; a blank line starts a paragraph.
prose_cadence :: proc(text: string) -> []Cadence_Sentence {
	out := make([dynamic]Cadence_Sentence, 0, 64)
	cursor, para := 0, 0
	for cursor < len(text) {
		for cursor < len(text) && is_space_byte(text[cursor]) {
			if text[cursor] == '\n' && cursor + 1 < len(text) && text[cursor + 1] == '\n' do para += 1
			cursor += 1
		}
		if cursor >= len(text) do break
		start := cursor
		for cursor < len(text) && text[cursor] != '.' && text[cursor] != '!' && text[cursor] != '?' do cursor += 1
		for cursor < len(text) && (text[cursor] == '.' || text[cursor] == '!' || text[cursor] == '?') do cursor += 1
		raw := strings.trim_space(text[start:cursor])
		if raw == "" do continue
		n := count_words(raw)
		append(&out, Cadence_Sentence{from = start, to = start + len(raw), paragraph = para, words = n, bucket = bucket_of(n)})
	}
	return out[:]
}

@(private = "file")
sort_items :: proc(items: []Lens_Item) {
	slice.sort_by(items, proc(a, b: Lens_Item) -> bool {
		return a.count > b.count || (a.count == b.count && a.label < b.label)
	})
}

@(private = "file")
lens_keyword :: proc(kw: []Keyword, toks: []Prose_Token) -> []Lens_Item {
	n := min(len(kw), 20)
	out := make([]Lens_Item, n)
	for k, i in kw[:n] {
		rs := make([dynamic]Text_Range, 0, k.count)
		for t in toks do if t.norm == k.word do append(&rs, Text_Range{t.from, t.to})
		out[i] = {k.word, strings.concatenate({itoa(k.count), " uses, ", ftoa1(k.percent), "% of words"}), k.count, severity_count(k.count, 8, 14), rs[:]}
	}
	return out
}

@(private = "file")
ftoa1 :: proc(v: f32) -> string {
	t := int(math.round(f64(v) * 10))
	if t % 10 == 0 do return itoa(t / 10)
	return strings.concatenate({itoa(t / 10), ".", itoa(abs(t % 10))})
}

@(private = "file")
lens_repetition :: proc(text: string, toks: []Prose_Token) -> []Lens_Item {
	Phrase :: struct {
		key, phrase: string,
		ranges:      [dynamic]Text_Range,
		starts:      [dynamic]int,
		words:       int,
	}
	phrases := make(map[string]int)
	list := make([dynamic]Phrase)
	for size in 2 ..= 5 {
		for i := 0; i + size <= len(toks); i += 1 {
			content := 0
			for t in toks[i:i + size] do if t.runes >= 4 && !is_stop_word(t.norm) do content += 1
			if content < 2 do continue
			kb := strings.builder_make(context.temp_allocator)
			for t, j in toks[i:i + size] {
				if j > 0 do strings.write_byte(&kb, ' ')
				strings.write_string(&kb, t.norm)
			}
			key := strings.to_string(kb)
			idx, found := phrases[key]
			if !found {
				pb := strings.builder_make()
				for t, j in toks[i:i + size] {
					if j > 0 do strings.write_byte(&pb, ' ')
					strings.write_string(&pb, strings.to_lower(text[t.from:t.to]))
				}
				key = strings.clone(key)
				idx = len(list)
				append(&list, Phrase{key = key, phrase = strings.to_string(pb), words = size})
				phrases[key] = idx
			}
			p := &list[idx]
			near := false
			for s in p.starts do if abs(s - i) < size {
				near = true
				break
			}
			if near do continue
			append(&p.starts, i)
			append(&p.ranges, Text_Range{toks[i].from, toks[i + size - 1].to})
		}
	}
	kept := make([dynamic]^Phrase)
	for &p in list do if len(p.ranges) >= 2 do append(&kept, &p)
	slice.stable_sort_by(kept[:], proc(a, b: ^Phrase) -> bool {
		if len(a.ranges) != len(b.ranges) do return len(a.ranges) > len(b.ranges)
		return len(a.key) > len(b.key)
	})
	n := min(len(kept), 12)
	out := make([]Lens_Item, n)
	for p, i in kept[:n] {
		c := len(p.ranges)
		out[i] = {p.phrase, strings.concatenate({itoa(c), " phrase echoes"}), c, severity_score(c + max(0, p.words - 2)), p.ranges[:]}
	}
	return out
}

@(private = "file")
lens_proximity :: proc(toks: []Prose_Token) -> []Lens_Item {
	groups := make(map[string]int)
	order := make([dynamic][dynamic]int)
	roots := make([dynamic]string)
	for t, i in toks {
		if t.runes < 4 || is_stop_word(t.norm) || utf8.rune_count_in_string(t.root) < 3 do continue
		g, ok := groups[t.root]
		if !ok {
			g = len(order)
			groups[t.root] = g
			append(&order, make([dynamic]int))
			append(&roots, t.root)
		}
		append(&order[g], i)
	}
	Prox :: struct {
		item: Lens_Item,
		dist: int,
	}
	items := make([dynamic]Prox)
	for g, gi in order {
		if len(g) < 2 do continue
		rs := make([dynamic]Text_Range)
		best := max(int)
		for k in 1 ..< len(g) {
			d := g[k] - g[k - 1]
			if d > 26 do continue
			best = min(best, d)
			for ti in ([2]int{g[k - 1], g[k]}) {
				r := Text_Range{toks[ti].from, toks[ti].to}
				dup := false
				for x in rs do if x == r {
					dup = true
					break
				}
				if !dup do append(&rs, r)
			}
		}
		if best == max(int) do continue
		forms := make([dynamic]string)
		for ti in g {
			low := strings.to_lower(toks[ti].low)
			if !slice.contains(forms[:], low) do append(&forms, low)
		}
		slice.sort_by(rs[:], proc(a, b: Text_Range) -> bool {return a.from < b.from})
		score := max(1, 6 - min(best, 5)) + max(0, len(rs) - 2)
		append(&items, Prox{{roots[gi], strings.concatenate({"root-family forms within ", itoa(best), " words"}), min(len(forms), 4), severity_score(score), rs[:]}, best})
	}
	slice.stable_sort_by(items[:], proc(a, b: Prox) -> bool {
		if a.dist != b.dist do return a.dist < b.dist
		return len(a.item.ranges) > len(b.item.ranges)
	})
	n := min(len(items), 12)
	out := make([]Lens_Item, n)
	for p, i in items[:n] do out[i] = p.item
	return out
}

@(private = "file")
lens_cadence :: proc(ss: []Cadence_Sentence) -> []Lens_Item {
	out := make([dynamic]Lens_Item)
	start := 0
	for start < len(ss) {
		end := start
		for end + 1 < len(ss) && abs(ss[end + 1].words - ss[end].words) <= 3 do end += 1
		n := end - start + 1
		if n >= 5 {
			rs := make([]Text_Range, n)
			for s, i in ss[start:end + 1] do rs[i] = {s.from, s.to}
			append(&out, Lens_Item{strings.concatenate({itoa(n), " similar-length sentences"}), "A long run of similarly sized sentences can flatten the rhythm.", n, severity_score(n - 1), rs})
		}
		start = end + 1
	}
	for i in 1 ..< max(len(ss), 1) {
		d := abs(ss[i].words - ss[i - 1].words)
		if d < 12 do continue
		rs := make([]Text_Range, 2)
		rs[0] = {ss[i - 1].from, ss[i - 1].to}
		rs[1] = {ss[i].from, ss[i].to}
		append(&out, Lens_Item{strings.concatenate({itoa(ss[i - 1].words), " -> ", itoa(ss[i].words), " words"}), "A sharp sentence-length jump creates a noticeable pacing snap.", 2, d >= 20 ? .High : .Medium, rs})
	}
	if len(out) > 16 do resize(&out, 16)
	return out[:]
}

// ASCII \w runs: the regexes in writing-lenses use \b without the u flag.
@(private = "file")
Ascii_Word :: struct {
	from, to: int,
}

@(private = "file")
ascii_words :: proc(text: string) -> []Ascii_Word {
	isw :: proc(c: u8) -> bool {return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_'}
	out := make([dynamic]Ascii_Word, 0, len(text) / 5 + 4, context.temp_allocator)
	i := 0
	for i < len(text) {
		if !isw(text[i]) {
			i += 1
			continue
		}
		j := i
		for j < len(text) && isw(text[j]) do j += 1
		append(&out, Ascii_Word{i, j})
		i = j
	}
	return out[:]
}

@(private = "file")
lens_negation :: proc(text: string) -> []Lens_Item {
	ws := ascii_words(text)
	is :: proc(text: string, w: Ascii_Word, s: string) -> bool {return strings.equal_fold(text[w.from:w.to], s)}
	Pat :: struct {label, detail: string}
	pats := [7]Pat{{"not", "hard negation"}, {"no", "absence frame"}, {"never", "hard negation"}, {"nothing", "absence frame"}, {"without", "absence frame"}, {"no longer", "state reversal"}, {"not X but Y", "contrast negation"}}
	out := make([dynamic]Lens_Item)
	for p, pi in pats {
		rs := make([dynamic]Text_Range)
		switch pi {
		case 0 ..= 4:
			for w in ws do if is(text, w, p.label) do append(&rs, Text_Range{w.from, w.to})
		case 5:
			for k in 0 ..< max(len(ws) - 1, 0) {
				if !is(text, ws[k], "no") || !is(text, ws[k + 1], "longer") do continue
				gap := text[ws[k].to:ws[k + 1].from]
				ok := len(gap) > 0
				for c in transmute([]u8)gap do if !is_space_byte(c) {ok = false; break}
				if ok do append(&rs, Text_Range{ws[k].from, ws[k + 1].to})
			}
		case 6:
			k := 0
			for k < len(ws) {
				if !is(text, ws[k], "not") {
					k += 1
					continue
				}
				best := -1
				for m := k + 1; m < len(ws); m += 1 {
					gap := text[ws[k].to:ws[m].from]
					if len(gap) > 80 do break
					if strings.contains_any(gap, ".!?\n") do break
					if is(text, ws[m], "but") do best = m
				}
				if best < 0 {
					k += 1
					continue
				}
				append(&rs, Text_Range{ws[k].from, ws[best].to})
				for k < len(ws) && ws[k].from < ws[best].to do k += 1
			}
		}
		if len(rs) > 0 do append(&out, Lens_Item{p.label, p.detail, len(rs), severity_count(len(rs), 4, 8), rs[:]})
	}
	sort_items(out[:])
	return out[:]
}

@(private = "file")
lens_ornament :: proc(text: string) -> []Lens_Item {
	out := make([dynamic]Lens_Item)
	// sentences: /[^.!?\n]+[.!?]?/g, trimmed
	i := 0
	for i < len(text) {
		c := text[i]
		if c == '.' || c == '!' || c == '?' || c == '\n' {
			i += 1
			continue
		}
		j := i
		for j < len(text) && text[j] != '.' && text[j] != '!' && text[j] != '?' && text[j] != '\n' do j += 1
		if j < len(text) && text[j] != '\n' do j += 1
		raw := text[i:j]
		lead := 0
		for lead < len(raw) && is_space_byte(raw[lead]) do lead += 1
		s := strings.trim_space(raw)
		from := i + lead
		i = j
		if s == "" do continue
		abstract, hyphen := 0, 0
		k := 0
		for {
			a, b, ok := prose_next_word(s, k)
			if !ok do break
			low := strings.to_lower(s[a:b], context.temp_allocator)
			if is_abstract_noun(low) do abstract += 1
			if strings.index_byte(low, '-') > 0 {
				letters := true
				for r in low do if r != '-' && !unicode.is_letter(r) {letters = false; break}
				if letters do hyphen += 1
			}
			k = b
		}
		ws := ascii_words(s)
		simile, prep := 0, 0
		w := 0
		for w < len(ws) {
			word := strings.to_lower(s[ws[w].from:ws[w].to], context.temp_allocator)
			if word == "like" {
				simile += 1
			} else if word == "as" && w + 1 < len(ws) && ws[w + 1].from == ws[w].to + 1 && s[ws[w].to] == ' ' {
				nx := strings.to_lower(s[ws[w + 1].from:ws[w + 1].to], context.temp_allocator)
				if nx == "if" || nx == "though" {
					simile += 1
					w += 2
					continue
				}
			}
			w += 1
		}
		w = 0
		for w < len(ws) {
			word := strings.to_lower(s[ws[w].from:ws[w].to], context.temp_allocator)
			switch word {
			case "of", "in", "with", "through", "around", "between":
				e := ws[w].to
				r := e
				for r < len(s) && strings.index_byte(".!?,;", s[r]) < 0 do r += 1
				if r - e >= 8 {
					prep += 1
					for w < len(ws) && ws[w].from < r do w += 1
					continue
				}
			}
			w += 1
		}
		score := abstract + simile + prep + hyphen
		if score == 0 do continue
		reasons := make([dynamic]string, 0, 4, context.temp_allocator)
		if abstract > 0 do append(&reasons, strings.concatenate({itoa(abstract), " abstract nouns"}, context.temp_allocator))
		if simile > 0 do append(&reasons, strings.concatenate({itoa(simile), " comparison frames"}, context.temp_allocator))
		if prep > 0 do append(&reasons, strings.concatenate({itoa(prep), " long tails"}, context.temp_allocator))
		if hyphen > 0 do append(&reasons, strings.concatenate({itoa(hyphen), " compound modifiers"}, context.temp_allocator))
		rs := make([]Text_Range, 1)
		rs[0] = {from, from + len(s)}
		append(&out, Lens_Item{summarize_sentence(s), strings.join(reasons[:], ", "), score, severity_count(score, 2, 4), rs})
	}
	sort_items(out[:])
	if len(out) > 24 do resize(&out, 24)
	return out[:]
}

@(private = "file")
summarize_sentence :: proc(s: string) -> string {
	sb := strings.builder_make()
	space := false
	for r in s {
		if unicode.is_space(r) {
			space = true
			continue
		}
		if space && strings.builder_len(sb) > 0 do strings.write_byte(&sb, ' ')
		space = false
		strings.write_rune(&sb, r)
	}
	c := strings.to_string(sb)
	if utf8.rune_count_in_string(c) <= 78 do return c
	n := 0
	for _, i in c {
		if n == 75 do return strings.concatenate({c[:i], "..."})
		n += 1
	}
	return c
}

@(private = "file")
lens_distance :: proc(toks: []Prose_Token) -> []Lens_Item {
	groups := make(map[string]int)
	out := make([dynamic]Lens_Item)
	ranges := make([dynamic][dynamic]Text_Range)
	for t in toks {
		detail, ok := distance_word(t.low)
		if !ok do continue
		g, seen := groups[t.low]
		if !seen {
			g = len(out)
			groups[t.low] = g
			append(&out, Lens_Item{label = t.low, detail = detail})
			append(&ranges, make([dynamic]Text_Range))
		}
		append(&ranges[g], Text_Range{t.from, t.to})
	}
	for &it, i in out {
		it.ranges = ranges[i][:]
		it.count = len(it.ranges)
		it.severity = severity_count(it.count, 3, 6)
	}
	sort_items(out[:])
	return out[:]
}

@(private = "file")
lens_diction :: proc(toks: []Prose_Token) -> []Lens_Item {
	out := make([dynamic]Lens_Item)
	for band in DICTION_BANDS {
		rs := make([dynamic]Text_Range)
		for t in toks do if slice.contains(band.words, t.low) do append(&rs, Text_Range{t.from, t.to})
		if len(rs) > 0 do append(&out, Lens_Item{band.label, band.detail, len(rs), severity_count(len(rs), 5, 10), rs[:]})
	}
	sort_items(out[:])
	return out[:]
}
