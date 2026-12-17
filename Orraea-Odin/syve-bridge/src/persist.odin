package syve_bridge

// SYVF01: checked binary persistence for a compiled bridge index (v0.3).
//
// Layout mirrors pharos-graph PHGX01: a 64-byte-aligned header, a 64-byte section descriptor table, then
// 64-byte-aligned sections. Every section carries its own BLAKE3 digest, and generation_hash covers the header
// (with generation_hash zeroed) plus the descriptor table.
//
// Warm open is zero-copy for every array: the file is read once into a 64-byte-aligned buffer, verified, and the
// Syve_Index / bridge arrays are slices of that buffer. The only structure rebuilt is ns_term_map (the one map on the
// Ring 2 query path), from a sorted pair section. ext_to_int and term_hash_map are build-time maps in syve and
// syve-weave; they are left empty on an opened index (the query path never reads them).
//
// Admission (bridge_open_or_rebuild) is fail-closed. A file is served only when all of these hold:
//   1. structure and every BLAKE3 digest verify;
//   2. its stamp (bc1_commit_id, vault_epoch, generation_id) equals the current cohort's;
//   3. its input_digest equals the digest of the current inputs (current revisions and caller ACLs);
//   4. it was built with the same ACL verify mode and ungraphed policy, and the graph-node ACL cross-check passes
//      again against the current cohort graph.
// Otherwise the index is rebuilt with bridge_build_checked and the file is replaced atomically.

import "core:mem"
import "core:os"
import "core:slice"
import sy "../../syve/src"
import sw "../../syve-weave/src"
import sub "../../pharos-substrate/src"
import ing "../../pharos-ingest/src"

SYVF_MAGIC        :: [8]u8{'S', 'Y', 'V', 'F', '0', '1', 0, 0}
SYVF_VERSION      :: u32(1)
SYVF_SECTIONS     :: 8
SYVF_MAX_BYTES    :: u64(16) << 30
SYVF_FLAG_ACL_CHECKED :: u32(1)

SYVF_Section_Kind :: enum u16 {
	Scalars     = 1,
	Docs_Hot    = 2,
	Docs_Cold   = 3,
	Terms       = 4,
	Blocks      = 5,
	Arena       = 6,
	NS_Pairs    = 7,
	Bridge_Docs = 8,
}

// Durable identity of the inputs an index was built from.
SYVF_Stamp :: struct {
	bc1_commit_id: [32]u8,
	vault_epoch:   u64,
	generation_id: u64,    // cohort graph generation
	input_digest:  [32]u8, // BLAKE3 over admitted (source_id, acl_mask, revision digest, byte_len)
}

SYVF_Header :: struct #align(64) {
	magic:           [8]u8,
	version:         u32,
	header_size:     u32,
	section_count:   u32,
	flags:           u32,
	total_len:       u64,
	stamp:           SYVF_Stamp,
	generation_hash: [32]u8,
}
#assert(size_of(SYVF_Header) % 64 == 0)

SYVF_Section_Desc :: struct {
	kind:        u16,
	flags:       u16,
	record_size: u32,
	offset:      u64,
	length:      u64,
	count:       u64,
	hash:        [32]u8,
}
#assert(size_of(SYVF_Section_Desc) == 64)

SYVF_NS_Pair :: struct {
	key:   u64,
	value: u32,
	_pad:  u32,
}

