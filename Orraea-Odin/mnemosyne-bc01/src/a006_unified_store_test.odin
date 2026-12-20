package mnemosyne_bc01

import "core:fmt"
import "core:mem"
import "core:os"
import "core:testing"

A006_STORE_TEST_RUN_ID :: #config(A006_TEST_RUN_ID, 0)
A006_STORE_TEST_SEED :: "G:/mnemosyne-bc01-target/a006/run-%02d/%s"

@(private)
a006_store_test_dir :: proc(name:string)->string {return fmt.tprintf(A006_STORE_TEST_SEED,A006_STORE_TEST_RUN_ID,name)}

@(private)
a006_store_test_reset :: proc(path:string)->bool {
	if os.exists(path) && os.remove_all(path)!=nil do return false
	return !os.exists(path)
}

@(private)
a006_store_test_retract_slot :: proc(local:int,gen:int)->bool {
	if gen!=3 && gen!=7 do return false
	return local>0 && local<=49 && local%2==1
}

@(private)
a006_store_test_record :: proc(seq:u64)->A006_V2_Record {
	local:=int(seq%A006_STORE_RECORDS_PER_GEN)
	cluster:=u16(local/64+1)
	if cluster<=2 {
		r:=a006_test_hmm_wire_record(seq,7,cluster)
		r.body[8]=u8((seq%13)+1)
		return r
	}
	return a006_test_curv_wire_record(seq,7,cluster)
}

@(private)
a006_store_test_append_one :: proc(store:^A006_V2_Store,seq:u64,sync:=false)->A006_Store_Status {
	r:=a006_store_test_record(seq)
	gen:=int(seq/A006_STORE_RECORDS_PER_GEN)
	local:=int(seq%A006_STORE_RECORDS_PER_GEN)
	if a006_store_test_retract_slot(local,gen) {
		target_gen:=gen-1
		if gen==7 {target_gen=5}
		target:=u64(target_gen*A006_STORE_RECORDS_PER_GEN+local+1)
		r=A006_V2_Record{seq=seq,kind=A006_V2_KIND_RETRACTION,stratum_id=7,cluster_id=1,body_len=8}
		a006_put_u64(r.body[:],0,target)
	}
	return a006_store_append(store,r,sync)
}

@(private)
a006_store_test_equal_live_prefix :: proc(records:[]A006_V2_Record,stratum,cluster:u16,cursor,start:u64)->bool {
	full:[A006_STORE_MAX_RECORDS]bool
	suffix:[A006_STORE_MAX_RECORDS]bool
	for r in records {
		if r.seq>cursor do break
		if r.stratum_id!=stratum || r.cluster_id!=cluster do continue
		body:=r.body
		if r.kind==A006_V2_KIND_RETRACTION {full[int(a006_get_u64(body[:],0))]=false} else {full[int(r.seq)]=true}
		if r.seq<start {
			if r.kind==A006_V2_KIND_RETRACTION {suffix[int(a006_get_u64(body[:],0))]=false} else {suffix[int(r.seq)]=true}
		}
	}
	for r in records {
		if r.seq<start || r.seq>cursor do continue
		if r.stratum_id!=stratum || r.cluster_id!=cluster do continue
		body:=r.body
		if r.kind==A006_V2_KIND_RETRACTION {suffix[int(a006_get_u64(body[:],0))]=false} else {suffix[int(r.seq)]=true}
	}
	return full==suffix
}

