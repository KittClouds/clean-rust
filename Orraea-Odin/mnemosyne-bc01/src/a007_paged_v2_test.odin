package mnemosyne_bc01

import "core:fmt"
import "core:mem"
import "core:os"
import "core:testing"
import cbwa "../../cbwa-v2/src"

@(private)
a007_test_dir :: proc(name: string) -> string { return fmt.tprintf("G:/mnemosyne-bc01-target/a007-test/%s",name) }

@(private)
a007_test_reset_dir :: proc(path: string) -> bool {
	if os.exists(path) && os.remove_all(path)!=nil do return false
	return os.make_directory_all(path)==nil
}

@(private)
a007_test_build_fixture :: proc(directory: string, generations: int=2) -> bool {
	if generations<1 || generations>A007_MAX_GENERATIONS || os.make_directory_all(directory)!=nil do return false
	gens:=make([]A007_Gen_Meta,generations)
	chunks:=make([]A007_Chunk_Meta,generations*8)
	defer delete(gens);defer delete(chunks)
	chunk_at:=0
	first_seq:u64=0
	parent_digest:[32]u8
	for gi in 0..<generations {
		records:=make([]A006_V2_Record,48)
		defer delete(records)
		for i in 0..<len(records) {
			cluster:=u16(1)
			if i>=24 {cluster=2}
			records[i]=a006_test_hmm_wire_record(first_seq+u64(i),7,cluster)
			if i%9==0 {records[i].body[8]=u8(i+2)}
			if cluster==1 {
				if gi==0 && i==0 {a006_put_u64(records[i].body[:],8,9);a006_put_u64(records[i].body[:],16,1)}
				else {a006_put_u64(records[i].body[:],8,1);a006_put_u64(records[i].body[:],16,1)}
			}
		}
		if gi==1 {
			records[46]=A006_V2_Record{seq=first_seq+46,kind=A006_V2_KIND_RETRACTION,stratum_id=7,cluster_id=1,body_len=8}
			a006_put_u64(records[46].body[:],0,0)
		}
		// One valid cluster-local retraction in the last record. The record
		// wire permits only backward references; replay validation checks target.
		records[47]=A006_V2_Record{seq=first_seq+47,kind=A006_V2_KIND_RETRACTION,stratum_id=7,cluster_id=2,body_len=8}
		a006_put_u64(records[47].body[:],0,first_seq+24)
		zero:[32]u8
		provisional:=a006_v2_build_cold_image(records[:],u64(gi+1),u64(gi),parent_digest,zero,1024)
		if provisional.status!=.Ok {if len(provisional.bytes)>0 do delete(provisional.bytes);return false}
		g:=&gens[gi]
		g.gen_id=u64(gi+1);g.first_seq=first_seq;g.record_count=u32(len(records));g.chunk_start=u32(chunk_at);g.chunk_count=a006_get_u32(provisional.bytes,24)
		pos:=FILE_HEADER_BYTES+ENVELOPE_BYTES
		seen:u32=0
		for ci in 0..<int(g.chunk_count) {
			h:=provisional.bytes[pos:pos+CHUNK_HEADER_BYTES]
			plen:=a006_get_u32(h,16);rc:=a006_get_u32(h,12)
			c:=&chunks[chunk_at]
			c.gen_index=u32(gi);c.chunk_index=u32(ci);c.first_seq=first_seq+u64(seen);c.record_count=rc;c.payload_len=plen;c.offset=u64(pos);copy(c.digest[:],h[24:56])
			payload:=provisional.bytes[pos+CHUNK_HEADER_BYTES:pos+CHUNK_HEADER_BYTES+int(plen)]
			at:=0
			for at<len(payload) {
				r,n,s:=a006_v2_decode_record(payload[at:])
				if s!=.Ok || n<=0 {delete(provisional.bytes);return false}
				c.cluster_bloom |= a007_cluster_bit(r.stratum_id,r.cluster_id)
				at+=n
			}
			seen+=rc;chunk_at+=1;pos+=CHUNK_HEADER_BYTES+int(plen)
		}
		if seen!=u32(len(records)) {delete(provisional.bytes);return false}
		summary:=make([]u8,int(g.chunk_count)*A007_MANIFEST_CHUNK_BYTES)
		for ci in 0..<int(g.chunk_count) {a007_encode_chunk_summary(summary[ci*A007_MANIFEST_CHUNK_BYTES:(ci+1)*A007_MANIFEST_CHUNK_BYTES],&chunks[int(g.chunk_start)+ci])}
		frontier:=a007_sha256(summary);delete(summary);delete(provisional.bytes)
		built:=a006_v2_build_cold_image(records[:],u64(gi+1),u64(gi),parent_digest,frontier,1024)
		if built.status!=.Ok {if len(built.bytes)>0 do delete(built.bytes);return false}
		g.file_bytes=u64(len(built.bytes));g._envelope_digest=built.envelope.envelope_digest
		path:=a007_gen_path(directory,u32(gi))
		if !write_file_sync(path,built.bytes) {delete(built.bytes);return false}
		parent_digest=built.envelope.envelope_digest
		first_seq+=u64(len(records))
		delete(built.bytes)
	}
	manifest,mstatus:=a007_manifest_build(gens,chunks[:chunk_at],first_seq)
	if mstatus!=.None {return false}
	defer delete(manifest)
	return write_file_sync(a007_manifest_path(directory),manifest)
}

