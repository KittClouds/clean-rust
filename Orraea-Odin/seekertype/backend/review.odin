package seeker_backend

// Atlas review: candidate relations, owner decisions and their publication, on the frozen
// Pharos contract (pharos-ingest external_ingress.odin), read-only:
//
//   proposer ──ingest_external_proposal──▶ quarantine (Stored_Candidate, EDGE_FLAG_CANDIDATE:
//                                           invisible to default traversals, never accepted)
//   owner    ──Accept/Reject/Defer/Undo──▶ review ledger (append-only, hash-chained, on disk)
//   owner    ──Publish──▶ apply_durable_decision (Decision_Record; approve promotes to
//                         Accepted_Edge_Record + EDGE_FLAG_ACCEPTED)
//
// No model runs here. The proposer is deterministic: two tagged entities named in the same
// paragraph make one candidate per unordered pair, bound to the exact bytes of the first
// sentence span that names both in the current revision. Pharos has no source slot for a
// deterministic proposer, so it enters through Agent_Proposed (the non-model seam); its
// producer identity names it. Decisions are published with BC1_Authority and the ledger
// receipt id as the commit id, so each Decision_Record points at the owner's receipt.
//
// A decision belongs to the relation (the entity pair), not to one byte range: when the
// evidence moves (an edit, another note) the decision carries over and is shown as
// PRESERVED. Published decisions are final: Pharos decisions are append-only.

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import ing "../../pharos-ingest/src"
import sub "../../pharos-substrate/src"

RELATION_CO_PRESENT :: u16(0x0101)
PROPOSER_NAME :: "seekertype.co-presence"
PROPOSER_RUNTIME :: "deterministic · same paragraph · v1"
PROPOSER_ID :: u32(0x5345_4b01)
LEDGER_NAME :: "atlas-review.log"
LEDGER_MAGIC :: "STRV1"

Review_State :: enum u8 {Open, Accepted, Rejected, Deferred}
Review_Action :: enum u8 {Accept, Reject, Defer, Undo, Publish}
Review_Fit :: enum u8 {Exact, Preserved}

REVIEW_ACTION_NAMES := [Review_Action]string{.Accept = "accept", .Reject = "reject", .Defer = "defer", .Undo = "undo", .Publish = "publish"}

Review_Candidate :: struct {
	key:         u64, // relation key: unordered pair of entity authority ids (stable across sessions)
	a, c:        i32, // entity slots, a has the lower authority id
	cand_id:     [32]u8,
	note:        i32,
	para:        i32,
	start, end:  u32,
	shared:      u32, // paragraphs naming both
	state:       Review_State,
	fit:         Review_Fit,
	published:   bool,
	head:        [32]u8, // newest receipt for this relation; zero when none
	quarantined: bool, // submitted to Pharos quarantine (on the first decision) and admitted
	refusal:     ing.Proposal_Reject_Reason,
	src, dst:    u64, // published Pharos stable ids of the two entity nodes
}

Review_Receipt :: struct {
	seq:        u64,
	action:     Review_Action,
	key:        u64,
	cand_id:    [32]u8,
	note:       string, // owned
	rev:        u32,
	start, end: u32,
	unix_ms:    i64,
	reason:     string, // owned
	prev, id:   [32]u8,
}

// What was last sent to Pharos for one relation. Same handle and endpoints → same candidate,
// so it is not sent again (Pharos would store a second copy).
Review_Ingested :: struct {
	rev:        sub.Rev_Id,
	start, end: u32,
	src, dst:   u64,
	cand_id:    [32]u8,
	refusal:    ing.Proposal_Reject_Reason,
}

