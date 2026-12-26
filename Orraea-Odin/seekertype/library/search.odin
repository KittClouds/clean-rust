package seeker_library

// Searching and opening records. Two sources make one list. The Library's own search reads
// documents and older records, but its index does not hold newer runs. So the titles of all
// runs are listed too and matched here.

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:mem/virtual"
import "core:slice"
import "core:strings"
import "core:time"
import "core:unicode"

HITS_MAX :: 20
PAGE_BYTES :: 6000 // of a document at a time
@(private) RECORD_BYTES :: 16384 // the most one read may ask for
@(private) SEARCH_LIMIT :: 12
@(private) RUN_HITS_MAX :: 8
@(private) DETAIL_MAX :: 10 // records whose own status is looked up per search
@(private) RUNS_MAX :: 6000
@(private) RUNS_PAGE :: 100
@(private) RUNS_FRESH :: 30 * time.Minute
@(private) RUN_PREFIX :: "research:run:"
@(private) RARE_WORD :: 12 // a whole word in the names of this few runs says enough by itself
@(private) JOB_TIME :: 30 * time.Second // for everything one search or one opening asks

Record :: struct {
	id, revision: string,
	title, kind:  string,
	lifecycle:    string, // proposed, superseded…
	status:       string, // completed, failed…; "" when the record gives none
	scope:        string, // its own scientific qualification, such as HOLD
	review:       string,
	excerpt:      string,
	length:       int,
	closed:       bool, // the Library shows its title and details, not its text
	bare:         bool, // it registers a run or points at its write-up, without saying what was found
	matched:      int, // of the words asked for
	strong:       bool, // enough of them to be about the question
	rank:         f64, // run titles only: rarer words count more
}

Results :: struct {
	arena:   virtual.Arena,
	words:   []string,
	records: []Record,
}

results_destroy :: proc(r: ^Results) {
	virtual.arena_destroy(&r.arena)
	r^ = {}
}

Page :: struct {
	arena:         virtual.Arena,
	record:        Record,
	text:          string,
	offset, next:  int, // `next` = 0 at the end
	changed:       bool, // a newer revision than the one asked for
}

page_destroy :: proc(p: ^Page) {
	virtual.arena_destroy(&p.arena)
	p^ = {}
}

// "failed · proposed · HOLD": the record's own words, never better ones.
record_state :: proc(r: ^Record, allocator := context.temp_allocator) -> string {
	parts := make([dynamic]string, 0, 3, context.temp_allocator)
	for s in ([]string{r.status, r.lifecycle, r.scope}) {
		if s != "" && !slice.contains(parts[:], s) do append(&parts, s)
	}
	return strings.join(parts[:], " · ", allocator)
}

// ------------------------------------------------------------------ words

@(private)
STOP_WORDS := [?]string{
	"about", "after", "all", "also", "an", "and", "any", "are", "as", "at", "be", "been", "before", "but", "by", "can", "did", "do", "does", "each",
	"ever", "every", "find", "for", "found", "from", "get", "give", "had", "has", "have", "how", "in", "into", "is", "it", "its", "kammi", "know", "library",
	"many", "me", "more", "most", "much", "my", "no", "not", "of", "on", "one", "or", "orraenix", "orrænix", "our", "out", "please", "record", "records",
	"say", "search", "show", "so", "some", "tell", "than", "that", "the", "their", "them", "then", "there", "these", "they", "this", "those", "to",
	"us", "use", "was", "we", "were", "what", "when", "where", "which", "who", "why", "will", "with", "would", "you", "your",
	// said of nearly every record
	"attempt", "attempts", "end", "ended", "experiment", "experiments", "off", "result", "results", "run", "runs", "should", "verified", "status",
}

// "a001": which try, not what about.
@(private)
is_attempt :: proc(w: string) -> bool {
	if len(w) < 3 || w[0] != 'a' do return false
	for b in w[1:] do if b < '0' || b > '9' do return false
	return true
}

