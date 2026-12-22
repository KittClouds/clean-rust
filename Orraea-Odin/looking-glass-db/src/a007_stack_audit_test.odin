package looking_glass_db

import "core:fmt"
import "core:os"
import "core:sys/windows"
import "core:testing"
import bj "../../bionic-jina/src"
import th "../../thist-space/src"

@(test)
a007_stack_frame_and_workspace_ownership :: proc(t:^testing.T){
 fmt.printf("A007 current sizes bytes: Semantic_Cow_Bridge=%d A005_Workspace=%d A005_Query_Result=%d Gear1=%d RDR=%d Shortcut_Registry=%d Bridge_Search=%d Thist_Group=%d Bpe_Scratch=%d Gpu_Engine=%d Crystal=%d\n",
  size_of(Semantic_Cow_Bridge),size_of(A005_Workspace),size_of(A005_Query_Result),size_of(Gear1_Workspace),size_of(RDR_Workspace),size_of(Shortcut_Registry),size_of(Bridge_Search_Workspace),size_of(th.Group_Search_Workspace),size_of(bj.Bpe_Scratch),size_of(bj.Gpu_Engine),size_of(bj.Crystal))
 testing.expect(t,size_of(Semantic_Cow_Bridge)<8192,"bridge includes only small descriptors and heap-owned CoW directory/basis")
 testing.expect(t,size_of(A005_Workspace)>8192,"large A005 workspace is explicitly allocated through new/free at call sites")
 w:=new(A005_Workspace,context.temp_allocator)
 testing.expect(t,w!=nil,"large workspace heap allocation succeeds")
 if w!=nil do free(w,context.temp_allocator)
 testing.expect(t,size_of(A005_Query_Result)<8192,"returned A005 result is below the audited stack-frame ceiling")
 testing.expect(t,size_of(Shortcut_Registry)>8192,"shortcut registry is explicitly heap-owned in the rent gate")
 testing.expect(t,size_of(Gear1_Workspace)>8192,"Gear1 workspace is heap-owned at its runtime call sites")
 testing.expect(t,size_of(RDR_Workspace)>8192,"RDR workspace scratch is retained in a heap-owned workspace")
 testing.expect(t,size_of(th.Group_Search_Workspace)>8192,"test group-search workspace is heap allocated")
 testing.expect(t,size_of(bj.Bpe_Scratch)<=8192&&size_of(bj.Gpu_Engine)<=8192&&size_of(bj.Crystal)<=8192,"Bionic-Jina caller-local structures remain below the 8 KiB audit threshold")
}

@(test)
a007_content_dedup_bindings_and_refcounts :: proc(t:^testing.T){
 store:=content_dedup_store_init()
 defer content_dedup_store_destroy(&store)
 raw:=transmute([]u8)string("same immutable chapter")
 r0,c0,new0,s0:=content_dedup_bind(&store,"C:/docs/a.txt",1,0xff,1,0,100,raw,0,0)
 r1,c1,new1,s1:=content_dedup_bind(&store,"C:/mirror/a.txt",2,0x0f,2,0,100,raw,0,0)
 testing.expect(t,s0==.Ok&&s1==.Ok&&new0&&!new1&&c0==c1,"byte-identical documents map to one content row")
 testing.expect(t,len(store.contents)==1&&store.contents[0].ref_count==2&&r0!=r1,"separate path/ACL bindings share content and count references")
 changed:=transmute([]u8)string("changed chapter")
 r2,c2,new2,s2:=content_dedup_bind(&store,"C:/docs/a.txt",1,0xff,3,0,100,changed,7,2)
 testing.expect(t,s2==.Ok&&new2&&c2!=c0&&store.contents[int(c0)].ref_count==1&&store.contents[int(c2)].ref_count==1,"path replacement retires only its old binding")
 testing.expect(t,content_dedup_retire(&store,r2,4)&&store.contents[int(c2)].ref_count==0,"retirement drops the active content reference")
 testing.expect(t,store.bindings[r0].retired_clock==3&&store.bindings[r1].retired_clock==0,"path identity and independent mirror binding remain distinct")
 _=r2
}

