package mnemosyne_bc01

import "core:math"
import "core:mem"
import "core:testing"
import cbwa "../../cbwa-v2/src"

@(private)
a005_grid_push_edge :: proc(edges: []Lawvere_Input_Edge, count: ^int, src, dst: int, cost: f64) {
	edges[count^] = Lawvere_Input_Edge{u32(src), u32(dst), cost, 0}
	count^ += 1
}

@(test)
test_a005_directed_alt_matches_dijkstra_and_stales :: proc(t: ^testing.T) {
	N :: 32*32
	E :: 4*32*31
	edges := make([]Lawvere_Input_Edge, E, context.allocator)
	defer delete(edges)
	count := 0
	for row in 0..<32 {
		for col in 0..<32 {
			node := row*32+col
			if col+1 < 32 {
				a005_grid_push_edge(edges, &count, node, node+1, 1.0)
				a005_grid_push_edge(edges, &count, node+1, node, 1.35)
			}
			if row+1 < 32 {
				a005_grid_push_edge(edges, &count, node, node+32, 1.1)
				a005_grid_push_edge(edges, &count, node+32, node, 1.45)
			}
		}
	}
	radii := [1]cbwa.Irreversibility_Radius{{undo_cost=1, undo_window_ticks=max(u64)}}
	landmarks: [16]u32
	coords := [4]int{0, 10, 21, 31}
	li := 0
	for row in coords { for col in coords { landmarks[li]=u32(row*32+col); li+=1 } }
	index: Lawvere_ALT_Index
	if !testing.expect(t, lawvere_index_init(&index, N, edges[:count], radii[:], landmarks[:], 0, 100) == .None, "directed CSR and landmark index builds") do return
	defer lawvere_index_destroy(&index)
	scratch: Lawvere_ALT_Scratch
	if !testing.expect(t, lawvere_scratch_init(&scratch, N), "A-star scratch is preallocated") do return
	defer lawvere_scratch_destroy(&scratch)
	dist := make([]f64, N, context.allocator)
	done := make([]bool, N, context.allocator)
	defer delete(dist); defer delete(done)
	astar_settled: u64 = 0
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track,context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	old_allocator := context.allocator
	context.allocator=mem.tracking_allocator(&track)
	all_pairs_ok := true
	for q in 0..<200 {
		source := u32((q*73+19)%N)
		target := u32((q*317+521)%N)
		lawvere_dijkstra_dense(index.forward_offsets, index.forward_edges, source, dist, done)
		exact := dist[int(target)]
		got := lawvere_alt_query(&index, &scratch, source, target, 50)
		if got.status != .None || math.abs(got.distance-exact) >= 1e-10 do all_pairs_ok=false
		h := lawvere_alt_heuristic(&index, source, target)
		if h > exact+1e-10 do all_pairs_ok=false
		astar_settled += u64(got.settled_nodes)
	}
	context.allocator=old_allocator
	testing.expect(t, all_pairs_ok, "all 200 directed ALT distances match Dijkstra and heuristics are admissible")
	testing.expect(t, track.total_memory_allocated==0 && len(track.allocation_map)==0, "200 warm Lawvere queries allocate zero bytes")
	testing.expect(t, astar_settled*5 < u64(200*N), "landmarks settle at least five times fewer nodes than full Dijkstra")
	stale := lawvere_alt_query(&index, &scratch, 0, 1023, 100)
	testing.expect(t, stale.status == .Cost_Quotient_Tick_Stale, "half-open cost quotient refuses the next-change tick")
}

@(test)
test_a005_lawvere_finite_undo_window_expires_and_refreshes_index :: proc(t: ^testing.T) {
	edges := [2]Lawvere_Input_Edge{{0,1,1.0,0},{1,0,2.0,0}}
	radius := cbwa.Irreversibility_Radius{undo_cost=5,undo_window_ticks=5,escaped_microbits_upper=3}
	radii := [1]cbwa.Irreversibility_Radius{radius}
	landmarks := [1]u32{0}
	index: Lawvere_ALT_Index
	if !testing.expect(t,lawvere_index_init(&index,2,edges[:],radii[:],landmarks[:],0,100)==.None,"finite-window quotient builds") do return
	defer lawvere_index_destroy(&index)
	scratch: Lawvere_ALT_Scratch
	if !testing.expect(t,lawvere_scratch_init(&scratch,2),"two-node route scratch allocates once") do return
	defer lawvere_scratch_destroy(&scratch)
	if !testing.expect(t,index.next_change_tick==1,"finite undo window clamps the quotient to the next world tick") do return
	at_start:=lawvere_alt_query(&index,&scratch,0,1,0)
	at_expiry:=lawvere_alt_query(&index,&scratch,0,1,1)
	if !testing.expect(t,at_start.status==.None && at_start.distance==1.0,"index is usable at its inclusive start tick") do return
	if !testing.expect(t,at_expiry.status==.Cost_Quotient_Tick_Stale,"the half-open boundary refuses an expired radius snapshot") do return
	refreshed_radius := [1]cbwa.Irreversibility_Radius{cbwa.radius_at_tick(0,1,radius)}
	refreshed: Lawvere_ALT_Index
	if !testing.expect(t,lawvere_index_init(&refreshed,2,edges[:],refreshed_radius[:],landmarks[:],1,100)==.None,"new radius snapshot rebuilds at the exact boundary") do return
	defer lawvere_index_destroy(&refreshed)
	refreshed_result:=lawvere_alt_query(&refreshed,&scratch,0,1,1)
	testing.expect(t,refreshed_result.status==.None && refreshed_result.distance==1.0,"refreshed quotient resumes at the new valid-from tick")
}

@(test)
test_a005_receding_horizon_prunes_glass_corridor :: proc(t: ^testing.T) {
	N :: 9
	delta := VIABILITY_Q40/100
	fault := VIABILITY_Q40/1000
	edges := [N+1]Viability_Edge{
		{0,0,VIABILITY_Q40-fault}, {0,1,fault},
		{1,2,VIABILITY_Q40}, {2,3,VIABILITY_Q40}, {3,4,VIABILITY_Q40},
		{4,5,VIABILITY_Q40}, {5,6,VIABILITY_Q40}, {6,7,VIABILITY_Q40},
		{7,8,VIABILITY_Q40}, {8,8,VIABILITY_Q40},
	}
	allowed: [N]bool
	viable: [N]bool
	for i in 0..<N do allowed[i] = i != 8
	status := viability_greatest_fixed_point(N, edges[:], 10, delta, allowed[:], viable[:], 16)
	if !testing.expect(t, status == .None, "outer greatest-fixed-point converges") do return
	testing.expect(t, viable[0], "Hub remains viable at one-percent risk budget")
	for i in 1..<8 do testing.expect(t, !viable[i], "glass corridor states are removed from the terminal set")
	testing.expect(t, !viable[8], "fatal state remains outside admitted set")
}
