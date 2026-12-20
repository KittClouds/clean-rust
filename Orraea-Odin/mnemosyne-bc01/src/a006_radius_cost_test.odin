package mnemosyne_bc01

import "core:mem"
import "core:testing"
import cbwa "../../cbwa-v2/src"

@(test)
test_a006_radius_to_cost_tiers_and_tick_boundary :: proc(t:^testing.T) {
	profile:=A006_Radius_Profile{
		radius=cbwa.Irreversibility_Radius{undo_cost=5,undo_window_ticks=5},
		committed_tick=0,undo_cost_weight=2,safe_window_ticks=3,urgency_surcharge=7,undo_gated=true,
	}
	cost0,next0,ok0:=a006_compile_radius_edge(1,profile,0,100)
	if !testing.expect(t,ok0 && cost0==11 && next0==3,"open undo tier compiles exact weighted cost and first urgency boundary") do return
	cost3,next3,ok3:=a006_compile_radius_edge(1,profile,3,100)
	if !testing.expect(t,ok3 && cost3==18 && next3==5,"urgency tier applies at its inclusive start and expires at the lock tick") do return
	cost5,_,ok5:=a006_compile_radius_edge(1,profile,5,100)
	if !testing.expect(t,ok5 && cost5==A006_INF_COST,"expired undo-gated edge compiles to unreachable") do return
	graph_edges:=[3]A006_Cost_Input_Edge{{0,1,1,0},{1,2,1,0},{0,2,50,1}}
	profiles:=[2]A006_Radius_Profile{profile,{radius=cbwa.RADIUS_EPISTEMIC}};landmarks:=[1]u32{0}
	index:A006_Cost_Index
	if !testing.expect(t,a006_cost_index_init(&index,3,graph_edges[:],profiles[:],landmarks[:],0,100)==.None,"compiled directed cost index builds") do return
	defer a006_cost_index_destroy(&index)
	if !testing.expect(t,index.next_change_tick==3,"index is stamped to earliest radius tier transition") do return
	scratch:A006_Cost_Scratch
	if !testing.expect(t,a006_cost_scratch_init(&scratch,3),"preallocated cost query workspace builds") do return
	defer a006_cost_scratch_destroy(&scratch)
	q0:=a006_cost_alt_query(&index,&scratch,0,2,2)
	if !testing.expect(t,q0.status==.None && q0.distance==22,"route uses the open-tier integer edge costs") do return
	if !testing.expect(t,a006_cost_alt_query(&index,&scratch,0,2,3).status==.Cost_Quotient_Tick_Stale,"query at the half-open tier boundary refuses stale costs") do return
	refreshed:A006_Cost_Index
	if !testing.expect(t,a006_cost_index_init(&refreshed,3,graph_edges[:],profiles[:],landmarks[:],3,100)==.None,"index refreshes exactly on the urgency transition") do return
	defer a006_cost_index_destroy(&refreshed)
	if !testing.expect(t,refreshed.next_change_tick==5,"refreshed urgency index ends at the lock boundary") do return
	rscratch:A006_Cost_Scratch
	if !testing.expect(t,a006_cost_scratch_init(&rscratch,3),"refreshed query workspace builds") do return
	defer a006_cost_scratch_destroy(&rscratch)
	q3:=a006_cost_alt_query(&refreshed,&rscratch,0,2,3)
	if !testing.expect(t,q3.status==.None && q3.distance==36,"urgency surcharge changes route cost at tick three") do return
	locked:A006_Cost_Index
	if !testing.expect(t,a006_cost_index_init(&locked,3,graph_edges[:],profiles[:],landmarks[:],5,100)==.None,"index refreshes after irreversible expiry") do return
	defer a006_cost_index_destroy(&locked)
	ls:A006_Cost_Scratch
	if !testing.expect(t,a006_cost_scratch_init(&ls,3),"locked query workspace builds") do return
	defer a006_cost_scratch_destroy(&ls)
	q5:=a006_cost_alt_query(&locked,&ls,0,2,5)
	testing.expect(t,q5.status==.None && q5.distance==50,"locked undo edges are skipped while an independent escape remains")
}

@(test)
test_a006_radius_alt_matches_u64_dijkstra_and_is_admissible :: proc(t:^testing.T) {
	N:=32*32
	E:=4*32*31
	edges:=make([]A006_Cost_Input_Edge,E,context.allocator);defer delete(edges)
	count:=0
	for row in 0..<32 {
		for col in 0..<32 {
			node:=row*32+col
			if col+1<32 {edges[count]=A006_Cost_Input_Edge{u32(node),u32(node+1),1,0};count+=1;edges[count]=A006_Cost_Input_Edge{u32(node+1),u32(node),3,0};count+=1}
			if row+1<32 {edges[count]=A006_Cost_Input_Edge{u32(node),u32(node+32),2,0};count+=1;edges[count]=A006_Cost_Input_Edge{u32(node+32),u32(node),4,0};count+=1}
		}
	}
	profiles:=[1]A006_Radius_Profile{{radius=cbwa.RADIUS_EPISTEMIC}}
	coords:=[4]int{0,10,21,31};landmarks:[16]u32;li:=0
	for row in coords {for col in coords {landmarks[li]=u32(row*32+col);li+=1}}
	index:A006_Cost_Index
	if !testing.expect(t,a006_cost_index_init(&index,N,edges[:count],profiles[:],landmarks[:],0,100)==.None,"u64 directed graph compiles from canonical cbwa radii") do return
	defer a006_cost_index_destroy(&index)
	s:A006_Cost_Scratch
	if !testing.expect(t,a006_cost_scratch_init(&s,N),"u64 ALT scratch arrays are preallocated") do return
	defer a006_cost_scratch_destroy(&s)
	dist:=make([]u64,N,context.allocator);done:=make([]bool,N,context.allocator);defer delete(dist);defer delete(done)
	track:mem.Tracking_Allocator;mem.tracking_allocator_init(&track,context.allocator);defer mem.tracking_allocator_destroy(&track)
	old:=context.allocator;context.allocator=mem.tracking_allocator(&track)
	all_ok:=true;alt_pops:u64=0
	for q in 0..<200 {
		source:=u32((q*73+19)%N);target:=u32((q*317+521)%N)
		a006_cost_dijkstra_dense(index.forward_offsets,index.forward_edges,source,dist,done)
		exact:=dist[int(target)];got:=a006_cost_alt_query(&index,&s,source,target,50)
		if got.status!=.None || got.distance!=exact do all_ok=false
		if a006_cost_heuristic(&index,source,target)>exact do all_ok=false
		alt_pops+=u64(got.settled_nodes)
	}
	context.allocator=old
	if !testing.expect(t,all_ok,"all 200 exact u64 directed distances match Dijkstra and ALT lower bounds are admissible") do return
	if !testing.expect(t,alt_pops*5<u64(200*N),"landmarks settle at least five times fewer nodes than full Dijkstra") do return
	testing.expect(t,track.total_memory_allocated==0 && len(track.allocation_map)==0,"warm u64 ALT queries allocate zero bytes")
}