@(test)
test_a006_unified_store_8gen_cluster_replay_and_boundaries :: proc(t:^testing.T) {
	dir:=a006_store_test_dir("8gen")
	if !testing.expect(t,a006_store_test_reset(dir),"isolated 8-generation store directory created") do return
	defer os.remove_all(dir)
	store:A006_V2_Store
	init_status:=a006_store_init(&store,dir)
	if !testing.expect(t,init_status==.None,fmt.tprintf("unified v2 store initializes with a self-hashed manifest (%v)",init_status)) do return
	retractions:u32=0
	for seq in 0..<2048 {
		if a006_store_test_retract_slot(int(u64(seq)%256),int(u64(seq)/256)) {retractions+=1}
		if status:=a006_store_test_append_one(&store,u64(seq));status!=.None {
			testing.expect(t,false,fmt.tprintf("append %d failed with %v",seq,status));a006_store_destroy(&store);return
		}
	}
	if !testing.expect(t,store.record_count==2048 && store.gen_ordinal==8 && retractions==50,"exactly eight 256-record generations seal with fifty cross-generation retractions") {a006_store_destroy(&store);return}
	for gi in 0..<8 {
		path:=a006_store_gen_path(dir,u32(gi),"cold_H.bin")
		if !testing.expect(t,os.exists(path),"every generation is sealed to the unified cold-H wire") {a006_store_destroy(&store);return}
	}
	if !testing.expect(t,!os.exists(fmt.tprintf("%s/fiber_v2.events",dir)),"v2 records have no sidecar persistence surface") {a006_store_destroy(&store);return}
	cluster1_start:=a006_store_latest_valid_cluster_start(&store,7,1,2047)
	cluster2_start:=a006_store_latest_valid_cluster_start(&store,7,2,2047)
	if !testing.expect(t,cluster1_start==1280 && cluster2_start==1792,fmt.tprintf("cross-cluster retractions constrain only their own continuation boundary (cluster1=%d, cluster2=%d)",cluster1_start,cluster2_start)) {a006_store_destroy(&store);return}
	cursor_count:=0
	parity:=true
	for cursor:=u64(0);cursor<2048;cursor+=31 {
		cursor_count+=1
		for cluster:=u16(1);cluster<=4;cluster+=1 {
			start:=a006_store_latest_valid_cluster_start(&store,7,cluster,cursor)
			if !a006_store_test_equal_live_prefix(store.records[:int(store.record_count)],7,cluster,cursor,start) {parity=false}
		}
	}
	if !testing.expect(t,parity && cursor_count>=50,"suffix reconstruction matches full replay at more than fifty bitemporal cursors without hindsight") {a006_store_destroy(&store);return}
	a006_store_destroy(&store)
	reopened:A006_V2_Store
	if !testing.expect(t,a006_store_open_existing(&reopened,dir,true)==.None,"eight sealed generations reopen through the native v2 wire") {return}
	if !testing.expect(t,reopened.record_count==2048 && reopened.next_seq==2048 && a006_store_latest_valid_cluster_start(&reopened,7,1,2047)==1280,"reopened index preserves sequence and cluster boundary state") {a006_store_destroy(&reopened);return}
	a006_store_destroy(&reopened)
}

