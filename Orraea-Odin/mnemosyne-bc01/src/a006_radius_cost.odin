package mnemosyne_bc01

import "core:mem"
import cbwa "../../cbwa-v2/src"

A006_INF_COST :: max(u64)
A006_MAX_LANDMARKS :: 16

A006_Radius_Profile :: struct {
	radius:             cbwa.Irreversibility_Radius,
	committed_tick:     u64,
	undo_cost_weight:   u64,
	safe_window_ticks:  u64,
	urgency_surcharge:  u64,
	undo_gated:          bool,
}

A006_Cost_Input_Edge :: struct { src:u32, dst:u32, base_cost:u64, profile_idx:u32 }
A006_Cost_Edge :: struct { dst:u32, cost:u64 }

A006_Cost_Status :: enum u8 { None, Invalid_Input, Allocation_Failed, Cost_Quotient_Tick_Stale, Unreachable, Scratch_Mismatch }

A006_Cost_Index :: struct {
	node_count:u32,
	edge_count:u32,
	landmark_count:u32,
	valid_from_tick:u64,
	next_change_tick:u64,
	forward_offsets:[]u32,
	forward_edges:[]A006_Cost_Edge,
	reverse_offsets:[]u32,
	reverse_edges:[]A006_Cost_Edge,
	landmark_nodes:[]u32,
	from_landmark:[]u64,
	to_landmark:[]u64,
	compiled_profiles:[]cbwa.Irreversibility_Radius,
	allocator:mem.Allocator,
}

A006_Cost_Scratch :: struct {
	dist:[]u64,
	seen_stamp:[]u32,
	settled_stamp:[]u32,
	heap_nodes:[]u32,
	heap_keys:[]u64,
	heap_pos:[]i32,
	heap_len:u32,
	stamp:u32,
}

A006_Cost_Result :: struct { distance:u64, settled_nodes:u32, status:A006_Cost_Status }

@(private)
a006_cost_sat_add :: #force_inline proc(a,b:u64)->u64 { if a>A006_INF_COST-b do return A006_INF_COST; return a+b }
@(private)
a006_cost_sat_mul :: #force_inline proc(a,b:u64)->u64 { if a!=0 && b>A006_INF_COST/a do return A006_INF_COST; return a*b }

// Compile one directed edge and return the first future tick at which its
// discrete urgency tier or undo lock can change.
a006_compile_radius_edge :: proc(edge_base:u64, profile:A006_Radius_Profile, now_tick:u64, requested_end:u64) -> (cost:u64, next_tick:u64, ok:bool) {
	if !cbwa.radius_valid(profile.radius) || requested_end<=now_tick do return A006_INF_COST,now_tick,false
	effective:=cbwa.radius_at_tick(profile.committed_tick,now_tick,profile.radius)
	next_tick=requested_end
	deadline:=cbwa.radius_deadline(profile.committed_tick,profile.radius)
	if profile.radius.undo_window_ticks!=max(u64) && now_tick<deadline {
		if deadline<next_tick do next_tick=deadline
		if profile.safe_window_ticks>0 && deadline>=profile.safe_window_ticks {
			first_urgent:=deadline-profile.safe_window_ticks+1
			if first_urgent>now_tick && first_urgent<next_tick do next_tick=first_urgent
		}
	}
	locked:=profile.radius.undo_cost==max(u64) || (profile.undo_gated && effective.undo_window_ticks==0)
	if locked do return A006_INF_COST,next_tick,true
	weighted:=a006_cost_sat_mul(profile.undo_cost_weight,effective.undo_cost)
	cost=a006_cost_sat_add(edge_base,weighted)
	if profile.safe_window_ticks>0 && effective.undo_window_ticks>0 && effective.undo_window_ticks<profile.safe_window_ticks {
		cost=a006_cost_sat_add(cost,profile.urgency_surcharge)
	}
	return cost,next_tick,true
}