@(private)
a007_test_flip_payload :: proc(directory: string, gen_index: u32) -> bool {
	path:=a007_gen_path(directory,gen_index)
	bytes,err:=os.read_entire_file(path,context.allocator)
	if err!=nil do return false
	defer delete(bytes)
	first:=int(FILE_HEADER_BYTES+ENVELOPE_BYTES+CHUNK_HEADER_BYTES+A006_V2_RECORD_HEADER_BYTES)
	if first>=len(bytes) do return false
	bytes[first]=bytes[first] ~ 1
	return write_file_sync(path,bytes)
}

@(private)
a007_test_make_image :: proc(records:[]A006_V2_Record,gen_index:u32,parent_id:u64,parent_digest:[32]u8,first_seq:u64,payload_cap:u32) -> (built:A006_V2_Build,chunks:[]A007_Chunk_Meta,status:A007_Paged_Error) {
	zero:[32]u8
	provisional:=a006_v2_build_cold_image(records,u64(gen_index)+1,parent_id,parent_digest,zero,payload_cap,context.allocator)
	if provisional.status!=.Ok do return {},{},.Seal_Validation
	chunk_count:=int(a006_get_u32(provisional.bytes,24))
	chunks=make([]A007_Chunk_Meta,chunk_count,context.allocator)
	if len(chunks)!=chunk_count {delete(provisional.bytes);return {},{},.Capacity}
	count,s:=a007_chunk_summaries_from_image(provisional.bytes,gen_index,first_seq,chunks)
	delete(provisional.bytes)
	if s!=.None || count!=chunk_count {delete(chunks);return {},{},.Seal_Validation}
	summary:=make([]u8,chunk_count*A007_MANIFEST_CHUNK_BYTES,context.allocator)
	for i in 0..<chunk_count {a007_encode_chunk_summary(summary[i*A007_MANIFEST_CHUNK_BYTES:(i+1)*A007_MANIFEST_CHUNK_BYTES],&chunks[i])}
	frontier:=a007_sha256(summary);delete(summary)
	built=a006_v2_build_cold_image(records,u64(gen_index)+1,parent_id,parent_digest,frontier,payload_cap,context.allocator)
	if built.status!=.Ok {delete(chunks);return {},{},.Seal_Validation}
	return built,chunks,.None
}

@(private)
a007_test_frame_append :: proc(path:string,gen_id:u64,r:A006_V2_Record) -> bool {
	frame:[A006_V2_WAL_HEADER_BYTES+A006_V2_MAX_RECORD_BYTES+A006_V2_WAL_TRAILER_BYTES]u8
	record:=r
	n,s:=a006_v2_wal_encode(frame[:],gen_id,&record)
	return s==.Ok && wal_append_bytes(path,frame[:n],false)
}

@(private)
a007_test_build_scale_fixture :: proc(directory:string,generation_count:int=64,records_per_gen:int=512,payload_cap:u32=4096) -> (bytes:u64,ok:bool) {
	if os.exists(directory) && os.remove_all(directory)!=nil do return 0,false
	if os.make_directory_all(directory)!=nil do return 0,false
	gens:=make([]A007_Gen_Meta,generation_count)
	chunks:=make([]A007_Chunk_Meta,generation_count*(records_per_gen+1))
	defer delete(gens);defer delete(chunks)
	chunk_at:=0;first_seq:u64=0;parent_digest:[32]u8
	for gi in 0..<generation_count {
		records:=make([]A006_V2_Record,records_per_gen)
		cluster1_count:=min(30,records_per_gen/2)
		for i in 0..<len(records) {
			r:=&records[i]
			r.seq=first_seq+u64(i);r.kind=A006_V2_KIND_CURVATURE;r.stratum_id=7;r.cluster_id=2;r.body_len=528
			if i<cluster1_count do r.cluster_id=1
			a006_put_u16(r.body[:],0,64)
			for d in 0..=64 {value:=f64((i+d+gi)%23)*0.03125;a006_put_u64(r.body[:],8+d*8,transmute(u64)value)}
			if i==cluster1_count-1 {
				r.kind=A006_V2_KIND_RETRACTION;r.body_len=8
				target:=first_seq
				if gi==generation_count-1 && generation_count>=64 {target=first_seq-u64(2*records_per_gen)+1}
				a006_put_u64(r.body[:],0,target)
			}
		}
		built,local_chunks,build_status:=a007_test_make_image(records,u32(gi),u64(gi),parent_digest,first_seq,payload_cap)
		delete(records)
		if build_status!=.None {if len(local_chunks)>0 do delete(local_chunks);return 0,false}
		if chunk_at+len(local_chunks)>len(chunks) {delete(local_chunks);delete(built.bytes);return 0,false}
		for i in 0..<len(local_chunks) {chunks[chunk_at+i]=local_chunks[i]}
		g:=&gens[gi]
		g.gen_id=u64(gi+1);g.first_seq=first_seq;g.record_count=u32(records_per_gen);g.chunk_count=u32(len(local_chunks));g.file_bytes=u64(len(built.bytes));g.chunk_start=u32(chunk_at);g._envelope_digest=built.envelope.envelope_digest
		if !write_file_sync(a007_gen_path(directory,u32(gi)),built.bytes) {delete(local_chunks);delete(built.bytes);return 0,false}
		bytes+=u64(len(built.bytes));first_seq+=u64(records_per_gen);parent_digest=built.envelope.envelope_digest;chunk_at+=len(local_chunks)
		delete(local_chunks);delete(built.bytes)
	}
	manifest,status:=a007_manifest_build(gens,chunks[:chunk_at],first_seq)
	if status!=.None {return 0,false}
	defer delete(manifest)
	return bytes,write_file_sync(a007_manifest_path(directory),manifest)
}