SYVF_Scalars :: struct {
	num_docs:           u32,
	active_scorer:      sy.Scorer_Kind,
	verify_mode:        Acl_Verify_Mode,
	ungraphed_policy:   Ungraphed_Policy,
	acl_checked:        bool,
	total_tokens:       u64,
	weights:            [sy.MAX_FIELDS]f32,
	avg_dl:             [sy.MAX_FIELDS]f64,
	alpha_dir:          [sy.MAX_FIELDS]f64,
	mu_dir:             [sy.MAX_FIELDS]f64,
	kappa_lxq:          f32,
	kappa_bxq:          f32,
	kappa_oz:           f32,
	kappa_olxq:         f32,
	kappa_zfbxq:        f32,
	universal_acl_mask: u64,
	mlm_ref:            [sy.MAX_FIELDS]f32,
	mlm_inv_ref:        [sy.MAX_FIELDS]f32,
	cfg:                sy.Index_Config,
	zfspl_k0:           f32,
	wtaat_window:       i64,
	weave_opts:         sw.Weave_Build_Options,
	literal_terms:      u32,
	stem_merged_terms:  u32,
	stem_alias_count:   u32,
	compound_merged:    u32,
	compound_aliases:   u32,
	build_stats:        Bridge_Build_Stats,
}

SYVF_Error :: enum u8 {
	None,
	Io_Error,
	Truncated,
	Too_Large,
	Misaligned_Buffer,
	Bad_Magic,
	Bad_Version,
	Bad_Header_Size,
	Bad_Section_Count,
	Bad_Total_Length,
	Bad_Generation_Hash,
	Bad_Section_Alignment,
	Bad_Section_Bounds,
	Bad_Section_Record_Size,
	Bad_Section_Hash,
	Duplicate_Section,
	Missing_Section,
	Bad_Scalars,
	Bad_Doc_Count,
	Bad_Term_Range,
	Bad_Block,
	Bad_NS_Pair,
	Bad_Bridge_Doc,
	Bad_Padding, // non-zero byte outside header, descriptor table and sections
}

@(private = "file")
syvf_align64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	return (v + 63) & ~u64(63)
}

@(private = "file")
as_bytes :: proc "contextless" (s: []$T) -> []u8 {
	if len(s) == 0 do return nil
	return ([^]u8)(raw_data(s))[:len(s) * size_of(T)]
}

@(private = "file")
view_as :: proc "contextless" (buf: []u8, d: SYVF_Section_Desc, $T: typeid) -> []T {
	if d.count == 0 do return nil
	return ([^]T)(&buf[d.offset])[:int(d.count)]
}

@(private = "file")
section_record_size :: proc "contextless" (kind: SYVF_Section_Kind) -> u32 {
	switch kind {
	case .Scalars:     return u32(size_of(SYVF_Scalars))
	case .Docs_Hot:    return u32(size_of(sy.Doc_Hot))
	case .Docs_Cold:   return u32(size_of(sy.Doc_Cold))
	case .Terms:       return u32(size_of(sy.Term_Meta))
	case .Blocks:      return u32(size_of(sy.Posting_Block_Header))
	case .Arena:       return 1
	case .NS_Pairs:    return u32(size_of(SYVF_NS_Pair))
	case .Bridge_Docs: return u32(size_of(Bridge_Doc))
	}
	return 0
}

// BLAKE3 over the documents the caller admits now: current, non-withdrawn revisions with an ACL entry, in caller order.
bridge_input_digest :: proc(st: ^sub.Source_Table, acls: []Bridge_Source) -> [32]u8 {
	buf := make([dynamic]u8, 0, 48 * max(1, len(acls)))
	defer delete(buf)
	for entry in acls {
		if entry.source_id == 0 || int(entry.source_id) >= len(st.current_by_src) do continue
		rev_id := st.current_by_src[entry.source_id]
		if rev_id == 0 || int(rev_id) >= len(st.revisions) do continue
		rev := st.revisions[rev_id]
		if !rev.is_current || rev.is_withdrawn do continue
		sid := u32(entry.source_id)
		acl := entry.acl_mask
		bl := rev.byte_len
		append(&buf, ..mem.ptr_to_bytes(&sid))
		append(&buf, ..mem.ptr_to_bytes(&acl))
		append(&buf, ..rev.blake3_digest[:])
		append(&buf, ..mem.ptr_to_bytes(&bl))
	}
	return sub.blake3_hash(buf[:])
}

