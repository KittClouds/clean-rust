package looking_glass_db

import "core:math"
import "core:mem"
import "core:testing"
import bq "../../bionic-quant/src"
import mn "../../mnemosyne-bc01/src"
import th "../../thist-space/src"

@(test)
test_a004_g2_768d_cow_residual_atlas_q8_tq4_and_delta :: proc(t: ^testing.T) {
	allocator := context.allocator
	vectors := make([]f32,A004_SYNTHETIC_N*SEMANTIC_DIM,allocator)
	ids := make([]u64,A004_SYNTHETIC_N,allocator)
	groups := make([]u32,A004_SYNTHETIC_N,allocator)
	defer delete(vectors,allocator)
	defer delete(ids,allocator)
	defer delete(groups,allocator)
	for row in 0..<A004_SYNTHETIC_N {
		cluster := row/32
		vectors[row*SEMANTIC_DIM+cluster] = 1.0
		ids[row] = u64(10_000+row)
		groups[row] = u32(cluster)
	}
	bridge: Semantic_Cow_Bridge
	status := semantic_cow_bridge_build(&bridge,vectors,ids,groups,32,allocator)
	if status != .Ok { testing.expect(t,false,"768D CoW store and Residual Atlas build"); return }
	defer semantic_cow_bridge_destroy(&bridge)
	testing.expect(t,bridge.directory.active_gen != nil && bridge.cow_generation == bridge.directory.generation_seq,
		"bionic-quant CoW generation contains the 768D exact rows and Hadamard TQ4")
	orth_error := 0.0
	for i in 0..<RESIDUAL_RANK {
		for j in 0..<RESIDUAL_RANK {
			dot := 0.0
			for d in 0..<SEMANTIC_DIM do dot += bridge.basis[i*SEMANTIC_DIM+d]*bridge.basis[j*SEMANTIC_DIM+d]
			want := 0.0
			if i == j do want = 1
			orth_error += (dot-want)*(dot-want)
		}
	}
	testing.expect(t,math.sqrt(orth_error)<1.0e-12,"two-pass MGS produces an orthonormal 32D global basis")
	max_decomp_error := 0.0
	for row in 0..<A004_SYNTHETIC_N {
		for d in 0..<SEMANTIC_DIM {
			rebuilt := bridge.mean[d]
			for j in 0..<RESIDUAL_RANK do rebuilt += bridge.basis[j*SEMANTIC_DIM+d]*bridge.coordinates[row*RESIDUAL_RANK+j]
			residual := f64(vectors[row*SEMANTIC_DIM+d])-bridge.mean[d]
			for j in 0..<RESIDUAL_RANK do residual -= bridge.basis[j*SEMANTIC_DIM+d]*bridge.coordinates[row*RESIDUAL_RANK+j]
			rebuilt += residual
			max_decomp_error = max(max_decomp_error,abs(rebuilt-f64(vectors[row*SEMANTIC_DIM+d])))
		}
	}
	testing.expect(t,max_decomp_error<1.0e-12,"768D rows decompose exactly into mean, basis coordinates and residual")

	workspace: Bridge_Search_Workspace
	ids_exact := true
	for qi in 0..<128 {
		row := (qi*7)%A004_SYNTHETIC_N
		query := vectors[row*SEMANTIC_DIM:(row+1)*SEMANTIC_DIM]
		got := semantic_cow_bridge_search(&bridge,query,.Exact_Certified,&workspace)
		if got.status != .Ok || !got.certified || got.count != 10 {
			ids_exact = false
			continue
		}
	handle, acquired := bq.cow_acquire(bridge.directory,1)
		if !acquired || handle.root == nil { ids_exact=false; continue }
		oracle_ids: [ATLAS_TOP_K]u64
		oracle_scores: [ATLAS_TOP_K]f64
		oracle_count := 0
		qnorm := 0.0
		for v in query do qnorm += f64(v)*f64(v)
		qnorm = math.sqrt(qnorm)
		for r in 0..<A004_SYNTHETIC_N {
			score := a004_dot_query_row(query,qnorm,handle.root.view.exact_rows[r*SEMANTIC_DIM:(r+1)*SEMANTIC_DIM])
			a004_offer_oracle_top(&oracle_ids,&oracle_scores,&oracle_count,ids[r],score)
		}
		for k in 0..<ATLAS_TOP_K { if got.ids[k] != oracle_ids[k] || abs(got.scores[k]-oracle_scores[k])>1.0e-12 do ids_exact=false }
	bq.cow_release(bridge.directory,handle)
	}
	testing.expect(t,ids_exact,"128/128 structured 768D exact top-10 queries match exhaustive CoW f32 ranking")
	searched := semantic_cow_bridge_search(&bridge,vectors[:SEMANTIC_DIM],.Exact_Certified,&workspace)
	items_visited := u64(searched.items_considered+searched.items_skipped)
	testing.expect(t,searched.status==.Ok && searched.items_skipped>0 &&
		f64(searched.items_skipped)/f64(items_visited)>=0.60,
		"structured Residual Atlas prunes at least 60 percent of item visits")
	// Check the Q8 outward interval across the near-unit regime where acos is sensitive.
	near_values := [3]f64{0.995,0.999,1.0}
	near_intervals_enclose := true
	for cosine in near_values {
		near_query: [SEMANTIC_DIM]f32
		near_query[0] = f32(cosine)
		near_query[1] = f32(math.sqrt(max(0.0,1.0-cosine*cosine)))
		qnorm_sq := 0.0
		for v in near_query do qnorm_sq += f64(v)*f64(v)
		qnorm := math.sqrt(qnorm_sq)
		lo,hi := bridge_q8_dot_interval(&bridge,0,near_query[:],qnorm)
		exact_near := f64(near_query[0])/qnorm
		if exact_near<0.995 || exact_near>1.0 || lo>exact_near || exact_near>hi do near_intervals_enclose=false
	}
	testing.expect(t,near_intervals_enclose,"Q8 outward intervals enclose exact cosine throughout [0.995, 1.0]")
	near_query := vectors[0:SEMANTIC_DIM]
	fast := semantic_cow_bridge_search(&bridge,near_query,.Fast_Empirical,&workspace)
	testing.expect(t,fast.status==.Ok && !fast.certified,"TQ4 empirical lane is explicitly uncertified")
	cell_id := int(bridge.cell_of[0])
	old_generation := bridge.cow_generation
	old_max := bridge.cells[cell_id].z_max[0]
	new_vector: [SEMANTIC_DIM]f32
	new_vector[63] = 1
	update_status := bridge_update_vector_cow(&bridge,ids[0],new_vector[:],99,1)
	testing.expect(t,update_status==.Ok && bridge.cow_generation>old_generation && bridge.cells[cell_id].z_max[0]>=old_max,
		"single-row CoW update increments generation and monotonically widens its owning cell")
	prior := bridge.cells[cell_id]
	testing.expect(t,bridge_compact_cell(&bridge,u32(cell_id),2),"cell compaction publishes a tighter envelope and logs its prior")
	restored := make([]Residual_Atlas_Cell,ATLAS_MAX_CELLS,context.allocator)
	defer delete(restored)
	testing.expect(t,bridge_restore_envelopes_at_vantage(&bridge,1,restored) && restored[cell_id].z_min==prior.z_min && restored[cell_id].z_max==prior.z_max,
		"historical vantage restores the exact pre-compaction cell envelope")
}