@(test)
test_a007_demand_paging_cluster_filter_cache_and_unbuffered :: proc(t:^testing.T) {
	dir:=a007_test_dir("paging")
	if !testing.expect(t,a007_test_reset_dir(dir),"isolated append-only a007 paging fixture directory is ready") do return
	defer os.remove_all(dir)
	if !testing.expect(t,a007_test_build_fixture(dir,2),"two chained v2 generations seal with authenticated per-chunk cluster summaries") do return
	reader:A007_Paged_Reader
	if !testing.expect(t,a007_paged_open(&reader,dir,8)==.None,"manifest, headers, envelopes, indexes and chunk headers reopen without payload reads") do return
	if !testing.expect(t,reader.telemetry.reopen_payload_bytes==0 && reader.telemetry.reopen_payload_sha_checks==0,"reopen reads zero payload bytes and computes zero payload hashes") {a007_paged_close(&reader);return}
	records: [128]A006_V2_Record
	count,read,skipped,status:=a007_paged_collect_cluster(&reader,7,1,40,records[:])
	if !testing.expect(t,status==.None && count==24 && read>0 && skipped>0,"as-of cluster query pages only the cluster-1 chunk partition") {a007_paged_close(&reader);return}
	for i in 0..<count {if !testing.expect(t,records[i].cluster_id==1 && records[i].seq<=40,"paged result is filtered by cluster and bitemporal cursor") {a007_paged_close(&reader);return}}
	_,_,_,status=a007_paged_collect_cluster(&reader,7,1,40,records[:])
	if !testing.expect(t,status==.None && reader.telemetry.cache_hits>0,"repeated query is served from verified chunk cache") {a007_paged_close(&reader);return}
	if !testing.expect(t,reader.telemetry.max_live_handles<=A007_MAX_OPEN_HANDLES && reader.telemetry.reopen_read_bytes>0,"metadata reopen keeps handle use bounded and records exact read volume") {a007_paged_close(&reader);return}
	a007_paged_close(&reader)

	unbuffered:A007_Paged_Reader
	if !testing.expect(t,a007_paged_open(&unbuffered,dir,0,.Unbuffered_No_Cache)==.None,"FILE_FLAG_NO_BUFFERING opens with sector-aligned metadata-derived read buffers") do return
	_,_,_,status=a007_paged_collect_cluster(&unbuffered,7,2,70,records[:])
	if !testing.expect(t,status==.None && unbuffered.telemetry.alignment_errors==0 && unbuffered.telemetry.query_aligned_bytes>=unbuffered.telemetry.query_logical_bytes,"uncached 4 KiB aligned reads preserve query payload and report read amplification") {a007_paged_close(&unbuffered);return}
	a007_paged_close(&unbuffered)
}

@(test)
test_a007_lazy_tamper_fails_without_cache_pollution :: proc(t:^testing.T) {
	dir:=a007_test_dir("tamper")
	if !testing.expect(t,a007_test_reset_dir(dir),"isolated tamper fixture directory is ready") do return
	defer os.remove_all(dir)
	if !testing.expect(t,a007_test_build_fixture(dir,2),"valid chained archives are prepared") do return
	if !testing.expect(t,a007_test_flip_payload(dir,1),"one bit is changed only in an uncached sealed payload") do return
	reader:A007_Paged_Reader
	if !testing.expect(t,a007_paged_open(&reader,dir,4)==.None,"demand reopen does not eagerly touch the tampered payload") do return
	payload,status:=a007_paged_read_chunk(&reader,1,0)
	valid_cache:=false
	for slot in reader.cache[:int(reader.cache_slots)] {if slot.valid && slot.gen_index==1 && slot.chunk_index==0 do valid_cache=true}
	if !testing.expect(t,status==.Chunk_Digest && len(payload)==0 && !valid_cache && reader.telemetry.query_sha_checks==1,"lazy SHA-256 failure refuses tamper and leaves the cache slot invalid") {a007_paged_close(&reader);return}
	a007_paged_close(&reader)
}

