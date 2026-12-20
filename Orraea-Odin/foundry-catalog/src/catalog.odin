package foundry_catalog

import "core:encoding/hex"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:sys/windows"
import kv "../../kitsune-vault/src"
import ps "../../pharos-substrate/src"
import ing "../../pharos-ingest/src"
import pg "../../pharos-graph/src"
import om "../../orraea-memory/src"

catalog_init :: proc(vault_root: string, allocator := context.allocator) -> (^Catalog_Store, bool) {
	cfg := kv.DEFAULT_VAULT_CONFIG(vault_root)
	v, verr := kv.vault_open(cfg)
	if verr != .None || v == nil do return nil, false
	return catalog_init_with_vault(v, true, allocator), true
}

catalog_init_with_vault :: proc(v: ^kv.Vault, take_ownership: bool = false, allocator := context.allocator) -> ^Catalog_Store {
	cs := new(Catalog_Store, allocator)
	cs^ = Catalog_Store{
		allocator       = allocator,
		vault           = v,
		vault_owned     = take_ownership,
		next_repo_id    = 1,
		next_wt_id      = 1,
		next_file_id    = 1,
		active_gen      = 0,
		repo_ids        = make(map[string]Repository_Id, 16, allocator),
		worktrees       = make([dynamic]Worktree_Info, 0, 8, allocator),
		files           = make([dynamic]Catalog_File_Record, 0, 256, allocator),
		path_to_file_id = make(map[string]File_Id, 256, allocator),
		content_to_rev  = make(map[Content_Id]i64, 256, allocator),
	}
	return cs
}

catalog_destroy :: proc(cs: ^Catalog_Store) {
	if cs == nil do return
	alloc := cs.allocator
	for &wt in cs.worktrees {
		if wt.has_watch && wt.watch_handle != windows.INVALID_HANDLE_VALUE && wt.watch_handle != nil {
			windows.FindCloseChangeNotification(wt.watch_handle)
		}
		delete(wt.repo_name, alloc)
		delete(wt.root_path, alloc)
		delete(wt.git_branch, alloc)
		delete(wt.git_head_sha, alloc)
	}
	delete(cs.worktrees)
	for &f in cs.files {
		delete(f.rel_path, alloc)
		delete(f.full_path, alloc)
	}
	delete(cs.files)
	for k in cs.repo_ids do delete(k, alloc)
	delete(cs.repo_ids)
	for k in cs.path_to_file_id do delete(k, alloc)
	delete(cs.path_to_file_id)
	delete(cs.content_to_rev)
	if cs.vault_owned && cs.vault != nil {
		kv.vault_close(cs.vault)
	}
	free(cs, alloc)
}

change_journal_destroy :: proc(cj: ^Change_Journal, allocator := context.allocator) {
	if cj == nil do return
	for &e in cj.entries {
		delete(e.rel_path, allocator)
		delete(e.full_path, allocator)
	}
	delete(cj.entries)
	cj^ = {}
}

// Fast zero-subprocess .git/HEAD inspection
@(private)
read_git_head :: proc(root_path: string, alloc: mem.Allocator) -> (branch: string, sha: string) {
	head_path := fmt.tprintf("%s\\.git\\HEAD", root_path)
	data, err := os.read_entire_file(head_path, context.temp_allocator)
	if err != nil {
		return strings.clone("detached", alloc), strings.clone("", alloc)
	}
	txt := strings.trim_space(string(data))
	if strings.has_prefix(txt, "ref: ") {
		ref_rel := strings.trim_space(txt[5:])
		branch = strings.clone(strings.trim_prefix(ref_rel, "refs/heads/"), alloc)
		ref_path := fmt.tprintf("%s\\.git\\%s", root_path, ref_rel)
		rdata, rerr := os.read_entire_file(ref_path, context.temp_allocator)
		if rerr == nil {
			sha = strings.clone(strings.trim_space(string(rdata)), alloc)
		} else {
			sha = strings.clone("", alloc)
		}
		return
	}
	return strings.clone("detached", alloc), strings.clone(txt, alloc)
}

@(private)
classify_lang :: proc(name: string) -> (Lang_Tag, bool) {
	if strings.has_suffix(name, ".odin") do return .Odin, true
	if strings.has_suffix(name, ".rs")   do return .Rust, true
	if strings.has_suffix(name, ".py")   do return .Python, true
	if strings.has_suffix(name, ".md")   do return .Markdown, true
	if strings.has_suffix(name, ".toml") || strings.has_suffix(name, ".json") do return .Config, true
	return .Unknown, false
}