@(test)
a007_lgcs01_positional_verified_lru_and_utf8 :: proc(t:^testing.T){
 path:="G:/looking-glass-db-a008-target/a007-cold-roundtrip.lgcs01"
 raw:=transmute([]u8)string("abcé copper flask warms; the valve cools through the long afternoon.")
	_=os.remove(path)
 writer,ws:=cold_span_store_create(path,16,16)
 if ws!=.Ok {testing.expect(t,false,"LGCS01 writer opens a new binary chunk store");return}
 coord,append_status:=cold_span_store_append(&writer,raw)
 finalize_status:=cold_span_store_finalize(&writer)
 cold_span_store_close(&writer)
 testing.expect(t,append_status==.Ok&&finalize_status==.Ok&&coord.byte_len==u64(len(raw)),"raw text is chunked and durably finalized")
 reader,rs:=cold_span_store_open(path,16)
 if rs!=.Ok {testing.expect(t,false,"LGCS01 reader verifies header and chunk index");return}
 out:[128]u8
 n,read_status:=cold_span_read_verified(&reader,coord,0,u64(len(raw)),out[:])
 testing.expect(t,read_status==.Ok&&n==len(raw)&&string(out[:n])==string(raw),"positional chunk reads reconstruct exact UTF-8 bytes")
 before_reads,before_hashes:=reader.disk_bytes_read,reader.digest_checks
	_,prime_status:=cold_span_read_verified(&reader,coord,0,8,out[:])
	before_reads,before_hashes=reader.disk_bytes_read,reader.digest_checks
	n2,hit_status:=cold_span_read_verified(&reader,coord,0,8,out[:])
 testing.expect(t,hit_status==.Ok&&n2==8&&reader.cache_hits>0&&reader.disk_bytes_read==before_reads&&reader.digest_checks==before_hashes,"verified warm cache hit performs zero disk reads and digest recomputations")
	_ = prime_status
 _,bad_boundary:=cold_span_read_verified(&reader,coord,4,8,out[:])
 testing.expect(t,bad_boundary==.Invalid_Utf8_Boundary,"slice boundary inside a multibyte codepoint is rejected")
 _,_=cold_span_read_verified(&reader,coord,0,8,out[:])
 _,_=cold_span_read_verified(&reader,coord,16,24,out[:])
 testing.expect(t,reader.evictions>0&&reader.lru_peak_bytes<=reader.lru_cap_bytes&&reader.lru_cap_bytes==16,"one-slot cache proves real bounded LRU eviction")
 cold_span_store_close(&reader)
 wide:[2048]u16;wp:=cold_path_wide(path,wide[:])
 h:=windows.CreateFileW(wp,windows.GENERIC_WRITE,windows.FILE_SHARE_READ,nil,windows.OPEN_EXISTING,windows.FILE_ATTRIBUTE_NORMAL,nil)
 tampered:=false
 if h!=nil&&h!=windows.INVALID_HANDLE_VALUE {
  pos:windows.LARGE_INTEGER=cast(windows.LARGE_INTEGER)u64(LGCS_HEADER_BYTES)
  byte:=[1]u8{'X'};wrote:windows.DWORD
		tampered=bool(windows.SetFilePointerEx(h,pos,nil,windows.FILE_BEGIN))&&bool(windows.WriteFile(h,raw_data(byte[:]),1,&wrote,nil))&&wrote==1
  windows.CloseHandle(h)
 }
 corrupt,cs:=cold_span_store_open(path,16)
 rejected:=false
 if cs==.Ok {_,e:=cold_span_read_verified(&corrupt,coord,0,8,out[:]);rejected=e==.Bad_Chunk_Digest;cold_span_store_close(&corrupt)}
 testing.expect(t,tampered&&rejected,"tampered chunk fails closed before bytes enter the verified cache")
	_=os.remove(path)
}

