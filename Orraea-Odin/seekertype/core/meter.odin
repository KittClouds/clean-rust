package seeker_core

// Meter analysis: vocal units per lyric line. English counts syllables (exception table,
// ambiguous-word table, then a vowel-group rule); Japanese counts kana morae (small kana
// join the previous mora; sokuon, n and the long-vowel mark are morae of their own).
// Kanji have no reading here, so a line with kanji is marked for review rather than
// given a count it cannot vouch for.
//
// 1:1 port of src/app/lib/analytics/meter-analysis.ts (the Angular app). Offsets are UTF-8
// byte offsets into the analysed text (the TS original used UTF-16 indices).

import "core:math"
import "core:strconv"
import "core:unicode/utf8"

Meter_Language :: enum u8 {Auto, En, Ja}
Meter_Detected :: enum u8 {En, Ja, Mixed, Unknown}
Meter_Unit :: enum u8 {Syllable, Mora}
Meter_Status :: enum u8 {Clean, Dense, Dragging, Clipped, Review}
Meter_Source :: enum u8 {Dictionary, Rule, Kana, Unknown}

Meter_Warning :: enum u8 {
	Ambiguous,   // "ambiguous pronunciation: 1 or 2"
	Proper_Name, // "proper name uses rule estimate"
	Empty_Token,
	Kanji,       // "kanji needs a reading before mora count is authoritative"
	Mixed,       // "mixed-language line uses partial estimates"
	No_Tokens,   // "no countable vocal tokens found"
}
Meter_Warnings :: bit_set[Meter_Warning]

METER_WARNING_TEXT := [Meter_Warning]string{
	.Ambiguous   = "ambiguous pronunciation: 1 or 2",
	.Proper_Name = "proper name uses rule estimate",
	.Empty_Token = "empty token",
	.Kanji       = "kanji needs a reading before mora count is authoritative",
	.Mixed       = "mixed-language line uses partial estimates",
	.No_Tokens   = "no countable vocal tokens found",
}
METER_STATUS_TEXT := [Meter_Status]string{.Clean = "clean", .Dense = "dense", .Dragging = "long", .Clipped = "clipped", .Review = "review"}

Meter_Token :: struct {
	from, to:   int,
	units:      int,
	unit:       Meter_Unit,
	confidence: f32,
	source:     Meter_Source,
	warnings:   Meter_Warnings,
}

Meter_Line :: struct {
	line_number:  int, // 1-based logical line, blank lines included
	stanza:       int,
	from, to:     int,
	language:     Meter_Detected,
	unit:         Meter_Unit,
	units:        int,
	confidence:   f32,
	target:       int, // 0 = no target
	delta:        int, // valid when target > 0
	status:       Meter_Status,
	density:      f32,
	tokens:       []Meter_Token,
	warnings:     Meter_Warnings,
}

Meter_Analysis :: struct {
	lines:         [dynamic]Meter_Line,
	total_lines:   int,
	counted_lines: int,
	dense_lines:   int,
	review_lines:  int,
	average_units: f32,
	min_units:     int,
	max_units:     int,
	target:        [32]int,
	target_len:    int,
}

english_exception :: proc "contextless" (w: string) -> (int, bool) {
	switch w {
	case "a", "i", "one", "once", "two", "toward", "hour":
		return 1, true
	case "every", "because", "business", "quiet", "really", "people", "always", "often", "heaven", "power", "flower":
		return 2, true
	case "everyone", "everything", "family", "beautiful", "different", "favorite", "finally":
		return 3, true
	}
	return 0, false
}

// Every ambiguous word reads as 1 or 2; the first reading is counted.
is_ambiguous_english :: proc "contextless" (w: string) -> bool {
	switch w {
	case "fire", "higher", "our", "poem", "poet", "real", "cruel", "fuel", "jewel":
		return true
	}
	return false
}

// JS Math.round(v * 10^d) / 10^d
round_to :: proc(v: f32, digits: int) -> f32 {
	f: f64 = digits == 1 ? 10 : 100
	return f32(math.floor(f64(v) * f + 0.5) / f)
}