@(private)
should_skip_dir :: proc(name: string) -> bool {
	return name == ".git" || name == "target" || name == "node_modules" || name == "__pycache__" || name == ".venv"
}

catalog_register_worktree :: proc(
	cs:        ^Catalog_Store,
	repo_name: string,
	root_path: string,
	acl_mask:  u64 = 0x01,
	enable_watch: bool = true,
) -> (Worktree_Id, bool) {
	if cs == nil do return 0, false
	alloc := cs.allocator
	rid, ok_r := cs.repo_ids[repo_name]
	if !ok_r {
		rid = cs.next_repo_id
		cs.next_repo_id += 1
		cs.repo_ids[strings.clone(repo_name, alloc)] = rid
	}
	wt_id := cs.next_wt_id
	cs.next_wt_id += 1
	clean_root := strings.trim_right(root_path, "/\\")
	br, sha := read_git_head(clean_root, alloc)

	wt := Worktree_Info{
		id           = wt_id,
		repo_id      = rid,
		repo_name    = strings.clone(repo_name, alloc),
		root_path    = strings.clone(clean_root, alloc),
		acl_mask     = acl_mask,
		git_branch   = br,
		git_head_sha = sha,
	}
	if enable_watch {
		wbuf: [1024]u16
		n := windows.MultiByteToWideChar(windows.CP_UTF8, 0, raw_data(clean_root), i32(len(clean_root)), raw_data(wbuf[:]), i32(len(wbuf) - 1))
		if n > 0 {
			wbuf[n] = 0
			h := windows.FindFirstChangeNotificationW(
				raw_data(wbuf[:]),
				true,
				windows.FILE_NOTIFY_CHANGE_FILE_NAME | windows.FILE_NOTIFY_CHANGE_LAST_WRITE | windows.FILE_NOTIFY_CHANGE_SIZE,
			)
			if h != windows.INVALID_HANDLE_VALUE && h != nil {
				wt.watch_handle = h
				wt.has_watch = true
			}
		}
	}
	append(&cs.worktrees, wt)
	return wt_id, true
}

@(private)
collect_admitted_files :: proc(root_dir, cur_dir: string, out_rels: ^[dynamic]string) {
	entries, err := os.read_all_directory_by_path(cur_dir, context.temp_allocator)
	if err != nil do return
	for e in entries {
		if e.type == .Directory {
			if should_skip_dir(e.name) do continue
			collect_admitted_files(root_dir, e.fullpath, out_rels)
		} else if e.type == .Regular {
			if _, ok := classify_lang(e.name); ok {
				rel := strings.trim_left(e.fullpath[len(root_dir):], "/\\")
				rel_norm, _ := strings.replace_all(rel, "\\", "/", context.temp_allocator)
				append(out_rels, strings.clone(rel_norm, context.temp_allocator))
			}
		}
	}
}

@(private)
commit_content_dedup :: proc(cs: ^Catalog_Store, cid: Content_Id, payload: []u8, rel_path: string, acl_mask: u64) -> (rev_id: i64, ok: bool) {
	if existing_rev, found := cs.content_to_rev[cid]; found {
		cs.dedup_hits += 1
		return existing_rev, true
	}
	cid_arr := ([32]u8)(cid)
	dig_hex := string(hex.encode(cid_arr[:], context.temp_allocator))
	rkey := fmt.tprintf("foundry:blob:%s", dig_hex)
	ci := [1]kv.Commit_Input{{
		resource_key = rkey,
		vault_id     = "foundry",
		kind         = "source_blob",
		title        = rel_path,
		bytes        = payload,
		digest_alg   = .Blake3,
		acl_mask     = acl_mask,
	}}
	rcpt, cerr := kv.vault_commit(cs.vault, ci[:])
	defer kv.commit_receipt_destroy(&rcpt)
	if cerr != .None || len(rcpt.revision_ids) == 0 do return 0, false
	rev_id = rcpt.revision_ids[0]
	cs.content_to_rev[cid] = rev_id
	cs.unique_blobs += 1
	return rev_id, true
}