Review :: struct {
	path:        string, // owned; empty = no workspace, decisions refused
	receipts:    [dynamic]Review_Receipt,
	head:        [32]u8,
	corrupt:     string, // owned; non-empty = ledger failed verification, writes refused
	candidates:  [dynamic]Review_Candidate,
	by_key:      map[u64]int,
	applied:     map[[32]u8]bool, // Pharos candidate ids already decided in the current coordinator
	ingested:    map[u64]Review_Ingested, // per relation: the proposal the current coordinator already holds
	coord_seen:  u64, // Backend.coord_epoch the caches below belong to
	proposed:    int,
	quarantined: int,
	refused:     int,
	open:        int,
	counts:      [Review_State]int,
	staged:      int, // accepted/rejected, not yet published
	published:   int,
	sent:        int, // proposals sent to Pharos (cumulative, this coordinator)
	last_ms:     f64,
	last_publish_ms: f64,
	last_pairs_ms:   f64,
	last_ingest_ms:  f64,
	last_tail_ms:    f64,
	scene_dirty: bool,
	// The full candidate list costs O(relations) to rebuild (≈23 ms at 20K paragraphs), so
	// scene refreshes only rebuild it while someone is looking (Atlas control open), on a new
	// coordinator, or after a decision. Otherwise it is marked stale and the scene takes the
	// published accepted relations from `accepted_ids`, which only publishing changes.
	watched:      bool,
	stale:        bool,
	accepted_ids: [dynamic][2]u64, // entity authority ids of published accepted relations
}

Review_Error :: enum u8 {
	None,
	No_Ledger,
	Ledger_Corrupt,
	Unknown_Relation,
	Stale_Head,       // the relation changed since the caller looked (another decision landed)
	Already_Published,
	Nothing_To_Undo,
	Not_Quarantined,
	Write_Failed,
	Publish_Failed,
}

REVIEW_ERROR_TEXT := [Review_Error]string{
	.None = "",
	.No_Ledger = "No workspace ledger is open.",
	.Ledger_Corrupt = "The review ledger failed verification; decisions are refused.",
	.Unknown_Relation = "That relation is no longer proposed.",
	.Stale_Head = "That relation changed since it was shown.",
	.Already_Published = "Published decisions are final (Pharos decisions are append-only).",
	.Nothing_To_Undo = "There is no unpublished decision to undo.",
	.Not_Quarantined = "Pharos refused this proposal, so it cannot be decided.",
	.Write_Failed = "Writing the review ledger failed.",
	.Publish_Failed = "Pharos refused the publication; nothing was written to the ledger.",
}

relation_key :: proc "contextless" (id_a, id_c: u64) -> u64 {
	lo, hi := min(id_a, id_c), max(id_a, id_c)
	return sub_mix(lo ~ sub_mix(hi ~ 0x7265_6c61_7469_6f6e)) // "relation"
}

@(private = "file")
sub_mix :: proc "contextless" (x: u64) -> u64 {
	z := x + 0x9e37_79b9_7f4a_7c15
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

review_init :: proc(r: ^Review) {
	r.receipts = make([dynamic]Review_Receipt, 0, 64)
	r.candidates = make([dynamic]Review_Candidate, 0, 256)
	r.by_key = make(map[u64]int, 256)
	r.applied = make(map[[32]u8]bool, 256)
}

review_destroy :: proc(r: ^Review) {
	for &rc in r.receipts {
		delete(rc.note)
		delete(rc.reason)
	}
	delete(r.receipts)
	delete(r.candidates)
	delete(r.ingested)
	delete(r.accepted_ids)
	delete(r.by_key)
	delete(r.applied)
	delete(r.path)
	delete(r.corrupt)
}

// ------------------------------------------------------------------ ledger

@(private = "file")
hex_put :: proc(sb: ^strings.Builder, d: [32]u8) {
	HEX := "0123456789abcdef"
	for v in d {
		strings.write_byte(sb, HEX[v >> 4])
		strings.write_byte(sb, HEX[v & 15])
	}
}

@(private = "file")
hex_get :: proc(s: string) -> (d: [32]u8, ok: bool) {
	if len(s) != 64 do return {}, false
	nib :: proc(c: u8) -> (u8, bool) {
		switch c {
		case '0' ..= '9': return c - '0', true
		case 'a' ..= 'f': return c - 'a' + 10, true
		}
		return 0, false
	}
	for i in 0 ..< 32 {
		h, ok1 := nib(s[i * 2])
		l, ok2 := nib(s[i * 2 + 1])
		if !ok1 || !ok2 do return {}, false
		d[i] = h << 4 | l
	}
	return d, true
}

@(private = "file")
clean_field :: proc(s: string, allocator := context.temp_allocator) -> string {
	out, _ := strings.replace_all(s, "\t", " ", allocator)
	out, _ = strings.replace_all(out, "\n", " ", allocator)
	out, _ = strings.replace_all(out, "\r", " ", allocator)
	return out
}

// The body is every field but the id; the id is BLAKE3 over the body bytes.
@(private = "file")
receipt_body :: proc(rc: ^Review_Receipt) -> string {
	sb := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&sb, "%s\t%d\t%s\t%x\t", LEDGER_MAGIC, rc.seq, REVIEW_ACTION_NAMES[rc.action], rc.key)
	hex_put(&sb, rc.cand_id)
	fmt.sbprintf(&sb, "\t%s\t%d\t%d\t%d\t%d\t", clean_field(rc.note), rc.rev, rc.start, rc.end, rc.unix_ms)
	hex_put(&sb, rc.prev)
	fmt.sbprintf(&sb, "\t%s", clean_field(rc.reason))
	return strings.to_string(sb)
}