bridge_stamp_for :: proc(st: ^sub.Source_Table, acls: []Bridge_Source, view: ^ing.Reader_Cohort_View) -> SYVF_Stamp {
	s := SYVF_Stamp{input_digest = bridge_input_digest(st, acls)}
	if view != nil {
		s.bc1_commit_id = view.meta.bc1_commit_id
		s.vault_epoch = view.meta.vault_epoch
		s.generation_id = view.meta.graph_gen
	}
	return s
}

// Serialize a built index. Output is deterministic: identical indexes produce identical bytes.
bridge_to_syvf_bytes :: proc(b: ^Bridge_Index, stamp: SYVF_Stamp, opts: Bridge_Build_Options, stats: Bridge_Build_Stats) -> []u8 {
	core := &b.weave.core
	sc := SYVF_Scalars{
		num_docs           = core.num_docs,
		active_scorer      = core.active_scorer,
		verify_mode        = opts.verify,
		ungraphed_policy   = opts.ungraphed,
		acl_checked        = opts.graph != nil,
		total_tokens       = core.total_tokens,
		weights            = core.weights,
		avg_dl             = core.avg_dl,
		alpha_dir          = core.alpha_dir,
		mu_dir             = core.mu_dir,
		kappa_lxq          = core.kappa_lxq,
		kappa_bxq          = core.kappa_bxq,
		kappa_oz           = core.kappa_oz,
		kappa_olxq         = core.kappa_olxq,
		kappa_zfbxq        = core.kappa_zfbxq,
		universal_acl_mask = core.universal_acl_mask,
		mlm_ref            = core.mlm_ref,
		mlm_inv_ref        = core.mlm_inv_ref,
		cfg                = core.cfg,
		zfspl_k0           = core.zfspl_k0,
		wtaat_window       = i64(core.adaptive_cfg.wtaat_window),
		weave_opts         = b.weave.opts,
		literal_terms      = b.weave.literal_terms,
		stem_merged_terms  = b.weave.stem_merged_terms,
		stem_alias_count   = b.weave.stem_alias_count,
		compound_merged    = b.weave.compound_merged,
		compound_aliases   = b.weave.compound_aliases,
		build_stats        = stats,
	}

	pairs := make([]SYVF_NS_Pair, len(b.weave.ns_term_map))
	defer delete(pairs)
	pi := 0
	for k, v in b.weave.ns_term_map {
		pairs[pi] = SYVF_NS_Pair{key = k, value = v}
		pi += 1
	}
	slice.sort_by(pairs, proc(a, b: SYVF_NS_Pair) -> bool { return a.key < b.key })

	Entry :: struct {
		kind:  SYVF_Section_Kind,
		count: u64,
		raw:   []u8,
	}
	entries := [SYVF_SECTIONS]Entry{
		{.Scalars, 1, mem.ptr_to_bytes(&sc)},
		{.Docs_Hot, u64(len(core.docs_hot)), as_bytes(core.docs_hot)},
		{.Docs_Cold, u64(len(core.docs_cold)), as_bytes(core.docs_cold)},
		{.Terms, u64(len(core.terms)), as_bytes(core.terms)},
		{.Blocks, u64(len(core.blocks)), as_bytes(core.blocks)},
		{.Arena, u64(len(core.arena)), core.arena},
		{.NS_Pairs, u64(len(pairs)), as_bytes(pairs)},
		{.Bridge_Docs, u64(len(b.docs)), as_bytes(b.docs)},
	}

	hdr_size := u64(size_of(SYVF_Header))
	tbl_size := u64(SYVF_SECTIONS) * u64(size_of(SYVF_Section_Desc))
	cursor := syvf_align64(hdr_size + tbl_size)
	descs: [SYVF_SECTIONS]SYVF_Section_Desc
	for e, i in entries {
		plen := u64(len(e.raw))
		descs[i] = SYVF_Section_Desc{
			kind        = u16(e.kind),
			record_size = section_record_size(e.kind),
			offset      = cursor,
			length      = plen,
			count       = e.count,
			hash        = sub.blake3_hash(e.raw),
		}
		cursor = syvf_align64(cursor + plen)
	}

	out := make([]u8, int(cursor)) // zeroed: padding bytes are deterministic
	for e, i in entries {
		if len(e.raw) > 0 do copy(out[descs[i].offset:], e.raw)
	}
	hdr := SYVF_Header{
		magic         = SYVF_MAGIC,
		version       = SYVF_VERSION,
		header_size   = u32(hdr_size),
		section_count = SYVF_SECTIONS,
		flags         = SYVF_FLAG_ACL_CHECKED if opts.graph != nil else 0,
		total_len     = cursor,
		stamp         = stamp,
	}
	mem.copy(raw_data(out), &hdr, int(hdr_size))
	mem.copy(&out[hdr_size], &descs[0], int(tbl_size))
	hdr.generation_hash = sub.blake3_hash(out[:hdr_size + tbl_size])
	mem.copy(raw_data(out), &hdr, int(hdr_size))
	return out
}