@(private)
a006_cost_dijkstra_dense :: proc(offsets:[]u32,edges:[]A006_Cost_Edge,source:u32,dist:[]u64,done:[]bool) {
	n:=len(offsets)-1
	for i in 0..<n {dist[i]=A006_INF_COST;done[i]=false}
	dist[int(source)]=0
	for _ in 0..<n {
		best:=-1
		for i in 0..<n {if !done[i] && (best<0 || dist[i]<dist[best]) do best=i}
		if best<0 || dist[best]==A006_INF_COST do break
		done[best]=true
		for ei in int(offsets[best])..<int(offsets[best+1]) {
			e:=edges[ei];if e.cost==A006_INF_COST do continue
			candidate:=a006_cost_sat_add(dist[best],e.cost)
			if candidate<dist[int(e.dst)] do dist[int(e.dst)]=candidate
		}
	}
}

a006_cost_index_init :: proc(
	index:^A006_Cost_Index,node_count:int,input_edges:[]A006_Cost_Input_Edge,
	profiles:[]A006_Radius_Profile,landmarks:[]u32,valid_from_tick,next_change_tick:u64,
	allocator:=context.allocator,
)->A006_Cost_Status {
	if index==nil || node_count<2 || u64(node_count)>u64(max(u32)) || len(input_edges)==0 || len(profiles)==0 || len(landmarks)==0 || len(landmarks)>A006_MAX_LANDMARKS || next_change_tick<=valid_from_tick do return .Invalid_Input
	for e in input_edges {if int(e.src)>=node_count || int(e.dst)>=node_count || int(e.profile_idx)>=len(profiles) do return .Invalid_Input}
	for l in landmarks do if int(l)>=node_count do return .Invalid_Input
	effective_end:=next_change_tick
	for p in profiles {
		if !cbwa.radius_valid(p.radius) do return .Invalid_Input
		_,boundary,ok:=a006_compile_radius_edge(0,p,valid_from_tick,effective_end)
		if !ok do return .Invalid_Input
		if boundary<effective_end do effective_end=boundary
	}
	if effective_end<=valid_from_tick do return .Invalid_Input
	index^={}
	index.allocator=allocator
	index.node_count=u32(node_count);index.edge_count=u32(len(input_edges));index.landmark_count=u32(len(landmarks))
	index.valid_from_tick=valid_from_tick;index.next_change_tick=effective_end
	index.forward_offsets=make([]u32,node_count+1,allocator);index.reverse_offsets=make([]u32,node_count+1,allocator)
	index.forward_edges=make([]A006_Cost_Edge,len(input_edges),allocator);index.reverse_edges=make([]A006_Cost_Edge,len(input_edges),allocator)
	index.landmark_nodes=make([]u32,len(landmarks),allocator);index.from_landmark=make([]u64,len(landmarks)*node_count,allocator);index.to_landmark=make([]u64,len(landmarks)*node_count,allocator)
	index.compiled_profiles=make([]cbwa.Irreversibility_Radius,len(profiles),allocator)
	for i in 0..<len(profiles) {index.compiled_profiles[i]=cbwa.radius_at_tick(profiles[i].committed_tick,valid_from_tick,profiles[i].radius)}
	for i in 0..<len(landmarks) do index.landmark_nodes[i]=landmarks[i]
	for e in input_edges {index.forward_offsets[int(e.src)+1]+=1;index.reverse_offsets[int(e.dst)+1]+=1}
	for i in 1..<node_count+1 {index.forward_offsets[i]+=index.forward_offsets[i-1];index.reverse_offsets[i]+=index.reverse_offsets[i-1]}
	fwd_cursor:=make([]u32,node_count,allocator);rev_cursor:=make([]u32,node_count,allocator)
	defer delete(fwd_cursor,allocator);defer delete(rev_cursor,allocator)
	for i in 0..<node_count {fwd_cursor[i]=index.forward_offsets[i];rev_cursor[i]=index.reverse_offsets[i]}
	for e in input_edges {
		cost,_,ok:=a006_compile_radius_edge(e.base_cost,profiles[int(e.profile_idx)],valid_from_tick,effective_end)
		if !ok {a006_cost_index_destroy(index);return .Invalid_Input}
		fi:=fwd_cursor[int(e.src)];ri:=rev_cursor[int(e.dst)]
		index.forward_edges[int(fi)]=A006_Cost_Edge{e.dst,cost};index.reverse_edges[int(ri)]=A006_Cost_Edge{e.src,cost}
		fwd_cursor[int(e.src)]+=1;rev_cursor[int(e.dst)]+=1
	}
	tmp_dist:=make([]u64,node_count,allocator);tmp_done:=make([]bool,node_count,allocator)
	defer delete(tmp_dist,allocator);defer delete(tmp_done,allocator)
	for li in 0..<len(landmarks) {
		l:=landmarks[li]
		a006_cost_dijkstra_dense(index.forward_offsets,index.forward_edges,l,tmp_dist,tmp_done)
		copy(index.from_landmark[li*node_count:(li+1)*node_count],tmp_dist)
		a006_cost_dijkstra_dense(index.reverse_offsets,index.reverse_edges,l,tmp_dist,tmp_done)
		copy(index.to_landmark[li*node_count:(li+1)*node_count],tmp_dist)
	}
	return .None
}