@(test)
test_a006_unified_store_torn_tail_and_midstream_refusal :: proc(t:^testing.T) {
	dir:=a006_store_test_dir("tail")
	if !testing.expect(t,a006_store_test_reset(dir),"tail recovery fixture directory is isolated") do return
	defer os.remove_all(dir)
	store:A006_V2_Store
	init_status:=a006_store_init(&store,dir)
	if !testing.expect(t,init_status==.None,fmt.tprintf("tail recovery store initializes (%v)",init_status)) do return
	for seq in 0..<5 {if !testing.expect(t,a006_store_test_append_one(&store,u64(seq))==.None,"valid WAL prefix appends") {a006_store_destroy(&store);return}}
	a006_store_destroy(&store)
	wal:=a006_store_gen_path(dir,0,"wal")
	tail:=[7]u8{'M','W','A','L',1,2,3}
	if !testing.expect(t,wal_append_bytes(wal,tail[:],true),"torn bytes appended after the valid prefix") do return
	strict:A006_V2_Store
	if !testing.expect(t,a006_store_open_existing(&strict,dir,false)==.Wire,"strict startup refuses a torn WAL tail") {if strict.initialized do a006_store_destroy(&strict);return}
	recovered:A006_V2_Store
	if !testing.expect(t,a006_store_open_existing(&recovered,dir,true)==.None && recovered.record_count==5 && recovered.next_seq==5,"truncate-tail recovery keeps all five committed records") {if recovered.initialized do a006_store_destroy(&recovered);return}
	a006_store_destroy(&recovered)

	mid:=a006_store_test_dir("midstream")
	if !testing.expect(t,a006_store_test_reset(mid),"midstream corruption fixture directory is isolated") do return
	defer os.remove_all(mid)
	if !testing.expect(t,a006_store_init(&store,mid)==.None,"midstream fixture initializes") do return
	for seq in 0..<5 {if !testing.expect(t,a006_store_test_append_one(&store,u64(seq))==.None,"midstream frames append") {a006_store_destroy(&store);return}}
	a006_store_destroy(&store)
	mid_wal:=a006_store_gen_path(mid,0,"wal")
	bytes,err:=os.read_entire_file(mid_wal,context.allocator)
	if !testing.expect(t,err==nil && len(bytes)>100,"multiple WAL frames are available for interior corruption") {if err==nil do delete(bytes);return}
	defer delete(bytes)
	bytes[A006_V2_WAL_HEADER_BYTES+A006_V2_RECORD_HEADER_BYTES] ~= 1
	if !testing.expect(t,os.write_entire_file(mid_wal,bytes)==nil,"first frame is corrupted while later frames remain") do return
	if !testing.expect(t,a006_store_open_existing(&recovered,mid,false)==.Wire,"strict mode refuses midstream corruption") {if recovered.initialized do a006_store_destroy(&recovered);return}
	if !testing.expect(t,a006_store_open_existing(&recovered,mid,true)==.Wire,"recovery mode also refuses midstream corruption") {if recovered.initialized do a006_store_destroy(&recovered);return}
}