@(test)
test_a007_kairos_reconstitutes_from_demand_paged_h :: proc(t:^testing.T) {
	dir:=a007_test_dir("kairos")
	if !testing.expect(t,a007_test_reset_dir(dir),"isolated demand-paged KAIROS fixture directory is ready") do return
	defer os.remove_all(dir)
	if !testing.expect(t,a007_test_build_fixture(dir,2),"chained fixture contains an informative HMM cluster") do return
	reader:A007_Paged_Reader
	if !testing.expect(t,a007_paged_open(&reader,dir,8)==.None,"KAIROS opens demand-paged manifest") do return
	defer a007_paged_close(&reader)
	prior:=[2]u64{HMM_PROB_SCALE/2,HMM_PROB_SCALE/2}
	transition:[2][MAX_HMM_STATES]u64
	transition[0][0]=HMM_PROB_SCALE;transition[1][1]=HMM_PROB_SCALE
	uncertain:HMM_Interval_State
	uncertain.k=2;uncertain.alpha_lo[0]=1;uncertain.alpha_lo[1]=1;uncertain.alpha_hi[0]=9;uncertain.alpha_hi[1]=9
	curv,curv_scratch:Curvature_Fiber
	if !testing.expect(t,curv_init(&curv,2,1,8)==.None && curv_refactor(&curv)==.None,"KAIROS hot curvature certificate is initialized") do return
	defer curv_destroy(&curv)
	if !testing.expect(t,curv_init(&curv_scratch,2,1,8)==.None,"KAIROS cold curvature scratch is preallocated") do return
	defer curv_destroy(&curv_scratch)
	index:A006_Cost_Index
	if !testing.expect(t,a006_test_kairos_cost_index(&index),"KAIROS route index builds") do return
	defer a006_cost_index_destroy(&index)
	cost_scratch:A006_Cost_Scratch
	_ = a006_cost_scratch_init(&cost_scratch,3)
	defer a006_cost_scratch_destroy(&cost_scratch)
	allowed:=[3]bool{true,true,true};edges:=a006_test_kairos_viability_edges();viable:[3]bool
	query:=[2]f64{1,0};record_scratch:[64]A006_V2_Record
	request:=A006_Kairos_Request{space_epoch=3,certificate_epoch=3,now_tick=0,query_cursor=40,stratum_id=7,hmm_cluster_id=1,
		hmm_state=&uncertain,hmm_prior_q40=prior[:],hmm_transition=transition[:],hmm_safe_mask=1,hmm_threshold_q40=HMM_PROB_SCALE*3/5,
		curvature_cluster_id=2,curvature_model=&curv,curvature_reconstitution_scratch=&curv_scratch,curvature_query_x=query[:],curvature_tolerance=100,
		target_safe_set=allowed[:],viability_edges=edges[:],viability_horizon=3,viability_delta_q40=VIABILITY_Q40/100,viability_scratch=viable[:],
		cost_index=&index,cost_scratch=&cost_scratch,cold_record_scratch=record_scratch[:],
		action=A006_Kairos_Action{after_state=1,safe_hub=0,max_escape_budget=3,radius=cbwa.RADIUS_EPISTEMIC,mission_cap=cbwa.RADIUS_PHYSICAL,sandbox_cap=cbwa.RADIUS_PHYSICAL,auth_state=.Auth_Proven}}
	audit:A006_Kairos_Audit
	track:mem.Tracking_Allocator;mem.tracking_allocator_init(&track,context.allocator)
	old:=context.allocator;context.allocator=mem.tracking_allocator(&track)
	got:=a007_kairos_evaluate(&reader,&request,&audit)
	context.allocator=old
	if !testing.expect(t,got.status==.None && got.result.verdict==.Allow && got.result.hmm_reconstituted && got.chunks_read>0,"ambiguous KAIROS decision reconstitutes through verified demand-paged chunks") {mem.tracking_allocator_destroy(&track);return}
	if !testing.expect(t,got.reconstituted_records==24 && audit.hmm_reconstitutions==1,"cluster filter supplies exactly the as-of HMM prefix to the locked a006 gate") {mem.tracking_allocator_destroy(&track);return}
	if !testing.expect(t,track.total_memory_allocated==0 && len(track.allocation_map)==0,"warm KAIROS paging/reconstitution path allocates zero bytes") {mem.tracking_allocator_destroy(&track);return}
	mem.tracking_allocator_destroy(&track)
	request.query_cursor=95
	audit={}
	track_after:mem.Tracking_Allocator;mem.tracking_allocator_init(&track_after,context.allocator)
	old=context.allocator;context.allocator=mem.tracking_allocator(&track_after)
	denied:=a007_kairos_evaluate(&reader,&request,&audit)
	context.allocator=old
	direct_state:HMM_Interval_State
	direct_ok:=a006_replay_hmm_from_records(&direct_state,request.cold_record_scratch[:int(denied.reconstituted_records)],95,7,1,prior[:],transition[:])
	direct_readout:=hmm_decide_safe_subset(&direct_state,1,HMM_PROB_SCALE*3/5)
	if !testing.expect(t,direct_ok && direct_readout.decision==.Non_Viable && denied.result.hmm.probability==direct_readout.probability,"paged continuation matches exact full-prefix replay after cross-generation retraction") {mem.tracking_allocator_destroy(&track_after);return}
	if !testing.expect(t,denied.status==.None && denied.result.verdict==.Deny_Non_Viable_Glass_Corridor && denied.result.hmm_reconstituted && denied.reconstituted_records==49 && denied.chunks_read>0,"G1-to-G0 retraction flips the paged KAIROS decision from allow to deny") {mem.tracking_allocator_destroy(&track_after);return}
	if !testing.expect(t,track_after.total_memory_allocated==0 && len(track_after.allocation_map)==0,"cross-generation retraction gate remains zero-allocation") {mem.tracking_allocator_destroy(&track_after);return}
	mem.tracking_allocator_destroy(&track_after)
}