// Opens (or starts) the workspace ledger and verifies its chain. A broken chain is
// reported and every later write is refused; the receipts before the break still count.
review_open :: proc(b: ^Backend, meta_dir: string) {
	r := &b.review
	for &rc in r.receipts {
		delete(rc.note)
		delete(rc.reason)
	}
	clear(&r.receipts)
	r.head = {}
	delete(r.corrupt)
	r.corrupt = ""
	delete(r.path)
	r.path = strings.concatenate({meta_dir, "\\", LEDGER_NAME})
	data, err := os.read_entire_file(r.path, context.temp_allocator)
	if err != nil do return // no ledger yet
	text := string(data)
	line_no := 0
	for line in strings.split_lines_iterator(&text) {
		line_no += 1
		if line == "" do continue
		f := strings.split(line, "\t", context.temp_allocator)
		bad := len(f) != 13 || f[0] != LEDGER_MAGIC
		rc: Review_Receipt
		if !bad {
			seq, ok1 := strconv.parse_u64(f[1])
			act := -1
			for name, ai in REVIEW_ACTION_NAMES do if name == f[2] do act = int(ai)
			key, ok2 := strconv.parse_u64(f[3], 16)
			cid, ok3 := hex_get(f[4])
			rev, ok4 := strconv.parse_u64(f[6])
			st, ok5 := strconv.parse_u64(f[7])
			en, ok6 := strconv.parse_u64(f[8])
			ms, ok7 := strconv.parse_i64(f[9])
			prev, ok8 := hex_get(f[10])
			id, ok9 := hex_get(f[12])
			bad = !(ok1 && ok2 && ok3 && ok4 && ok5 && ok6 && ok7 && ok8 && ok9) || act < 0
			rc = Review_Receipt{
				seq = seq, action = Review_Action(max(act, 0)), key = key, cand_id = cid, note = f[5],
				rev = u32(rev), start = u32(st), end = u32(en), unix_ms = ms, reason = f[11], prev = prev, id = id,
			}
			// fields 0..10 then reason, then id: the body is the line without its trailing id
			if !bad {
				body := line[:len(line) - 65]
				bad = rc.prev != r.head || rc.seq != u64(len(r.receipts) + 1) || sub.blake3_hash(transmute([]u8)body) != rc.id
			}
		}
		if bad {
			r.corrupt = fmt.aprintf("Review ledger line %d failed verification.", line_no)
			return
		}
		rc.note = strings.clone(rc.note)
		rc.reason = strings.clone(rc.reason)
		append(&r.receipts, rc)
		r.head = rc.id
	}
}

@(private = "file")
ledger_append :: proc(r: ^Review, rc: ^Review_Receipt) -> Review_Error {
	if r.path == "" do return .No_Ledger
	if r.corrupt != "" do return .Ledger_Corrupt
	rc.seq = u64(len(r.receipts) + 1)
	rc.prev = r.head
	rc.unix_ms = time.time_to_unix_nano(time.now()) / 1_000_000
	body := receipt_body(rc)
	rc.id = sub.blake3_hash(transmute([]u8)body)
	sb := strings.builder_make(context.temp_allocator)
	strings.write_string(&sb, body)
	strings.write_byte(&sb, '\t')
	hex_put(&sb, rc.id)
	strings.write_byte(&sb, '\n')
	f, err := os.open(r.path, {.Write, .Append, .Create})
	if err != nil do return .Write_Failed
	n, werr := os.write(f, transmute([]u8)strings.to_string(sb))
	serr := os.sync(f)
	os.close(f)
	if werr != nil || serr != nil || n != len(sb.buf) do return .Write_Failed
	rc.note = strings.clone(rc.note)
	rc.reason = strings.clone(rc.reason)
	append(&r.receipts, rc^)
	r.head = rc.id
	return .None
}