@(test)
a007_lgdb01_aligned_snapshot_integrity :: proc(t:^testing.T){
 path:="G:/looking-glass-db-a008-target/a007-snapshot.lgdb01"
	_=os.remove(path)
 first:=transmute([]u8)string("binding rows and content table")
 second:=transmute([]u8)string("graph/vector section")
 sections:=[2]LGDB_Section_Input{{section_id=1,bytes=first},{section_id=7,bytes=second}}
 write_status:=lgdb01_write_atomic(path,sections[:])
 out:[64]u8
 n,status:=lgdb01_read_verified(path,7,out[:])
 testing.expect(t,write_status==.Ok&&status==.Ok&&n==len(second)&&string(out[:n])==string(second),"LGDB01 atomically writes and verifies the selected section")
 bad_out:[8]u8
 _,small:=lgdb01_read_verified(path,1,bad_out[:])
 testing.expect(t,small==.Output_Too_Small,"section reader rejects undersized caller storage")
	corrupt_path:="G:/looking-glass-db-a008-target/a007-snapshot-corrupt.lgdb01"
	_=os.remove(corrupt_path)
	copy_status:=lgdb01_write_atomic(corrupt_path,sections[:])
	wide:[2048]u16;wp:=cold_path_wide(corrupt_path,wide[:])
	h:=windows.CreateFileW(wp,windows.GENERIC_WRITE,windows.FILE_SHARE_READ,nil,windows.OPEN_EXISTING,windows.FILE_ATTRIBUTE_NORMAL,nil)
	tampered:=false
	if h!=nil&&h!=windows.INVALID_HANDLE_VALUE{pos:windows.LARGE_INTEGER=cast(windows.LARGE_INTEGER)256;byte:=[1]u8{'X'};wrote:windows.DWORD;tampered=bool(windows.SetFilePointerEx(h,pos,nil,windows.FILE_BEGIN))&&bool(windows.WriteFile(h,raw_data(byte[:]),1,&wrote,nil))&&wrote==1;windows.CloseHandle(h)}
	_,digest_status:=lgdb01_read_verified(corrupt_path,1,out[:])
	testing.expect(t,copy_status==.Ok&&tampered&&digest_status==.Bad_Section_Digest,"modified section bytes fail BLAKE3 verification")
	_=os.remove(path)
	_=os.remove(corrupt_path)
	temp_path:=fmt.tprintf("%s.tmp",path)
	_=os.remove(temp_path)
}

@(test)
a007_lgwl01_framed_replay :: proc(t:^testing.T){
 path:="G:/looking-glass-db-a008-target/a007-deltas.lgwl01"
	_=os.remove(path)
 store,open_status:=lgwl_open(path)
 if open_status!=.Ok {testing.expect(t,false,"LGWL01 initializes a durable delta log");return}
 key:=transmute([]u8)string("document/1")
 p0:=transmute([]u8)string("insert")
 p1:=transmute([]u8)string("replace")
 s0,e0:=lgwl_append(&store,1,key,p0)
 s1,e1:=lgwl_append(&store,2,key,p1)
 lgwl_close(&store)
 acc:=LGWL_Test_Accumulator{}
 count,replay_status:=lgwl_replay(path,a007_collect_wal,rawptr(&acc))
 testing.expect(t,e0==.Ok&&e1==.Ok&&s0==0&&s1==1&&count==2&&replay_status==.Ok,"two flushed WAL frames replay in order")
 testing.expect(t,acc.count==2&&acc.last_sequence==1&&acc.last_operation==2&&acc.payload_ok,"replay exposes the exact final frame without materializing the whole log")
	snapshot_path:="G:/looking-glass-db-a008-target/a007-wal-checkpoint.lgdb01"
	_=os.remove(snapshot_path)
	state:=transmute([]u8)string("compacted current state")
	sections:=[1]LGDB_Section_Input{{section_id=9,bytes=state}}
	compacted,compact_status:=lgwl_compact_snapshot(path,snapshot_path,sections[:])
	reopened,reopen_status:=lgwl_open(path)
	testing.expect(t,compact_status==.Ok&&compacted==2&&reopen_status==.Ok&&reopened.next_sequence==2&&reopened.generation==1,"streaming compaction publishes a checkpoint and preserves the next WAL sequence")
	if reopen_status==.Ok do lgwl_close(&reopened)
	checkpoint:[8]u8
	checkpoint_n,checkpoint_status:=lgdb01_read_verified(snapshot_path,0,checkpoint[:])
	checkpoint_sequence:=lgwl_get64(checkpoint[:],0)
	zero_acc:=LGWL_Test_Accumulator{}
	remaining,remaining_status:=lgwl_replay(path,a007_collect_wal,rawptr(&zero_acc))
	testing.expect(t,checkpoint_status==.Ok&&checkpoint_n==8&&checkpoint_sequence==2&&remaining==0&&remaining_status==.Ok,"snapshot carries a verified replay watermark and compacted WAL has no old frames")
 _=os.remove(path)
	_=os.remove(snapshot_path)
}

LGWL_Test_Accumulator :: struct {count:u64,last_sequence:u64,last_operation:u32,payload_ok:bool}
a007_collect_wal :: proc(frame:^LGWL_Frame,user:rawptr)->bool{
 acc:=(^LGWL_Test_Accumulator)(user)
 acc.count+=1;acc.last_sequence=frame.sequence;acc.last_operation=frame.operation
 acc.payload_ok=string(frame.payload)=="replace"
 return true
}