a006_cost_index_destroy :: proc(index:^A006_Cost_Index) {
	if index==nil do return
	a:=index.allocator
	delete(index.forward_offsets,a);delete(index.forward_edges,a);delete(index.reverse_offsets,a);delete(index.reverse_edges,a)
	delete(index.landmark_nodes,a);delete(index.from_landmark,a);delete(index.to_landmark,a);delete(index.compiled_profiles,a)
	index^={}
}

a006_cost_scratch_init :: proc(s:^A006_Cost_Scratch,node_count:int,allocator:=context.allocator)->bool {
	if s==nil || node_count<1 do return false
	s^={};s.dist=make([]u64,node_count,allocator);s.seen_stamp=make([]u32,node_count,allocator);s.settled_stamp=make([]u32,node_count,allocator)
	s.heap_nodes=make([]u32,node_count,allocator);s.heap_keys=make([]u64,node_count,allocator);s.heap_pos=make([]i32,node_count,allocator)
	return true
}

a006_cost_scratch_destroy :: proc(s:^A006_Cost_Scratch,allocator:=context.allocator) {
	if s==nil do return
	delete(s.dist,allocator);delete(s.seen_stamp,allocator);delete(s.settled_stamp,allocator);delete(s.heap_nodes,allocator);delete(s.heap_keys,allocator);delete(s.heap_pos,allocator);s^={}
}

@(private)
a006_cost_less :: #force_inline proc(ak:u64,an:u32,bk:u64,bn:u32)->bool {return ak<bk || (ak==bk && an<bn)}
@(private)
a006_cost_heap_swap :: proc(s:^A006_Cost_Scratch,a,b:int) {s.heap_nodes[a],s.heap_nodes[b]=s.heap_nodes[b],s.heap_nodes[a];s.heap_keys[a],s.heap_keys[b]=s.heap_keys[b],s.heap_keys[a];s.heap_pos[int(s.heap_nodes[a])]=i32(a);s.heap_pos[int(s.heap_nodes[b])]=i32(b)}
@(private)
a006_cost_heap_up :: proc(s:^A006_Cost_Scratch,at:int) {i:=at;for i>0 {p:=(i-1)/2;if !a006_cost_less(s.heap_keys[i],s.heap_nodes[i],s.heap_keys[p],s.heap_nodes[p]) do break;a006_cost_heap_swap(s,i,p);i=p}}
@(private)
a006_cost_heap_down :: proc(s:^A006_Cost_Scratch,at:int) {i:=at;for {l:=i*2+1;if l>=int(s.heap_len) do break;r:=l+1;b:=l;if r<int(s.heap_len)&&a006_cost_less(s.heap_keys[r],s.heap_nodes[r],s.heap_keys[l],s.heap_nodes[l]) do b=r;if !a006_cost_less(s.heap_keys[b],s.heap_nodes[b],s.heap_keys[i],s.heap_nodes[i]) do break;a006_cost_heap_swap(s,i,b);i=b}}
@(private)
a006_cost_heap_decrease :: proc(s:^A006_Cost_Scratch,node:u32,key:u64)->bool {
	if int(node)>=len(s.heap_pos) do return false
	pos:=s.heap_pos[int(node)]
	if pos<0 {if s.heap_len>=u32(len(s.heap_nodes)) do return false;pos=i32(s.heap_len);s.heap_len+=1;s.heap_nodes[int(pos)]=node;s.heap_keys[int(pos)]=key;s.heap_pos[int(node)]=pos}
	else {i:=int(pos);if key>=s.heap_keys[i] do return true;s.heap_keys[i]=key}
	a006_cost_heap_up(s,int(pos));return true
}
@(private)
a006_cost_heap_pop :: proc(s:^A006_Cost_Scratch)->(node:u32,key:u64,ok:bool) {
	if s.heap_len==0 do return 0,0,false
	node=s.heap_nodes[0];key=s.heap_keys[0];s.heap_pos[int(node)]=-1;s.heap_len-=1
	if s.heap_len>0 {s.heap_nodes[0]=s.heap_nodes[int(s.heap_len)];s.heap_keys[0]=s.heap_keys[int(s.heap_len)];s.heap_pos[int(s.heap_nodes[0])]=0;a006_cost_heap_down(s,0)}
	return node,key,true
}

