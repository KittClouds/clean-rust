package mnemosyne_bc01

import "core:crypto/sha2"
import "core:math"
import "core:mem"
import "core:sys/windows"

MAX_FIBER_CLUSTERS :: 64
FIBER_FRAME_HEADER :: 64
FIBER_MAX_PAYLOAD :: 520
FIBER_MAGIC :: [4]u8{'M','F','B','2'}
FIBER_KIND_HMM :: u8(11)
FIBER_KIND_CURVATURE :: u8(12)
FIBER_KIND_RETRACTION :: u8(13)

Fiber_Error :: enum u8 {
	None,
	Invalid_Input,
	Io,
	Wire,
	Sequence_Mismatch,
	Stratum_Mismatch,
	Cluster_Not_Found,
	Cluster_Capacity,
	Event_Capacity,
	Base_Store,
	HMM,
	Curvature,
	Poisoned,
}

Fiber_Cluster_Kind :: enum u8 { Empty, HMM, Curvature }

Curvature_Boundary :: struct {
	valid:   bool,
	seq:     u64,
	gen_id:  u64,
}

Curvature_Boundary_Store :: struct {
	dim:        u32,
	checkpoints:[A004_MAX_GENERATIONS+1]Curvature_Boundary,
	matrix_data:[]f64,
	linear_data:[]f64,
	allocator:  mem.Allocator,
}

Fiber_Cluster :: struct {
	used:       bool,
	stratum_id: u16,
	cluster_id: u16,
	kind:       Fiber_Cluster_Kind,
	hmm:        HMM_Interval_State,
	transition: [MAX_HMM_STATES][MAX_HMM_STATES]u64,
	curvature:  ^Curvature_Fiber,
	curv_boundaries: Curvature_Boundary_Store,
}

Fiber_Event_Index :: struct {
	seq:          u64,
	gen_id:       u64,
	offset:       u64,
	payload_len:  u32,
	target_seq:   u64,
	stratum_id:   u16,
	cluster_id:   u16,
	kind:         u8,
}

Fiber_Telemetry :: struct {
	query_payload_bytes: u64,
	query_sha_checks:    u64,
	query_events:        u64,
	last_boundary_seq:   u64,
	last_boundary_gen:   u32,
	last_curv_boundary_seq: u64,
	last_curv_boundary_gen: u32,
	last_curv_query_events: u32,
	last_curv_query_bytes: u64,
	cluster_payload_bytes: [MAX_FIBER_CLUSTERS]u64,
	cluster_sha_checks:    [MAX_FIBER_CLUSTERS]u64,
}

Fiber_HMM_Query :: struct {
	state:           HMM_Interval_State,
	decision:        HMM_Readout,
	boundary_seq:    u64,
	boundary_gen:    u32,
	file_bytes_read: u64,
	sha_checks:      u32,
	status:          Fiber_Error,
}

Continuation_Fiber_Space :: struct {
	store:          ^Multi_Gen_Store,
	file:           windows.HANDLE,
	path:           string,
	file_bytes:     u64,
	event_count:    u32,
	poisoned:        bool,
	clusters:       [MAX_FIBER_CLUSTERS]Fiber_Cluster,
	events:         [A004_MAX_TOTAL_RECORDS]Fiber_Event_Index,
	hmm_entries:    [A004_MAX_GENERATIONS+1][MAX_FIBER_CLUSTERS]HMM_Interval_State,
	hmm_entry_live: [A004_MAX_GENERATIONS+1][MAX_FIBER_CLUSTERS]bool,
	telemetry:      Fiber_Telemetry,
}

@(private)
fiber_put_u16 :: #force_inline proc(b: []u8, at: int, v: u16) { for i in 0..<2 do b[at+i]=u8(v>>uint(i*8)) }
@(private)
fiber_put_u32 :: #force_inline proc(b: []u8, at: int, v: u32) { for i in 0..<4 do b[at+i]=u8(v>>uint(i*8)) }
@(private)
fiber_put_u64 :: #force_inline proc(b: []u8, at: int, v: u64) { for i in 0..<8 do b[at+i]=u8(v>>uint(i*8)) }
@(private)
fiber_get_u16 :: #force_inline proc(b: []u8, at: int) -> u16 { return u16(b[at])|u16(b[at+1])<<8 }
@(private)
fiber_get_u32 :: #force_inline proc(b: []u8, at: int) -> u32 { v:u32=0; for i in 0..<4 do v|=u32(b[at+i])<<uint(i*8); return v }
@(private)
fiber_get_u64 :: #force_inline proc(b: []u8, at: int) -> u64 { v:u64=0; for i in 0..<8 do v|=u64(b[at+i])<<uint(i*8); return v }