// The words of a question that can find something, in order, each once.
words_of :: proc(s: string, allocator := context.temp_allocator) -> []string {
	out := make([dynamic]string, 0, 12, allocator)
	low := strings.to_lower(s, context.temp_allocator)
	for w in strings.fields_proc(low, proc(r: rune) -> bool {return !unicode.is_letter(r) && !unicode.is_number(r)}, context.temp_allocator) {
		if strings.rune_count(w) < 2 || slice.contains(STOP_WORDS[:], w) || slice.contains(out[:], w) do continue
		append(&out, strings.clone(w, allocator))
		if len(out) == 12 do break
	}
	return out[:]
}

// Whether a word of `low` starts with `word`.
@(private)
has_word :: proc(low, word: string, whole := false) -> bool {
	at := 0
	for {
		i := strings.index(low[at:], word)
		if i < 0 do return false
		i += at
		end := i + len(word)
		if (i == 0 || !is_word_byte(low[i - 1])) && (!whole || end == len(low) || !is_word_byte(low[end])) do return true
		at = i + 1
	}
}

@(private)
is_word_byte :: proc(b: u8) -> bool {
	return b >= 0x80 || b >= 'a' && b <= 'z' || b >= '0' && b <= '9'
}

@(private)
enough :: proc(matched, asked: int) -> bool {
	return matched > 0 && matched >= (asked <= 2 ? asked : (asked + 1) / 2)
}

// ------------------------------------------------------------------ run titles

@(private)
Run_Title :: struct {
	id, revision, title, lifecycle: string,
	low:  string, // title and name, lower case
	name: string, // the campaign and attempt in its id, a part of `low`
}

@(private)
Run_Titles :: struct {
	arena:  virtual.Arena,
	list:   []Run_Title,
	loaded: time.Tick,
	whole:  bool,
}

@(private)
run_titles_destroy :: proc(r: ^Run_Titles) {
	virtual.arena_destroy(&r.arena)
	r^ = {}
}

@(private)
load_run_titles :: proc(c: ^Client, stop: ^bool) -> Fault {
	if c.runs.whole && time.tick_since(c.runs.loaded) < RUNS_FRESH do return .None
	fresh: Run_Titles
	if virtual.arena_init_growing(&fresh.arena, 1 << 20) != nil do return .Unavailable
	keep := virtual.arena_allocator(&fresh.arena)
	list := make([dynamic]Run_Title, 0, 1024, context.temp_allocator)
	after := RUN_PREFIX
	pages: for len(list) < RUNS_MAX {
		val, f := read(c, "records_list", fmt.tprintf(`{{"domain":"%s","after_local_id":%s,"limit":%d}}`, DOMAIN, quote(after), RUNS_PAGE), stop)
		rows, is := val.(json.Array)
		if f == .None && !is do f = .Bad_Reply
		if f != .None {
			run_titles_destroy(&fresh)
			return f
		}
		last := after
		for row in rows {
			o, good := row.(json.Object)
			r := good ? record_from(o) : {}
			if !strings.has_prefix(r.id, RUN_PREFIX) || len(list) == RUNS_MAX do break pages
			t := Run_Title{strings.clone(r.id, keep), strings.clone(r.revision, keep), strings.clone(clip(r.title, 240), keep), strings.clone(r.lifecycle, keep), "", ""}
			t.low = strings.to_lower(strings.concatenate({t.title, " ", t.id[len(RUN_PREFIX):]}, context.temp_allocator), keep)
			t.name = t.low[min(strings.last_index_byte(t.low, ' ') + 1, len(t.low)):]
			append(&list, t)
			last = t.id
		}
		if len(rows) < RUNS_PAGE || last <= after do break
		after = last
	}
	fresh.list = slice.clone(list[:], keep)
	fresh.loaded, fresh.whole = time.tick_now(), true
	run_titles_destroy(&c.runs)
	c.runs = fresh
	return .None
}

// ------------------------------------------------------------------ reading what comes back

@(private)
clip :: proc(s: string, n: int) -> string {
	if len(s) <= n do return s
	k := n
	for k > 0 && s[k] & 0xC0 == 0x80 do k -= 1
	return s[:k]
}