@(test)
test_a007_live_append_seal_and_c1_c5_recovery :: proc(t:^testing.T) {
	writer_dir:=a007_test_dir("writer")
	if !testing.expect(t,a007_test_reset_dir(writer_dir) && a007_test_build_fixture(writer_dir,2),"two-generation sealed prefix is ready for live append") do return
	for i in 0..<2 {
		r:=a006_test_hmm_wire_record(96+u64(i),7,1);a006_put_u64(r.body[:],8,9);a006_put_u64(r.body[:],16,1)
		if !testing.expect(t,a007_append_record(writer_dir,r,false)==.None,"active WAL accepts a monotonic observation frame") do return
	}
	if !testing.expect(t,a007_seal_active_generation(writer_dir,1024)==.None,"durable seal verifies payload, atomically advances manifest, and rotates WAL") do return
	if !testing.expect(t,os.exists(a007_gen_path(writer_dir,2)) && os.exists(a007_wal_path(writer_dir,3)),"sealed G2 remains immutable and G3 has a fresh active WAL") do return
	if !testing.expect(t,write_file_sync(a007_wal_path(writer_dir,0),{}),"stale pre-commit WAL is staged for C4") do return
	if !testing.expect(t,a007_recover(writer_dir,false)==.None && !os.exists(a007_wal_path(writer_dir,0)),"C4 ignores stale WALs from committed generations") do return

	tail_dir:=a007_test_dir("crash-tail")
	if !testing.expect(t,a007_test_reset_dir(tail_dir) && a007_test_build_fixture(tail_dir,2),"C1 tail fixture is isolated") do return
	tail_record:=a006_test_hmm_wire_record(96,7,1)
	if !testing.expect(t,a007_test_frame_append(a007_wal_path(tail_dir,2),3,tail_record),"C1 contains one committed active frame") do return
	torn_tail:=[7]u8{1,2,3,4,5,6,7};orphan_tmp:=[1]u8{9}
	if !testing.expect(t,wal_append_bytes(a007_wal_path(tail_dir,2),torn_tail[:],false),"C1 contains a torn final frame") do return
	if !testing.expect(t,write_file_sync(a007_tmp_seal_path(tail_dir,2),orphan_tmp[:]),"C2 orphan .tmp seal is staged") do return
	if !testing.expect(t,a007_recover(tail_dir,false)==.Wal_Torn_Tail,"C1 refuse mode preserves the exact torn tail") do return
	if !testing.expect(t,a007_recover(tail_dir,true)==.None && !os.exists(a007_tmp_seal_path(tail_dir,2)),"C1 truncate mode retains valid frame and C2 removes orphan tmp") do return
	wal_bytes,err:=os.read_entire_file(a007_wal_path(tail_dir,2),context.allocator)
	if !testing.expect(t,err==nil && a006_v2_wal_scan(wal_bytes,3,96).record_count==1,"tail recovery loses zero committed WAL frames") {if err==nil do delete(wal_bytes);return}
	delete(wal_bytes)

	mid_dir:=a007_test_dir("crash-midstream")
	if !testing.expect(t,a007_test_reset_dir(mid_dir) && a007_test_build_fixture(mid_dir,2),"midstream corruption fixture is isolated") do return
	r0:=a006_test_hmm_wire_record(96,7,1);r1:=a006_test_hmm_wire_record(97,7,1)
	if !testing.expect(t,a007_test_frame_append(a007_wal_path(mid_dir,2),3,r0) && a007_test_frame_append(a007_wal_path(mid_dir,2),3,r1),"midstream fixture has two complete frames") do return
	mid_bytes,mid_err:=os.read_entire_file(a007_wal_path(mid_dir,2),context.allocator)
	if !testing.expect(t,mid_err==nil,"midstream WAL can be read for deterministic mutation") {if mid_err==nil do delete(mid_bytes);return}
	mid_bytes[A006_V2_WAL_HEADER_BYTES+A006_V2_RECORD_HEADER_BYTES] = mid_bytes[A006_V2_WAL_HEADER_BYTES+A006_V2_RECORD_HEADER_BYTES] ~ 1
	if !testing.expect(t,write_file_sync(a007_wal_path(mid_dir,2),mid_bytes),"interior WAL frame is corrupted") {delete(mid_bytes);return}
	delete(mid_bytes)
	if !testing.expect(t,a007_recover(mid_dir,true)==.Wal_Midstream_Corruption,"C1 recovery never truncates interior corruption") do return
	if !testing.expect(t,a007_recover(mid_dir,false)==.Wal_Midstream_Corruption,"C1 midstream corruption is refused in both recovery modes") do return

	orphan_dir:=a007_test_dir("crash-orphan-seal")
	if !testing.expect(t,a007_test_reset_dir(orphan_dir) && a007_test_build_fixture(orphan_dir,2),"C3 orphan-seal fixture is isolated") do return
	previous:A007_Paged_Reader
	if !testing.expect(t,a007_paged_open(&previous,orphan_dir,0)==.None,"C3 reads authoritative prior generation chain") do return
	parent:=previous.gens[1]._envelope_digest
	a007_paged_close(&previous)
	orphan_records:=[2]A006_V2_Record{a006_test_hmm_wire_record(96,7,1),a006_test_hmm_wire_record(97,7,1)}
	orphan_image,orphan_chunks,orphan_status:=a007_test_make_image(orphan_records[:],2,2,parent,96,1024)
	if !testing.expect(t,orphan_status==.None,"C3 candidate seal is valid and parent-bound") do return
	defer delete(orphan_image.bytes);defer delete(orphan_chunks)
	if !testing.expect(t,write_file_sync(a007_gen_path(orphan_dir,2),orphan_image.bytes),"C3 simulates crash after seal rename and before manifest commit") do return
	if !testing.expect(t,a007_recover(orphan_dir,false)==.None,"C3 verifies and adopts the orphan generation idempotently") do return
	adopted:A007_Paged_Reader
	if !testing.expect(t,a007_paged_open(&adopted,orphan_dir,0)==.None && adopted.gen_count==3 && adopted.next_seq==98,"C3 recovery publishes the new chain boundary exactly once") {a007_paged_close(&adopted);return}
	a007_paged_close(&adopted)
	bad_orphan_dir:=a007_test_dir("crash-tampered-orphan")
	if !testing.expect(t,a007_test_reset_dir(bad_orphan_dir) && a007_test_build_fixture(bad_orphan_dir,2),"C3 tampered orphan fixture is isolated") do return
	bad_parent_reader:A007_Paged_Reader
	if !testing.expect(t,a007_paged_open(&bad_parent_reader,bad_orphan_dir,0)==.None,"C3 tamper fixture parent is readable") do return
	bad_parent:=bad_parent_reader.gens[1]._envelope_digest;a007_paged_close(&bad_parent_reader)
	bad_records:=[1]A006_V2_Record{a006_test_hmm_wire_record(96,7,1)}
	bad_image,bad_chunks,bad_status:=a007_test_make_image(bad_records[:],2,2,bad_parent,96,1024)
	if !testing.expect(t,bad_status==.None,"C3 tampered candidate starts as a valid parent-bound seal") do return
	if !testing.expect(t,write_file_sync(a007_gen_path(bad_orphan_dir,2),bad_image.bytes),"C3 crash lands after seal rename") {delete(bad_chunks);delete(bad_image.bytes);return}
	delete(bad_chunks);delete(bad_image.bytes)
	manifest_original,manifest_original_err:=os.read_entire_file(a007_manifest_path(bad_orphan_dir),context.allocator)
	if !testing.expect(t,manifest_original_err==nil,"C3 manifest bytes are captured before adoption attempt") {if manifest_original_err==nil do delete(manifest_original);return}
	manifest_original_digest:=a007_sha256(manifest_original);delete(manifest_original)
	if !testing.expect(t,a007_test_flip_payload(bad_orphan_dir,2),"C3 orphan payload is corrupted after rename") do return
	if !testing.expect(t,a007_recover(bad_orphan_dir,false)==.Seal_Validation,"C3 tampered post-rename seal is never adopted") do return
	manifest_before,manifest_before_err:=os.read_entire_file(a007_manifest_path(bad_orphan_dir),context.allocator)
	if !testing.expect(t,manifest_before_err==nil,"C3 authoritative manifest remains readable after tampered adoption refusal") {if manifest_before_err==nil do delete(manifest_before);return}
	manifest_after_digest:=a007_sha256(manifest_before)
	delete(manifest_before)
	if !testing.expect(t,manifest_after_digest==manifest_original_digest,"C3 failed orphan adoption leaves the active manifest byte-identical") do return
	if !testing.expect(t,os.remove_all(bad_orphan_dir)==nil,"C3 tampered seal refusal leaves no leaked archive handles") do return

	bad_manifest:=a007_test_dir("crash-bad-manifest")
	if !testing.expect(t,a007_test_reset_dir(bad_manifest) && a007_test_build_fixture(bad_manifest,2),"C5 corrupted-manifest fixture is isolated") do return
	manifest_path:=a007_manifest_path(bad_manifest)
	manifest_bytes,manifest_err:=os.read_entire_file(manifest_path,context.allocator)
	if !testing.expect(t,manifest_err==nil,"C5 active manifest is available for corruption") {if manifest_err==nil do delete(manifest_bytes);return}
	manifest_bytes[24]=manifest_bytes[24] ~ 1
	_ = write_file_sync(manifest_path,manifest_bytes);delete(manifest_bytes)
	torn_manifest_tmp:=[1]u8{0}
	if !testing.expect(t,write_file_sync(fmt.tprintf("%s\\MANIFEST.active.tmp",bad_manifest),torn_manifest_tmp[:]),"C5 torn temp manifest is staged") do return
	if !testing.expect(t,a007_recover(bad_manifest,true)==.Manifest_Digest_Mismatch && os.exists(fmt.tprintf("%s\\MANIFEST.active.tmp",bad_manifest)),"C5 refuses a corrupt active manifest and does not promote its temp") do return
	if !testing.expect(t,os.remove_all(bad_manifest)==nil,"C5 corrupted manifest refusal leaves no leaked Windows handles") do return
}