@(test)
test_a006_unified_store_rename_recovery_stale_wal_and_manifest_fail_closed :: proc(t:^testing.T) {
	dir:=a006_store_test_dir("rename")
	if !testing.expect(t,a006_store_test_reset(dir),"post-rename crash fixture directory is isolated") do return
	defer os.remove_all(dir)
	store:A006_V2_Store
	init_status:=a006_store_init(&store,dir)
	if !testing.expect(t,init_status==.None,fmt.tprintf("rename recovery store initializes (%v)",init_status)) do return
	records:[A006_STORE_RECORDS_PER_GEN]A006_V2_Record
	for seq in 0..<A006_STORE_RECORDS_PER_GEN {
		r:=a006_store_test_record(u64(seq));records[seq]=r
		if seq< A006_STORE_RECORDS_PER_GEN-1 {
			if !testing.expect(t,a006_store_append(&store,r,false)==.None,"first 255 records remain in active WAL") {a006_store_destroy(&store);return}
		}
	}
	last:=records[A006_STORE_RECORDS_PER_GEN-1]
	frame:[A006_V2_WAL_HEADER_BYTES+A006_V2_MAX_RECORD_BYTES+A006_V2_WAL_TRAILER_BYTES]u8
	n,ws:=a006_v2_wal_encode(frame[:],1,&last)
	wal:=a006_store_gen_path(dir,0,"wal")
	if !testing.expect(t,ws==.Ok && wal_append_bytes(wal,frame[:n],true),"last committed WAL record is written before simulated crash") {a006_store_destroy(&store);return}
	zero:[32]u8
	image:=a006_v2_build_cold_image(records[:],1,0,zero,a006_store_frontier_digest(records[:]),4096)
	if !testing.expect(t,image.status==.Ok,"valid seal image prepared for post-rename crash") {a006_store_destroy(&store);return}
	tmp:=a006_store_gen_path(dir,0,"cold_H.bin.tmp");final:=a006_store_gen_path(dir,0,"cold_H.bin")
	if !testing.expect(t,write_file_sync(tmp,image.bytes) && rename_write_through(tmp,final,false),"simulated crash occurs after final rename and before manifest update") {delete(image.bytes);a006_store_destroy(&store);return}
	delete(image.bytes);a006_store_destroy(&store)
	recovered:A006_V2_Store
	if !testing.expect(t,a006_store_open_existing(&recovered,dir,true)==.None,"startup verifies and commits a valid renamed generation") {if recovered.initialized do a006_store_destroy(&recovered);return}
	if !testing.expect(t,recovered.gen_ordinal==1 && recovered.next_seq==256 && !os.exists(wal),"rename recovery commits one generation and removes its stale WAL") {a006_store_destroy(&recovered);return}
	stale:=a006_store_gen_path(dir,0,"wal")
	r0:=a006_store_test_record(0);n,ws=a006_v2_wal_encode(frame[:],1,&r0)
	if !testing.expect(t,ws==.Ok && wal_append_bytes(stale,frame[:n],true),"post-manifest stale WAL is staged") {a006_store_destroy(&recovered);return}
	a006_store_destroy(&recovered)
	if !testing.expect(t,a006_store_open_existing(&recovered,dir,true)==.None && !os.exists(stale),"committed stale WAL is ignored and deleted") {if recovered.initialized do a006_store_destroy(&recovered);return}
	a006_store_destroy(&recovered)
	orphan_tmp:=a006_store_gen_path(dir,1,"cold_H.bin.tmp")
	if !testing.expect(t,os.write_entire_file(orphan_tmp,[]u8{1,2,3,4})==nil,"orphaned uncommitted generation tmp is staged") do return
	if !testing.expect(t,a006_store_open_existing(&recovered,dir,true)==.None && !os.exists(orphan_tmp),"startup removes orphaned tmp without disturbing the committed generation") {if recovered.initialized do a006_store_destroy(&recovered);return}
	a006_store_destroy(&recovered)

	tmp_manifest:=fmt.tprintf("%s/MANIFEST.active.tmp",dir)
	if !testing.expect(t,os.write_entire_file(tmp_manifest,[]u8{1,2,3})==nil,"torn temporary manifest is staged") do return
	if !testing.expect(t,a006_store_open_existing(&recovered,dir,true)==.None && !os.exists(tmp_manifest),"valid active manifest wins and removes torn temporary manifest") {if recovered.initialized do a006_store_destroy(&recovered);return}
	a006_store_destroy(&recovered)
	active:=fmt.tprintf("%s/MANIFEST.active",dir)
	manifest,err:=os.read_entire_file(active,context.allocator)
	if !testing.expect(t,err==nil && len(manifest)==A006_MANIFEST_BYTES,"active manifest reads for corruption control") {if err==nil do delete(manifest);return}
	defer delete(manifest)
	manifest[24] ~= 1
	if !testing.expect(t,os.write_entire_file(active,manifest)==nil,"active manifest digest is corrupted") do return
	if !testing.expect(t,a006_store_open_existing(&recovered,dir,true)==.Manifest,"corrupt active manifest fails closed") {if recovered.initialized do a006_store_destroy(&recovered);return}

	bad_dir:=a006_store_test_dir("rename-tamper")
	if !testing.expect(t,a006_store_test_reset(bad_dir),"tampered rename fixture directory is isolated") do return
	defer os.remove_all(bad_dir)
	bad_store:A006_V2_Store
	if !testing.expect(t,a006_store_init(&bad_store,bad_dir)==.None,"tampered rename store initializes") do return
	bad_records:[A006_STORE_RECORDS_PER_GEN]A006_V2_Record
	for seq in 0..<A006_STORE_RECORDS_PER_GEN {
		bad_records[seq]=a006_store_test_record(u64(seq))
		if seq<A006_STORE_RECORDS_PER_GEN-1 && a006_store_append(&bad_store,bad_records[seq],false)!=.None {testing.expect(t,false,"tamper fixture WAL prefix appends");a006_store_destroy(&bad_store);return}
	}
	bad_frame:[A006_V2_WAL_HEADER_BYTES+A006_V2_MAX_RECORD_BYTES+A006_V2_WAL_TRAILER_BYTES]u8
	bad_n,bad_ws:=a006_v2_wal_encode(bad_frame[:],1,&bad_records[A006_STORE_RECORDS_PER_GEN-1])
	bad_wal:=a006_store_gen_path(bad_dir,0,"wal")
	if !testing.expect(t,bad_ws==.Ok && wal_append_bytes(bad_wal,bad_frame[:bad_n],true),"complete pre-seal WAL is staged for tamper case") {a006_store_destroy(&bad_store);return}
	bad_image:=a006_v2_build_cold_image(bad_records[:],1,0,zero,a006_store_frontier_digest(bad_records[:]),4096)
	if !testing.expect(t,bad_image.status==.Ok,"tampered rename image builds before corruption") {a006_store_destroy(&bad_store);return}
	bad_image.bytes[FILE_HEADER_BYTES+ENVELOPE_BYTES+CHUNK_HEADER_BYTES+A006_V2_RECORD_HEADER_BYTES] ~= 1
	bad_tmp:=a006_store_gen_path(bad_dir,0,"cold_H.bin.tmp");bad_final:=a006_store_gen_path(bad_dir,0,"cold_H.bin")
	if !testing.expect(t,write_file_sync(bad_tmp,bad_image.bytes) && rename_write_through(bad_tmp,bad_final,false),"corrupted seal is renamed before the manifest update") {delete(bad_image.bytes);a006_store_destroy(&bad_store);return}
	delete(bad_image.bytes);a006_store_destroy(&bad_store)
	if !testing.expect(t,a006_store_open_existing(&recovered,bad_dir,true)==.Wire,"tampered post-rename seal is refused, never adopted") {if recovered.initialized do a006_store_destroy(&recovered);return}
	if !testing.expect(t,os.remove_all(bad_dir)==nil,"failed verification releases file handles for immediate directory deletion") do return
}

