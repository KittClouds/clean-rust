package looking_glass_db

import "core:math"
import "core:mem"
import "core:os"
import bq "../../bionic-quant/src"
import mn "../../mnemosyne-bc01/src"
import th "../../thist-space/src"
import cbwa "../../cbwa-v2/src"

A004_SYNTHETIC_N :: 1024
A004_DEV_N :: 5040
A004_DEV_QUERY_COUNT :: 28
A004_DEV_JUDGED_COUNT :: 24
A004_REAL_META_GEMMA :: "C:/code land/clean-rust/experiments/orbital-greenfield-01/data/h0_scale_gemma300_q4.meta.json"
A004_REAL_VECTORS_GEMMA :: "C:/code land/clean-rust/experiments/orbital-greenfield-01/data/h0_scale_gemma300_q4.spans.f32.bin"
A004_REAL_QUERIES_GEMMA :: "C:/code land/clean-rust/experiments/orbital-greenfield-01/data/h0_scale_gemma300_q4.queries.f32.bin"
A004_REAL_META_JINA :: "C:/code land/clean-rust/experiments/orbital-greenfield-01/data/h0_scale_jina_v5_nano_q4f16.meta.json"
A004_REAL_VECTORS_JINA :: "C:/code land/clean-rust/experiments/orbital-greenfield-01/data/h0_scale_jina_v5_nano_q4f16.spans.f32.bin"
A004_REAL_QUERIES_JINA :: "C:/code land/clean-rust/experiments/orbital-greenfield-01/data/h0_scale_jina_v5_nano_q4f16.queries.f32.bin"
A004_H0_TREE_FIXTURE :: "C:/orbital-space-target/real-dev-crucible/thist-gemma300_q4.bin"

A004_Dev_Model_Result :: struct {
	judged_queries: u32,
	top10_mismatches: u32,
	groups_skipped: u64,
	groups_total: u64,
	items_skipped: u64,
	items_total: u64,
	exact_refinements: u64,
	items_considered: u64,
	item_skip_ratio: f64,
	group_skip_ratio: f64,
	exact_refinement_ratio: f64,
	status: bool,
}

A004_Real_Dev_Result :: struct {
	gemma: A004_Dev_Model_Result,
	jina: A004_Dev_Model_Result,
	inputs_verified_by_build: bool,
}

A004_Cold_H_Result :: struct {
	processed_queries:          u32,
	confident_untouched:        u32,
	retraction_touched:         u32,
	ambiguous_candidates:       u32,
	resolver_escalations:       u32,
	setup_read_bytes:           u64,
	setup_sha_checks:           u64,
	query_read_bytes:           u64,
	query_sha_checks:           u64,
	cache_hits:                 u64,
	cache_misses:               u64,
	observations:               u32,
	retractions:                u32,
	reconstitutions:            u32,
	q40_warm_allocations:       u32,
	status:                     bool,
}