is_latin_letter :: proc "contextless" (r: rune) -> bool {
	switch r {
	case 'A' ..= 'Z', 'a' ..= 'z': return true
	case 0xD7, 0xF7: return false
	case 0xC0 ..= 0x24F, 0x1E00 ..= 0x1EFF, 0xAA, 0xBA: return true
	}
	return false
}
is_kana :: proc "contextless" (r: rune) -> bool {
	return (r >= 0x3040 && r <= 0x30FF) || (r >= 0xFF66 && r <= 0xFF9F)
}
is_kanji :: proc "contextless" (r: rune) -> bool {
	return r >= 0x3400 && r <= 0x9FFF
}
@(private = "file")
is_small_kana :: proc "contextless" (r: rune) -> bool {
	switch r {
	case 'ゃ', 'ゅ', 'ょ', 'ぁ', 'ぃ', 'ぅ', 'ぇ', 'ぉ', 'ゎ', 'ゕ', 'ゖ',
	     'ャ', 'ュ', 'ョ', 'ァ', 'ィ', 'ゥ', 'ェ', 'ォ', 'ヮ', 'ヶ',
	     'ｧ', 'ｨ', 'ｩ', 'ｪ', 'ｫ', 'ｬ', 'ｭ', 'ｮ':
		return true
	}
	return false
}

// Latin letter folded to ASCII lowercase (NFKD + mark removal for Latin-1 letters).
fold_latin :: proc "contextless" (r: rune) -> rune {
	switch r {
	case 'A' ..= 'Z': return r + 32
	case 0xC0 ..= 0xC5, 0xE0 ..= 0xE5: return 'a'
	case 0xC7, 0xE7: return 'c'
	case 0xC8 ..= 0xCB, 0xE8 ..= 0xEB: return 'e'
	case 0xCC ..= 0xCF, 0xEC ..= 0xEF: return 'i'
	case 0xD1, 0xF1: return 'n'
	case 0xD2 ..= 0xD6, 0xF2 ..= 0xF6: return 'o'
	case 0xD9 ..= 0xDC, 0xF9 ..= 0xFC: return 'u'
	case 0xDD, 0xFD, 0xFF: return 'y'
	case 0x2019: return '\''
	}
	return r
}

// normalizeEnglish: fold, lowercase, trim leading non-letters and trailing non-[a-z'-].
@(private = "file")
normalize_english :: proc(word: string, buf: []u8) -> string {
	n := 0
	for r in word {
		f := fold_latin(r)
		if f < 0x80 && n < len(buf) {
			buf[n] = u8(f)
			n += 1
		}
	}
	s := string(buf[:n])
	lo := 0
	for lo < len(s) && !(s[lo] >= 'a' && s[lo] <= 'z') do lo += 1
	hi := len(s)
	for hi > lo && !((s[hi - 1] >= 'a' && s[hi - 1] <= 'z') || s[hi - 1] == '\'' || s[hi - 1] == '-') do hi -= 1
	return s[lo:hi]
}

@(private = "file")
is_vowel_y :: proc "contextless" (c: u8) -> bool {
	return c == 'a' || c == 'e' || c == 'i' || c == 'o' || c == 'u' || c == 'y'
}

// countEnglishByRule
english_rule_count :: proc(word: string) -> int {
	if len(word) <= 3 do return 1
	v := word
	n := len(v)
	// (?:[^laeiouy]es|(?<![td])ed|[^laeiouy]e)$
	if n >= 3 && v[n - 2] == 'e' && v[n - 1] == 's' && !(v[n - 3] == 'l' || is_vowel_y(v[n - 3])) {
		v = v[:n - 3]
	} else if n >= 2 && v[n - 2] == 'e' && v[n - 1] == 'd' && !(n >= 3 && (v[n - 3] == 't' || v[n - 3] == 'd')) {
		v = v[:n - 2]
	} else if n >= 2 && v[n - 1] == 'e' && !(v[n - 2] == 'l' || is_vowel_y(v[n - 2])) {
		v = v[:n - 2]
	}
	if len(v) > 0 && v[0] == 'y' do v = v[1:]
	groups := 0
	in_run := false
	for i in 0 ..< len(v) {
		vw := is_vowel_y(v[i])
		if vw && !in_run do groups += 1
		in_run = vw
	}
	m := len(word)
	le := m >= 3 && word[m - 2] == 'l' && word[m - 1] == 'e' && !is_vowel_y(word[m - 3]) ? 1 : 0
	ia := 0
	for i in 0 ..< m - 1 {
		a, b := word[i], word[i + 1]
		if ((a == 'i' || a == 'u') && b == 'a') || (a == 'i' && b == 'o') {
			ia = 1
			break
		}
	}
	return max(1, groups + le + ia)
}