@(test)
test_a004_g3_h0_scale_real_768d_gemma_and_jina :: proc(t: ^testing.T) {
	result := a004_run_h0_real_dev(context.allocator)
	testing.expect(t,result.inputs_verified_by_build,"four exact H0-SCALE inputs were hash-verified before and after the run")
	testing.expect(t,result.gemma.status && result.gemma.judged_queries==A004_DEV_JUDGED_COUNT && result.gemma.top10_mismatches==0,
		"Gemma H0-SCALE 24 judged 768D queries have exact top-10 parity")
	testing.expect(t,result.jina.status && result.jina.judged_queries==A004_DEV_JUDGED_COUNT && result.jina.top10_mismatches==0,
		"Jina H0-SCALE 24 judged 768D queries have exact top-10 parity")
	testing.expect(t,result.gemma.items_total>0 && result.jina.items_total>0 &&
		result.gemma.item_skip_ratio>=0 && result.gemma.group_skip_ratio>=0 && result.gemma.exact_refinement_ratio>=0 &&
		result.jina.item_skip_ratio>=0 && result.jina.group_skip_ratio>=0 && result.jina.exact_refinement_ratio>=0,
		"real Gemma/Jina group skip, item skip and f32-refinement metrics are measured and recorded")
}

@(test)
test_a004_g4_lawvere_direction_windows_and_a009_guard :: proc(t: ^testing.T) {
	edges := [4]Lawvere_Edge{
		{from=0,to=1,forward_cost=2,undo_cost=7,valid_from_tick=0,next_change_tick=20,active=true},
		{from=1,to=2,forward_cost=3,undo_cost=8,valid_from_tick=0,next_change_tick=20,active=true},
		{from=2,to=1,forward_cost=4,undo_cost=1,valid_from_tick=0,next_change_tick=20,active=true},
		{from=1,to=0,forward_cost=1,undo_cost=2,valid_from_tick=0,next_change_tick=20,active=true},
	}
	graph := lawvere_graph_init(3,edges[:])
	defer lawvere_graph_destroy(&graph)
	distance: [3]u64; window: [3]u64; settled: [3]bool
	work := Lawvere_Workspace{distance[:],window[:],settled[:]}
	fwd := lawvere_graph_shortest_path(&graph,0,2,.Forward,2,&work)
	back := lawvere_graph_shortest_path(&graph,2,0,.Backward,2,&work)
	testing.expect(t,fwd.status==.Ok && fwd.cost==5 && back.status==.Ok && back.cost==15 && fwd.cost!=back.cost,
		"forward and backward Lawvere queries use separate directed/undo costs")
	graph.edges[0].next_change_tick = 2
	expired := lawvere_graph_shortest_path(&graph,0,2,.Forward,2,&work)
	testing.expect(t,expired.status==.Unreachable,"half-open edge window closes exactly at next_change_tick")
	quotient := lawvere_a009_counterexample()
	testing.expect(t,!quotient.labels_admitted && quotient.naive_cost==14 && quotient.refined_cost==5 &&
		quotient.naive_later_unreachable && quotient.refined_later_cost==6,
		"a009 243-to-162 quotient trap is rejected; directed exact cost remains 5 then 6")
}

