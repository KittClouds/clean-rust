package orbital_space

import "core:math"

ASTROLABE_EPSILON :: 1.0e-12

astrolabe_score :: proc "contextless" (query: Astrolabe_Query, candidate: Astrolabe_Record) -> (hit: Astrolabe_Hit, status: Lookup_Status) {
	if len(query.base) == 0 || len(query.base) != len(candidate.base) ||
		!quat_valid_ball(query.fiber) || !quat_valid_ball(candidate.fiber) ||
		!unit_vector_f64(query.base) || !unit_vector_f64(candidate.base) ||
		!is_finite_f64(query.alpha_base) || !is_finite_f64(query.alpha_fiber) ||
		query.alpha_base < 0 || query.alpha_fiber < 0 ||
		math.abs(query.alpha_base+query.alpha_fiber-1) > 1.0e-12 {
		return hit, .Invalid_State
	}
	if query.exclude_source && query.source_id != 0 && candidate.source_id == query.source_id {
		return hit, .Absent
	}
	base_dot := 0.0
	for i in 0..<len(query.base) {
		if !is_finite_f64(query.base[i]) || !is_finite_f64(candidate.base[i]) do return hit, .Invalid_State
		base_dot += query.base[i]*candidate.base[i]
	}
	fiber_dot := 0.0
	// This branch is the exact unframed cosine contract: no fiber reads affect the score.
	if query.alpha_fiber != 0 {
		fiber_dot = quat_dot(query.fiber,candidate.fiber)
	}
	score := query.alpha_base*base_dot + query.alpha_fiber*fiber_dot
	if !is_finite_f64(score) do return hit, .Invalid_State
	return Astrolabe_Hit{record_index=0,id=candidate.id,score=score,base_score=base_dot,fiber_score=fiber_dot},.Present
}

astrolabe_search_topk :: proc "contextless" (query: Astrolabe_Query, records: []Astrolabe_Record, top: []Astrolabe_Hit) -> Search_Result {
	if len(records)==0 || len(top)==0 do return Search_Result{status=.Invalid_State}
	result:=Search_Result{status=.Present}
	for i in 0..<len(records) {
		result.counters.items_seen += 1
		hit,st:=astrolabe_score(query,records[i])
		if st==.Absent { result.counters.items_skipped+=1; continue }
		if st!=.Present { result.status=st; return result }
		hit.record_index=u32(i)
		result.counters.items_scored+=1
		astrolabe_insert(top,&result.count,hit)
	}
	return result
}

// Astrolabe preserves the global base results, then adds transported candidates.
// The caller owns the returned top-k buffer; this routine performs no heap allocation.
astrolabe_search_additive :: proc "contextless" (
	query: Astrolabe_Query,
	records: []Astrolabe_Record,
	bundle: ^Orbital_Bundle,
	seed_count: int,
	max_hops: u32,
	top: []Astrolabe_Hit,
) -> Search_Result {
	base_result:=astrolabe_search_topk(query,records,top)
	if base_result.status!=.Present do return base_result
	if bundle==nil || seed_count<=0 { base_result.status=.Invalid_State; return base_result }
	if max_hops==0 || max_hops>3 { base_result.status=.Invalid_State; return base_result }
	base_count:=base_result.count
	seeds:=min(seed_count,base_count)
	for si in 0..<seeds {
		seed_record:=records[top[si].record_index]
		if u64(seed_record.node)>=u64(len(bundle.anchors)) { base_result.status=.Invalid_State; return base_result }
		recruited:[64]Recruitment_Hit
		n,st:=recruit_transported_facets(bundle,seed_record.node,query.fiber,max_hops,recruited[:])
		if st!=.Present { base_result.status=st; return base_result }
		for ri in 0..<n {
			for ci in 0..<len(records) {
				record:=records[ci]
				if record.node!=recruited[ri].node || record.fiber_index!=recruited[ri].fiber_index do continue
				duplicate:=false
				for ti in 0..<base_result.count { if top[ti].id==record.id { duplicate=true; break } }
				if duplicate do break
				if query.exclude_source && query.source_id != 0 && record.source_id == query.source_id do break
				base_dot:=0.0
				for d in 0..<len(query.base) { base_dot+=query.base[d]*record.base[d] }
				fiber_dot:=recruited[ri].score
				score:=query.alpha_base*base_dot+query.alpha_fiber*fiber_dot
				if !is_finite_f64(score) { base_result.status=.Invalid_State; return base_result }
				hit:=Astrolabe_Hit{record_index=u32(ci),id=record.id,score=score,base_score=base_dot,fiber_score=fiber_dot}
				astrolabe_insert(top,&base_result.count,hit)
				base_result.counters.items_seen+=1
				base_result.counters.items_scored+=1
				break
			}
		}
	}
	return base_result
}

