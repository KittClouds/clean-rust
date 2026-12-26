package seeker_models

// Memory recall (R08 ResidentMemory → orraea-recall a002 over orraea-memory), in-process.
//
//   notes ──publish (one revision per changed note)──▶ orraea-memory store  <ws>\.seekertype\memory
//         ──build_domain_representations / sync_domain_deltas──▶ syve-weave lexical + bionic-quant
//           numerical directory (Jina vectors from the engine this package already holds)
//   query ──execute_recall──▶ fused, ACL- and currentness-checked context packet (≤ 24 items)
//
// R08 recalls over documents and conversation turns with a scope (Workspace / Document /
// Conversation). Documents and the Workspace / Document scopes are wired here; conversation
// turns arrive with KAMMI chat, which waits on the deferred OpenRouter connection.
// Runs on the model worker thread only: the numerical organ drives the shared CUDA context.
//
// The store keeps every revision, and orraea-recall indexes all revisions of a note again each time the note
// changes, and all revisions of everything at start-up. Autosave would make that grow without limit, so:
//   * a note being written is published at most once a minute; a recall publishes what is waiting first;
//   * when old revisions outweigh the notes, memory moves to a new domain that starts from the current notes
//     (memory_renew). The old domain stays in the store on disk and is no longer read.

import "core:fmt"
import "core:hash"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"
import bj "../../bionic-jina/src"
import om "../../orraea-memory/src"
import orc "../../orraea-recall/src"

MEMORY_DOMAIN :: "seekertype-notes"
MEMORY_OWNER :: "seekertype-owner"
MEMORY_PREFIX :: "note:"
MEMORY_INDEX_FILE :: "memory-index.tsv"
MEMORY_PACK_BYTES :: u64(8 * 1024 * 1024)

Memory_Note :: struct {
	rel, title, text: string,
}

Memory_Item :: struct {
	rel:        string, // owned
	title:      string, // owned
	start, end: u32,
	excerpt:    string, // owned
	score:      f64,
	lexical:    bool,
	numerical:  bool,
	direct:     bool,
}

Memory_Stats :: struct {
	ready:         bool,
	error:         string, // static
	records:       int, // notes held as current records
	published:     int, // revisions published by the last sync
	withdrawn:     int,
	synced:        int, // records re-indexed by the last delta sync
	renewed:       int, // moves to a new domain this session
	numerical:     bool, // the Jina organ is plugged in
	last_sync_ms:  f64,
	last_recall_ms: f64,
	discovered:    int, // stage metrics of the last recall
	delivered:     int,
	bytes:         int,
	tokens:        int,
	completeness:  orc.Recall_Completeness,
}

// What the store holds of a note.
@(private = "file")
Memory_Known :: struct {
	hash:  u64, // fnv64 of the last published text
	bytes: int, // its length, once this session has seen it
	at:    time.Tick, // last published in this session
}

@(private = "file")
Memory_Waiting :: struct {
	title, text: string, // owned
}

MEMORY_SETTLE :: 60 * time.Second

Memory :: struct {
	store:   ^om.Memory_Store,
	models:  ^Models,
	domain:  string, // owned
	eng:     ^orc.Recall_Engine,
	plug:    orc.Numerical_Plug_Provider,
	actor:   om.Request_Actor,
	root:    string, // owned
	index:   string, // owned: path of memory-index.tsv
	known:   map[string]Memory_Known, // by rel (owned)
	waiting: map[string]Memory_Waiting, // by rel (owned): saved, not published yet
	built:   bool,
	renew_failed: bool, // not tried again this session
	settle:  time.Duration,
	stats:   Memory_Stats,
}