@(test)
a007_budget_gate_repeated_edits_and_warm_reads :: proc(t:^testing.T){
 path:="G:/looking-glass-db-a008-target/a007-gate-cold.lgcs01"
 wal_path:="G:/looking-glass-db-a008-target/a007-gate.wal"
 raw:=transmute([]u8)string("warm stable query text with enough data for the cold span reader.")
	_=os.remove(path);_=os.remove(wal_path)
 writer,ws:=cold_span_store_create(path,64,64)
 if ws!=.Ok {testing.expect(t,false,"create bounded store for allocator gate");return}
 coord,as:=cold_span_store_append(&writer,raw);fs:=cold_span_store_finalize(&writer);cold_span_store_close(&writer)
 if as!=.Ok||fs!=.Ok {testing.expect(t,false,"seed cold store");return}
 budget:Budgeted_Tracking_Allocator
 budgeted_tracking_allocator_init(&budget,4*1024*1024)
 alloc:=budgeted_tracking_allocator(&budget)
 reader,rs:=cold_span_store_open(path,64,alloc)
 if rs!=.Ok {testing.expect(t,false,"open cold cache under hard budget");return}
 content:=content_dedup_store_init(alloc)
 wal,we:=lgwl_open(wal_path,alloc)
 if we!=.Ok {testing.expect(t,false,"open WAL under hard budget");return}
 out:[16]u8
 _,first_read:=cold_span_read_verified(&reader,coord,0,8,out[:])
 steady:=budget.live_bytes
 edit_errors:=0
 key:=transmute([]u8)string("doc/steady")
 for i in 0..<100 {
  body:=[1]u8{u8(i)}
  _,_,_,bind_status:=content_dedup_bind(&content,"doc/steady",1,max(u64),u64(i+1),0,100,body[:],0,0)
  _,wal_status:=lgwl_append(&wal,3,key,body[:])
  if bind_status!=.Ok||wal_status!=.Ok do edit_errors+=1
 }
 allocs_before_queries:=budget.alloc_count
 query_errors:=0
 for _ in 0..<1000 {
  n,e:=cold_span_read_verified(&reader,coord,0,8,out[:])
  if e!=.Ok||n!=8 do query_errors+=1
 }
 warm_allocs:=budget.alloc_count-allocs_before_queries
 ratio:=f64(budget.peak_live_bytes)/max(1.0,f64(steady))
 testing.expect(t,first_read==.Ok&&edit_errors==0&&query_errors==0&&warm_allocs==0,"100 replacement/WAL edits and 1,000 warm reads complete with zero query allocations")
 testing.expect(t,ratio<=1.05&&reader.lru_peak_bytes<=reader.lru_cap_bytes&&budget.live_bytes<=budget.cap_bytes,"tracked peak stays within 1.05x steady and the cache and allocator caps hold")
 testing.expect(t,budget.bad_free_count==0&&budget.denied_count==0,"budget allocator reports no bad frees or denied in-budget allocations")
 peak_live:=budget.peak_live_bytes
 lru_peak,lru_cap:=reader.lru_peak_bytes,reader.lru_cap_bytes
 lgwl_close(&wal);content_dedup_store_destroy(&content);cold_span_store_close(&reader)
 testing.expect(t,budget.live_bytes==0,"all tracked store, cache, and WAL allocations are released")
 fmt.printf("A007 memory gate bytes: edits=100 queries=1000 steady=%d peak=%d warm_allocations=%d edit_errors=%d query_errors=%d denied=%d bad_frees=%d live_after_cleanup=%d allocator_cap=%d lru_peak=%d lru_cap=%d\n",
  steady,peak_live,warm_allocs,edit_errors,query_errors,budget.denied_count,budget.bad_free_count,budget.live_bytes,budget.cap_bytes,lru_peak,lru_cap)
	_=os.remove(path);_=os.remove(wal_path)
}