// Zero-trust checked open. `buf` must be 64-byte aligned and is owned by the returned index on success
// (bridge_index_destroy frees it). On failure the caller still owns `buf`.
bridge_from_syvf_checked :: proc(buf: []u8) -> (b: Bridge_Index, stamp: SYVF_Stamp, sc: SYVF_Scalars, err: SYVF_Error) {
	if len(buf) < size_of(SYVF_Header) do return {}, {}, {}, .Truncated
	if u64(len(buf)) > SYVF_MAX_BYTES do return {}, {}, {}, .Too_Large
	if uintptr(raw_data(buf)) & 63 != 0 do return {}, {}, {}, .Misaligned_Buffer

	hdr: SYVF_Header
	mem.copy(&hdr, raw_data(buf), size_of(SYVF_Header))
	if hdr.magic != SYVF_MAGIC do return {}, {}, {}, .Bad_Magic
	if hdr.version != SYVF_VERSION do return {}, {}, {}, .Bad_Version
	if hdr.header_size != u32(size_of(SYVF_Header)) do return {}, {}, {}, .Bad_Header_Size
	if hdr.section_count != SYVF_SECTIONS do return {}, {}, {}, .Bad_Section_Count
	if hdr.total_len != u64(len(buf)) do return {}, {}, {}, .Bad_Total_Length

	tbl_size := u64(SYVF_SECTIONS) * u64(size_of(SYVF_Section_Desc))
	meta_end := u64(hdr.header_size) + tbl_size
	if meta_end > hdr.total_len do return {}, {}, {}, .Truncated

	// generation_hash over header (generation_hash zeroed) + descriptor table, hashed in place then restored.
	saved := hdr.generation_hash
	zero: [32]u8
	gh_off := offset_of(SYVF_Header, generation_hash)
	mem.copy(&buf[gh_off], &zero, 32)
	computed := sub.blake3_hash(buf[:meta_end])
	mem.copy(&buf[gh_off], &saved, 32)
	if computed != saved do return {}, {}, {}, .Bad_Generation_Hash

	descs: [SYVF_SECTIONS]SYVF_Section_Desc
	mem.copy(&descs[0], &buf[hdr.header_size], int(tbl_size))

	by_kind: [SYVF_SECTIONS + 1]SYVF_Section_Desc
	seen: [SYVF_SECTIONS + 1]bool
	// Every byte not covered by the header, descriptor table or a section must be zero, so no byte of the file is unverified.
	all_zero :: proc "contextless" (b: []u8) -> bool {
		for x in b do if x != 0 do return false
		return true
	}
	prev_end := meta_end
	for d in descs {
		if d.offset & 63 != 0 do return {}, {}, {}, .Bad_Section_Alignment
		if d.offset < prev_end || d.offset > hdr.total_len || d.length > hdr.total_len - d.offset {
			return {}, {}, {}, .Bad_Section_Bounds
		}
		if !all_zero(buf[prev_end:d.offset]) do return {}, {}, {}, .Bad_Padding
		prev_end = d.offset + d.length
		if d.kind < 1 || d.kind > SYVF_SECTIONS do return {}, {}, {}, .Bad_Section_Record_Size
		if seen[d.kind] do return {}, {}, {}, .Duplicate_Section
		seen[d.kind] = true
		exp := section_record_size(SYVF_Section_Kind(d.kind))
		if d.record_size != exp || d.count * u64(exp) != d.length do return {}, {}, {}, .Bad_Section_Record_Size
		if sub.blake3_hash(buf[d.offset:d.offset + d.length]) != d.hash do return {}, {}, {}, .Bad_Section_Hash
		by_kind[d.kind] = d
	}
	for k in 1 ..= SYVF_SECTIONS do if !seen[k] do return {}, {}, {}, .Missing_Section
	if !all_zero(buf[prev_end:]) do return {}, {}, {}, .Bad_Padding

	d_sc := by_kind[SYVF_Section_Kind.Scalars]
	if d_sc.count != 1 do return {}, {}, {}, .Bad_Scalars
	mem.copy(&sc, &buf[d_sc.offset], size_of(SYVF_Scalars))
	if u8(sc.active_scorer) > u8(max(sy.Scorer_Kind)) || u8(sc.verify_mode) > u8(max(Acl_Verify_Mode)) ||
	   u8(sc.ungraphed_policy) > u8(max(Ungraphed_Policy)) || sc.wtaat_window <= 0 ||
	   sc.wtaat_window > i64(sy.WTAAT_MAX_WINDOW) || sc.wtaat_window % 64 != 0 {
		return {}, {}, {}, .Bad_Scalars
	}

	hot := view_as(buf, by_kind[SYVF_Section_Kind.Docs_Hot], sy.Doc_Hot)
	cold := view_as(buf, by_kind[SYVF_Section_Kind.Docs_Cold], sy.Doc_Cold)
	terms := view_as(buf, by_kind[SYVF_Section_Kind.Terms], sy.Term_Meta)
	blocks := view_as(buf, by_kind[SYVF_Section_Kind.Blocks], sy.Posting_Block_Header)
	arena := view_as(buf, by_kind[SYVF_Section_Kind.Arena], u8)
	pairs := view_as(buf, by_kind[SYVF_Section_Kind.NS_Pairs], SYVF_NS_Pair)
	bdocs := view_as(buf, by_kind[SYVF_Section_Kind.Bridge_Docs], Bridge_Doc)

	n := int(sc.num_docs)
	if len(hot) != n || len(cold) != n || len(bdocs) != n do return {}, {}, {}, .Bad_Doc_Count
	for h in hot do if int(h.ext_doc_id) >= n do return {}, {}, {}, .Bad_Doc_Count
	for t in terms {
		if u64(t.first_block) + u64(t.block_count) > u64(len(blocks)) do return {}, {}, {}, .Bad_Term_Range
	}
	for blk in blocks {
		if blk.doc_count == 0 || blk.doc_count > sy.BLOCK_SIZE || blk.min_doc_id > blk.max_doc_id ||
		   int(blk.max_doc_id) >= n || blk.delta_width_bits > 32 || int(blk.payload_offset) >= len(arena) {
			return {}, {}, {}, .Bad_Block
		}
	}
	for p, i in pairs {
		if int(p.value) >= len(terms) do return {}, {}, {}, .Bad_NS_Pair
		if i > 0 && pairs[i - 1].key >= p.key do return {}, {}, {}, .Bad_NS_Pair
	}
	for d in bdocs do if d.source_id == 0 do return {}, {}, {}, .Bad_Bridge_Doc

	ns := make(map[u64]u32, max(64, len(pairs)))
	for p in pairs do ns[p.key] = p.value

	core := sy.Syve_Index{
		num_docs           = sc.num_docs,
		total_tokens       = sc.total_tokens,
		weights            = sc.weights,
		avg_dl             = sc.avg_dl,
		alpha_dir          = sc.alpha_dir,
		mu_dir             = sc.mu_dir,
		kappa_lxq          = sc.kappa_lxq,
		kappa_bxq          = sc.kappa_bxq,
		kappa_oz           = sc.kappa_oz,
		kappa_olxq         = sc.kappa_olxq,
		kappa_zfbxq        = sc.kappa_zfbxq,
		universal_acl_mask = sc.universal_acl_mask,
		mlm_ref            = sc.mlm_ref,
		mlm_inv_ref        = sc.mlm_inv_ref,
		active_scorer      = sc.active_scorer,
		cfg                = sc.cfg,
		zfspl_k0           = sc.zfspl_k0,
		adaptive_cfg       = sy.Adaptive_Config{wtaat_window = int(sc.wtaat_window)},
		docs_hot           = hot,
		docs_cold          = cold,
		terms              = terms,
		blocks             = blocks,
		arena              = arena,
	}
	b = Bridge_Index{
		weave = sw.Weave_Index{
			core              = core,
			opts              = sc.weave_opts,
			ns_term_map       = ns,
			literal_terms     = sc.literal_terms,
			stem_merged_terms = sc.stem_merged_terms,
			stem_alias_count  = sc.stem_alias_count,
			compound_merged   = sc.compound_merged,
			compound_aliases  = sc.compound_aliases,
		},
		docs     = bdocs,
		built    = true,
		file_buf = buf,
	}
	return b, hdr.stamp, sc, .None
}