// ------------------------------------------------------------------ fold

Fold_Entry :: struct {
	state:     Review_State,
	published: bool,
	cand_id:   [32]u8,
	receipt:   int, // index in receipts
}

// Folds the ledger into the current decision per relation (a stack: undo pops).
@(private = "file")
review_fold :: proc(r: ^Review) -> map[u64][dynamic]Fold_Entry {
	m := make(map[u64][dynamic]Fold_Entry, 64, context.temp_allocator)
	for rc, ri in r.receipts {
		st, ok := &m[rc.key]
		if !ok {
			m[rc.key] = make([dynamic]Fold_Entry, 0, 2, context.temp_allocator)
			st = &m[rc.key]
		}
		switch rc.action {
		case .Accept: append(st, Fold_Entry{.Accepted, false, rc.cand_id, ri})
		case .Reject: append(st, Fold_Entry{.Rejected, false, rc.cand_id, ri})
		case .Defer:  append(st, Fold_Entry{.Deferred, false, rc.cand_id, ri})
		case .Undo:   if len(st) > 0 && !st[len(st) - 1].published do pop(st)
		case .Publish:
			if len(st) > 0 {
				top := &st[len(st) - 1]
				top.published = true
				top.cand_id = rc.cand_id
			}
		}
	}
	return m
}

@(private = "file")
review_apply_fold :: proc(r: ^Review) {
	fold := review_fold(r)
	r.counts = {}
	r.staged = 0
	r.published = 0
	for &cd in r.candidates {
		cd.state, cd.fit, cd.published, cd.head = .Open, .Exact, false, {}
		if st, ok := fold[cd.key]; ok {
			// newest receipt touching this relation, for compare-and-set
			for ri := len(r.receipts) - 1; ri >= 0; ri -= 1 {
				if r.receipts[ri].key == cd.key {
					cd.head = r.receipts[ri].id
					break
				}
			}
			if len(st) > 0 {
				top := st[len(st) - 1]
				cd.state = top.state
				cd.published = top.published
				cd.fit = top.cand_id == cd.cand_id ? .Exact : .Preserved
			}
		}
		r.counts[cd.state] += 1
		if cd.published do r.published += 1
		else if cd.state == .Accepted || cd.state == .Rejected do r.staged += 1
	}
	r.open = r.counts[.Open]
}

// ------------------------------------------------------------------ proposer