@(private)
fiber_sha256_pair :: proc(prefix, payload: []u8) -> (d: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, prefix)
	sha2.update(&ctx, payload)
	sha2.final(&ctx, d[:])
	return
}

@(private)
fiber_open_file :: proc(path: string) -> windows.HANDLE {
	wide: [4096]u16
	wpath := windows.utf8_to_wstring_buf(wide[:], path)
	if wpath == nil do return nil
	return windows.CreateFileW(wpath, windows.GENERIC_READ|windows.GENERIC_WRITE, windows.FILE_SHARE_READ, nil, windows.OPEN_ALWAYS, windows.FILE_ATTRIBUTE_NORMAL|windows.FILE_FLAG_WRITE_THROUGH, nil)
}

@(private)
fiber_seek :: proc(handle: windows.HANDLE, offset: u64) -> bool {
	pos: windows.LARGE_INTEGER = windows.LARGE_INTEGER(offset)
	return windows.SetFilePointerEx(handle, pos, nil, windows.FILE_BEGIN) == windows.TRUE
}

@(private)
fiber_read_exact :: proc(handle: windows.HANDLE, dst: []u8) -> bool {
	read_total := 0
	for read_total < len(dst) {
		got: windows.DWORD
		ok := windows.ReadFile(handle, raw_data(dst[read_total:]), windows.DWORD(len(dst)-read_total), &got, nil)
		if ok != windows.TRUE || got == 0 do return false
		read_total += int(got)
	}
	return true
}

@(private)
fiber_truncate_at :: proc(space: ^Continuation_Fiber_Space, offset: u64) -> bool {
	if !fiber_seek(space.file,offset) || windows.SetEndOfFile(space.file)!=windows.TRUE || windows.FlushFileBuffers(space.file)!=windows.TRUE do return false
	space.file_bytes=offset
	return true
}

@(private)
fiber_write_exact :: proc(handle: windows.HANDLE, src: []u8) -> bool {
	written_total := 0
	for written_total < len(src) {
		put: windows.DWORD
		ok := windows.WriteFile(handle, raw_data(src[written_total:]), windows.DWORD(len(src)-written_total), &put, nil)
		if ok != windows.TRUE || put == 0 do return false
		written_total += int(put)
	}
	return true
}

@(private)
fiber_read_indexed_frame :: proc(space: ^Continuation_Fiber_Space, entry: Fiber_Event_Index, payload_out: []u8) -> Fiber_Error {
	if len(payload_out) < int(entry.payload_len) do return .Invalid_Input
	var_hdr: [FIBER_FRAME_HEADER]u8
	if !fiber_seek(space.file, entry.offset) || !fiber_read_exact(space.file, var_hdr[:]) do return .Io
	if var_hdr[0] != FIBER_MAGIC[0] || var_hdr[1] != FIBER_MAGIC[1] || var_hdr[2] != FIBER_MAGIC[2] || var_hdr[3] != FIBER_MAGIC[3] ||
		fiber_get_u64(var_hdr[:],4) != entry.seq || fiber_get_u64(var_hdr[:],12) != entry.gen_id ||
		fiber_get_u16(var_hdr[:],20) != entry.stratum_id || fiber_get_u16(var_hdr[:],22) != entry.cluster_id ||
		var_hdr[24] != entry.kind || fiber_get_u32(var_hdr[:],28) != entry.payload_len {
		return .Wire
	}
	if entry.payload_len > 0 && !fiber_read_exact(space.file, payload_out[:int(entry.payload_len)]) do return .Io
	digest := fiber_sha256_pair(var_hdr[0:32], payload_out[:int(entry.payload_len)])
	stored_digest: [32]u8
	copy(stored_digest[:],var_hdr[32:64])
	if digest != stored_digest do return .Wire
	return .None
}