Syllable_Count :: struct {
	count:      int,
	confidence: f32,
	source:     Meter_Source,
	warnings:   Meter_Warnings,
}

// countEnglishSyllables
english_syllables :: proc(word: string) -> Syllable_Count {
	buf: [256]u8
	norm := normalize_english(word, buf[:])
	return english_syllables_norm(word, norm)
}

@(private = "file")
english_syllables_norm :: proc(word, norm: string) -> Syllable_Count {
	if norm == "" do return {0, 0, .Unknown, {.Empty_Token}}
	for i in 0 ..< len(norm) do if norm[i] == '-' {
		out := Syllable_Count{confidence = 0.86, source = .Dictionary}
		rest := norm
		parts := 0
		for len(rest) > 0 {
			j := 0
			for j < len(rest) && rest[j] != '-' do j += 1
			part := rest[:j]
			rest = rest[min(j + 1, len(rest)):]
			if part == "" do continue
			pb: [256]u8
			pn := normalize_english(part, pb[:])
			p := english_syllables_norm(pn, pn)
			out.count += p.count
			out.confidence = min(out.confidence, p.confidence)
			if p.source != .Dictionary do out.source = .Rule
			out.warnings += p.warnings
			parts += 1
		}
		if parts == 0 do out.source = .Dictionary
		out.count = max(1, out.count)
		out.confidence = round_to(out.confidence, 2)
		return out
	}
	if is_ambiguous_english(norm) do return {1, 0.62, .Dictionary, {.Ambiguous}}
	if n, ok := english_exception(norm); ok do return {n, 0.98, .Dictionary, {}}
	sb: [256]u8
	k := 0
	stem := norm
	if len(stem) >= 2 && stem[len(stem) - 2] == '\'' && stem[len(stem) - 1] == 's' do stem = stem[:len(stem) - 2]
	for i in 0 ..< len(stem) do if stem[i] != '\'' {
		sb[k] = stem[i]
		k += 1
	}
	count := english_rule_count(string(sb[:k]))
	proper := len(word) > 1 && word[0] >= 'A' && word[0] <= 'Z'
	return {count, proper ? 0.68 : 0.82, .Rule, proper ? {.Proper_Name} : {}}
}

// Morae in a kana run.
kana_morae :: proc(s: string) -> (n: int) {
	for r in s {
		if is_small_kana(r) do continue
		if is_kana(r) do n += 1
	}
	return
}

// parseTargetPattern: numbers 1..64, at most 32.
meter_parse_target :: proc(input: string, out: ^[32]int) -> (n: int) {
	i := 0
	for i < len(input) && n < 32 {
		if input[i] < '0' || input[i] > '9' {
			i += 1
			continue
		}
		j := i
		for j < len(input) && input[j] >= '0' && input[j] <= '9' do j += 1
		v, _ := strconv.parse_int(input[i:min(j, i + 9)], 10)
		if v > 0 && v <= 64 {
			out[n] = v
			n += 1
		}
		i = j
	}
	return
}

@(private = "file")
detect_line :: proc(text: string, mode: Meter_Language) -> Meter_Detected {
	if mode == .En do return .En
	if mode == .Ja do return .Ja
	ja, latin := false, false
	for r in text {
		if is_kana(r) || is_kanji(r) do ja = true
		else if is_latin_letter(r) do latin = true
	}
	if ja && latin do return .Mixed
	if ja do return .Ja
	if latin do return .En
	return .Unknown
}

@(private = "file")
latin_joiner :: proc "contextless" (r: rune) -> bool {
	return r == '\'' || r == 0x2019 || r == '-'
}