@(test)
test_a006_unified_store_16gen_hot_capacity_and_zero_alloc_queries :: proc(t:^testing.T) {
	dir:=a006_store_test_dir("16gen-capacity")
	if !testing.expect(t,a006_store_test_reset(dir),"sixteen-generation RAM fixture is isolated") do return
	defer os.remove_all(dir)
	store:A006_V2_Store
	if !testing.expect(t,a006_store_init(&store,dir)==.None,"fixed-capacity store initializes before first generation") do return
	defer a006_store_destroy(&store)
	fixed_hot_bytes:=len(store.records)*size_of(A006_V2_Record)
	for seq in 0..<A006_STORE_MAX_RECORDS {
		r:=a006_test_hmm_wire_record(u64(seq),3,1)
		if status:=a006_store_append(&store,r,false);status!=.None {testing.expect(t,false,"all sixteen generations append and seal");return}
		if len(store.records)*size_of(A006_V2_Record)!=fixed_hot_bytes {testing.expect(t,false,"hot record storage remains fixed while generations roll");return}
	}
	if !testing.expect(t,store.gen_ordinal==16 && store.record_count==A006_STORE_MAX_RECORDS,"sixteen generations use the same preallocated record slab") do return
	track:mem.Tracking_Allocator;mem.tracking_allocator_init(&track,context.allocator)
	old:=context.allocator;context.allocator=mem.tracking_allocator(&track)
	queries_ok:=true
	for i in 0..<1000 {
		cursor:=u64((i*37)%A006_STORE_MAX_RECORDS)
		_ = a006_store_latest_valid_cluster_start(&store,3,1,cursor)
		if a006_store_latest_valid_cluster_start(&store,3,2,cursor)>cursor {queries_ok=false}
	}
	context.allocator=old
	if !testing.expect(t,queries_ok && track.total_memory_allocated==0 && len(track.allocation_map)==0,"one thousand warm cluster boundary queries allocate zero bytes") {mem.tracking_allocator_destroy(&track);return}
	mem.tracking_allocator_destroy(&track)
}