fiber_space_open :: proc(space: ^Continuation_Fiber_Space, store: ^Multi_Gen_Store, path: string) -> Fiber_Error {
	if space == nil || store == nil || !store.initialized do return .Invalid_Input
	space^ = {}
	space.store, space.path = store, path
	space.file = fiber_open_file(path)
	if space.file == nil || space.file == windows.INVALID_HANDLE_VALUE do return .Io
	size: windows.LARGE_INTEGER
	if windows.GetFileSizeEx(space.file, &size) != windows.TRUE || size < 0 { fiber_space_close(space); return .Io }
	space.file_bytes = u64(size)
	if !fiber_seek(space.file, 0) { fiber_space_close(space); return .Io }
	off: u64 = 0
	for off < space.file_bytes {
		// Sidecar bytes beyond a004's committed next_seq are an uncommitted tail.
		// Drop them only after every committed sequence has already verified.
		if space.event_count >= u32(store.next_seq) {
			if !fiber_truncate_at(space,off) { fiber_space_close(space); return .Io }
			break
		}
		if space.event_count >= A004_MAX_TOTAL_RECORDS || space.file_bytes-off < FIBER_FRAME_HEADER { fiber_space_close(space); return .Wire }
		hdr: [FIBER_FRAME_HEADER]u8
		if !fiber_read_exact(space.file, hdr[:]) { fiber_space_close(space); return .Io }
		plen := fiber_get_u32(hdr[:],28)
		seq := fiber_get_u64(hdr[:],4)
		kind := hdr[24]
		gen_id := fiber_get_u64(hdr[:],12)
		if hdr[0] != FIBER_MAGIC[0] || hdr[1] != FIBER_MAGIC[1] || hdr[2] != FIBER_MAGIC[2] || hdr[3] != FIBER_MAGIC[3] ||
			seq != u64(space.event_count) || plen > FIBER_MAX_PAYLOAD || off+FIBER_FRAME_HEADER+u64(plen)>space.file_bytes ||
			(kind != FIBER_KIND_HMM && kind != FIBER_KIND_CURVATURE && kind != FIBER_KIND_RETRACTION) ||
			gen_id == 0 || gen_id != fiber_expected_gen_id(store,seq) { fiber_space_close(space); return .Wire }
		payload: [FIBER_MAX_PAYLOAD]u8
		if plen > 0 && !fiber_read_exact(space.file, payload[:int(plen)]) { fiber_space_close(space); return .Io }
		digest := fiber_sha256_pair(hdr[0:32], payload[:int(plen)])
		stored_digest: [32]u8
		copy(stored_digest[:],hdr[32:64])
		if digest != stored_digest { fiber_space_close(space); return .Wire }
		entry := &space.events[space.event_count]
		entry.seq, entry.gen_id, entry.offset = seq, gen_id, off
		entry.stratum_id, entry.cluster_id, entry.kind, entry.payload_len = fiber_get_u16(hdr[:],20), fiber_get_u16(hdr[:],22), kind, plen
		if kind == FIBER_KIND_RETRACTION {
			if plen != 8 { fiber_space_close(space); return .Wire }
			entry.target_seq = fiber_get_u64(payload[:],0)
			if entry.target_seq >= seq { fiber_space_close(space); return .Wire }
			prior := &space.events[int(entry.target_seq)]
			if prior.stratum_id != entry.stratum_id || prior.cluster_id != entry.cluster_id ||
				(prior.kind != FIBER_KIND_HMM && prior.kind != FIBER_KIND_CURVATURE) { fiber_space_close(space); return .Wire }
		} else if kind == FIBER_KIND_HMM {
			if plen < 24 { fiber_space_close(space); return .Wire }
			k := int(payload[0])
			if k < 2 || k > MAX_HMM_STATES || plen != u32(8+k*8) { fiber_space_close(space); return .Wire }
		} else {
			if plen < 32 { fiber_space_close(space); return .Wire }
			dim := int(fiber_get_u16(payload[:],0))
			if dim < 2 || dim > MAX_CURV_DIM || plen != u32(16+dim*8) { fiber_space_close(space); return .Wire }
		}
		space.event_count += 1
		off += FIBER_FRAME_HEADER+u64(plen)
	}
	if space.event_count != u32(store.next_seq) { fiber_space_close(space); return .Sequence_Mismatch }
	if !fiber_seek(space.file, space.file_bytes) { fiber_space_close(space); return .Io }
	return .None
}