// Rebuilds the candidate list from the current Story, submits every decided relation through
// the Pharos quarantine seam and re-applies published decisions the current coordinator has
// not seen (a rebuilt coordinator, or evidence that moved to a new revision).
backend_review_refresh :: proc(b: ^Backend) {
	t0 := time.tick_now()
	r := &b.review
	if b.coord_epoch != r.coord_seen {
		clear(&r.applied)
		clear(&r.ingested)
		r.coord_seen = b.coord_epoch
		r.sent = 0
	}
	hint := max(256, len(r.candidates) + len(r.candidates) / 4) // no rehash on a steady workspace
	clear(&r.candidates)
	clear(&r.by_key)
	pair_ix := make(map[u64]int, hint, context.temp_allocator)
	ents := make([dynamic]i32, 0, 16, context.temp_allocator)
	for p, pi in b.paras {
		if p.heading || p.mentions[1] <= p.mentions[0] do continue
		clear(&ents)
		for mi in p.mentions[0] ..< p.mentions[1] {
			e := b.mentions[mi].entity
			if e < 0 || entity_is_retired(b, int(e)) do continue
			if !slice.contains(ents[:], e) do append(&ents, e)
		}
		for i in 0 ..< len(ents) {
			for j in i + 1 ..< len(ents) {
				x, y := ents[i], ents[j]
				if b.entities[x].id > b.entities[y].id do x, y = y, x
				pk := u64(u32(x)) << 32 | u64(u32(y))
				if ix, ok := pair_ix[pk]; ok {
					r.candidates[ix].shared += 1
					continue
				}
				pair_ix[pk] = len(r.candidates)
				append(&r.candidates, Review_Candidate{
					key = relation_key(b.entities[x].id, b.entities[y].id), a = x, c = y,
					note = i32(p.part) - 1, para = i32(pi), shared = 1,
				})
			}
		}
	}
	t1 := time.tick_now()
	r.last_pairs_ms = time.duration_milliseconds(time.tick_diff(t0, t1))
	r.proposed, r.quarantined, r.refused = len(r.candidates), 0, 0
	// Only relations the owner has decided are submitted to Pharos quarantine; an undecided
	// candidate stays local, so the Pharos graph carries no edge per co-presence pair.
	fold := review_fold(r)
	for &cd, ci in r.candidates {
		r.by_key[cd.key] = ci
		p := b.paras[cd.para]
		cd.start, cd.end = evidence_span(b, p, cd.a, cd.c)
		src, ok_s := b.node_ids[ref_make(REF_ENTITY, u64(cd.a))]
		dst, ok_d := b.node_ids[ref_make(REF_ENTITY, u64(cd.c))]
		if !ok_s || !ok_d || cd.note < 0 || int(cd.note) >= len(b.notes) {
			cd.refusal = .Missing_Source_Node
			r.refused += 1
			continue
		}
		cd.src, cd.dst = src, dst
		if st, decided := fold[cd.key]; decided && len(st) > 0 do review_quarantine(b, &cd)
		else if prev, ok := r.ingested[cd.key]; ok && review_same_proposal(b, prev, cd) {
			cd.cand_id, cd.refusal, cd.quarantined = prev.cand_id, prev.refusal, prev.refusal == .Ok
		}
		if cd.quarantined do r.quarantined += 1
		else if cd.refusal != .Ok do r.refused += 1
	}
	t2 := time.tick_now()
	r.last_ingest_ms = time.duration_milliseconds(time.tick_diff(t1, t2))
	review_apply_fold(r)
	// published authority carries into this coordinator / this revision's candidate
	for cd in r.candidates {
		if !cd.published || !cd.quarantined || r.applied[cd.cand_id] do continue
		review_apply_one(b, cd)
	}
	sort_candidates(r)
	review_capture_accepted(b)
	r.stale = false
	r.last_tail_ms = time.duration_milliseconds(time.tick_since(t2))
	r.last_ms = time.duration_milliseconds(time.tick_since(t0))
}

@(private = "file")
review_same_proposal :: proc(b: ^Backend, prev: Review_Ingested, cd: Review_Candidate) -> bool {
	return prev.rev == b.notes[cd.note].rev && prev.start == cd.start && prev.end == cd.end && prev.src == cd.src && prev.dst == cd.dst
}

// Submits one candidate through the Pharos quarantine seam, unless the current coordinator
// already holds this exact proposal (same revision, span and endpoints).
@(private = "file")
review_quarantine :: proc(b: ^Backend, cd: ^Review_Candidate) -> bool {
	r := &b.review
	if prev, ok := r.ingested[cd.key]; ok && review_same_proposal(b, prev, cd^) {
		cd.cand_id, cd.refusal, cd.quarantined = prev.cand_id, prev.refusal, prev.refusal == .Ok
		return cd.quarantined
	}
	conf := 1 - 1 / f32(cd.shared + 1)
	rev := b.notes[cd.note].rev
	prop := ing.External_Proposal{
		source = .Agent_Proposed, producer_id = PROPOSER_ID, producer_name = PROPOSER_NAME,
		runtime_name = PROPOSER_RUNTIME,
		artifact_hash = sub.blake3_hash(transmute([]u8)string(PROPOSER_NAME)),
		config_hash = sub.blake3_hash(transmute([]u8)string(PROPOSER_RUNTIME)),
		handle = sub.Text_Handle{rev_id = rev, start_byte = cd.start, end_byte = cd.end},
		src_stable_id = cd.src, dst_stable_id = cd.dst, relation_kind = RELATION_CO_PRESENT,
		confidence_bits = transmute(u32)conf, acl_mask = ACL,
	}
	id, why := ing.ingest_external_proposal(b.coord, prop)
	r.ingested[cd.key] = Review_Ingested{rev, cd.start, cd.end, cd.src, cd.dst, id, why}
	r.sent += 1
	cd.cand_id, cd.refusal, cd.quarantined = id, why, why == .Ok
	return cd.quarantined
}