memory_open :: proc(mem: ^Memory, meta_dir: string, m: ^Models) -> bool {
	mem.models = m
	mem.settle = MEMORY_SETTLE
	mem.root, _ = filepath.join({meta_dir, "memory"})
	mem.index, _ = filepath.join({meta_dir, MEMORY_INDEX_FILE})
	mem.known = make(map[string]Memory_Known)
	mem.waiting = make(map[string]Memory_Waiting)
	_ = os.make_directory_all(mem.root)
	// what was published in earlier sessions; a line that starts with a tab names the domain
	domain := MEMORY_DOMAIN
	if data, rerr := os.read_entire_file(mem.index, context.temp_allocator); rerr == nil {
		rest := string(data)
		for line in strings.split_lines_iterator(&rest) {
			tab := strings.last_index_byte(line, '\t')
			if tab == 0 && strings.has_prefix(line[1:], MEMORY_DOMAIN) do domain = line[1:]
			if tab <= 0 do continue
			v: u64 = 0
			for c in transmute([]u8)line[tab + 1:] do if c >= '0' && c <= '9' do v = v * 10 + u64(c - '0')
			mem.known[strings.clone(line[:tab])] = Memory_Known{hash = v}
		}
	}
	mem.domain = strings.clone(domain)
	cfg := orc.recommended_recall_memory_config(mem.root)
	cfg.pack_target_bytes = MEMORY_PACK_BYTES // a notes workspace, not a library
	st, err := om.memory_open(cfg)
	if err != .None {
		mem.stats.error = "The memory store did not open."
		return false
	}
	mem.store = st
	mem.actor = actor_of(mem.domain)
	if !domain_create(mem, mem.domain) {
		mem.stats.error = "The memory domain could not be created."
		return false
	}
	engine_open(mem)
	mem.stats.ready = true
	return true
}

@(private = "file")
domain_create :: proc(mem: ^Memory, domain: string) -> bool {
	cid := strings.concatenate({"c-dom-", domain}, context.temp_allocator)
	_, err := om.create_domain(mem.store, om.Domain_Definition{
		domain_id = domain, kind = .Generic, display_name = "SeekerType notes",
		isolation = .Shared_Database, policy_version = 1, owner_principal_id = MEMORY_OWNER,
		owner_kind = .Human, idempotency_key = cid, commit_id = cid,
	})
	return err == .None
}

@(private = "file")
actor_of :: proc(domain: string) -> om.Request_Actor {
	return om.Request_Actor{principal_id = MEMORY_OWNER, domain_id = domain}
}

@(private = "file")
engine_open :: proc(mem: ^Memory) {
	m := mem.models
	mem.eng = orc.recall_engine_init(mem.store)
	mem.plug = {}
	mem.stats.numerical = false
	if m == nil || m.state != .Ready do return
	mem.plug = orc.Numerical_Plug_Provider{
		available = true, space_id_hex = "6a696e612d76352d6336622d71387600", producer_id = "bionic_jina/c6b-q8v",
		dimension = DIM, config_sha256 = "seekertype-jina-v5-c6b-q8v",
		crystal = &m.jina_crystal, bpe = &m.bpe,
	}
	switch m.jina_path {
	case .Gpu: mem.plug.gpu, mem.plug.has_gpu = &m.jina_gpu, true
	case .Cpu: mem.plug.cpu, mem.plug.has_cpu = &m.jina_cpu, true
	case .None: mem.plug.available = false
	}
	if mem.plug.available {
		bj.bpe_scratch_init(&mem.plug.bpe_scratch) // freed by recall_engine_destroy
		mem.eng.plug = &mem.plug
		mem.stats.numerical = true
	}
}

memory_close :: proc(mem: ^Memory) {
	if mem.eng != nil do orc.recall_engine_destroy(mem.eng) // also frees the plug's BPE scratch
	if mem.store != nil do om.memory_close(mem.store)
	for k in mem.known do delete(k)
	delete(mem.known)
	waiting_clear(mem) // the next session publishes them: their text no longer matches the index
	delete(mem.waiting)
	delete(mem.domain)
	delete(mem.root)
	delete(mem.index)
	mem^ = {}
}

@(private = "file")
waiting_drop :: proc(mem: ^Memory, rel: string) {
	if rel not_in mem.waiting do return
	k, w := delete_key(&mem.waiting, rel)
	delete(k)
	delete(w.title)
	delete(w.text)
}

@(private = "file")
waiting_clear :: proc(mem: ^Memory) {
	for k, w in mem.waiting {
		delete(k)
		delete(w.title)
		delete(w.text)
	}
	clear(&mem.waiting)
}

@(private = "file")
note_key :: proc(domain, rel: string) -> om.Record_Key {
	return om.Record_Key{domain_id = domain, local_id = strings.concatenate({MEMORY_PREFIX, rel}, context.temp_allocator)}
}

