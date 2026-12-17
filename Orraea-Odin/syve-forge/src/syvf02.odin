package syve_forge

import "core:mem"
import "core:os"
import "core:sys/windows"
import "core:thread"
import sy "../../syve/src"
import sw "../../syve-weave/src"
import sub "../../pharos-substrate/src"

// ── SYVF02: Zero-Parse Binary Wire Format with Parallel BLAKE3 Verification ──
//
// 64-byte aligned header + 8 x 64-byte Section Descriptors + 64-byte aligned sections:
//   1. Scalars          (1 record)
//   2. Docs_Hot         ([]sy.Doc_Hot)
//   3. Docs_Cold        ([]sy.Doc_Cold)
//   4. Terms            ([]sy.Term_Meta)
//   5. Blocks           ([]sy.Posting_Block_Header)
//   6. Arena            ([]u8; verified via deterministic 8-chunk parallel BLAKE3 when >= 64 KiB)
//   7. Flat_Vocab_Slots ([]Flat_Term_Entry; power-of-2 open-addressed at <= 0.65 load -> 0 map rebuild on open)
//   8. Flat_Vocab_Keys  ([]u8)

SYVF02_SECTIONS       :: 8
SYVF02_ARENA_CHUNKS   :: 8
SYVF02_ARENA_PAR_MIN  :: 65536

SYVF02_Section_Kind :: enum u16 {
	Scalars          = 1,
	Docs_Hot         = 2,
	Docs_Cold        = 3,
	Terms            = 4,
	Blocks           = 5,
	Arena            = 6,
	Flat_Vocab_Slots = 7,
	Flat_Vocab_Keys  = 8,
}

SYVF02_Header :: struct #align(64) {
	magic:           [8]u8,
	version:         u32,
	header_size:     u32,
	section_count:   u32,
	flags:           u32,
	total_len:       u64,
	generation_hash: [32]u8,
}
#assert(size_of(SYVF02_Header) == 64)

SYVF02_Section_Desc :: struct {
	kind:        u16,
	flags:       u16, // Bit 0 set on Arena when verified via 8-chunk parallel BLAKE3 tree digest
	record_size: u32,
	offset:      u64,
	length:      u64,
	count:       u64,
	hash:        [32]u8,
}
#assert(size_of(SYVF02_Section_Desc) == 64)

SYVF02_Scalars :: struct {
	num_docs:           u32,
	active_scorer:      sy.Scorer_Kind,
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
	adaptive_cfg:       sy.Adaptive_Config,
	weave_opts:         sw.Weave_Build_Options,
	literal_terms:      u32,
	stem_merged_terms:  u32,
	stem_alias_count:   u32,
	compound_merged:    u32,
	compound_aliases:   u32,
	flat_vocab_mask:    u64,
	flat_vocab_count:   u32,
}

SYVF02_Error :: enum u8 {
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
	Bad_Vocab,
	Bad_Padding,
}

@(private = "file")
syvf02_align64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	return (v + 63) & ~u64(63)
}

@(private = "file")
as_bytes02 :: proc "contextless" (s: []$T) -> []u8 {
	if len(s) == 0 do return nil
	return ([^]u8)(raw_data(s))[:len(s) * size_of(T)]
}

@(private = "file")
view_as02 :: proc "contextless" (buf: []u8, d: SYVF02_Section_Desc, $T: typeid) -> []T {
	if d.count == 0 do return nil
	return ([^]T)(&buf[d.offset])[:int(d.count)]
}

@(private = "file")
section_record_size02 :: proc "contextless" (kind: SYVF02_Section_Kind) -> u32 {
	switch kind {
	case .Scalars:          return u32(size_of(SYVF02_Scalars))
	case .Docs_Hot:         return u32(size_of(sy.Doc_Hot))
	case .Docs_Cold:        return u32(size_of(sy.Doc_Cold))
	case .Terms:            return u32(size_of(sy.Term_Meta))
	case .Blocks:           return u32(size_of(sy.Posting_Block_Header))
	case .Arena:            return 1
	case .Flat_Vocab_Slots: return u32(size_of(Flat_Term_Entry))
	case .Flat_Vocab_Keys:  return 1
	}
	return 0
}