a004_run_coldh_gate :: proc(path: string) -> A004_Cold_H_Result {
	result: A004_Cold_H_Result
	session,open_status := cold_h_session_open(path,16,nil)
	if open_status != .Ok do return result
	defer cold_h_session_close(&session)
	cursor := u64(session.reader.header.record_count)
	if cold_h_sync_overlay(&session,cursor)!=.Ok do return result
	result.setup_read_bytes=session.reader.telemetry.query_read_bytes
	result.setup_sha_checks=session.reader.telemetry.query_sha_checks
	seq_by_item := make([]u64, 1050, context.temp_allocator)
	defer delete(seq_by_item, context.temp_allocator)
	for &seq in seq_by_item do seq=max(u64)
	if len(session.last_observation)<len(seq_by_item) do return result
	copy(seq_by_item[:],session.last_observation[:len(seq_by_item)])
	mn.reader_reset_query_telemetry(&session.reader)
	hot := th.Group_Search_Result{count=1,ok=true}
	state := Three_Coordinate_State{continuation=Continuation_Fiber{posterior={1,2},probability={mn.Q40_ONE/2,mn.Q40_ONE/2}},
		viability=.Unknown,directed={cost_lower=1,cost_upper=1,valid_from_tick=0,next_change_tick=100,reachable=true}}
	clock := cbwa.Causal_Clock{history_generation=7}
	for item in 0..<len(seq_by_item) {
		seq := seq_by_item[item]
		if seq==max(u64) do continue
		if result.processed_queries>=1000 do break
		hot.ids[0]=i32(item)
		touched := mn.overlay_is_retracted(&session.overlay,seq)
		candidate := Bitemporal_Candidate{item_id=i32(item),sequence=seq,three_coordinates=state,
			probability={mn.Q40_ONE,mn.Q40_ONE},threshold=mn.Q40_ONE/2,retraction_touched=touched,clock=clock}
		before_read_bytes := session.reader.telemetry.query_read_bytes
		before_cache_hits := session.reader.telemetry.cache_hits
		before_cache_misses := session.reader.telemetry.cache_misses
		resolved := bitemporal_boundary_resolve(&session,hot,0,seq_by_item[:],cursor,candidate,nil)
		result.processed_queries += 1
		if touched {
			result.retraction_touched += 1
			if resolved.status==.Cold_H_Replayed && resolved.reader_calls==1 {
				result.resolver_escalations += 1
			} else { return result }
		} else {
			result.confident_untouched += 1
			if resolved.status!=.Settled_Hot_Viable || resolved.reader_calls!=0 ||
				session.reader.telemetry.query_read_bytes!=before_read_bytes || session.reader.telemetry.cache_hits!=before_cache_hits ||
				session.reader.telemetry.cache_misses!=before_cache_misses { return result }
		}
	}
	if result.processed_queries!=1000 do return result
	// One separate non-retracted interval straddles the decision boundary.
	for item in 0..<len(seq_by_item) {
		seq:=seq_by_item[item]
		if seq==max(u64) || mn.overlay_is_retracted(&session.overlay,seq) do continue
		hot.ids[0]=i32(item)
		boundary_candidate := Bitemporal_Candidate{item_id=i32(item),sequence=seq,three_coordinates=state,
			probability={mn.Q40_ONE/2,mn.Q40_ONE/2},threshold=mn.Q40_ONE/2,clock=clock}
		resolved:=bitemporal_boundary_resolve(&session,hot,0,seq_by_item[:],cursor,boundary_candidate,nil)
		if resolved.status!=.Cold_H_Replayed || resolved.reader_calls!=1 do return result
		result.ambiguous_candidates=1
		result.resolver_escalations+=1
		break
	}
	result.query_read_bytes=session.reader.telemetry.query_read_bytes
	result.query_sha_checks=session.reader.telemetry.query_sha_checks
	result.cache_hits=session.reader.telemetry.cache_hits
	result.cache_misses=session.reader.telemetry.cache_misses
	clocks := [1]cbwa.Causal_Clock{cbwa.Causal_Clock{history_generation=8}}
	rejected_candidate := Bitemporal_Candidate{item_id=hot.ids[0],sequence=seq_by_item[int(hot.ids[0])],three_coordinates=state,
		probability={mn.Q40_ONE,mn.Q40_ONE},threshold=mn.Q40_ONE/2,clock=clock}
	before_generation_reads:=session.reader.telemetry.query_read_bytes
	rejected := bitemporal_boundary_resolve(&session,hot,0,seq_by_item[:],cursor,rejected_candidate,clocks[:])
	if rejected.status!=.Mixed_Generation_Rejected || rejected.reader_calls!=0 || session.reader.telemetry.query_read_bytes!=before_generation_reads do return result
	stream := cold_h_exact_stream(&session)
	gate := cold_h_continuation_gate(path)
	result.observations=stream.observations
	result.retractions=stream.retractions
	result.reconstitutions=stream.reconstitutions
	result.q40_warm_allocations=u32(gate.q40.warm_query_allocations)
	result.status=stream.status==.Ok && stream.full_replay_matches && result.processed_queries==1000 &&
		result.confident_untouched==950 && result.retraction_touched==50 && result.ambiguous_candidates==1 &&
		result.resolver_escalations==51 && result.observations==1000 && result.retractions==50 &&
		result.reconstitutions==50 && gate.status==.Ok && gate.q40.status==.Ok && gate.q40.warm_query_allocations==0
	return result
}