@(private = "file")
note_mutation :: proc(rk: om.Record_Key, title, text, head: string, has_head, withdraw: bool, stamp: i64) -> om.Record_Mutation {
	return om.Record_Mutation{
		key = rk, revision_id = fmt.tprintf("%s-%s-%d", rk.local_id, withdraw ? "withdrawn" : "r", stamp),
		expected_current_revision_id = head, has_expected_current = has_head,
		format_id = "text/utf-8", schema_id = "seekertype/note/v1",
		payload = withdraw ? nil : transmute([]u8)text,
		envelope = om.Record_Envelope{
			schema_version = 1, lifecycle = withdraw ? .Withdrawn : .Proposed, access_tier = .Domain_Shared,
			owner_principal_id = MEMORY_OWNER, title = title,
			family_data = om.Family_Data{family = .Narrative, kind_label = "note"},
			authority_rationale = withdraw ? "note removed from the workspace" : "", has_authority_rationale = withdraw,
		},
	}
}

@(private = "file")
publish_one :: proc(mem: ^Memory, rel, title, text: string, withdraw: bool) -> bool {
	rk := note_key(mem.domain, rel)
	hrev, has_h := om.resource_head_rev(mem.store, rk, context.temp_allocator)
	if !withdraw || has_h {
		stamp := time.to_unix_nanoseconds(time.now())
		muts := [1]om.Record_Mutation{note_mutation(rk, title, text, hrev, has_h, withdraw, stamp)}
		cid := fmt.tprintf("c-%s-%d", rk.local_id, stamp)
		rc, err := om.publish(mem.store, mem.actor, om.Typed_Change_Set{commit_id = cid, idempotency_key = cid, records = muts[:]})
		if err != .None do return false
		om.commit_receipt_destroy(&rc)
	}
	if withdraw {
		if rel in mem.known {
			k, _ := delete_key(&mem.known, rel)
			delete(k)
		}
		return true
	}
	entry := Memory_Known{hash = hash.fnv64a(transmute([]u8)text), bytes = len(text), at = time.tick_now()}
	if known, ok := &mem.known[rel]; ok do known^ = entry
	else do mem.known[strings.clone(rel)] = entry
	return true
}

@(private = "file")
save_index :: proc(mem: ^Memory) -> bool {
	sb := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&sb, "\t%s\n", mem.domain)
	for k, v in mem.known do fmt.sbprintf(&sb, "%s\t%d\n", k, v.hash)
	tmp := strings.concatenate({mem.index, ".tmp"}, context.temp_allocator)
	return os.write_entire_file(tmp, sb.buf[:]) == nil && os.rename(tmp, mem.index) == nil
}

// Revisions and records the current domain holds; counted before the first build of a session.
@(private = "file")
domain_revisions :: proc(mem: ^Memory) -> (revisions: int) {
	after := ""
	for {
		sums, err := om.list_records_after(mem.store, mem.actor, mem.domain, false, .Source, false, "", after != "", after, 1000, context.temp_allocator)
		if err != .None || len(sums) == 0 do return
		for s in sums {
			revs, herr := om.record_history(mem.store, mem.actor, s.key, context.temp_allocator)
			if herr == .None do revisions += len(revs)
		}
		if len(sums) < 1000 do return
		after = sums[len(sums) - 1].key.local_id
	}
}

// Index entries, and how many of them belong to a note's current text.
memory_index_size :: proc(mem: ^Memory) -> (entries, live: int) {
	if mem.eng == nil do return
	dom, ok := mem.eng.domains[mem.domain]
	if !ok do return
	for d in dom.lex_docs do if d.is_current && !d.deleted do live += 1
	return len(dom.lex_docs), live
}