// Deterministic parallel BLAKE3 hashing over `data` in SYVF02_ARENA_CHUNKS slices when len >= 64 KiB.
Blake3_Chunk_Task :: struct {
	slice:  []u8,
	digest: [32]u8,
}

blake3_chunk_worker :: proc(t: ^Blake3_Chunk_Task) {
	t.digest = sub.blake3_hash(t.slice)
}

parallel_arena_blake3 :: proc(data: []u8, workers_in: int = 0) -> (digest: [32]u8, chunked: bool) {
	if len(data) < SYVF02_ARENA_PAR_MIN {
		return sub.blake3_hash(data), false
	}
	tasks: [SYVF02_ARENA_CHUNKS]Blake3_Chunk_Task
	n := len(data)
	for ci in 0 ..< SYVF02_ARENA_CHUNKS {
		s := (ci * n) / SYVF02_ARENA_CHUNKS
		e := ((ci + 1) * n) / SYVF02_ARENA_CHUNKS
		tasks[ci].slice = data[s:e]
	}

	p_cnt := workers_in
	if p_cnt <= 0 do p_cnt = MAX_FORGE_WORKERS
	p_cnt = max(1, min(p_cnt, SYVF02_ARENA_CHUNKS))

	if p_cnt == 1 {
		for ci in 0 ..< SYVF02_ARENA_CHUNKS do blake3_chunk_worker(&tasks[ci])
	} else {
		wctx := make_worker_ctx()
		threads: [SYVF02_ARENA_CHUNKS]^thread.Thread
		spawned := 0
		for ci in 0 ..< SYVF02_ARENA_CHUNKS {
			threads[spawned] = thread.create_and_start_with_poly_data(&tasks[ci], blake3_chunk_worker, wctx)
			spawned += 1
		}
		thread.join_multiple(..threads[:spawned])
		for ti in 0 ..< spawned do thread.destroy(threads[ti])
	}

	digs: [SYVF02_ARENA_CHUNKS][32]u8
	for ci in 0 ..< SYVF02_ARENA_CHUNKS do digs[ci] = tasks[ci].digest
	return sub.blake3_hash(([^]u8)(&digs[0])[:SYVF02_ARENA_CHUNKS * 32]), true
}