fiber_space_close :: proc(space: ^Continuation_Fiber_Space) {
	if space == nil do return
	if space.file != nil && space.file != windows.INVALID_HANDLE_VALUE do windows.CloseHandle(space.file)
	space.file = nil
	for i in 0..<MAX_FIBER_CLUSTERS {
		store := &space.clusters[i].curv_boundaries
		if len(store.matrix_data) > 0 do delete(store.matrix_data, store.allocator)
		if len(store.linear_data) > 0 do delete(store.linear_data, store.allocator)
		store^ = {}
	}
}

@(private)
fiber_expected_gen_id :: proc(store: ^Multi_Gen_Store, seq: u64) -> u64 {
	for gi in 0..<int(store.gen_count) {
		g := &store.gens[gi]
		if seq >= g.first_seq && seq < g.first_seq+u64(g.record_count) do return g.gen_id
	}
	if seq >= store.active_first_seq && seq < store.next_seq do return store.active_gen_id
	return 0
}

@(private)
fiber_find_cluster :: proc(space: ^Continuation_Fiber_Space, stratum, cluster: u16) -> int {
	for i in 0..<MAX_FIBER_CLUSTERS {
		if space.clusters[i].used && space.clusters[i].stratum_id == stratum && space.clusters[i].cluster_id == cluster do return i
	}
	return -1
}

fiber_register_hmm :: proc(space: ^Continuation_Fiber_Space, stratum, cluster: u16, prior: []u64, transition: [][MAX_HMM_STATES]u64) -> Fiber_Error {
	if space == nil || len(prior) < 2 || len(prior) > MAX_HMM_STATES || !hmm_transition_valid(len(prior), transition) do return .Invalid_Input
	if fiber_find_cluster(space, stratum, cluster) >= 0 do return .Invalid_Input
	for i in 0..<MAX_FIBER_CLUSTERS {
		c := &space.clusters[i]
		if c.used do continue
		if hmm_init(&c.hmm, prior) != .None do return .HMM
		c.used, c.stratum_id, c.cluster_id, c.kind = true, stratum, cluster, .HMM
		for r in 0..<len(prior) do for col in 0..<len(prior) do c.transition[r][col] = transition[r][col]
		space.hmm_entries[0][i] = c.hmm
		space.hmm_entry_live[0][i] = true
		for gen in 1..=int(space.store.gen_count) {
			if gen >= A004_MAX_GENERATIONS+1 do return .Cluster_Capacity
			boundary := space.store.active_first_seq
			if gen < int(space.store.gen_count) do boundary = space.store.gens[gen].first_seq
			if gen == int(space.store.gen_count) && space.store.active_count == 0 do boundary = space.store.next_seq
			if boundary == 0 || boundary > space.store.next_seq do continue
			query := fiber_hmm_query(space,stratum,cluster,boundary-1,0,0)
			if query.status != .None do return query.status
			space.hmm_entries[gen][i] = query.state
			space.hmm_entry_live[gen][i] = true
		}
		return .None
	}
	return .Cluster_Capacity
}

fiber_register_curvature :: proc(space: ^Continuation_Fiber_Space, stratum, cluster: u16, model: ^Curvature_Fiber) -> Fiber_Error {
	if space == nil || model == nil || model.dim < 2 || model.dim > MAX_CURV_DIM do return .Invalid_Input
	if fiber_find_cluster(space, stratum, cluster) >= 0 do return .Invalid_Input
	for i in 0..<MAX_FIBER_CLUSTERS {
		c := &space.clusters[i]
		if c.used do continue
		d := int(model.dim)
		boundary_count := A004_MAX_GENERATIONS+1
		c.curv_boundaries = Curvature_Boundary_Store{
			dim=u32(d),
			matrix_data=make([]f64,boundary_count*d*d,context.allocator),
			linear_data=make([]f64,boundary_count*d,context.allocator),
			allocator=context.allocator,
		}
		c.used, c.stratum_id, c.cluster_id, c.kind, c.curvature = true, stratum, cluster, .Curvature, model
		fiber_save_curv_boundary(c,0,0,0,model)
		// Rebuild each existing boundary in order from the registered initial state.
		// A later checkpoint is admitted only after the preceding prefix replay succeeds.
		for gen in 1..=int(space.store.gen_count) {
			boundary := space.store.active_first_seq
			if gen < int(space.store.gen_count) do boundary=space.store.gens[gen].first_seq
			if gen == int(space.store.gen_count) && space.store.active_count == 0 do boundary=space.store.next_seq
			if boundary == 0 || boundary > space.store.next_seq do continue
			if fiber_curvature_replay(space,stratum,cluster,boundary-1,model) != .None do return .Curvature
			fiber_save_curv_boundary(c,gen,boundary,fiber_expected_gen_id(space.store,boundary),model)
		}
		if space.store.next_seq > 0 {
			if fiber_curvature_replay(space,stratum,cluster,space.store.next_seq-1,model) != .None do return .Curvature
		}
		return .None
	}
	return .Cluster_Capacity
}