// Empty when the row is not a record of the Library.
@(private)
record_from :: proc(o: json.Object) -> (r: Record) {
	key, _ := o["key"].(json.Object)
	if text_of(key, "domain_id") != DOMAIN || text_of(key, "local_id") == "" do return
	r = {id = text_of(key, "local_id"), revision = text_of(o, "revision_id"), title = text_of(o, "title"), kind = text_of(o, "record_kind"), lifecycle = text_of(o, "lifecycle"), length = max(number_of(o, "payload_length"), 0)}
	if r.title == "" do r.title = r.id
	if current, has := o["is_current"].(json.Boolean); has && !bool(current) do r.lifecycle = "superseded"
	r.status = title_status(r.title)
	return
}

// Registered runs are titled "campaign / attempt / status / n".
@(private)
title_status :: proc(title: string) -> string {
	parts := strings.split(title, " / ", context.temp_allocator)
	if len(parts) < 4 do return ""
	for s in ([]string{"completed", "failed", "partial", "null", "aborted", "superseded"}) do if parts[len(parts) - 2] == s do return s
	return ""
}

// A run and the pointers to its write-ups differ only in the last number.
@(private)
same_run :: proc(x, y: string) -> bool {
	i, j := strings.last_index(x, " / "), strings.last_index(y, " / ")
	return i > 0 && i == j && x[:i] == y[:j]
}

@(private)
copy_record :: proc(r: Record, a := context.allocator) -> (out: Record) {
	out = r
	for s in ([]^string{&out.id, &out.revision, &out.title, &out.kind, &out.lifecycle, &out.status, &out.scope, &out.review, &out.excerpt}) do s^ = strings.clone(s^, a)
	return
}

@(private)
read_text :: proc(c: ^Client, r: ^Record, offset, length: int, stop: ^bool) -> (text: string, f: Fault) {
	n := min(length, r.length - offset, RECORD_BYTES)
	if n <= 0 do return "", .None
	for cut in 0 ..< 4 { // a page may not end inside a character
		if n - cut <= 0 do break
		val, fault := read(c, "source_read", fmt.tprintf(`{{"domain":"%s","reference":{{"key":{{"domain_id":"%s","local_id":%s}},"revision_id":%s}},"offset":%d,"length":%d}}`, DOMAIN, DOMAIN, quote(r.id), quote(r.revision), offset, n - cut), stop)
		if fault == .Cut_Letter do continue
		if fault != .None do return "", fault
		o, _ := val.(json.Object)
		s, is := o["data"].(json.String)
		if !is || len(s) != n - cut do return "", .Bad_Reply
		return string(s), .None
	}
	return "", .Denied
}

// Fills in what a record says about itself, and gives a structured one readable lines. As
// an excerpt it keeps the plain facts and drops nested parts, which are mostly hashes.
@(private)
take_text :: proc(r: ^Record, text: string, excerpt: bool) -> string {
	trimmed := strings.trim_space(text)
	if !strings.has_prefix(trimmed, "{") {
		if excerpt do r.excerpt = trimmed
		return text
	}
	val, err := json.parse(transmute([]u8)trimmed, .JSON, true, context.temp_allocator)
	o, is := val.(json.Object)
	if err != nil || !is {
		if excerpt do r.excerpt = trimmed
		return text
	}
	if s := text_of(o, "status"); s != "" do r.status = clip(s, 40)
	if s := text_of(o, "scientific_qualification"); s != "" do r.scope = clip(s, 40)
	if s := text_of(o, "review"); s != "" do r.review = clip(s, 80)
	_, points_elsewhere := o["sources"].(json.Array)
	_, points_at := o["reference"].(json.Object)
	_, commits := o["commit_id"].(json.String)
	r.bare = r.kind == "run" && points_elsewhere || points_at && commits
	if excerpt {
		plain := make(json.Object, context.temp_allocator)
		for k, v in o {
			#partial switch _ in v {
			case json.Object, json.Array:
			case: plain[k] = v
			}
		}
		o = plain
	}
	sb := strings.builder_make(context.temp_allocator)
	write_value(&sb, o, 0)
	if excerpt do r.excerpt = strings.trim_space(strings.to_string(sb))
	return strings.trim_space(strings.to_string(sb))
}