// Open first (strongest first), then staged, then published; stable by key.
@(private = "file")
sort_candidates :: proc(r: ^Review) {
	rank :: proc(c: Review_Candidate) -> int {
		if c.published do return 3
		switch c.state {
		case .Open: return 0
		case .Deferred: return 1
		case .Accepted, .Rejected: return 2
		}
		return 4
	}
	slice.sort_by(r.candidates[:], proc(x, y: Review_Candidate) -> bool {
		rx, ry := rank(x), rank(y)
		if rx != ry do return rx < ry
		if x.shared != y.shared do return x.shared > y.shared
		return x.key < y.key
	})
	clear(&r.by_key)
	for cd, ci in r.candidates do r.by_key[cd.key] = ci
}

// Smallest span naming both entities in the paragraph, widened to sentence bounds.
@(private = "file")
evidence_span :: proc(b: ^Backend, p: Story_Para, x, y: i32) -> (u32, u32) {
	lo, hi := p.end, p.start
	got_x, got_y := false, false
	for mi in p.mentions[0] ..< p.mentions[1] {
		m := b.mentions[mi]
		if m.entity == x && !got_x {
			got_x = true
			lo, hi = min(lo, m.start), max(hi, m.end)
		} else if m.entity == y && !got_y {
			got_y = true
			lo, hi = min(lo, m.start), max(hi, m.end)
		}
	}
	if !got_x || !got_y do return p.start, p.end
	note := int(p.part) - 1
	bytes, ok := sub.source_get_bytes(&b.coord.sources, b.notes[note].rev)
	if !ok || int(p.end) > len(bytes) do return lo, hi
	for k := 0; k < 200 && lo > p.start; k += 1 {
		if lo >= 2 && (bytes[lo - 2] == '.' || bytes[lo - 2] == '!' || bytes[lo - 2] == '?') && bytes[lo - 1] == ' ' do break
		lo -= 1
	}
	for k := 0; k < 240 && hi < p.end; k += 1 {
		c := bytes[hi]
		hi += 1
		if (c == '.' || c == '!' || c == '?') && (hi >= p.end || bytes[hi] == ' ' || bytes[hi] == '"') do break
	}
	for lo < hi && (bytes[lo] & 0xC0) == 0x80 do lo += 1
	return lo, hi
}

@(private = "file")
review_apply_one :: proc(b: ^Backend, cd: Review_Candidate) {
	if ing.apply_durable_decision(b.coord, review_decision(b, cd)) == .Ok do b.review.applied[cd.cand_id] = true
}

@(private = "file")
review_decision :: proc(b: ^Backend, cd: Review_Candidate) -> ing.Durable_Decision {
	r := &b.review
	// the newest receipt for the relation is the authority this decision carries
	rid: [32]u8
	seq: u64
	for ri := len(r.receipts) - 1; ri >= 0; ri -= 1 {
		if r.receipts[ri].key == cd.key && r.receipts[ri].action != .Publish {
			rid, seq = r.receipts[ri].id, r.receipts[ri].seq
			break
		}
	}
	approve := cd.state == .Accepted
	dec := ing.Durable_Decision{
		decision_id = seq, candidate_id = cd.cand_id,
		reason = approve ? "accepted in Atlas control" : "rejected in Atlas control",
		decided_at_revision = u64(b.notes[cd.note].rev), approve = approve,
		authority_source = .BC1_Authority, bc1_commit_id = rid,
	}
	return dec
}

// ------------------------------------------------------------------ owner actions