@(test)
a007_lgwl01_corruption_fails_closed :: proc(t:^testing.T){
	path:="G:/looking-glass-db-a008-target/a007-corrupt-frame.wal"
	_=os.remove(path)
	store,open_status:=lgwl_open(path)
	if open_status!=.Ok {testing.expect(t,false,"open WAL for tamper control");return}
	key:=transmute([]u8)string("k")
	payload:=transmute([]u8)string("value")
	_,append_status:=lgwl_append(&store,9,key,payload)
	lgwl_close(&store)
	wide:[2048]u16;wp:=cold_path_wide(path,wide[:])
	h:=windows.CreateFileW(wp,windows.GENERIC_WRITE,windows.FILE_SHARE_READ,nil,windows.OPEN_EXISTING,windows.FILE_ATTRIBUTE_NORMAL,nil)
	tampered:=false
	if h!=nil&&h!=windows.INVALID_HANDLE_VALUE {
		pos:windows.LARGE_INTEGER=cast(windows.LARGE_INTEGER)u64(LGWL_HEADER_BYTES+LGWL_FRAME_HEADER_BYTES+1)
		byte:=[1]u8{'X'};wrote:windows.DWORD
		tampered=bool(windows.SetFilePointerEx(h,pos,nil,windows.FILE_BEGIN))&&bool(windows.WriteFile(h,raw_data(byte[:]),1,&wrote,nil))&&wrote==1
		windows.CloseHandle(h)
	}
	acc:=LGWL_Test_Accumulator{}
	frames,replay_status:=lgwl_replay(path,a007_collect_wal,rawptr(&acc))
	testing.expect(t,append_status==.Ok&&tampered&&frames==0&&replay_status==.Bad_Frame,"WAL payload corruption is rejected before callback exposure")
	_=os.remove(path)
}

@(test)
a007_h0_content_addressed_persistence_smoke :: proc(t:^testing.T){
	base:="G:/looking-glass-db-a008-target"
	index_path:=fmt.tprintf("%s/index.lgdb01",base)
	cold_path:=fmt.tprintf("%s/spans.lgcs01",base)
	wal_path:=fmt.tprintf("%s/delta.lgwl01",base)
	_=os.remove(index_path);_=os.remove(cold_path);_=os.remove(fmt.tprintf("%s.building",cold_path));_=os.remove(wal_path);_=os.remove(fmt.tprintf("%s.compact.tmp",wal_path))
	spans:=[2]Graptor_H0_Span{
		{span_id="copy-a",doc_id="doc-a",text="Copper Flask cools beside Valve.",numeric_id=1},
		{span_id="copy-b",doc_id="doc-b",text="Copper Flask cools beside Valve.",numeric_id=1},
	}
	index,index_status:=graptor_build_index(spans[:])
	defer graptor_index_destroy(&index)
	crosswalk,crosswalk_status:=a006_crosswalk_build(spans[:],&index)
	defer delete(crosswalk)
	vectors:=make([]f32,2*SEMANTIC_DIM,context.temp_allocator)
	defer delete(vectors,context.temp_allocator)
	for i in 0..<SEMANTIC_DIM do vectors[i]=f32(i+1)/1000
	copy(vectors[SEMANTIC_DIM:],vectors[:SEMANTIC_DIM])
	result:=a007_persist_h0(spans[:],&index,crosswalk,vectors[:],base)
	testing.expect(t,index_status==.Ok&&crosswalk_status==.Ok&&result.status==.Ok,"H0 persistence composes dedup, cold text, LGDB snapshot and compacted WAL")
	testing.expect(t,result.bindings==2&&result.unique_contents==1&&result.vector_rows==1&&result.cold_bytes==u64(len(spans[0].text)),"byte-identical spans share one content row, cold blob and vector row")
	testing.expect(t,result.warm_reopen_bitwise_parity&&result.warm_reopen_sections==7&&result.warm_reopen_bytes==result.snapshot_bytes,"all seven reopened LGDB01 sections match their serialized bytes without rebuilding the graph")
	watermark:[8]u8
	n,db_status:=lgdb01_read_verified(index_path,0,watermark[:])
	stored_sequence:=lgwl_get64(watermark[:],0)
	cold,cs:=cold_span_store_open(cold_path,16*1024)
	cold_verified:=false
	if cs==.Ok&&len(cold.entries)>0{out:[128]u8;coord:=Cold_Span_Coord{start_chunk=0,byte_len=u64(cold.entries[0].payload_len)};count,e:=cold_span_read_verified(&cold,coord,0,coord.byte_len,out[:]);cold_verified=e==.Ok&&count==len(spans[0].text);cold_span_store_close(&cold)}
	testing.expect(t,n==8&&db_status==.Ok&&stored_sequence==1&&cs==.Ok&&cold_verified,"persisted checkpoint and cold bytes reopen with integrity checks")
	_=os.remove(index_path);_=os.remove(cold_path);_=os.remove(wal_path)
}