// Encode Forge_Index into a deterministic 64-byte-aligned SYVF02 byte buffer (zeroed padding).
syvf02_encode :: proc(fi: ^Forge_Index, workers_in: int = 0) -> []u8 {
	core := &fi.wi.core
	sc := SYVF02_Scalars{
		num_docs           = core.num_docs,
		active_scorer      = core.active_scorer,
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
		adaptive_cfg       = core.adaptive_cfg,
		weave_opts         = fi.wi.opts,
		literal_terms      = fi.wi.literal_terms,
		stem_merged_terms  = fi.wi.stem_merged_terms,
		stem_alias_count   = fi.wi.stem_alias_count,
		compound_merged    = fi.wi.compound_merged,
		compound_aliases   = fi.wi.compound_aliases,
		flat_vocab_mask    = fi.flat_vocab.mask,
		flat_vocab_count   = fi.flat_vocab.count,
	}

	Entry :: struct {
		kind:  SYVF02_Section_Kind,
		count: u64,
		raw:   []u8,
	}
	entries := [SYVF02_SECTIONS]Entry{
		{.Scalars, 1, mem.ptr_to_bytes(&sc)},
		{.Docs_Hot, u64(len(core.docs_hot)), as_bytes02(core.docs_hot)},
		{.Docs_Cold, u64(len(core.docs_cold)), as_bytes02(core.docs_cold)},
		{.Terms, u64(len(core.terms)), as_bytes02(core.terms)},
		{.Blocks, u64(len(core.blocks)), as_bytes02(core.blocks)},
		{.Arena, u64(len(core.arena)), core.arena},
		{.Flat_Vocab_Slots, u64(len(fi.flat_vocab.slots)), as_bytes02(fi.flat_vocab.slots)},
		{.Flat_Vocab_Keys, u64(len(fi.flat_vocab.key_bytes)), fi.flat_vocab.key_bytes},
	}

	hdr_size := u64(size_of(SYVF02_Header))
	tbl_size := u64(SYVF02_SECTIONS) * u64(size_of(SYVF02_Section_Desc))
	cursor := syvf02_align64(hdr_size + tbl_size)

	// Hash sections cleanly (Arena via parallel 8-chunk BLAKE3 when >= 64 KiB)
	descs: [SYVF02_SECTIONS]SYVF02_Section_Desc
	for e, i in entries {
		plen := u64(len(e.raw))
		flags: u16 = 0
		h: [32]u8
		if e.kind == .Arena {
			chunked: bool
			h, chunked = parallel_arena_blake3(e.raw, workers_in)
			if chunked do flags = 1
		} else {
			h = sub.blake3_hash(e.raw)
		}
		descs[i] = SYVF02_Section_Desc{
			kind        = u16(e.kind),
			flags       = flags,
			record_size = section_record_size02(e.kind),
			offset      = cursor,
			length      = plen,
			count       = e.count,
			hash        = h,
		}
		cursor = syvf02_align64(cursor + plen)
	}

	out := make([]u8, int(cursor)) // zeroed: deterministic zero-padding
	for e, i in entries {
		if len(e.raw) > 0 do copy(out[descs[i].offset:], e.raw)
	}
	hdr := SYVF02_Header{
		magic         = FORGE_MAGIC,
		version       = FORGE_VERSION,
		header_size   = u32(hdr_size),
		section_count = SYVF02_SECTIONS,
		flags         = 0,
		total_len     = cursor,
	}
	mem.copy(raw_data(out), &hdr, int(hdr_size))
	mem.copy(&out[hdr_size], &descs[0], int(tbl_size))
	hdr.generation_hash = sub.blake3_hash(out[:hdr_size + tbl_size])
	mem.copy(raw_data(out), &hdr, int(hdr_size))
	return out
}

// Compute BLAKE3 over verified SYVF02 payload buffer.
syvf02_file_hash :: proc(fi: ^Forge_Index, workers_in: int = 0) -> [32]u8 {
	buf := syvf02_encode(fi, workers_in)
	defer delete(buf)
	return sub.blake3_hash(buf)
}

syvf02_write_atomic :: proc(path: string, data: []u8) -> bool {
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
		if werr != nil || n == 0 {
			os.close(f)
			os.remove(tmp)
			return false
		}
		written += n
	}
	_ = os.flush(f)
	os.close(f)

	w_tmp: [1024]u16
	w_dst: [1024]u16
	n1 := windows.MultiByteToWideChar(windows.CP_UTF8, 0, raw_data(tmp), i32(len(tmp)), raw_data(w_tmp[:]), i32(len(w_tmp) - 1))
	n2 := windows.MultiByteToWideChar(windows.CP_UTF8, 0, raw_data(path), i32(len(path)), raw_data(w_dst[:]), i32(len(w_dst) - 1))
	if n1 <= 0 || n2 <= 0 {
		os.remove(tmp)
		return false
	}
	w_tmp[n1] = 0
	w_dst[n2] = 0
	ok := windows.MoveFileExW(cstring16(raw_data(w_tmp[:])), cstring16(raw_data(w_dst[:])), windows.MOVEFILE_REPLACE_EXISTING)
	if !ok {
		os.remove(tmp)
		return false
	}
	return true
}

syvf02_save :: proc(fi: ^Forge_Index, path: string, workers_in: int = 0) -> bool {
	buf := syvf02_encode(fi, workers_in)
	defer delete(buf)
	return syvf02_write_atomic(path, buf)
}

syvf02_read_aligned :: proc(path: string) -> (buf: []u8, err: SYVF02_Error) {
	f, oerr := os.open(path)
	if oerr != nil do return nil, .Io_Error
	defer os.close(f)
	size, serr := os.file_size(f)
	if serr != nil || size < 0 do return nil, .Io_Error
	if u64(size) > FORGE_MAX_BYTES do return nil, .Too_Large
	if size < i64(size_of(SYVF02_Header)) do return nil, .Truncated
	data, aerr := mem.alloc_bytes_non_zeroed(int(size), 64)
	if aerr != nil do return nil, .Io_Error
	n, rerr := os.read_full(f, data)
	if rerr != nil || n != int(size) {
		mem.free_bytes(data)
		return nil, .Io_Error
	}
	return data, .None
}