// Rank the global base pool first, add transported candidates, then incorporate
// multi-route consensus. All scratch storage belongs to the caller.
astrolabe_search_additive_consensus :: proc "contextless" (
	query: Astrolabe_Query,
	records: []Astrolabe_Record,
	bundle: ^Orbital_Bundle,
	seed_count: int,
	max_hops: u32,
	cfg: Attractor_Config,
	cycle: Holonomy_Result,
	alpha_graph, min_twist, low_coherence: f64,
	workspace: ^Astrolabe_Additive_Workspace,
	top: []Astrolabe_Hit,
) -> Search_Result {
	if workspace==nil || len(top)==0 || len(workspace.seed_hits)<len(top) ||
		len(workspace.rerank_hits)<len(top) || len(workspace.route_hits)<64 ||
		!is_finite_f64(alpha_graph) || alpha_graph<0 || alpha_graph>1 ||
		!is_finite_f64(min_twist) || !is_finite_f64(low_coherence) || low_coherence<0 || low_coherence>1 {
		return Search_Result{status=.Invalid_State}
	}
	base:=astrolabe_search_topk(query,records,top)
	if base.status!=.Present do return base
	seed_n:=min(seed_count,base.count)
	if seed_count<=0 || seed_n>8 || max_hops==0 || max_hops>3 || bundle==nil || len(workspace.evidence)<seed_n*64 {
		base.status=.Invalid_State; return base
	}
	copy(workspace.seed_hits[:base.count],top[:base.count])
	result:=astrolabe_search_additive(query,records,bundle,seed_count,max_hops,top)
	if result.status!=.Present do return result

	ranked_count:=0
	for hi in 0..<result.count {
		hit:=top[hi]
		if u64(hit.record_index)>=u64(len(records)) { result.status=.Invalid_State; return result }
		candidate:=records[hit.record_index]
		evidence_count:=0
		support_sum:=0.0
		for si in 0..<seed_n {
			seed:=records[workspace.seed_hits[si].record_index]
			route_count,route_status:=recruit_transported_facets(bundle,seed.node,query.fiber,max_hops,workspace.route_hits[:64])
			if route_status!=.Present { result.status=route_status; return result }
			for ri in 0..<route_count {
				route:=workspace.route_hits[ri]
				if route.node!=candidate.node || route.fiber_index!=candidate.fiber_index ||
					!is_finite_f64(route.support_mass) || route.support_mass<=0 { continue }
				if evidence_count>=len(workspace.evidence) { result.status=.Invalid_State; return result }
				direction,direction_status:=quat_unit(route.transported)
				if direction_status!=.Present { continue }
				workspace.evidence[evidence_count]=Evidence_Direction{route.support_mass,direction}
				evidence_count+=1
				support_sum+=route.support_mass
			}
		}
		if evidence_count>0 && support_sum>0 {
			for ei in 0..<evidence_count { workspace.evidence[ei].weight/=support_sum }
			local_cfg:=cfg
			local_cfg.evidence_mass=support_sum
			consensus:=astrolabe_multi_path_consensus(candidate.fiber,workspace.evidence[:evidence_count],local_cfg,quat_one,cycle,min_twist,low_coherence)
			if consensus.primary.status==.Present {
				boost:=alpha_graph*max(0.0,quat_dot(consensus.primary.z,candidate.fiber))
				hit.score+=boost
				hit.has_tension=consensus.has_tension
				if consensus.has_tension do hit.tension=consensus.tension
			}
		}
		astrolabe_insert(workspace.rerank_hits,&ranked_count,hit)
	}
	copy(top[:ranked_count],workspace.rerank_hits[:ranked_count])
	result.count=ranked_count
	return result
}