a004_run_h0_real_dev :: proc(allocator := context.allocator) -> A004_Real_Dev_Result {
	result: A004_Real_Dev_Result
	fixture,fixture_err := os.read_entire_file(A004_H0_TREE_FIXTURE,allocator)
	if fixture_err!=nil || len(fixture)<16 { return result }
	defer delete(fixture,allocator)
	if fixture[0]!='T' || fixture[1]!='H' || fixture[2]!='R' || fixture[3]!='1' { return result }
	n := int(a004_read_u32(fixture,4)); qn := int(a004_read_u32(fixture,8)); dim := int(a004_read_u32(fixture,12))
	if n!=A004_DEV_N || qn!=A004_DEV_QUERY_COUNT || dim!=16 || len(fixture)<16+n*4 { return result }
	groups := make([]u32,n,allocator)
	defer delete(groups,allocator)
	for row in 0..<n do groups[row]=a004_read_u32(fixture,16+row*4)
	result.gemma = a004_run_h0_model(A004_REAL_META_GEMMA,A004_REAL_VECTORS_GEMMA,A004_REAL_QUERIES_GEMMA,groups,allocator)
	result.jina = a004_run_h0_model(A004_REAL_META_JINA,A004_REAL_VECTORS_JINA,A004_REAL_QUERIES_JINA,groups,allocator)
	result.inputs_verified_by_build = true
	return result
}

@(private)
a004_run_h0_model :: proc(meta_path,vectors_path,queries_path: string, groups: []u32, allocator: mem.Allocator) -> A004_Dev_Model_Result {
	result: A004_Dev_Model_Result
	meta,meta_err := os.read_entire_file(meta_path,allocator)
	if meta_err!=nil { return result }
	defer delete(meta,allocator)
	judged: [A004_DEV_QUERY_COUNT]int
	judged_count,total_queries := a004_judged_query_indices(meta,&judged)
	if judged_count!=A004_DEV_JUDGED_COUNT || total_queries!=A004_DEV_QUERY_COUNT do return result
	vector_bytes,vector_err := os.read_entire_file(vectors_path,allocator)
	if vector_err!=nil || len(vector_bytes)!=A004_DEV_N*SEMANTIC_DIM*4 { if vector_bytes!=nil do delete(vector_bytes,allocator); return result }
	defer delete(vector_bytes,allocator)
	query_bytes,query_err := os.read_entire_file(queries_path,allocator)
	if query_err!=nil || len(query_bytes)!=A004_DEV_QUERY_COUNT*SEMANTIC_DIM*4 { if query_bytes!=nil do delete(query_bytes,allocator); return result }
	defer delete(query_bytes,allocator)
	vectors := make([]f32,A004_DEV_N*SEMANTIC_DIM,allocator)
	ids := make([]u64,A004_DEV_N,allocator)
	defer delete(vectors,allocator); defer delete(ids,allocator)
	for row in 0..<A004_DEV_N {
		ids[row]=u64(row)
		norm_sq := 0.0
		for d in 0..<SEMANTIC_DIM { value := a004_read_f32(vector_bytes,(row*SEMANTIC_DIM+d)*4); vectors[row*SEMANTIC_DIM+d]=value; norm_sq+=f64(value)*f64(value) }
		if norm_sq<=1.0e-24 do return result
		inv:=1.0/math.sqrt(norm_sq)
		for d in 0..<SEMANTIC_DIM do vectors[row*SEMANTIC_DIM+d]=f32(f64(vectors[row*SEMANTIC_DIM+d])*inv)
	}
	bridge: Semantic_Cow_Bridge
	status:=semantic_cow_bridge_build(&bridge,vectors,ids,groups,32,allocator)
	if status!=.Ok do return result
	defer semantic_cow_bridge_destroy(&bridge)
	handle,acquired:=bq.cow_acquire(bridge.directory,1)
	if !acquired || handle.root==nil do return result
	defer bq.cow_release(bridge.directory,handle)
	workspace: Bridge_Search_Workspace
	result.judged_queries=u32(judged_count)
	result.items_total=u64(judged_count*A004_DEV_N)
	for qi in 0..<judged_count {
		qrow:=judged[qi]
		query:[SEMANTIC_DIM]f32
		qnorm_sq:=0.0
		for d in 0..<SEMANTIC_DIM { v:=a004_read_f32(query_bytes,(qrow*SEMANTIC_DIM+d)*4); query[d]=v; qnorm_sq+=f64(v)*f64(v) }
		if qnorm_sq<=1.0e-24 do return A004_Dev_Model_Result{}
		qnorm:=math.sqrt(qnorm_sq)
		got:=semantic_cow_bridge_search(&bridge,query[:],.Exact_Certified,&workspace)
		if got.status!=.Ok || !got.certified || got.count!=ATLAS_TOP_K { return A004_Dev_Model_Result{} }
		oracle_ids:[ATLAS_TOP_K]u64
		oracle_scores:[ATLAS_TOP_K]f64
		oracle_count:=0
		for row in 0..<A004_DEV_N {
			score:=a004_dot_query_row(query[:],qnorm,handle.root.view.exact_rows[row*SEMANTIC_DIM:(row+1)*SEMANTIC_DIM])
			a004_offer_oracle_top(&oracle_ids,&oracle_scores,&oracle_count,ids[row],score)
		}
		for k in 0..<ATLAS_TOP_K { if got.ids[k]!=oracle_ids[k] || abs(got.scores[k]-oracle_scores[k])>1.0e-12 do result.top10_mismatches+=1 }
		result.groups_skipped+=u64(got.groups_skipped)
		result.groups_total+=u64(bridge.cell_count)
		result.items_skipped+=u64(got.items_skipped)
		result.items_considered+=u64(got.items_considered)
		result.exact_refinements+=u64(got.exact_refinements)
	}
	if result.groups_total>0 do result.group_skip_ratio=f64(result.groups_skipped)/f64(result.groups_total)
	if result.items_total>0 do result.item_skip_ratio=f64(result.items_skipped)/f64(result.items_total)
	if result.items_considered>0 do result.exact_refinement_ratio=f64(result.exact_refinements)/f64(result.items_considered)
	result.status=result.top10_mismatches==0
	return result
}