// Open and verify a SYVF02 file with ZERO hash-map rebuilds and ZERO data copies.
// Backing 64-byte-aligned buffer is owned by returned Forge_Index (freed by forge_index_destroy).
syvf02_from_checked_buffer :: proc(buf: []u8, workers_in: int = 0) -> (fi: Forge_Index, err: SYVF02_Error) {
	if len(buf) < size_of(SYVF02_Header) do return {}, .Truncated
	if u64(len(buf)) > FORGE_MAX_BYTES do return {}, .Too_Large
	if uintptr(raw_data(buf)) & 63 != 0 do return {}, .Misaligned_Buffer

	hdr: SYVF02_Header
	mem.copy(&hdr, raw_data(buf), size_of(SYVF02_Header))
	if hdr.magic != FORGE_MAGIC do return {}, .Bad_Magic
	if hdr.version != FORGE_VERSION do return {}, .Bad_Version
	if hdr.header_size != u32(size_of(SYVF02_Header)) do return {}, .Bad_Header_Size
	if hdr.section_count != SYVF02_SECTIONS do return {}, .Bad_Section_Count
	if hdr.total_len != u64(len(buf)) do return {}, .Bad_Total_Length

	tbl_size := u64(SYVF02_SECTIONS) * u64(size_of(SYVF02_Section_Desc))
	meta_end := u64(hdr.header_size) + tbl_size
	if meta_end > hdr.total_len do return {}, .Truncated

	saved := hdr.generation_hash
	zero: [32]u8
	gh_off := offset_of(SYVF02_Header, generation_hash)
	mem.copy(&buf[gh_off], &zero, 32)
	computed := sub.blake3_hash(buf[:meta_end])
	mem.copy(&buf[gh_off], &saved, 32)
	if computed != saved do return {}, .Bad_Generation_Hash

	descs: [SYVF02_SECTIONS]SYVF02_Section_Desc
	mem.copy(&descs[0], &buf[hdr.header_size], int(tbl_size))

	by_kind: [SYVF02_SECTIONS + 1]SYVF02_Section_Desc
	seen: [SYVF02_SECTIONS + 1]bool
	all_zero :: proc "contextless" (b: []u8) -> bool {
		for x in b do if x != 0 do return false
		return true
	}

	prev_end := meta_end
	for d in descs {
		if d.offset & 63 != 0 do return {}, .Bad_Section_Alignment
		if d.offset < prev_end || d.offset > hdr.total_len || d.length > hdr.total_len - d.offset {
			return {}, .Bad_Section_Bounds
		}
		if !all_zero(buf[prev_end:d.offset]) do return {}, .Bad_Padding
		prev_end = d.offset + d.length
		if d.kind < 1 || d.kind > SYVF02_SECTIONS do return {}, .Bad_Section_Record_Size
		if seen[d.kind] do return {}, .Duplicate_Section
		seen[d.kind] = true
		exp := section_record_size02(SYVF02_Section_Kind(d.kind))
		if d.record_size != exp || d.count * u64(exp) != d.length do return {}, .Bad_Section_Record_Size
		by_kind[d.kind] = d
	}
	for k in 1 ..= SYVF02_SECTIONS do if !seen[k] do return {}, .Missing_Section
	if !all_zero(buf[prev_end:]) do return {}, .Bad_Padding

	// Verify all section BLAKE3 hashes (Arena via parallel 8-chunk BLAKE3 when flag bit 0 set!)
	for d in descs {
		sec := buf[d.offset:d.offset + d.length]
		if SYVF02_Section_Kind(d.kind) == .Arena && (d.flags & 1) != 0 {
			h, chunked := parallel_arena_blake3(sec, workers_in)
			if !chunked || h != d.hash do return {}, .Bad_Section_Hash
		} else {
			if sub.blake3_hash(sec) != d.hash do return {}, .Bad_Section_Hash
		}
	}

	d_sc := by_kind[SYVF02_Section_Kind.Scalars]
	if d_sc.count != 1 do return {}, .Bad_Scalars
	sc: SYVF02_Scalars
	mem.copy(&sc, &buf[d_sc.offset], size_of(SYVF02_Scalars))

	hot := view_as02(buf, by_kind[SYVF02_Section_Kind.Docs_Hot], sy.Doc_Hot)
	cold := view_as02(buf, by_kind[SYVF02_Section_Kind.Docs_Cold], sy.Doc_Cold)
	terms := view_as02(buf, by_kind[SYVF02_Section_Kind.Terms], sy.Term_Meta)
	blocks := view_as02(buf, by_kind[SYVF02_Section_Kind.Blocks], sy.Posting_Block_Header)
	arena := buf[by_kind[SYVF02_Section_Kind.Arena].offset : by_kind[SYVF02_Section_Kind.Arena].offset + by_kind[SYVF02_Section_Kind.Arena].length]
	slots := view_as02(buf, by_kind[SYVF02_Section_Kind.Flat_Vocab_Slots], Flat_Term_Entry)
	keys := buf[by_kind[SYVF02_Section_Kind.Flat_Vocab_Keys].offset : by_kind[SYVF02_Section_Kind.Flat_Vocab_Keys].offset + by_kind[SYVF02_Section_Kind.Flat_Vocab_Keys].length]

	if u64(len(hot)) != u64(sc.num_docs) || u64(len(cold)) != u64(sc.num_docs) do return {}, .Bad_Doc_Count
	n_blocks := u64(len(blocks))
	for t in terms {
		if u64(t.first_block) + u64(t.block_count) > n_blocks do return {}, .Bad_Term_Range
	}
	for b in blocks {
		if b.doc_count == 0 || b.doc_count > sy.BLOCK_SIZE do return {}, .Bad_Block
		if u64(b.payload_offset) > u64(len(arena)) do return {}, .Bad_Block
		if sc.num_docs > 0 && (b.min_doc_id >= sc.num_docs || b.max_doc_id >= sc.num_docs || b.min_doc_id > b.max_doc_id) {
			return {}, .Bad_Block
		}
	}
	if len(slots) == 0 || u64(len(slots) - 1) != sc.flat_vocab_mask do return {}, .Bad_Vocab
	n_terms := u32(len(terms))
	n_keys := u64(len(keys))
	for s in slots {
		if s.key_len == 0 do continue
		if s.term_id >= n_terms do return {}, .Bad_Vocab
		if u64(s.key_off) + u64(s.key_len) > n_keys do return {}, .Bad_Vocab
	}

	fi.wi = sw.Weave_Index{
		core = sy.Syve_Index{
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
			adaptive_cfg       = sc.adaptive_cfg,
			docs_hot           = hot,
			docs_cold          = cold,
			terms              = terms,
			blocks             = blocks,
			arena              = arena,
		},
		opts              = sc.weave_opts,
		literal_terms     = sc.literal_terms,
		stem_merged_terms = sc.stem_merged_terms,
		stem_alias_count  = sc.stem_alias_count,
		compound_merged   = sc.compound_merged,
		compound_aliases  = sc.compound_aliases,
	}
	fi.flat_vocab = Flat_Term_Table{
		slots     = slots,
		key_bytes = keys,
		mask      = sc.flat_vocab_mask,
		count     = sc.flat_vocab_count,
		owns_mem  = false,
	}
	fi.backing_buf = buf
	fi.is_compat = false
	return fi, .None
}

syvf02_open :: proc(path: string, workers_in: int = 0) -> (fi: Forge_Index, err: SYVF02_Error) {
	buf, rerr := syvf02_read_aligned(path)
	if rerr != .None do return {}, rerr
	fi, err = syvf02_from_checked_buffer(buf, workers_in)
	if err != .None {
		mem.free_bytes(buf)
		return {}, err
	}
	return fi, .None
}