// Call before combining predictions or certificates from separate clusters.
fiber_require_same_stratum :: proc(stratum_a, stratum_b: u16) -> Fiber_Error {
	if stratum_a != stratum_b do return .Stratum_Mismatch
	return .None
}

@(private)
fiber_save_curv_boundary :: proc(cluster: ^Fiber_Cluster, slot: int, seq, gen_id: u64, model: ^Curvature_Fiber) {
	if cluster == nil || model == nil || slot < 0 || slot > A004_MAX_GENERATIONS do return
	store := &cluster.curv_boundaries
	d := int(model.dim)
	if store.dim != u32(d) || len(store.matrix_data) < (slot+1)*d*d || len(store.linear_data) < (slot+1)*d do return
	base := slot*d*d
	for row in 0..<d {
		for col in 0..<d do store.matrix_data[base+row*d+col]=model.a[row][col]
		store.linear_data[slot*d+row]=model.b[row]
	}
	store.checkpoints[slot]=Curvature_Boundary{valid=true,seq=seq,gen_id=gen_id}
}

@(private)
fiber_restore_curv_boundary :: proc(cluster: ^Fiber_Cluster, slot: int, out: ^Curvature_Fiber) -> bool {
	if cluster == nil || out == nil || slot < 0 || slot > A004_MAX_GENERATIONS do return false
	store := &cluster.curv_boundaries
	if !store.checkpoints[slot].valid || store.dim != out.dim || len(out.events) != int(out.item_capacity) do return false
	d := int(out.dim)
	base := slot*d*d
	for row in 0..<d {
		for col in 0..<d do out.a[row][col]=store.matrix_data[base+row*d+col]
		out.b[row]=store.linear_data[slot*d+row]
	}
	for i in 0..<int(out.item_count) do out.events[i]={}
	out.item_count=0
	return curv_refactor(out)==.None
}

@(private)
fiber_append_wire :: proc(space: ^Continuation_Fiber_Space, seq: u64, stratum, cluster: u16, kind: u8, target_seq: u64, payload: []u8) -> Fiber_Error {
	if space.poisoned do return .Poisoned
	if space.event_count >= A004_MAX_TOTAL_RECORDS || seq != space.store.next_seq || seq != u64(space.event_count) || len(payload)>FIBER_MAX_PAYLOAD do return .Event_Capacity
	frame: [FIBER_FRAME_HEADER+FIBER_MAX_PAYLOAD]u8
	for &b in frame do b=0
	magic := FIBER_MAGIC
	copy(frame[0:4], magic[:])
	fiber_put_u64(frame[:],4,seq)
	fiber_put_u64(frame[:],12,space.store.active_gen_id)
	fiber_put_u16(frame[:],20,stratum)
	fiber_put_u16(frame[:],22,cluster)
	frame[24]=kind
	fiber_put_u32(frame[:],28,u32(len(payload)))
	copy(frame[FIBER_FRAME_HEADER:FIBER_FRAME_HEADER+len(payload)],payload)
	digest := fiber_sha256_pair(frame[0:32],payload)
	copy(frame[32:64],digest[:])
	if !fiber_seek(space.file,space.file_bytes) || !fiber_write_exact(space.file,frame[:FIBER_FRAME_HEADER+len(payload)]) || windows.FlushFileBuffers(space.file)!=windows.TRUE { space.poisoned=true; return .Io }
	marker := Cold_H_Record{seq=seq,item_id=u32(seq),kind=OBSERVATION_KIND,root=0,outcome=0,tick=seq}
	if kind == FIBER_KIND_RETRACTION { marker.kind=RETRACTION_KIND; marker.root=255; marker.tick=target_seq }
	base_status := multi_gen_append(space.store,marker,.Flush_Every_Append)
	if base_status != .None { space.poisoned=true; return .Base_Store }
	entry := &space.events[space.event_count]
	entry.seq, entry.gen_id, entry.offset = seq, space.store.active_gen_id, space.file_bytes
	entry.payload_len, entry.stratum_id, entry.cluster_id, entry.kind, entry.target_seq = u32(len(payload)), stratum, cluster, kind, target_seq
	space.file_bytes += FIBER_FRAME_HEADER+u64(len(payload))
	space.event_count += 1
	return .None
}