@(private = "file")
analyze_line :: proc(text: string, from, line_number, stanza, target: int, mode: Meter_Language, allocator := context.allocator) -> Meter_Line {
	ln := Meter_Line{line_number = line_number, stanza = stanza, from = from, to = from + len(text), target = target}
	ln.language = detect_line(text, mode)
	ln.unit = ln.language == .Ja ? .Mora : .Syllable
	toks := make([dynamic]Meter_Token, 0, 16, allocator)
	if ln.language == .Ja {
		i := 0
		for i < len(text) {
			r, w := utf8.decode_rune_in_string(text[i:])
			if !is_kana(r) {
				i += w
				continue
			}
			j := i + w
			for j < len(text) {
				r2, w2 := utf8.decode_rune_in_string(text[j:])
				if !is_kana(r2) do break
				j += w2
			}
			append(&toks, Meter_Token{from = from + i, to = from + j, units = kana_morae(text[i:j]), unit = .Mora, confidence = 0.99, source = .Kana})
			i = j
		}
	} else {
		mixed := ln.language == .Mixed
		i := 0
		for i < len(text) {
			r, w := utf8.decode_rune_in_string(text[i:])
			if !is_latin_letter(r) {
				i += w
				continue
			}
			j := i + w
			for j < len(text) {
				r2, w2 := utf8.decode_rune_in_string(text[j:])
				if is_latin_letter(r2) {
					j += w2
					continue
				}
				// a joiner continues the word only when a letter follows it
				if latin_joiner(r2) && j + w2 < len(text) {
					r3, _ := utf8.decode_rune_in_string(text[j + w2:])
					if is_latin_letter(r3) {
						j += w2
						continue
					}
				}
				break
			}
			c := english_syllables(text[i:j])
			conf := mixed ? min(c.confidence, 0.78) : c.confidence
			append(&toks, Meter_Token{from = from + i, to = from + j, units = c.count, unit = .Syllable, confidence = conf, source = c.source, warnings = c.warnings})
			i = j
		}
	}
	ln.tokens = toks[:]
	conf_sum: f32 = 0
	big_token := false
	for t in toks {
		ln.units += t.units
		conf_sum += t.confidence
		ln.warnings += t.warnings
		if t.units >= 5 do big_token = true
	}
	if ln.language == .Ja || ln.language == .Mixed {
		for r in text do if is_kanji(r) {
			ln.warnings += {.Kanji}
			break
		}
	}
	if ln.language == .Mixed do ln.warnings += {.Mixed}
	if ln.language == .Unknown do ln.warnings += {.No_Tokens}
	if len(toks) > 0 {
		ln.confidence = round_to(conf_sum / f32(len(toks)), 2)
		ln.density = round_to(f32(ln.units) / f32(len(toks)), 2)
	}
	if target > 0 do ln.delta = ln.units - target
	// classifyLineStatus
	switch {
	case ln.confidence < 0.72 || .Kanji in ln.warnings: ln.status = .Review
	case target > 0 && ln.delta <= -3:                   ln.status = .Clipped
	case target > 0 && ln.delta >= 4:                    ln.status = .Dragging
	case ln.unit == .Mora && len(toks) > 0:             ln.status = .Clean
	case ln.density >= 2.4 || big_token:                 ln.status = .Dense
	case:                                                ln.status = .Clean
	}
	return ln
}

meter_analyze :: proc(text: string, language: Meter_Language, target_pattern: string, allocator := context.allocator) -> (m: Meter_Analysis) {
	m.target_len = meter_parse_target(target_pattern, &m.target)
	m.lines = make([dynamic]Meter_Line, 0, 64, allocator)
	stanza, counted := 0, 0
	start, line_number := 0, 1
	total := 0
	for i := 0; i <= len(text); i += 1 {
		if i < len(text) && text[i] != '\n' && text[i] != '\r' do continue
		raw := text[start:i]
		total += 1
		blank := true
		for c in raw do if c != ' ' && c != '\t' && c != 0xA0 && c != 0x3000 {
			blank = false
			break
		}
		if blank {
			stanza += 1
		} else {
			target := m.target_len > 0 ? m.target[counted % m.target_len] : 0
			append(&m.lines, analyze_line(raw, start, line_number, stanza, target, language, allocator))
			counted += 1
		}
		if i < len(text) && text[i] == '\r' && i + 1 < len(text) && text[i + 1] == '\n' do i += 1
		start = i + 1
		line_number += 1
	}
	m.total_lines = total
	m.counted_lines = len(m.lines)
	sum := 0
	m.min_units = max(int)
	for l in m.lines {
		if l.status == .Dense || l.status == .Dragging do m.dense_lines += 1
		if l.status == .Review || l.confidence < 0.8 do m.review_lines += 1
		sum += l.units
		m.min_units = min(m.min_units, l.units)
		m.max_units = max(m.max_units, l.units)
	}
	if len(m.lines) == 0 do m.min_units = 0
	else do m.average_units = round_to(f32(sum) / f32(len(m.lines)), 1)
	return
}
