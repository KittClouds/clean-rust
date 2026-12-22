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
	numerical:     bool, // the Jina organ is plugged in
	last_sync_ms:  f64,
	last_recall_ms: f64,
	discovered:    int, // stage metrics of the last recall
	delivered:     int,
	bytes:         int,
	tokens:        int,
	completeness:  orc.Recall_Completeness,
}

Memory :: struct {
	store:   ^om.Memory_Store,
	eng:     ^orc.Recall_Engine,
	plug:    orc.Numerical_Plug_Provider,
	actor:   om.Request_Actor,
	root:    string, // owned
	index:   string, // owned: path of memory-index.tsv
	hashes:  map[string]u64, // rel (owned) → fnv64 of the last published text
	built:   bool,
	stats:   Memory_Stats,
}

memory_open :: proc(mem: ^Memory, meta_dir: string, m: ^Models) -> bool {
	mem.root, _ = filepath.join({meta_dir, "memory"})
	mem.index, _ = filepath.join({meta_dir, MEMORY_INDEX_FILE})
	mem.hashes = make(map[string]u64)
	_ = os.make_directory_all(mem.root)
	cfg := orc.recommended_recall_memory_config(mem.root)
	cfg.pack_target_bytes = MEMORY_PACK_BYTES // a notes workspace, not a library
	st, err := om.memory_open(cfg)
	if err != .None {
		mem.stats.error = "The memory store did not open."
		return false
	}
	mem.store = st
	cid := "c-dom-" + MEMORY_DOMAIN
	if _, derr := om.create_domain(st, om.Domain_Definition{
		domain_id = MEMORY_DOMAIN, kind = .Generic, display_name = "SeekerType notes",
		isolation = .Shared_Database, policy_version = 1, owner_principal_id = MEMORY_OWNER,
		owner_kind = .Human, idempotency_key = cid, commit_id = cid,
	}); derr != .None {
		mem.stats.error = "The memory domain could not be created."
		return false
	}
	mem.actor = om.Request_Actor{principal_id = MEMORY_OWNER, domain_id = MEMORY_DOMAIN}
	mem.eng = orc.recall_engine_init(st)
	if m != nil && m.state == .Ready {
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
	// what was published in earlier sessions
	if data, rerr := os.read_entire_file(mem.index, context.temp_allocator); rerr == nil {
		rest := string(data)
		for line in strings.split_lines_iterator(&rest) {
			tab := strings.last_index_byte(line, '\t')
			if tab <= 0 do continue
			v: u64 = 0
			for c in transmute([]u8)line[tab + 1:] do if c >= '0' && c <= '9' do v = v * 10 + u64(c - '0')
			mem.hashes[strings.clone(line[:tab])] = v
		}
	}
	mem.stats.ready = true
	return true
}

memory_close :: proc(mem: ^Memory) {
	if mem.eng != nil do orc.recall_engine_destroy(mem.eng) // also frees the plug's BPE scratch
	if mem.store != nil do om.memory_close(mem.store)
	for k in mem.hashes do delete(k)
	delete(mem.hashes)
	delete(mem.root)
	delete(mem.index)
	mem^ = {}
}

@(private = "file")
publish_one :: proc(mem: ^Memory, rel, title, text: string, withdraw: bool) -> bool {
	rk := om.Record_Key{domain_id = MEMORY_DOMAIN, local_id = strings.concatenate({MEMORY_PREFIX, rel}, context.temp_allocator)}
	hrev, has_h := om.resource_head_rev(mem.store, rk, context.temp_allocator)
	if withdraw && !has_h do return true
	stamp := time.to_unix_nanoseconds(time.now())
	rev := fmt.tprintf("%s-%s-%d", rk.local_id, withdraw ? "withdrawn" : "r", stamp)
	muts := [1]om.Record_Mutation{{
		key = rk, revision_id = rev,
		expected_current_revision_id = hrev, has_expected_current = has_h,
		format_id = "text/utf-8", schema_id = "seekertype/note/v1",
		payload = withdraw ? nil : transmute([]u8)text,
		envelope = om.Record_Envelope{
			schema_version = 1, lifecycle = withdraw ? .Withdrawn : .Proposed, access_tier = .Domain_Shared,
			owner_principal_id = MEMORY_OWNER, title = title,
			family_data = om.Family_Data{family = .Narrative, kind_label = "note"},
			authority_rationale = withdraw ? "note removed from the workspace" : "", has_authority_rationale = withdraw,
		},
	}}
	cid := fmt.tprintf("c-%s-%d", rk.local_id, stamp)
	rc, err := om.publish(mem.store, mem.actor, om.Typed_Change_Set{commit_id = cid, idempotency_key = cid, records = muts[:]})
	if err != .None do return false
	om.commit_receipt_destroy(&rc)
	return true
}

@(private = "file")
save_index :: proc(mem: ^Memory) {
	sb := strings.builder_make(context.temp_allocator)
	for k, v in mem.hashes do fmt.sbprintf(&sb, "%s\t%d\n", k, v)
	tmp := strings.concatenate({mem.index, ".tmp"}, context.temp_allocator)
	if os.write_entire_file(tmp, sb.buf[:]) == nil do _ = os.rename(tmp, mem.index)
}

// Publishes every note whose bytes changed since its last revision. With all = true the
// list is the whole workspace: notes no longer present are withdrawn, and the first call
// of a session builds the representations; later calls sync deltas only.
memory_sync :: proc(mem: ^Memory, notes: []Memory_Note, all: bool) -> bool {
	if !mem.stats.ready do return false
	t0 := time.tick_now()
	published, withdrawn := 0, 0
	for n in notes {
		h := hash.fnv64a(transmute([]u8)n.text)
		if old, ok := mem.hashes[n.rel]; ok && old == h {
			if mem.built do continue
			// unchanged since an earlier session: skip it if the store still holds it
			rk := om.Record_Key{domain_id = MEMORY_DOMAIN, local_id = strings.concatenate({MEMORY_PREFIX, n.rel}, context.temp_allocator)}
			if _, has := om.resource_head_rev(mem.store, rk, context.temp_allocator); has do continue
		}
		if !publish_one(mem, n.rel, n.title, n.text, false) {
			mem.stats.error = "Publishing a note revision failed."
			return false
		}
		published += 1
		if _, ok := mem.hashes[n.rel]; ok do mem.hashes[n.rel] = h
		else do mem.hashes[strings.clone(n.rel)] = h
	}
	if all {
		keep := make(map[string]bool, len(notes), context.temp_allocator)
		for n in notes do keep[n.rel] = true
		gone := make([dynamic]string, 0, 4, context.temp_allocator)
		for k in mem.hashes do if !keep[k] do append(&gone, k)
		for k in gone {
			if publish_one(mem, k, k, "", true) do withdrawn += 1
			delete_key(&mem.hashes, k)
			delete(k)
		}
	}
	if published > 0 || withdrawn > 0 do save_index(mem)
	err: orc.Recall_Error
	synced := 0
	if !mem.built {
		err = orc.build_domain_representations(mem.eng, mem.actor, MEMORY_DOMAIN, "seekertype")
		mem.built = err == .None
	} else if published > 0 || withdrawn > 0 {
		synced, err = orc.sync_domain_deltas(mem.eng, mem.actor, MEMORY_DOMAIN)
	}
	if err != .None {
		mem.stats.error = "Building the recall indexes failed."
		return false
	}
	mem.stats.error = ""
	mem.stats.records = len(mem.hashes)
	mem.stats.published = published
	mem.stats.withdrawn = withdrawn
	mem.stats.synced = synced
	mem.stats.last_sync_ms = time.duration_milliseconds(time.tick_since(t0))
	return true
}

// R08 RecallMemory: scope_rel empty = Workspace, else Document (that note only).
memory_recall :: proc(mem: ^Memory, query, scope_rel: string, out: ^[dynamic]Memory_Item) -> bool {
	if !mem.stats.ready || !mem.built do return false
	q := strings.trim_space(query)
	if len(q) == 0 do return true
	t0 := time.tick_now()
	req := orc.simple_recall_request(MEMORY_DOMAIN, q)
	req.budgets.enable_numerical = mem.stats.numerical
	if scope_rel != "" {
		req.output_budget.per_source_limit = req.output_budget.max_items
		req.budgets.max_total_candidates = 512
	}
	pkt, err := orc.execute_recall(mem.eng, mem.actor, req)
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