// Records one owner decision for a relation. `expected_head` is the newest receipt the
// caller saw for it (zero for none); a mismatch means it changed and nothing is written.
backend_review_act :: proc(b: ^Backend, key: u64, action: Review_Action, expected_head: [32]u8) -> Review_Error {
	r := &b.review
	ix, ok := r.by_key[key]
	if !ok do return .Unknown_Relation
	cd := r.candidates[ix]
	if cd.head != expected_head do return .Stale_Head
	if cd.published do return .Already_Published
	if action == .Publish do return .None
	if action == .Undo {
		fold := review_fold(r)
		st, has := fold[key]
		if !has || len(st) == 0 do return .Nothing_To_Undo
	}
	// the first decision submits the candidate to Pharos quarantine
	if !cd.quarantined {
		if cd.refusal != .Ok || !review_quarantine(b, &r.candidates[ix]) {
			r.refused += 1
			return .Not_Quarantined
		}
		r.quarantined += 1
		cd = r.candidates[ix]
	}
	reason: string
	switch action {
	case .Accept: reason = "accepted in Atlas control"
	case .Reject: reason = "rejected in Atlas control"
	case .Defer:  reason = "deferred in Atlas control"
	case .Undo:   reason = "undone in Atlas control"
	case .Publish:
	}
	rc := Review_Receipt{
		action = action, key = key, cand_id = cd.cand_id, note = b.notes[cd.note].rel,
		rev = u32(b.notes[cd.note].rev), start = cd.start, end = cd.end, reason = reason,
	}
	if err := ledger_append(r, &rc); err != .None do return err
	review_apply_fold(r)
	return .None
}

// Publishes every staged accept/reject as one Pharos cohort: the decisions go through
// ingest_apply_mutations (apply_durable_decision inside the writer lock, then an atomic EBR
// publication), so the live generation advances exactly once. Then one publish receipt per
// relation is written. Deferred and open relations stay in review.
backend_review_publish :: proc(b: ^Backend) -> (n: int, err: Review_Error) {
	t0 := time.tick_now()
	r := &b.review
	if r.path == "" do return 0, .No_Ledger
	if r.corrupt != "" do return 0, .Ledger_Corrupt
	decs := make([dynamic]ing.Durable_Decision, 0, 16, context.temp_allocator)
	picks := make([dynamic]int, 0, 16, context.temp_allocator)
	for cd, ci in r.candidates {
		if cd.published || !cd.quarantined || (cd.state != .Accepted && cd.state != .Rejected) do continue
		append(&picks, ci)
		if !r.applied[cd.cand_id] do append(&decs, review_decision(b, cd))
	}
	if len(picks) == 0 do return 0, .None
	if len(decs) > 0 {
		_, perr := ing.ingest_apply_mutations(b.coord, decisions = decs[:])
		b.stats.error = perr
		if perr != .Ok do return 0, .Publish_Failed
		for d in decs do r.applied[d.candidate_id] = true
	}
	for ci in picks {
		cd := r.candidates[ci]
		rc := Review_Receipt{
			action = .Publish, key = cd.key, cand_id = cd.cand_id, note = b.notes[cd.note].rel,
			rev = u32(b.notes[cd.note].rev), start = cd.start, end = cd.end,
			reason = cd.state == .Accepted ? "published accept" : "published reject",
		}
		if e := ledger_append(r, &rc); e != .None do return n, e
		n += 1
	}
	review_apply_fold(r)
	sort_candidates(r)
	review_capture_accepted(b)
	r.scene_dirty = true
	r.last_publish_ms = time.duration_milliseconds(time.tick_since(t0))
	return n, .None
}

// Accepted relations that are published become Accepted edges in the scene.
backend_review_accepted :: proc(b: ^Backend) -> int {
	return len(b.review.accepted_ids)
}

// Whether a scene refresh should rebuild the candidate list now.
review_wanted :: proc(b: ^Backend) -> bool {
	r := &b.review
	return r.watched || r.coord_seen != b.coord_epoch || .Proposed in b.view.reviews
}

@(private = "file")
review_capture_accepted :: proc(b: ^Backend) {
	r := &b.review
	clear(&r.accepted_ids)
	for cd in r.candidates {
		if !cd.published || cd.state != .Accepted do continue
		append(&r.accepted_ids, [2]u64{b.entities[cd.a].id, b.entities[cd.c].id})
	}
}

// Short hex of a digest for display.
short_hex :: proc(d: [32]u8, buf: []u8) -> string {
	HEX := "0123456789abcdef"
	n := min(len(buf) / 2, 6)
	for i in 0 ..< n {
		buf[i * 2] = HEX[d[i] >> 4]
		buf[i * 2 + 1] = HEX[d[i] & 15]
	}
	return string(buf[:n * 2])
}