@(private)
fiber_after_append :: proc(space: ^Continuation_Fiber_Space) -> Fiber_Error {
	if space.store.active_count != A004_MAX_RECORDS_PER_GEN do return .None
	if multi_gen_seal(space.store) != .None { space.poisoned=true; return .Base_Store }
	gen := int(space.store.gen_count)
	if gen <= A004_MAX_GENERATIONS {
		for i in 0..<MAX_FIBER_CLUSTERS {
			if space.clusters[i].used && space.clusters[i].kind == .HMM {
				space.hmm_entries[gen][i] = space.clusters[i].hmm
				space.hmm_entry_live[gen][i] = true
			} else if space.clusters[i].used && space.clusters[i].kind == .Curvature {
				boundary := space.store.active_first_seq
				fiber_save_curv_boundary(&space.clusters[i],gen,boundary,space.store.active_gen_id,space.clusters[i].curvature)
			}
		}
	}
	return .None
}

fiber_append_hmm_observation :: proc(space: ^Continuation_Fiber_Space, stratum, cluster: u16, likelihoods: []u64) -> Fiber_Error {
	ci := fiber_find_cluster(space,stratum,cluster)
	if ci < 0 do return .Cluster_Not_Found
	c := &space.clusters[ci]
	if c.kind != .HMM || len(likelihoods) != int(c.hmm.k) do return .Invalid_Input
	copy_state := c.hmm
	if hmm_interval_step(&copy_state,c.transition[:int(c.hmm.k)],likelihoods) != .None do return .HMM
	payload: [8+MAX_HMM_STATES*8]u8
	for &b in payload do b=0
	payload[0]=u8(c.hmm.k)
	for i in 0..<len(likelihoods) do fiber_put_u64(payload[:],8+i*8,likelihoods[i])
	seq := space.store.next_seq
	if err := fiber_append_wire(space,seq,stratum,cluster,FIBER_KIND_HMM,0,payload[:8+len(likelihoods)*8]); err != .None do return err
	c.hmm=copy_state
	return fiber_after_append(space)
}

fiber_append_curvature_observation :: proc(space: ^Continuation_Fiber_Space, stratum, cluster: u16, x: []f64, y: f64) -> Fiber_Error {
	ci := fiber_find_cluster(space,stratum,cluster)
	if ci < 0 do return .Cluster_Not_Found
	c := &space.clusters[ci]
	if c.kind != .Curvature || len(x) != int(c.curvature.dim) || c.curvature.item_count >= c.curvature.item_capacity do return .Invalid_Input
	if math.is_nan(y) || math.is_inf(y) do return .Invalid_Input
	for value in x do if math.is_nan(value) || math.is_inf(value) do return .Invalid_Input
	payload: [8+MAX_CURV_DIM*8]u8
	for &b in payload do b=0
	fiber_put_u16(payload[:],0,u16(len(x)))
	fiber_put_u64(payload[:],8,transmute(u64)y)
	for i in 0..<len(x) do fiber_put_u64(payload[:],16+i*8,transmute(u64)x[i])
	seq := space.store.next_seq
	if err := fiber_append_wire(space,seq,stratum,cluster,FIBER_KIND_CURVATURE,0,payload[:16+len(x)*8]); err != .None do return err
	if curv_add(c.curvature,seq,x,y) != .None { space.poisoned=true; return .Curvature }
	return fiber_after_append(space)
}