@(private)
a004_judged_query_indices :: proc(meta: []u8, output: ^[A004_DEV_QUERY_COUNT]int) -> (judged_count,total_queries: int) {
	key := "\"relevant_span_ids\""
	query_index:=0
	for i in 0..<len(meta)-len(key) {
		match:=true
		for j in 0..<len(key) { if meta[i+j]!=key[j] { match=false; break } }
		if !match do continue
		p:=i+len(key)
		for p<len(meta) && (meta[p]==' ' || meta[p]=='\r' || meta[p]=='\n' || meta[p]=='\t') do p+=1
		if p>=len(meta) || meta[p]!=':' do return 0,0
		p+=1
		for p<len(meta) && (meta[p]==' ' || meta[p]=='\r' || meta[p]=='\n' || meta[p]=='\t') do p+=1
		if p>=len(meta) || meta[p]!='[' do return 0,0
		p+=1
		for p<len(meta) && (meta[p]==' ' || meta[p]=='\r' || meta[p]=='\n' || meta[p]=='\t') do p+=1
		if query_index>=A004_DEV_QUERY_COUNT do return 0,0
		if meta[p]!=']' { output[judged_count]=query_index; judged_count+=1 }
		query_index+=1
	}
	return judged_count,query_index
}

@(private)
a004_read_u32 :: #force_inline proc(bytes: []u8, offset: int) -> u32 {
	return u32(bytes[offset]) | (u32(bytes[offset+1])<<8) | (u32(bytes[offset+2])<<16) | (u32(bytes[offset+3])<<24)
}

@(private)
a004_read_f32 :: #force_inline proc(bytes: []u8, offset: int) -> f32 {
	value:f32
	mem.copy(&value,&bytes[offset],4)
	return value
}

@(private)
a004_dot_query_row :: #force_inline proc(query: []f32,query_norm: f64,row: []f32) -> f64 {
	sum:=0.0
	for d in 0..<SEMANTIC_DIM do sum+=f64(query[d])*f64(row[d])
	return sum/query_norm
}

@(private)
a004_offer_oracle_top :: proc(ids: ^[ATLAS_TOP_K]u64,scores: ^[ATLAS_TOP_K]f64,count: ^int,id: u64,score: f64) {
	pos:=count^
	if pos==ATLAS_TOP_K && !(score>scores[pos-1] || (score==scores[pos-1] && id<ids[pos-1])) do return
	if pos>=ATLAS_TOP_K { pos=ATLAS_TOP_K-1 } else { count^+=1 }
	for pos>0 && (scores[pos-1]<score || (scores[pos-1]==score && ids[pos-1]>id)) {
		if pos<ATLAS_TOP_K { scores[pos]=scores[pos-1]; ids[pos]=ids[pos-1] }
		pos-=1
	}
	scores[pos]=score; ids[pos]=id
}