@(private)
write_value :: proc(sb: ^strings.Builder, v: json.Value, depth: int) {
	indent :: proc(sb: ^strings.Builder, n: int) {for _ in 0 ..< n do strings.write_string(sb, "  ")}
	switch x in v {
	case json.Object:
		keys, _ := slice.map_keys(x, context.temp_allocator)
		slice.sort(keys)
		for k in keys {
			strings.write_byte(sb, '\n')
			indent(sb, depth)
			name, _ := strings.replace_all(k, "_", " ", context.temp_allocator)
			strings.write_string(sb, name)
			strings.write_string(sb, ": ")
			write_value(sb, x[k], depth + 1)
		}
	case json.Array:
		for item, i in x {
			strings.write_byte(sb, '\n')
			indent(sb, depth)
			fmt.sbprintf(sb, "%d. ", i + 1)
			write_value(sb, item, depth + 1)
		}
	case json.String:  strings.write_string(sb, string(x))
	case json.Integer: fmt.sbprint(sb, i64(x))
	case json.Float:   fmt.sbprint(sb, f64(x))
	case json.Boolean: strings.write_string(sb, x ? "yes" : "no")
	case json.Null:    strings.write_string(sb, "none")
	}
}

@(private)
look_up :: proc(c: ^Client, id: string, stop: ^bool) -> (r: Record, f: Fault) {
	val := read(c, "record_current", fmt.tprintf(`{{"domain":"%s","local_id":%s}}`, DOMAIN, quote(id)), stop) or_return
	o, _ := val.(json.Object)
	r = record_from(o)
	return r, r.id == id ? .None : .Bad_Reply
}

// ------------------------------------------------------------------ the two things it does

// Finds records for `query`: whatever a person typed. An empty list is a real answer.
// After a fault there is nothing in it, and nothing to free.
search :: proc(c: ^Client, query: string, stop: ^bool) -> (out: Results, f: Fault) {
	f = search_into(c, &out, query, stop)
	if f != .None do results_destroy(&out)
	return
}