fiber_append_retraction :: proc(space: ^Continuation_Fiber_Space, stratum, cluster: u16, target_seq: u64) -> Fiber_Error {
	ci := fiber_find_cluster(space,stratum,cluster)
	if ci < 0 do return .Cluster_Not_Found
	if target_seq >= space.store.next_seq || target_seq >= u64(space.event_count) do return .Invalid_Input
	target := &space.events[int(target_seq)]
	if target.stratum_id != stratum || target.cluster_id != cluster || (target.kind != FIBER_KIND_HMM && target.kind != FIBER_KIND_CURVATURE) do return .Stratum_Mismatch
	payload: [8]u8
	fiber_put_u64(payload[:],0,target_seq)
	seq := space.store.next_seq
	if err := fiber_append_wire(space,seq,stratum,cluster,FIBER_KIND_RETRACTION,target_seq,payload[:]); err != .None do return err
	if space.clusters[ci].kind == .Curvature {
	already_retracted := false
	for i in 0..<int(seq) {
		e := space.events[i]
		if e.kind == FIBER_KIND_RETRACTION && e.stratum_id == stratum && e.cluster_id == cluster && e.target_seq == target_seq { already_retracted=true; break }
	}
	if !already_retracted && curv_retract(space.clusters[ci].curvature,target_seq) != .None { space.poisoned=true; return .Curvature }
	}
	if space.clusters[ci].kind == .HMM {
		query := fiber_hmm_query(space,stratum,cluster,seq,0,0)
		if query.status != .None { space.poisoned=true; return query.status }
		space.clusters[ci].hmm=query.state
	}
	return fiber_after_append(space)
}

@(private)
fiber_boundary_for_cluster :: proc(space: ^Continuation_Fiber_Space, slot: int, stratum, cluster: u16, cursor: u64) -> (boundary_gen: u32, boundary_seq: u64) {
	store := space.store
	boundary_gen, boundary_seq = 0, 0
	max_gen := int(store.gen_count)
	for candidate in 1..=max_gen {
		seq := store.active_first_seq
		if candidate < max_gen do seq = store.gens[candidate].first_seq
		if candidate == max_gen && store.active_count == 0 && candidate > 0 { seq=store.next_seq }
		if seq > cursor || !space.hmm_entry_live[candidate][slot] do continue
		crossed := false
		for i in 0..<int(space.event_count) {
			e := space.events[i]
			if e.seq > cursor do break
			if e.kind == FIBER_KIND_RETRACTION && e.stratum_id == stratum && e.cluster_id == cluster && e.seq >= seq && e.target_seq < seq { crossed=true; break }
		}
		if !crossed { boundary_gen=u32(candidate); boundary_seq=seq }
	}
	return
}

fiber_hmm_query :: proc(space: ^Continuation_Fiber_Space, stratum, cluster: u16, cursor: u64, safe_mask: u16, threshold_q40: u64) -> Fiber_HMM_Query {
	result := Fiber_HMM_Query{status=.Invalid_Input}
	if space == nil || space.store == nil || space.poisoned || cursor >= space.store.next_seq || cursor >= u64(space.event_count) do return result
	ci := fiber_find_cluster(space,stratum,cluster)
	if ci < 0 { result.status=.Cluster_Not_Found; return result }
	if space.clusters[ci].kind != .HMM { result.status=.Invalid_Input; return result }
	base_query := multi_gen_query(space.store,cursor)
	if base_query.status != .None { result.status=.Base_Store; return result }
	gen, boundary := fiber_boundary_for_cluster(space,ci,stratum,cluster,cursor)
	state := space.hmm_entries[gen][ci]
	retracted: [A004_MAX_TOTAL_RECORDS]bool
	for i in 0..=int(cursor) {
		e := space.events[i]
		if e.seq > cursor do break
		if e.kind == FIBER_KIND_RETRACTION && e.stratum_id == stratum && e.cluster_id == cluster && e.target_seq < u64(A004_MAX_TOTAL_RECORDS) { retracted[int(e.target_seq)]=true }
	}
	for i in int(boundary)..=int(cursor) {
		e := space.events[i]
		if e.kind != FIBER_KIND_HMM || e.stratum_id != stratum || e.cluster_id != cluster || retracted[i] do continue
		payload: [FIBER_MAX_PAYLOAD]u8
		if err := fiber_read_indexed_frame(space,e,payload[:]); err != .None { result.status=err; return result }
		k := int(payload[0])
		if k != int(state.k) || e.payload_len != u32(8+k*8) { result.status=.Wire; return result }
		likes: [MAX_HMM_STATES]u64
		for j in 0..<k do likes[j]=fiber_get_u64(payload[:],8+j*8)
		if hmm_interval_step(&state,space.clusters[ci].transition[:k],likes[:k]) != .None { result.status=.HMM; return result }
		result.file_bytes_read += u64(FIBER_FRAME_HEADER)+u64(e.payload_len)
		result.sha_checks += 1
	}
	result.state=state
	result.decision=hmm_decide_safe_subset(&state,safe_mask,threshold_q40)
	result.boundary_gen, result.boundary_seq, result.status = gen, boundary, .None
	space.telemetry.query_payload_bytes += result.file_bytes_read
	space.telemetry.query_sha_checks += u64(result.sha_checks)
	space.telemetry.query_events += u64(result.sha_checks)
	space.telemetry.cluster_payload_bytes[ci] += result.file_bytes_read
	space.telemetry.cluster_sha_checks[ci] += u64(result.sha_checks)
	space.telemetry.last_boundary_gen, space.telemetry.last_boundary_seq = gen, boundary
	return result
}