// Read a whole file into a 64-byte-aligned buffer (caller frees with mem.free_bytes).
syvf_read_aligned :: proc(path: string) -> (buf: []u8, err: SYVF_Error) {
	f, oerr := os.open(path)
	if oerr != nil do return nil, .Io_Error
	defer os.close(f)
	size, serr := os.file_size(f)
	if serr != nil || size < 0 do return nil, .Io_Error
	if u64(size) > SYVF_MAX_BYTES do return nil, .Too_Large
	if size < i64(size_of(SYVF_Header)) do return nil, .Truncated
	data, aerr := mem.alloc_bytes_non_zeroed(int(size), 64)
	if aerr != nil do return nil, .Io_Error
	n, rerr := os.read_full(f, data)
	if rerr != nil || n != int(size) {
		mem.free_bytes(data)
		return nil, .Io_Error
	}
	return data, .None
}

// Write to <path>.tmp, flush it to disk, then atomically replace <path> (MoveFileExW REPLACE_EXISTING on Windows).
syvf_write_atomic :: proc(path: string, data: []u8) -> bool {
	tmp_buf: [1024]u8
	if len(path) + 4 > len(tmp_buf) do return false
	copy(tmp_buf[:], path)
	copy(tmp_buf[len(path):], ".tmp")
	tmp := string(tmp_buf[:len(path) + 4])

	f, oerr := os.open(tmp, {.Write, .Create, .Trunc})
	if oerr != nil do return false
	written := 0
	for written < len(data) {
		n, werr := os.write(f, data[written:])
		if werr != nil || n <= 0 {
			os.close(f)
			_ = os.remove(tmp)
			return false
		}
		written += n
	}
	if os.sync(f) != nil {
		os.close(f)
		_ = os.remove(tmp)
		return false
	}
	os.close(f)
	if os.rename(tmp, path) != nil {
		_ = os.remove(tmp)
		return false
	}
	return true
}