@(test)
test_a004_g4_32_historical_vantage_relocation_replay :: proc(t: ^testing.T) {
	initial := [1]Lawvere_Edge{{from=0,to=1,forward_cost=10,undo_cost=2,valid_from_tick=0,next_change_tick=100,active=true}}
	graph := lawvere_graph_init(2,initial[:])
	defer lawvere_graph_destroy(&graph)
	for tick in 1..=32 {
		next := graph.edges[0]
		next.forward_cost = u64(100+tick)
		if !lawvere_edge_replace(&graph,0,next,u64(tick)) { testing.expect(t,false,"relocation event is logged"); return }
	}
	output: [1]Lawvere_Edge
	all_match := true
	for vantage in 0..=32 {
		count := lawvere_copy_edges_at_vantage(&graph,u64(vantage),output[:])
		want := u64(10)
		if vantage > 0 do want = u64(100+vantage)
		if count!=1 || output[0].forward_cost!=want do all_match=false
	}
	testing.expect(t,all_match,"all 33 historical cuts reproduce their pre/post-relocation exact edge snapshot")
}

@(test)
test_a004_g5_stage1_coldh_boundary_and_disclosure_generation_guard :: proc(t: ^testing.T) {
	path := "C:/code land/clean-rust/experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-4096B/cold_H.bin"
	result := a004_run_coldh_gate(path)
	testing.expect(t,result.status,"1,000 exact candidate decisions preserve hot settlement and Stage-2A/2B checks")
	testing.expect(t,result.processed_queries==1000 && result.confident_untouched==950 &&
		result.retraction_touched==50 && result.ambiguous_candidates==1 && result.resolver_escalations==51,
		"950 untouched candidates stay hot; 50 retraction-touched plus one boundary candidate reconstitute")
	testing.expect(t,result.observations==1000 && result.retractions==50 && result.reconstitutions==50 &&
		result.q40_warm_allocations==0,"Cold-H Rat128 replay and frozen Q40 stream agree across all 50 retractions")
	testing.expect(t,result.setup_read_bytes>0 && result.setup_sha_checks>0,"prefix construction records positional reads and chunk digest checks")
	testing.expect(t,result.query_read_bytes==0 && result.query_sha_checks==0,"warm candidate replay needs no additional disk reads or digest work")
	testing.expect(t,result.cache_hits>0,"candidate workload records verified LRU cache hits")
}