fiber_curvature_replay :: proc(space: ^Continuation_Fiber_Space, stratum, cluster: u16, cursor: u64, out: ^Curvature_Fiber) -> Fiber_Error {
	if space == nil || out == nil || space.poisoned || cursor >= space.store.next_seq || cursor >= u64(space.event_count) do return .Invalid_Input
	ci := fiber_find_cluster(space,stratum,cluster)
	if ci < 0 do return .Cluster_Not_Found
	if space.clusters[ci].kind != .Curvature || out.dim != space.clusters[ci].curvature.dim || out.rank != space.clusters[ci].curvature.rank do return .Invalid_Input
	if multi_gen_query(space.store,cursor).status != .None do return .Base_Store
	start_gen := 0
	boundary_seq: u64 = 0
	for candidate in 1..=int(space.store.gen_count) {
		cp := space.clusters[ci].curv_boundaries.checkpoints[candidate]
		if !cp.valid || cp.seq > cursor do continue
		crossed := false
		for i in 0..=int(cursor) {
			e := space.events[i]
			if e.seq > cursor do break
			if e.kind == FIBER_KIND_RETRACTION && e.stratum_id == stratum && e.cluster_id == cluster && e.seq >= cp.seq && e.target_seq < cp.seq { crossed=true; break }
		}
		if !crossed { start_gen=candidate; boundary_seq=cp.seq }
	}
	if !fiber_restore_curv_boundary(&space.clusters[ci],start_gen,out) do return .Curvature
	space.telemetry.last_curv_boundary_gen=u32(start_gen)
	space.telemetry.last_curv_boundary_seq=boundary_seq
	space.telemetry.last_curv_query_events=0
	space.telemetry.last_curv_query_bytes=0
	old_threshold := out.refactor_after
	out.refactor_after = max(f64)
	for i in int(boundary_seq)..=int(cursor) {
		e := space.events[i]
		if e.stratum_id != stratum || e.cluster_id != cluster do continue
		if e.kind == FIBER_KIND_RETRACTION {
			if e.target_seq < boundary_seq { out.refactor_after=old_threshold; return .Wire }
			retract_status:=curv_retract(out,e.target_seq)
			if retract_status != .None && retract_status != .Already_Retracted { out.refactor_after=old_threshold; return .Curvature }
			continue
		}
		if e.kind != FIBER_KIND_CURVATURE do continue
		payload: [FIBER_MAX_PAYLOAD]u8
		if err := fiber_read_indexed_frame(space,e,payload[:]); err != .None { out.refactor_after=old_threshold; return err }
		dim := int(fiber_get_u16(payload[:],0))
		if dim != int(out.dim) || e.payload_len != u32(16+dim*8) { out.refactor_after=old_threshold; return .Wire }
		y := transmute(f64)fiber_get_u64(payload[:],8)
		feature: [MAX_CURV_DIM]f64
		for j in 0..<dim do feature[j]=transmute(f64)fiber_get_u64(payload[:],16+j*8)
		if curv_add(out,e.seq,feature[:dim],y) != .None { out.refactor_after=old_threshold; return .Curvature }
		space.telemetry.query_payload_bytes += u64(FIBER_FRAME_HEADER)+u64(e.payload_len)
		space.telemetry.query_sha_checks += 1
		space.telemetry.query_events += 1
		space.telemetry.cluster_payload_bytes[ci] += u64(FIBER_FRAME_HEADER)+u64(e.payload_len)
		space.telemetry.cluster_sha_checks[ci] += 1
		space.telemetry.last_curv_query_bytes += u64(FIBER_FRAME_HEADER)+u64(e.payload_len)
		space.telemetry.last_curv_query_events += 1
	}
	out.refactor_after=old_threshold
	if curv_refactor(out) != .None do return .Curvature
	return .None
}