@(test)
test_a007_64_generation_demand_paged_scale_and_handle_bound :: proc(t:^testing.T) {
	dir:=a007_test_dir("scale-64")
	bytes,ok:=a007_test_build_scale_fixture(dir)
	fmt.println("A007_SCALE64_BYTES",bytes)
	if !testing.expect(t,ok && bytes>=16*1024*1024,"64 sealed curvature generations exceed the 16 MiB demand-paging floor") do return
	reader:A007_Paged_Reader
	if !testing.expect(t,a007_paged_open(&reader,dir,8)==.None,"64-generation manifest opens by reading metadata and chunk headers only") do return
	defer a007_paged_close(&reader)
	fmt.println("A007_SCALE64_CHUNKS",reader.chunk_count)
	if !testing.expect(t,reader.gen_count==64 && reader.telemetry.reopen_payload_bytes==0 && reader.telemetry.reopen_payload_sha_checks==0,"reopen touches no payload bytes or payload hashes across G0..G63") do return
	for gi in 0..<64 {
		g:=reader.gens[gi]
		chunk_index:=reader.chunks[int(g.chunk_start)].chunk_index
		payload,status:=a007_paged_read_chunk(&reader,u32(gi),chunk_index)
		if !testing.expect(t,status==.None && len(payload)>0,"selective cache miss verifies a chunk in every sealed generation") do return
	}
	if !testing.expect(t,reader.telemetry.max_live_handles==A007_MAX_OPEN_HANDLES && reader.telemetry.handle_evictions>=60,"LRU file-handle pool caps live generation handles at four") do return
	fmt.println("A007_SCALE64_MAX_HANDLES",reader.telemetry.max_live_handles)
	fmt.println("A007_SCALE64_EVICTIONS",reader.telemetry.handle_evictions)
	fmt.println("A007_SCALE64_HOT_BYTES",len(reader.cache_storage)+len(reader.scratch))
	if !testing.expect(t,reader.cache_slots==8 && u64(len(reader.cache_storage)+len(reader.scratch))<=64*1024,"hot verified payload cache and scratch stay within the 64 KiB stress budget") do return
	cluster1_records:=make([]A006_V2_Record,64*30);defer delete(cluster1_records)
	count,_,_,status:=a007_paged_collect_cluster(&reader,7,1,reader.next_seq-1,cluster1_records)
	if !testing.expect(t,status==.None && count==64*30,"cluster 1 replay returns all 64 generations including their retractions") do return
	ret_count:=0
	for i in 0..<count {
		r:=&cluster1_records[i]
		if i>0 && !testing.expect(t,r.seq>cluster1_records[i-1].seq,"cross-generation cluster replay is strictly sequence ordered") do return
		if r.kind==A006_V2_KIND_RETRACTION {
			ret_count+=1
			target:=a006_get_u64(r.body[:],0)
			if !testing.expect(t,target<r.seq,"cold-H retraction points strictly into the visible past") do return
		}
	}
	last_gen:=reader.gens[63]
	cross_target:=reader.gens[61].first_seq+1
	if !testing.expect(t,ret_count==64 && a006_get_u64(cluster1_records[count-1].body[:],0)==cross_target,"G63 carries the explicit G61 cross-generation retraction") do return
	pre_count,_,_,pre_status:=a007_paged_collect_cluster(&reader,7,1,last_gen.first_seq+28,cluster1_records)
	if !testing.expect(t,pre_status==.None && pre_count==64*30-1 && cluster1_records[pre_count-1].seq==last_gen.first_seq+28,"cursor immediately before the G63 retraction has no hindsight visibility") do return
	reader2:A007_Paged_Reader
	if !testing.expect(t,a007_paged_open(&reader2,dir,0)==.None,"independent-cluster replay uses a clean uncached reader") do return
	cluster2_records:=make([]A006_V2_Record,64*482);defer delete(cluster2_records)
	before_hashes:=reader2.telemetry.query_sha_checks
	cluster2_count,_,_,cluster2_status:=a007_paged_collect_cluster(&reader2,7,2,reader2.next_seq-1,cluster2_records)
	cluster2_hashes:=reader2.telemetry.query_sha_checks-before_hashes
	cluster2_chunk_count:=0;cluster2_bit:=a007_cluster_bit(7,2)
	for c in reader2.chunks {if c.cluster_bloom&cluster2_bit!=0 do cluster2_chunk_count+=1}
	if !testing.expect(t,cluster2_status==.None && cluster2_count==64*482 && cluster2_hashes==u64(cluster2_chunk_count),"independent cluster 2 replay reads only cluster-2 chunks despite cluster-1 retractions") {a007_paged_close(&reader2);return}
	a007_paged_close(&reader2)
	overlay:Retraction_Bitset
	overlay_ok:bool
	overlay,overlay_ok=overlay_init(reader.next_seq)
	if !testing.expect(t,overlay_ok,"cluster replay overlay has fixed capacity for the full generation range") do return
	defer overlay_destroy(&overlay)
	for i in 0..<count {
		r:=&cluster1_records[i]
		if r.kind==A006_V2_KIND_CURVATURE {if !testing.expect(t,overlay_observe(&overlay,r.seq)==.None,"cluster observation enters the full replay overlay") do return}
		else if !testing.expect(t,overlay_apply_retraction(&overlay,r.seq,a006_get_u64(r.body[:],0))==.None,"same- and cross-generation retractions reproduce the exact live overlay") do return
	}
	if !testing.expect(t,overlay_is_retracted(&overlay,cross_target),"cross-generation retraction changes the exact cluster continuation input") do return
	a007_paged_close(&reader)
	tamper_reader:A007_Paged_Reader
	if !testing.expect(t,a007_paged_open(&tamper_reader,dir,0)==.None,"G17 lazy-tamper fixture reopens without payload reads") do return
	if !testing.expect(t,a007_test_flip_payload(dir,16),"G17 chunk is changed after metadata-only reopen") {a007_paged_close(&tamper_reader);return}
	uncached:=tamper_reader.chunks[int(tamper_reader.gens[16].chunk_start)]
	_,tamper_status:=a007_paged_read_chunk(&tamper_reader,16,uncached.chunk_index)
	if !testing.expect(t,tamper_status==.Chunk_Digest && tamper_reader.telemetry.query_sha_checks==1,"G17 lazy payload tamper fails before cache admission") {a007_paged_close(&tamper_reader);return}
	a007_paged_close(&tamper_reader)
	if !testing.expect(t,os.remove_all(dir)==nil,"G17 tamper failure closes every file handle immediately") {a007_paged_close(&tamper_reader);return}
}