// Moves memory to a new domain that holds only the current text of each note. The index still names the old
// domain until every note is in the new one, so an interruption leaves things as they were.
@(private = "file")
memory_renew :: proc(mem: ^Memory) -> bool {
	stamp := time.to_unix_nanoseconds(time.now())
	domain := fmt.tprintf("%s-%d", MEMORY_DOMAIN, stamp)
	if !domain_create(mem, domain) do return false
	actor := actor_of(domain)
	batch := make([dynamic]om.Record_Mutation, 0, 32, context.temp_allocator)
	sources := make([dynamic]om.Stored_Record, 0, 32, context.temp_allocator)
	batches := 0
	flush :: proc(mem: ^Memory, actor: om.Request_Actor, batch: ^[dynamic]om.Record_Mutation, sources: ^[dynamic]om.Stored_Record, stamp: i64, batches: ^int) -> bool {
		defer {
			for &r in sources do om.stored_record_destroy(&r)
			clear(sources)
			clear(batch)
		}
		if len(batch) == 0 do return true
		cid := fmt.tprintf("c-renew-%d-%d", stamp, batches^)
		batches^ += 1
		rc, err := om.publish(mem.store, actor, om.Typed_Change_Set{commit_id = cid, idempotency_key = cid, records = batch[:]})
		if err != .None do return false
		om.commit_receipt_destroy(&rc)
		return true
	}
	for rel in mem.known {
		r, err := om.read_current(mem.store, mem.actor, note_key(mem.domain, rel))
		if err != .None {
			flush(mem, actor, &batch, &sources, stamp, &batches)
			return false
		}
		append(&sources, r)
		append(&batch, note_mutation(note_key(domain, rel), r.envelope.title, string(r.payload), "", false, false, stamp))
		if len(batch) == 32 && !flush(mem, actor, &batch, &sources, stamp, &batches) do return false
	}
	if !flush(mem, actor, &batch, &sources, stamp, &batches) do return false

	old := mem.domain
	mem.domain = strings.clone(domain)
	if !save_index(mem) {
		delete(mem.domain)
		mem.domain = old
		return false
	}
	delete(old)
	mem.actor = actor_of(mem.domain)
	orc.recall_engine_destroy(mem.eng)
	engine_open(mem)
	mem.built = false
	mem.stats.renewed += 1
	return true
}

@(private = "file")
memory_index_update :: proc(mem: ^Memory, changed: bool) -> bool {
	err: orc.Recall_Error
	mem.stats.synced = 0
	if !mem.built {
		if !mem.renew_failed && domain_revisions(mem) > 2 * len(mem.known) + 64 do mem.renew_failed = !memory_renew(mem)
	} else if changed {
		mem.stats.synced, err = orc.sync_domain_deltas(mem.eng, mem.actor, mem.domain)
		entries, live := memory_index_size(mem)
		if err == .None && !mem.renew_failed && entries > 3 * live + 4096 do mem.renew_failed = !memory_renew(mem)
	}
	if !mem.built {
		err = orc.build_domain_representations(mem.eng, mem.actor, mem.domain, "seekertype")
		mem.built = err == .None
	}
	if err != .None {
		mem.stats.error = "Building the recall indexes failed."
		return false
	}
	return true
}

// Publishes every note whose bytes changed since its last revision. With all = true the
// list is the whole workspace: notes no longer present are withdrawn, and the first call
// of a session builds the representations; later calls sync deltas only. With all = false a
// note published less than `settle` ago waits for a later call or the next recall.
memory_sync :: proc(mem: ^Memory, notes: []Memory_Note, all: bool) -> bool {
	if !mem.stats.ready do return false
	t0 := time.tick_now()
	published, withdrawn := 0, 0
	for n in notes {
		if known, ok := &mem.known[n.rel]; ok {
			if known.hash == hash.fnv64a(transmute([]u8)n.text) {
				known.bytes = len(n.text)
				waiting_drop(mem, n.rel)
				if mem.built do continue
				// unchanged since an earlier session: skip it if the store still holds it
				if _, has := om.resource_head_rev(mem.store, note_key(mem.domain, n.rel), context.temp_allocator); has do continue
			} else if !all && mem.built && known.at != {} && time.tick_since(known.at) < mem.settle {
				waiting_drop(mem, n.rel)
				mem.waiting[strings.clone(n.rel)] = Memory_Waiting{strings.clone(n.title), strings.clone(n.text)}
				continue
			}
		}
		if !publish_one(mem, n.rel, n.title, n.text, false) {
			mem.stats.error = "Publishing a note revision failed."
			return false
		}
		waiting_drop(mem, n.rel)
		published += 1
	}
	if all {
		waiting_clear(mem)
		keep := make(map[string]bool, len(notes), context.temp_allocator)
		for n in notes do keep[n.rel] = true
		gone := make([dynamic]string, 0, 4, context.temp_allocator)
		for k in mem.known do if !keep[k] do append(&gone, strings.clone(k, context.temp_allocator))
		for k in gone do if publish_one(mem, k, k, "", true) do withdrawn += 1
	}
	changed := published > 0 || withdrawn > 0
	if changed do save_index(mem)
	if !memory_index_update(mem, changed) do return false
	mem.stats.error = ""
	mem.stats.records = len(mem.known)
	mem.stats.published = published
	mem.stats.withdrawn = withdrawn
	mem.stats.last_sync_ms = time.duration_milliseconds(time.tick_since(t0))
	return true
}