@(private)
a006_cost_heuristic :: proc(index:^A006_Cost_Index,node,target:u32)->u64 {
	best:u64=0;n:=int(index.node_count)
	for li in 0..<int(index.landmark_count) {
		base:=li*n;lt:=index.from_landmark[base+int(target)];lu:=index.from_landmark[base+int(node)]
		if lt!=A006_INF_COST && lu!=A006_INF_COST && lt>lu do best=max(best,lt-lu)
		ul:=index.to_landmark[base+int(node)];tl:=index.to_landmark[base+int(target)]
		if ul!=A006_INF_COST && tl!=A006_INF_COST && ul>tl do best=max(best,ul-tl)
	}
	return best
}

a006_cost_alt_query :: proc(index:^A006_Cost_Index,s:^A006_Cost_Scratch,source,target:u32,tick:u64)->A006_Cost_Result {
	r:=A006_Cost_Result{distance=A006_INF_COST,status=.Invalid_Input}
	if index==nil || s==nil || source>=index.node_count || target>=index.node_count || len(s.dist)!=int(index.node_count) do return r
	if tick<index.valid_from_tick || tick>=index.next_change_tick {r.status=.Cost_Quotient_Tick_Stale;return r}
	s.stamp+=1;if s.stamp==0 {for i in 0..<len(s.seen_stamp){s.seen_stamp[i]=0;s.settled_stamp[i]=0};s.stamp=1}
	stamp:=s.stamp;s.heap_len=0
	for i in 0..<len(s.heap_pos) do s.heap_pos[i]=-1
	s.dist[int(source)]=0;s.seen_stamp[int(source)]=stamp
	if !a006_cost_heap_decrease(s,source,a006_cost_heuristic(index,source,target)) {r.status=.Scratch_Mismatch;return r}
	for s.heap_len>0 {
		node,_,ok:=a006_cost_heap_pop(s);if !ok do break
		if s.settled_stamp[int(node)]==stamp do continue
		s.settled_stamp[int(node)]=stamp;r.settled_nodes+=1
		if node==target {r.distance=s.dist[int(node)];r.status=.None;return r}
		for ei in int(index.forward_offsets[int(node)])..<int(index.forward_offsets[int(node)+1]) {
			e:=index.forward_edges[ei];if e.cost==A006_INF_COST || s.settled_stamp[int(e.dst)]==stamp do continue
			candidate:=a006_cost_sat_add(s.dist[int(node)],e.cost)
			if s.seen_stamp[int(e.dst)]!=stamp || candidate<s.dist[int(e.dst)] {
				s.dist[int(e.dst)]=candidate;s.seen_stamp[int(e.dst)]=stamp
				if !a006_cost_heap_decrease(s,e.dst,a006_cost_sat_add(candidate,a006_cost_heuristic(index,e.dst,target))) {r.status=.Scratch_Mismatch;return r}
			}
		}
	}
	r.status=.Unreachable;return r
}