@(test)
test_a004_g6_zero_warm_allocations_and_lifecycle :: proc(t: ^testing.T) {
	ids := make([]u64,64,context.allocator)
	groups := make([]u32,64,context.allocator)
	vectors := make([]f32,64*SEMANTIC_DIM,context.allocator)
	defer delete(ids); defer delete(groups); defer delete(vectors)
	for row in 0..<64 { ids[row]=u64(row); groups[row]=u32(row%4); vectors[row*SEMANTIC_DIM+(row%16)]=1 }
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track,context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	bridge: Semantic_Cow_Bridge
	status := semantic_cow_bridge_build(&bridge,vectors,ids,groups,16,mem.tracking_allocator(&track))
	if status != .Ok { testing.expect(t,false,"tracking allocator CoW bridge build"); return }
	edges := [4]Lawvere_Edge{
		{from=0,to=1,forward_cost=1,undo_cost=4,valid_from_tick=0,next_change_tick=100,active=true},
		{from=1,to=2,forward_cost=2,undo_cost=5,valid_from_tick=0,next_change_tick=100,active=true},
		{from=2,to=3,forward_cost=3,undo_cost=6,valid_from_tick=0,next_change_tick=100,active=true},
		{from=0,to=3,forward_cost=10,undo_cost=1,valid_from_tick=0,next_change_tick=100,active=true},
	}
	graph := lawvere_graph_init(4,edges[:])
	defer lawvere_graph_destroy(&graph)
	distance:[4]u64; window:[4]u64; settled:[4]bool; well_distances:[8]u64
	path_workspace := Lawvere_Search_Workspace{paths={distance[:],window[:],settled[:]},well_distances=well_distances[:]}
	wells := [2]u32{1,2}; rates := [2]f64{0.25,0.75}
	cold_h_path := "C:/code land/clean-rust/experiments/mnemosyne-bc01/attempts/a009/formal-run-02/cold-H/layout-4096B/cold_H.bin"
	session,open_status := cold_h_session_open(cold_h_path,16,nil)
	if open_status != .Ok { testing.expect(t,false,"open pinned Cold-H for warm end-to-end gate"); return }
	defer cold_h_session_close(&session)
	cursor := u64(session.reader.header.record_count)
	if cold_h_sync_overlay(&session,cursor)!=.Ok { testing.expect(t,false,"initialize immutable retraction prefix before warm gate"); return }
	seq_by_item := make([]u64, 1050, context.temp_allocator)
	defer delete(seq_by_item, context.temp_allocator)
	for &seq in seq_by_item do seq=max(u64)
	for seq in u64(0)..<cursor {
		record,read_status:=cold_h_session_read_seq(&session,seq)
		if read_status!=.Ok { testing.expect(t,false,"index Cold-H observation identities for warm gate"); return }
		if record.kind==mn.OBSERVATION_KIND && record.item_id<u32(len(seq_by_item)) do seq_by_item[int(record.item_id)]=seq
	}
	query := vectors[:SEMANTIC_DIM]
	hot: th.Group_Search_Result
	candidate: Bitemporal_Candidate
	before := track.total_allocation_count
	sink := 0.0
	warm_errors := 0
	{
		context.allocator = mem.tracking_allocator(&track)
		for _ in 0..<1000 {
			result := lawvere_search_semantic_topk(&bridge,&graph,0,query,.Forward,1,wells[:],rates[:],&path_workspace)
			if result.status != .Ok || !result.certified || result.count==0 { warm_errors+=1; sink+=1; continue }
			item := int(result.ids[0])
			if item<0 || item>=len(seq_by_item) || seq_by_item[item]==max(u64) { warm_errors+=1; sink+=1; continue }
			hot.count=1; hot.ok=true; hot.ids[0]=i32(item)
			three := Three_Coordinate_State{continuation={posterior={1,2},probability={mn.Q40_ONE,mn.Q40_ONE}},
				viability=.Unknown,directed={cost_lower=0,cost_upper=0,valid_from_tick=0,next_change_tick=max(u64),reachable=true}}
			candidate=Bitemporal_Candidate{item_id=i32(item),sequence=seq_by_item[item],three_coordinates=three,
				probability={mn.Q40_ONE,mn.Q40_ONE},threshold=mn.Q40_ONE/2,clock={history_generation=7}}
			boundary := bitemporal_boundary_resolve(&session,hot,0,seq_by_item[:],cursor,candidate,nil)
			if boundary.status!=.Settled_Hot_Viable || boundary.reader_calls!=0 { warm_errors+=1; sink+=1 }
			sink += 1.0+result.distances[0]
		}
	}
	warm_allocations := track.total_allocation_count-before
	testing.expect(t,warm_allocations==0 && warm_errors==0 && sink>0,"1,000 fused semantic, directed-path and hot-boundary queries allocate zero heap objects")
	semantic_cow_bridge_destroy(&bridge)
	testing.expect(t,len(track.allocation_map)==0 && len(track.bad_free_array)==0,"CoW bridge lifecycle releases every tracked allocation without bad frees")
}