catalog_scan_worktree :: proc(cs: ^Catalog_Store, wt_id: Worktree_Id) -> (gen: Generation_Id, cj: Change_Journal, ok: bool) {
	if cs == nil do return 0, {}, false
	wt_idx := -1
	for &w, i in cs.worktrees {
		if w.id == wt_id { wt_idx = i; break }
	}
	if wt_idx < 0 do return 0, {}, false
	wt := &cs.worktrees[wt_idx]

	// Refresh git branch/head
	delete(wt.git_branch, cs.allocator)
	delete(wt.git_head_sha, cs.allocator)
	wt.git_branch, wt.git_head_sha = read_git_head(wt.root_path, cs.allocator)

	rels := make([dynamic]string, 0, 128, context.temp_allocator)
	collect_admitted_files(wt.root_path, wt.root_path, &rels)
	slice.sort(rels[:])

	cs.active_gen += 1
	gen = cs.active_gen
	cj.generation = gen
	cj.entries = make([dynamic]Change_Journal_Entry, 0, 32, cs.allocator)

	seen_fids := make(map[File_Id]struct{}, len(rels) * 2, context.temp_allocator)
	for rel in rels {
		full := fmt.tprintf("%s\\%s", wt.root_path, rel)
		raw, rerr := os.read_entire_file(full, context.temp_allocator)
		if rerr != nil do continue
		cid := Content_Id(ps.blake3_hash(raw))
		lang, _ := classify_lang(rel)
		map_key := fmt.tprintf("%d:%s", u32(wt_id), rel)

		if fid, exists := cs.path_to_file_id[map_key]; exists {
			seen_fids[fid] = {}
			rec := &cs.files[int(fid) - 1]
			if !rec.deleted && rec.content_id == cid {
				rec.generation = gen
				continue
			}
			vrev, cok := commit_content_dedup(cs, cid, raw, rel, wt.acl_mask)
			if !cok do continue
			rec.content_id = cid
			rec.vault_rev_id = vrev
			rec.byte_len = u64(len(raw))
			rec.generation = gen
			rec.deleted = false
			append(&cj.entries, Change_Journal_Entry{
				kind         = .Modified,
				file_id      = fid,
				worktree_id  = wt_id,
				rel_path     = strings.clone(rel, cs.allocator),
				full_path    = strings.clone(full, cs.allocator),
				lang         = lang,
				acl_mask     = wt.acl_mask,
				content_id   = cid,
				vault_rev_id = vrev,
				byte_len     = u64(len(raw)),
			})
		} else {
			vrev, cok := commit_content_dedup(cs, cid, raw, rel, wt.acl_mask)
			if !cok do continue
			new_fid := cs.next_file_id
			cs.next_file_id += 1
			seen_fids[new_fid] = {}
			rec := Catalog_File_Record{
				file_id      = new_fid,
				worktree_id  = wt_id,
				rel_path     = strings.clone(rel, cs.allocator),
				full_path    = strings.clone(full, cs.allocator),
				lang         = lang,
				acl_mask     = wt.acl_mask,
				content_id   = cid,
				vault_rev_id = vrev,
				byte_len     = u64(len(raw)),
				generation   = gen,
			}
			append(&cs.files, rec)
			cs.path_to_file_id[strings.clone(map_key, cs.allocator)] = new_fid
			append(&cj.entries, Change_Journal_Entry{
				kind         = .Added,
				file_id      = new_fid,
				worktree_id  = wt_id,
				rel_path     = strings.clone(rel, cs.allocator),
				full_path    = strings.clone(full, cs.allocator),
				lang         = lang,
				acl_mask     = wt.acl_mask,
				content_id   = cid,
				vault_rev_id = vrev,
				byte_len     = u64(len(raw)),
			})
		}
	}

	// Detect deleted files inside this worktree
	for &rec in cs.files {
		if rec.worktree_id == wt_id && !rec.deleted {
			if _, ok_s := seen_fids[rec.file_id]; !ok_s {
				rec.deleted = true
				rec.generation = gen
				append(&cj.entries, Change_Journal_Entry{
					kind        = .Deleted,
					file_id     = rec.file_id,
					worktree_id = wt_id,
					rel_path    = strings.clone(rec.rel_path, cs.allocator),
					full_path   = strings.clone(rec.full_path, cs.allocator),
					lang        = rec.lang,
					acl_mask    = rec.acl_mask,
				})
			}
		}
	}
	return gen, cj, true
}