@(private = "file")
publish_waiting :: proc(mem: ^Memory) -> bool {
	if len(mem.waiting) == 0 do return true
	for rel, w in mem.waiting do if !publish_one(mem, rel, w.title, w.text, false) {
		mem.stats.error = "Publishing a note revision failed."
		return false
	}
	waiting_clear(mem)
	save_index(mem)
	return memory_index_update(mem, true)
}

// orraea-recall works in one fixed block and does not check whether it is full: it reads up to 64 whole notes
// for a query by meaning, and every note when no word matches, which stopped the program at about 3 MB of
// notes. So the block follows the size of the notes, and the read of every note only runs while it fits.
@(private = "file")
recall_block :: proc(mem: ^Memory) -> (bytes: int, read_all: bool) {
	total, largest := 0, 0
	for _, k in mem.known {
		total += k.bytes
		largest = max(largest, k.bytes)
	}
	read_all = total <= 1 << 20
	return orc.DEFAULT_WS_ARENA_BYTES + min(4 * 64 * largest, 4 * total), read_all
}

// R08 RecallMemory: scope_rel empty = Workspace, else Document (that note only).
memory_recall :: proc(mem: ^Memory, query, scope_rel: string, out: ^[dynamic]Memory_Item) -> bool {
	if !mem.stats.ready || !mem.built do return false
	q := strings.trim_space(query)
	if len(q) == 0 do return true
	t0 := time.tick_now()
	if !publish_waiting(mem) do return false
	req := orc.simple_recall_request(mem.domain, q)
	block, read_all := recall_block(mem)
	req.budgets.allow_raw_fallback = read_all
	ws := orc.workspace_init(block)
	defer orc.workspace_destroy(&ws)
	req.budgets.enable_numerical = mem.stats.numerical
	if scope_rel != "" {
		req.output_budget.per_source_limit = req.output_budget.max_items
		req.budgets.max_total_candidates = 512
	}
	pkt, err := orc.execute_recall(mem.eng, mem.actor, req, &ws)
	defer orc.destroy_recall_packet(&pkt)
	if err != .None {
		mem.stats.error = "Recall failed."
		return false
	}
	for b in pkt.context_blocks {
		if !strings.has_prefix(b.key.local_id, MEMORY_PREFIX) do continue
		rel := b.key.local_id[len(MEMORY_PREFIX):]
		if scope_rel != "" && rel != scope_rel do continue
		it := Memory_Item{
			rel = strings.clone(rel), title = strings.clone(b.title), score = b.fused_score,
			excerpt = strings.clone(b.source_excerpt),
		}
		// the first interval is the record root (the heading); the evidence follows it
		if len(b.intervals) > 0 {
			iv := b.intervals[len(b.intervals) > 1 ? 1 : 0]
			it.start, it.end = u32(iv.start), u32(iv.end)
		}
		for o in b.provenance_organs {
			#partial switch o {
			case .Contextual_Lexical, .Raw_Source_Fallback: it.lexical = true
			case .Numerical_Plug: it.numerical = true
			case .Direct_Record: it.direct = true
			}
		}
		append(out, it)
	}
	s := &mem.stats
	s.error = ""
	s.last_recall_ms = time.duration_milliseconds(time.tick_since(t0))
	s.discovered = pkt.stage_metrics.discovered
	s.delivered = pkt.stage_metrics.final_delivered
	s.bytes = pkt.rendered_bytes
	s.tokens = pkt.estimated_tokens
	s.completeness = pkt.completeness
	return true
}

memory_items_clear :: proc(items: ^[dynamic]Memory_Item) {
	for it in items {
		delete(it.rel)
		delete(it.title)
		delete(it.excerpt)
	}
	clear(items)
}