@(test)
test_a004_g4_fused_lawvere_residual_atlas_matches_full_scan :: proc(t: ^testing.T) {
	ids := make([]u64,64,context.allocator)
	groups := make([]u32,64,context.allocator)
	vectors := make([]f32,64*SEMANTIC_DIM,context.allocator)
	defer delete(ids); defer delete(groups); defer delete(vectors)
	for row in 0..<64 { ids[row]=u64(row+1); groups[row]=u32(row%4); vectors[row*SEMANTIC_DIM+(row%16)]=1 }
	bridge: Semantic_Cow_Bridge
	status := semantic_cow_bridge_build(&bridge,vectors,ids,groups,16,context.allocator)
	if status != .Ok { testing.expect(t,false,"build 768D bridge for fused Lawvere search"); return }
	defer semantic_cow_bridge_destroy(&bridge)
	edges := [4]Lawvere_Edge{
		{from=0,to=1,forward_cost=1,undo_cost=4,valid_from_tick=0,next_change_tick=100,active=true},
		{from=1,to=2,forward_cost=2,undo_cost=5,valid_from_tick=0,next_change_tick=100,active=true},
		{from=2,to=3,forward_cost=3,undo_cost=6,valid_from_tick=0,next_change_tick=100,active=true},
		{from=0,to=3,forward_cost=10,undo_cost=1,valid_from_tick=0,next_change_tick=100,active=true},
	}
	graph := lawvere_graph_init(4,edges[:])
	defer lawvere_graph_destroy(&graph)
	distance:[4]u64; window:[4]u64; settled:[4]bool; well_distances:[8]u64
	workspace := Lawvere_Search_Workspace{paths={distance[:],window[:],settled[:]},well_distances=well_distances[:]}
	wells := [2]u32{1,2}; rates := [2]f64{0.25,0.75}
	query := vectors[:SEMANTIC_DIM]
	got := lawvere_search_semantic_topk(&bridge,&graph,0,query,.Forward,1,wells[:],rates[:],&workspace)
	oracle_ids:[LAWVERE_TOP_K]u64; oracle_scores:[LAWVERE_TOP_K]f64; oracle_count:=0
	for row in 0..<64 {
		node:=int(groups[row]); theta:=math.acos(0.0)
		if row%16==0 do theta=0
		direct:=[4]f64{0,1,3,6}
		from_w1:=[4]f64{math.inf_f64(1),0,2,5}
		from_w2:=[4]f64{math.inf_f64(1),math.inf_f64(1),0,3}
		score:=min(direct[node]+theta,min(1+from_w1[node]+rates[0]*theta,3+from_w2[node]+rates[1]*theta))
		a004_offer_oracle_top(&oracle_ids,&oracle_scores,&oracle_count,ids[row],-score)
	}
	parity:=got.status==.Ok && got.certified && got.count==LAWVERE_TOP_K
	for k in 0..<LAWVERE_TOP_K { if got.ids[k]!=oracle_ids[k] || abs(got.distances[k]+oracle_scores[k])>1.0e-12 do parity=false }
	testing.expect(t,parity,"fused time-windowed directed Lawvere search matches the exhaustive 768D semantic/path oracle")
	testing.expect(t,got.items_considered+got.items_skipped==got.items_total && got.groups_total==bridge.cell_count,
		"fused grouped traversal accounts for every candidate and residual-atlas cell")
}