astrolabe_insert :: proc "contextless" (top: []Astrolabe_Hit, count: ^int, hit: Astrolabe_Hit) {
	for i in 0..<count^ { if top[i].id==hit.id { return } }
	pos:=count^
	if pos==len(top) && (hit.score<top[pos-1].score || (hit.score==top[pos-1].score && hit.id>=top[pos-1].id)) do return
	if pos==len(top) { pos-=1 } else { count^+=1 }
	for pos>0 && (top[pos-1].score<hit.score || (top[pos-1].score==hit.score && top[pos-1].id>hit.id)) {
		top[pos]=top[pos-1]; pos-=1
	}
	top[pos]=hit
}

astrolabe_fiber_probe :: proc "contextless" (z: Quat, rotor: Quat, mode: Departure_Mode) -> (probe: Quat,status: Lookup_Status) {
	if !quat_valid_ball(z) do return quat_zero,.Invalid_State
	r,st:=checked_unit_rotor(rotor)
	if st!=.Present do return quat_zero,st
	if mode==.Target do return quat_mul(r,z),.Present
	sine:=math.sqrt(r.x*r.x+r.y*r.y+r.u*r.u)
	if mode==.Pure_Departure {
		if sine<=1.0e-12 do return quat_zero,.Invalid_State
		axis:=Quat{0,r.x/sine,r.y/sine,r.u/sine}
		return quat_mul(axis,z),.Present
	}
	chord:=quat_sub(r,quat_one)
	n:=quat_norm(chord)
	if n<=1.0e-12 do return quat_zero,.Invalid_State
	return quat_scale(quat_mul(chord,z),1.0/n),.Present
}

// Apply the registered low-rank base operator and shift, renormalize on the
// anchor sphere, and independently form the antipode-safe fiber query.
astrolabe_prepare_query :: proc "contextless" (
	base:[]f64,fiber:Quat,relation:Astrolabe_Relation,out_base:[]f64,
) -> (out_fiber:Quat,status:Lookup_Status) {
	dim:=len(base)
	if dim==0 || dim>MAX_BASE_DIM || len(out_base)!=dim || !unit_vector_f64(base) || !quat_valid_ball(fiber) do return quat_zero,.Invalid_State
	base_array:=[64]f64{}
	for d in 0..<dim { base_array[d]=base[d] }
	mapped:=base_array
	if relation.has_base_map {
		if relation.base_map.dim!=u32(dim) do return quat_zero,.Invalid_State
		map_output,map_status:=local_ortho_apply(relation.base_map,base_array)
		if map_status!=.Present do return quat_zero,map_status
		mapped=map_output
	}
	norm2:=0.0
	for d in 0..<dim {
		if !is_finite_f64(relation.delta[d]) do return quat_zero,.Invalid_State
		mapped[d]+=relation.delta[d]
		norm2+=mapped[d]*mapped[d]
	}
	if !is_finite_f64(norm2) || norm2<=1.0e-24 do return quat_zero,.Invalid_State
	inv:=1/math.sqrt(norm2)
	for d in 0..<dim { out_base[d]=mapped[d]*inv }
	out_fiber,status=astrolabe_fiber_probe(fiber,relation.fiber_rotor,relation.departure)
	return
}

astrolabe_full_pool_weights :: proc "contextless" (source_gaps, entity_gaps: []Gap_Observation) -> Full_Pool_Weights {
	out:=Full_Pool_Weights{lambda_min=0,lambda_max=1.7976931348623157e308,status=.Invalid}
	if len(source_gaps)==0 || len(entity_gaps)==0 do return out
	source_a,source_b:=0.0,1.0
	entity_c,entity_d:=0.0,0.0
	for g in source_gaps {
		if !is_finite_f64(g.base_gap) || !is_finite_f64(g.fiber_gap) do return out
		if g.fiber_gap<=0 {
			if g.base_gap<=0 { out.status=.Linear_Infeasible_Full_Pool; return out }
			continue
		}
		ratio:=-g.base_gap/g.fiber_gap
		if ratio>out.lambda_min { out.lambda_min=ratio; source_a,source_b=-g.base_gap,g.fiber_gap }
	}
	for g in entity_gaps {
		if !is_finite_f64(g.base_gap) || !is_finite_f64(g.fiber_gap) do return out
		if g.fiber_gap>=0 {
			if g.base_gap<=0 { out.status=.Linear_Infeasible_Full_Pool; return out }
			continue
		}
		ratio:=g.base_gap/-g.fiber_gap
		if ratio<out.lambda_max { out.lambda_max=ratio; entity_c,entity_d=g.base_gap,-g.fiber_gap }
	}
	if out.lambda_max<=out.lambda_min || out.lambda_min<0 { out.status=.Linear_Infeasible_Full_Pool; return out }
	if out.lambda_max==1.7976931348623157e308 { out.status=.Two_Stage_Orbit_Lock; return out }
	if source_b<=0 || entity_d<=0 { out.status=.Invalid; return out }
	denom:=source_b+entity_d
	if denom<=0 || !is_finite_f64(denom) do return out
	lambda:=(source_a+entity_c)/denom
	if !is_finite_f64(lambda) || lambda<=out.lambda_min || lambda>=out.lambda_max { out.status=.Linear_Infeasible_Full_Pool; return out }
	out.lambda_star=lambda
	out.alpha_base=1/(1+lambda)
	out.alpha_fiber=lambda/(1+lambda)
	out.status=.Feasible_Mediant
	return out
}