@(private)
search_into :: proc(c: ^Client, out: ^Results, query: string, stop: ^bool) -> (f: Fault) {
	if virtual.arena_init_growing(&out.arena, 64 << 10) != nil do return .Unavailable
	keep := virtual.arena_allocator(&out.arena)
	out.words = words_of(query, keep)
	if len(out.words) == 0 do return

	found := make([dynamic]Record, 0, 32, context.temp_allocator)
	topics := 0 // the words that say what it is about
	for w in out.words do if !is_attempt(w) do topics += 1
	counts :: proc(w: string, topics: int) -> bool {return topics == 0 || !is_attempt(w)}
	asked := topics > 0 ? topics : len(out.words)

	c.until = time.tick_add(time.tick_now(), JOB_TIME)
	defer c.until = {} // or the next start would be out of time already
	load_run_titles(c, stop) or_return
	df := make([]int, len(out.words), context.temp_allocator)
	names := make([]int, len(out.words), context.temp_allocator)
	for &t in c.runs.list do for w, i in out.words {
		if has_word(t.low, w) do df[i] += 1
		if has_word(t.name, w, true) do names[i] += 1
	}
	runs := make([dynamic]Record, 0, 64, context.temp_allocator)
	for &t in c.runs.list {
		r := Record{id = t.id, revision = t.revision, title = t.title, kind = "run", lifecycle = t.lifecycle, status = title_status(t.title)}
		for w, i in out.words do if has_word(t.low, w) {
			if counts(w, topics) do r.matched += 1
			r.rank += math.ln(f64(len(c.runs.list) + 1) / f64(df[i]))
			if counts(w, topics) && names[i] <= RARE_WORD && len(w) >= 4 && has_word(t.name, w, true) do r.strong = true
		}
		if enough(r.matched, asked) do r.strong = true
		if r.strong do append(&runs, r)
	}
	slice.stable_sort_by(runs[:], proc(x, y: Record) -> bool {return x.rank > y.rank})
	append(&found, ..runs[:min(len(runs), RUN_HITS_MAX)])

	val := read(c, "archive_search", fmt.tprintf(`{{"domains":["%s"],"query":%s,"limit":%d,"include_context":true}}`, DOMAIN, quote(strings.join(out.words, " ", context.temp_allocator)), SEARCH_LIMIT), stop) or_return
	top, _ := val.(json.Object)
	per_domain, listed := top["domains"].(json.Array)
	if !listed do return .Bad_Reply
	for d in per_domain {
		o, _ := d.(json.Object)
		blocks, _ := o["context_blocks"].(json.Array)
		rows, _ := o["records"].(json.Array)
		next: for row in rows {
			ro, _ := row.(json.Object)
			r := record_from(ro)
			if r.id == "" do continue
			for &have in found do if have.id == r.id {
				have.length = r.length
				continue next
			}
			for b in blocks {
				bo, _ := b.(json.Object)
				key, _ := bo["key"].(json.Object)
				if text_of(key, "local_id") == r.id && text_of(bo, "revision_id") == r.revision {
					r.excerpt = strings.trim_space(text_of(bo, "source_excerpt"))
					break
				}
			}
			if strings.has_prefix(r.excerpt, "{") do take_text(&r, r.excerpt, true)
			if r.bare do for have in found do if same_run(have.title, r.title) do continue next
			low := strings.to_lower(strings.concatenate({r.title, " ", r.excerpt}, context.temp_allocator), context.temp_allocator)
			for w in out.words do if counts(w, topics) && has_word(low, w) do r.matched += 1
			r.strong = enough(r.matched, asked)
			if r.matched > 0 do append(&found, r)
		}
	}
	slice.stable_sort_by(found[:], proc(x, y: Record) -> bool {return x.strong && !y.strong})
	if len(found) > HITS_MAX do resize(&found, HITS_MAX)

	details := 0
	for &r in found {
		if r.kind == "document" || details == DETAIL_MAX do continue
		details += 1
		if r.length == 0 {
			now, lf := look_up(c, r.id, stop)
			if lf == .Denied do continue
			if lf != .None do return lf
			r.revision, r.kind, r.lifecycle, r.length = now.revision, now.kind, now.lifecycle, now.length
		}
		text, tf := read_text(c, &r, 0, RECORD_BYTES, stop)
		if tf == .Denied {
			r.closed = r.excerpt == ""
			continue
		}
		if tf != .None do return tf
		take_text(&r, text, true)
	}
	out.records = make([]Record, len(found), keep)
	for r, i in found {
		out.records[i] = copy_record(r, keep)
		out.records[i].excerpt = strings.clone(clip(r.excerpt, 1500), keep)
	}
	return
}

// Reads one record from `offset`. Give the revision someone saw to learn whether it has
// changed since; what is read is always the current one.
open :: proc(c: ^Client, id, seen_revision: string, offset: int, stop: ^bool) -> (p: Page, f: Fault) {
	f = open_into(c, &p, id, seen_revision, offset, stop)
	if f != .None do page_destroy(&p)
	return
}

@(private)
open_into :: proc(c: ^Client, p: ^Page, id, seen_revision: string, offset: int, stop: ^bool) -> (f: Fault) {
	if virtual.arena_init_growing(&p.arena, 64 << 10) != nil do return .Unavailable
	keep := virtual.arena_allocator(&p.arena)
	c.until = time.tick_add(time.tick_now(), JOB_TIME)
	defer c.until = {} // or the next start would be out of time already
	r := look_up(c, id, stop) or_return
	p.changed = seen_revision != "" && seen_revision != r.revision
	p.offset = clamp(offset, 0, r.length)
	whole := r.kind != "document" && r.length <= RECORD_BYTES // structured records are read in one piece
	text, tf := read_text(c, &r, p.offset, whole ? RECORD_BYTES : PAGE_BYTES, stop)
	if tf == .Denied do r.closed = true
	else if tf != .None do return tf
	if end := p.offset + len(text); !r.closed && end < r.length do p.next = end
	if whole || p.offset == 0 && p.next == 0 do text = take_text(&r, text, false)
	p.text = strings.clone(text, keep)
	p.record = copy_record(r, keep)
	return
}