Bridge_Admission :: enum u8 {
	Warm_Open,
	Rebuilt_Missing,     // no file
	Rebuilt_Corrupt,     // file failed structural or BLAKE3 verification
	Rebuilt_Stale,       // stamp, input digest or build options differ
	Rebuilt_Acl_Recheck, // file verified but the persisted ACLs no longer pass the graph cross-check
	Build_Failed,        // rebuild refused (Acl_Graph_Mismatch); no index served, file left untouched
}

Bridge_Lifecycle_Report :: struct {
	admission:   Bridge_Admission,
	load_error:  SYVF_Error,
	build_stats: Bridge_Build_Stats,
	build_error: Bridge_Build_Error,
	saved:       bool,
	file_bytes:  u64,
}

// Re-run the graph-node ACL cross-check over the documents of an opened index.
@(private = "file")
recheck_persisted_acls :: proc(docs: []Bridge_Doc, opts: Bridge_Build_Options) -> bool {
	if opts.graph == nil do return true
	part_of := make(map[sub.Source_Id]u32, len(opts.partitions))
	defer delete(part_of)
	for sp in opts.partitions do part_of[sp.source_id] = sp.part_id
	part_masks: map[u32]Graph_Part_Mask
	defer delete(part_masks)
	graph_part_masks(opts.graph, &part_masks)
	for d in docs {
		gm, has := graph_mask_for_source(d.source_id, part_of, part_masks)
		if !has {
			if opts.ungraphed == .Deny_Fail_Closed do return false
			continue
		}
		mismatch := d.acl_mask & ~gm != 0 if opts.verify == .Subset else d.acl_mask != gm
		if mismatch do return false
	}
	return true
}