astrolabe_consensus :: proc "contextless" (initial: Quat,evidence: []Evidence_Direction,cfg: Attractor_Config,stage: Quat) -> Attractor_Result {
	return attractor_step(initial,evidence,cfg,stage)
}

// Split a contested interpretation only when both the graph cycle and incoming
// route directions support it. A tree has no authority to emit holonomy tension.
astrolabe_multi_path_consensus :: proc "contextless" (
	initial:Quat,evidence:[]Evidence_Direction,cfg:Attractor_Config,stage:Quat,
	cycle:Holonomy_Result,min_twist,low_coherence:f64,
) -> Astrolabe_Consensus_Result {
	out:=Astrolabe_Consensus_Result{
		primary=Attractor_Result{status=.Invalid_State},
		alternate=Attractor_Result{status=.Absent},
	}
	if !is_finite_f64(min_twist) || !is_finite_f64(low_coherence) || min_twist<0 || low_coherence<0 || low_coherence>1 ||
		(cycle.status==.Valid_Tension && (!is_finite_f64(cycle.twist_rad) || !is_finite_f64(cycle.commutator))) {
		return out
	}
	if len(evidence)==0 do return out
	resultant:=quat_zero; weight_sum:=0.0
	for item in evidence {
		if !is_finite_f64(item.weight) || item.weight<=0 || !quat_is_finite(item.direction) do return out
		resultant=quat_add(resultant,quat_scale(item.direction,item.weight)); weight_sum+=item.weight
	}
	if math.abs(weight_sum-1)>1.0e-12 do return out
	out.coherence=quat_norm(resultant)
	out.primary=astrolabe_attractor_iterate(initial,evidence,cfg,stage,256,1.0e-12)
	if out.primary.status!=.Present do return out
	if cycle.status==.Valid_Tension && cycle.lookup==.Present && cycle.twist_rad>=min_twist && out.coherence<=low_coherence {
		out.alternate=astrolabe_attractor_iterate(quat_scale(initial,-1),evidence,cfg,stage,256,1.0e-12)
		if out.alternate.status!=.Present do return out
		pn,an:=quat_norm(out.primary.z),quat_norm(out.alternate.z)
		if pn>=1.0e-4 && an>=1.0e-4 && quat_dot(out.primary.z,out.alternate.z)/(pn*an)<-0.5 {
			out.has_tension=true
			out.tension=holonomy_tension_signal(cycle,cycle.commutator)
		}
	}
	return out
}

astrolabe_attractor_iterate :: proc "contextless" (initial:Quat,evidence:[]Evidence_Direction,cfg:Attractor_Config,stage:Quat,max_iterations:int,tolerance:f64) -> Attractor_Result {
	if max_iterations<=0 || max_iterations>1024 || !is_finite_f64(tolerance) || tolerance<=0 do return Attractor_Result{status=.Invalid_State}
	z:=initial
	for _ in 0..<max_iterations {
		next:=attractor_step(z,evidence,cfg,stage)
		if next.status!=.Present do return next
		if quat_norm(quat_sub(next.z,z))<=tolerance { return next }
		z=next.z
	}
	return Attractor_Result{z=z,status=.Invalid_State}
}