// Non-blocking / bounded Windows directory watcher check + incremental scan on notification.
catalog_watch_poll :: proc(cs: ^Catalog_Store, wt_id: Worktree_Id, timeout_ms: u32 = 0) -> (changed: bool, gen: Generation_Id, cj: Change_Journal) {
	if cs == nil do return false, 0, {}
	for &w in cs.worktrees {
		if w.id != wt_id do continue
		if !w.has_watch do break
		res := windows.WaitForSingleObject(w.watch_handle, timeout_ms)
		if res == windows.WAIT_OBJECT_0 {
			_ = windows.FindNextChangeNotification(w.watch_handle)
			g, j, ok := catalog_scan_worktree(cs, wt_id)
			return ok && len(j.entries) > 0, g, j
		}
		return false, cs.active_gen, {}
	}
	return false, cs.active_gen, {}
}

// Read verified source bytes from kitsune-vault BC0 (with optional slice span).
catalog_read_verified :: proc(cs: ^Catalog_Store, vault_rev_id: i64, allocator := context.allocator) -> ([]u8, bool) {
	if cs == nil || cs.vault == nil || vault_rev_id <= 0 do return nil, false
	data, st := kv.vault_read_full(cs.vault, vault_rev_id, .Require_Current, true, nil, allocator)
	if st != .Ok do return nil, false
	return data, true
}

// Emit Change_Journal into pharos-ingest Source_Mutation slice.
catalog_emit_to_ingest :: proc(
	cs:      ^Catalog_Store,
	cj:      ^Change_Journal,
	out:     ^[dynamic]ing.Source_Mutation,
	buf_out: ^[dynamic][]u8,
	alloc    := context.allocator,
) {
	if cs == nil || cj == nil do return
	for e in cj.entries {
		if e.kind == .Deleted do continue
		bytes, ok := catalog_read_verified(cs, e.vault_rev_id, alloc)
		if !ok do continue
		append(buf_out, bytes)
		append(out, ing.Source_Mutation{
			part_id   = u32(e.file_id),
			source_id = ps.Source_Id(e.file_id),
			raw_bytes = bytes,
			domain    = pg.Node_Domain.Code_Symbol,
			acl_mask  = e.acl_mask,
		})
	}
}

// Emit Change_Journal records into orraea-memory store so orraea-recall sync_domain_deltas advances cleanly.
catalog_emit_to_recall_store :: proc(
	cs:        ^Catalog_Store,
	store:     ^om.Memory_Store,
	actor:     om.Request_Actor,
	domain_id: string,
	cj:        ^Change_Journal,
) -> (written: int) {
	if cs == nil || store == nil || cj == nil || len(cj.entries) == 0 do return 0
	muts := make([dynamic]om.Record_Mutation, 0, len(cj.entries), context.temp_allocator)
	for e in cj.entries {
		lid := fmt.tprintf("fdr:%d:%s", u32(e.worktree_id), e.rel_path)
		rk := om.Record_Key{domain_id = domain_id, local_id = lid}
		hrev, has_h := om.resource_head_rev(store, rk, context.temp_allocator)
		rev_id := fmt.tprintf("r-fdr-%d-%d", u64(cj.generation), u32(e.file_id))
		lc := om.Lifecycle.Withdrawn if e.kind == .Deleted else om.Lifecycle.Working
		raw: []u8 = nil
		if e.kind != .Deleted {
			r, ok := catalog_read_verified(cs, e.vault_rev_id, context.temp_allocator)
			if !ok do continue
			raw = r
		}
		append(&muts, om.Record_Mutation{
			key                          = rk,
			revision_id                  = rev_id,
			expected_current_revision_id = hrev,
			has_expected_current         = has_h,
			format_id                    = "text/utf-8",
			schema_id                    = "orraea/foundry/v1",
			payload                      = raw,
			envelope                     = om.Record_Envelope{
				schema_version          = 1,
				lifecycle               = lc,
				access_tier             = .Domain_Shared,
				owner_principal_id      = actor.principal_id,
				title                   = e.rel_path,
				family_data             = om.Family_Data{family = .Source, kind_label = "source_file"},
				authority_rationale     = "deleted in worktree" if e.kind == .Deleted else "",
				has_authority_rationale = e.kind == .Deleted,
			},
		})
	}
	if len(muts) == 0 do return 0
	cid := fmt.tprintf("c-fdr-%d", u64(cj.generation))
	_, err := om.publish(store, actor, om.Typed_Change_Set{
		commit_id       = cid,
		idempotency_key = cid,
		records         = muts[:],
	})
	if err == .None do written = len(muts)
	_ = filepath.base
	return written
}