// Point each persisted document at the current revision of its source (revision ids are table-local).
// Fails if a source has no current revision or its length changed (the input digest already pins content).
@(private = "file")
rebind_revisions :: proc(docs: []Bridge_Doc, st: ^sub.Source_Table) -> bool {
	for &d in docs {
		if int(d.source_id) >= len(st.current_by_src) do return false
		rid := st.current_by_src[d.source_id]
		if rid == 0 || int(rid) >= len(st.revisions) do return false
		rev := st.revisions[rid]
		if !rev.is_current || rev.is_withdrawn || rev.byte_len != d.byte_len do return false
		d.rev_id = rid
	}
	return true
}

// Lifecycle entry point: serve the persisted index when admission passes, otherwise rebuild and persist.
bridge_open_or_rebuild :: proc(
	path: string,
	st:   ^sub.Source_Table,
	acls: []Bridge_Source,
	view: ^ing.Reader_Cohort_View,
	opts: Bridge_Build_Options,
) -> (b: Bridge_Index, rep: Bridge_Lifecycle_Report) {
	want := bridge_stamp_for(st, acls, view)
	cohort_id := view.meta.cohort_id if view != nil else 0

	rep.admission = .Rebuilt_Missing
	if os.exists(path) {
		buf, lerr := syvf_read_aligned(path)
		rep.load_error = lerr
		if lerr != .None {
			rep.admission = .Rebuilt_Corrupt
		} else {
			opened, got, sc, oerr := bridge_from_syvf_checked(buf)
			rep.load_error = oerr
			switch {
			case oerr != .None:
				rep.admission = .Rebuilt_Corrupt
				mem.free_bytes(buf)
			case got != want || sc.acl_checked != (opts.graph != nil) || sc.verify_mode != opts.verify || sc.ungraphed_policy != opts.ungraphed:
				rep.admission = .Rebuilt_Stale
				bridge_index_destroy(&opened)
			case !recheck_persisted_acls(opened.docs, opts):
				rep.admission = .Rebuilt_Acl_Recheck
				bridge_index_destroy(&opened)
			case !rebind_revisions(opened.docs, st):
				rep.admission = .Rebuilt_Stale
				bridge_index_destroy(&opened)
			case:
				opened.cohort_id = cohort_id
				rep.admission = .Warm_Open
				rep.build_stats = sc.build_stats
				rep.file_bytes = u64(len(buf))
				return opened, rep
			}
		}
	}

	built, stats, berr := bridge_build_checked(st, acls, cohort_id, opts)
	rep.build_stats = stats
	rep.build_error = berr
	if berr != .None {
		rep.admission = .Build_Failed
		return {}, rep
	}
	bytes := bridge_to_syvf_bytes(&built, want, opts, stats)
	defer delete(bytes)
	rep.saved = syvf_write_atomic(path, bytes)
	rep.file_bytes = u64(len(bytes))
	return built, rep
}