@(test)
test_a007_unbuffered_benchmark_inputs_are_frozen :: proc(t:^testing.T) {
	caps:=[2]u32{1024,4096}
	for cap in caps {
		dir:=fmt.tprintf("G:/mnemosyne-bc01-target/a007-bench-input-%d",cap)
		_,ok:=a007_test_build_scale_fixture(dir,64,128,cap)
		if !testing.expect(t,ok,"64-generation high-dimensional benchmark input is generated for each chunk cap") do return
		reader:A007_Paged_Reader
		if !testing.expect(t,a007_paged_open(&reader,dir,0,.Unbuffered_No_Cache)==.None,"benchmark input opens in physical unbuffered mode") do return
		if !testing.expect(t,reader.gen_count==64 && reader.telemetry.reopen_payload_bytes==0,"benchmark reopen remains payload-free across all generations") {a007_paged_close(&reader);return}
		entry:=reader.chunks[int(reader.gens[63].chunk_start)]
		_,status:=a007_paged_read_chunk(&reader,63,entry.chunk_index)
		if !testing.expect(t,status==.None && reader.telemetry.alignment_errors==0,"unbuffered benchmark sample respects 4 KiB offset and length alignment") {a007_paged_close(&reader);return}
		a007_paged_close(&reader)
		slot_values:=[3]u32{0,8,32}
		for slots in slot_values {
			cached:A007_Paged_Reader
			if !testing.expect(t,a007_paged_open(&cached,dir,slots)==.None,"warm-allocation cache mode opens") do return
			cache_entry:=cached.chunks[0]
			track:mem.Tracking_Allocator;mem.tracking_allocator_init(&track,context.allocator)
			old:=context.allocator;context.allocator=mem.tracking_allocator(&track)
			_,first_status:=a007_paged_read_chunk(&cached,cache_entry.gen_index,cache_entry.chunk_index)
			_,second_status:=a007_paged_read_chunk(&cached,cache_entry.gen_index,cache_entry.chunk_index)
			context.allocator=old
			if !testing.expect(t,first_status==.None && second_status==.None && track.total_memory_allocated==0 && len(track.allocation_map)==0,"chunk misses and warm hits allocate zero bytes for 0/8/32-slot caches") {a007_paged_close(&cached);mem.tracking_allocator_destroy(&track);return}
			a007_paged_close(&cached);mem.tracking_allocator_destroy(&track)
		}
	}
}

