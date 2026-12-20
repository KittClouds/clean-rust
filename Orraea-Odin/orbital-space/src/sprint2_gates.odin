package orbital_space

import "core:math"
import "core:mem"

Sprint2_Gate_Results :: struct {
	o6_passed: bool,
	quotient_exact: bool,
	role_lift_exact: bool,
	astrolabe_exact: bool,
	sextant_exact: bool,
	u1_exact: bool,
	consensus_exact: bool,
	additive_graph_integration: bool,
	warm_allocations: int,
	bad_frees: int,
	structured_skipped: u32,
	structured_total: u32,
	false_exclusions: u32,
	u1_corner_cuts: u32,
	u1_queries: u32,
	u1_oracle_mismatches: u32,
}

run_o6 :: proc() -> Sprint2_Gate_Results {
	quotient_ok := sprint2_quotient_gate()
	role_lift_ok:=sprint2_role_lift_gate()
	probe_ok, weights_ok := sprint2_astrolabe_gate()
	sextant_ok, structured_skipped, structured_total, false_exclusions := sprint2_sextant_gate()
	u1_ok,u1_corner_cuts,u1_queries,u1_oracle_mismatches:=sprint2_u1_gate()
	consensus_ok:=sprint2_consensus_gate()
	warm_allocations, bad_frees := sprint2_warm_allocation_gate()
	return Sprint2_Gate_Results{
		o6_passed=quotient_ok && role_lift_ok && probe_ok && weights_ok && sextant_ok && u1_ok && consensus_ok && warm_allocations==0 && bad_frees==0,
		quotient_exact=quotient_ok,
		role_lift_exact=role_lift_ok,
		astrolabe_exact=probe_ok && weights_ok,
		sextant_exact=sextant_ok,
		u1_exact=u1_ok,
		consensus_exact=consensus_ok,
		additive_graph_integration=consensus_ok,
		warm_allocations=warm_allocations,
		bad_frees=bad_frees,
		structured_skipped=structured_skipped,
		structured_total=structured_total,
		false_exclusions=false_exclusions,
		u1_corner_cuts=u1_corner_cuts,
		u1_queries=u1_queries,
		u1_oracle_mismatches=u1_oracle_mismatches,
	}
}

sprint2_quotient_gate :: proc() -> bool {
	// Thirty-two train-only (entity, role) pairs, each with two unit template variants.
	// The held-out comparison below is independent of the fitted Gram eigensystem.
	train: [64*64]f64
	entities: [64]u64
	pairs: [32]Template_Pair
	angles: [32]f64
	for e in 0..<32 {
		angles[e]=0.08+0.01*f64(e)
		entities[e*2],entities[e*2+1]=u64(e+1),u64(e+1)
		pairs[e]=Template_Pair{u32(e*2),u32(e*2+1)}
		c,s:=math.cos(angles[e]),math.sin(angles[e])
		for d in 0..<64 {
			if d==e%4 { train[(2*e)*64+d]=s; train[(2*e+1)*64+d]=-s }
			if d==16+e { train[(2*e)*64+d]=c; train[(2*e+1)*64+d]=c }
		}
	}
	model:=Quotient_Model{}
	defer delete_quotient_model(&model)
	if fit_template_whitener(train[:],64,64,entities[:],pairs[:],4,&model)!=.Present do return false
	if model.rank!=4 || model.positive_rank!=4 || model.p_eff<=2 || model.identity_whitener || model.eta<=0 do return false
	input: [64]f64
	input[0],input[4],input[20],input[31]=0.3,0.4,0.5,0.1
	norm:=0.0; for v in input { norm+=v*v }; inv:=1/math.sqrt(norm); for d in 0..<64 { input[d]*=inv }
	got: [64]f64
	if apply_template_whitener(model,input[:],got[:],1)!=.Present do return false
	want:=input
	for d in 0..<64 { want[d]-=model.mean[d] }
	for e in 0..<4 {
		lambda:=0.0
		for p in 0..<32 { if p%4==e { lambda+=2*math.sin(angles[p])*math.sin(angles[p])/32 } }
		attenuation:=1-math.sqrt(model.eta/(lambda+model.eta))
		want[e]-=attenuation*want[e]
	}
	norm=0; for v in want { norm+=v*v }; inv=1/math.sqrt(norm); max_error:=0.0
	for d in 0..<64 { max_error=max(max_error,math.abs(got[d]-want[d]*inv)) }
	if max_error>=1.0e-12 do return false

	// Positive-part James-Stein shrinkage on unit training examples and a strict
	// train-only gate: the shifted value is accepted only with a non-worse Hit@1.
	gamma,mean,status:=cone_shrink_js(train[:],64,64,entities[:])
	defer delete(mean)
	if status!=.Present || mean==nil || gamma<0 || gamma>1 do return false
	accepted,ast:=cone_gate_loeo(gamma,0.1,0.2,7,7)
	rejected,rst:=cone_gate_loeo(gamma,0.1,0.2,7,6)
	return ast==.Present && rst==.Present && accepted==gamma && rejected==0
}

sprint2_role_lift_gate :: proc() -> bool {
	train: [40*64]f64
	entities: [40]u64
	roles: [40]u8
	for e in 0..<8 { for r in 0..<5 {
		i:=e*5+r
		entities[i]=u64(e+1); roles[i]=u8(r)
		train[i*64+r]=0.3
		train[i*64+16+e]=math.sqrt(0.91)
	} }
	model:=Role_Lift_Model{}
	if fit_role_lift(train[:],40,64,entities[:],roles[:],&model)!=.Present do return false
	if model.dim!=64 || model.rank!=4 || model.rms_role_norm<=0 do return false
	for a in 0..<4 { for b in 0..<4 {
		dot:=0.0; for d in 0..<64 { dot+=model.projection[a][d]*model.projection[b][d] }
		want:=a==b ? 1.0 : 0.0
		if math.abs(dot-want)>1.0e-12 do return false
	} }
	z,status:=role_fiber_lift(model.projection,64,model.rms_role_norm,train[:64])
	return status==.Present && quat_norm(z)<1 && quat_norm(z)>0
}

sprint2_astrolabe_gate :: proc() -> (probe_ok,weights_ok:bool) {
	probe_ok=true
	probe_angles := [2]f64{2*math.PI/3,math.PI}
	for theta in probe_angles {
		rotor:=Quat{math.cos(theta),math.sin(theta),0,0}
		probe,status:=astrolabe_fiber_probe(quat_one,rotor,.Chord_Difference)
		want:=2*math.sin(theta/2)
		if status!=.Present || !quat_valid_ball(probe) || math.abs(quat_norm(quat_sub(quat_mul(rotor,quat_one),quat_one))-want)>1.0e-14 do probe_ok=false
		if theta==math.PI && math.abs(probe.w+1)>1.0e-14 do probe_ok=false
	}
	base:=[3]f64{0.2,-0.4,0.7}; candidate:=[3]f64{-0.3,0.8,0.1}
	for i in 0..<3 { base[i]/=math.sqrt(0.69); candidate[i]/=math.sqrt(0.74) }
	query:=Astrolabe_Query{base=base[:],fiber=quat_zero,alpha_base=1,alpha_fiber=0}
	record:=Astrolabe_Record{id=1,base=candidate[:],fiber=quat_zero}
	hit,score_status:=astrolabe_score(query,record)
	expected:=0.0; for i in 0..<len(query.base) { expected+=query.base[i]*record.base[i] }
	if score_status!=.Present || hit.score!=expected || hit.fiber_score!=0 do probe_ok=false
	prepare_base:=[3]f64{1,0,0}; prepared:[3]f64
	rotor:=Quat{math.cos(0.6),math.sin(0.6),0,0}
	relation_delta:=[64]f64{}; relation_delta[1]=1
	relation:=Astrolabe_Relation{fiber_rotor=rotor,departure=.Chord_Difference,delta=relation_delta}
	prepared_fiber,prepare_status:=astrolabe_prepare_query(prepare_base[:],Quat{0.5,0,0,0},relation,prepared[:])
	if prepare_status!=.Present || math.abs(prepared[0]-math.sqrt(0.5))>1.0e-14 || math.abs(prepared[1]-math.sqrt(0.5))>1.0e-14 || !quat_valid_ball(prepared_fiber) do probe_ok=false
	source:=[1]Gap_Observation{{base_gap=-1,fiber_gap=2}}
	entity:=[1]Gap_Observation{{base_gap=2,fiber_gap=-1}}
	weights:=astrolabe_full_pool_weights(source[:],entity[:])
	weights_ok=weights.status==.Feasible_Mediant && weights.lambda_min==0.5 && weights.lambda_max==2 && weights.lambda_star==1 && weights.alpha_base==0.5 && weights.alpha_fiber==0.5
	bad_entity:=[1]Gap_Observation{{base_gap=0.4,fiber_gap=-1}}
	bad:=astrolabe_full_pool_weights(source[:],bad_entity[:])
	weights_ok=weights_ok && bad.status==.Linear_Infeasible_Full_Pool
	unbounded_entity:=[1]Gap_Observation{{base_gap=1,fiber_gap=1}}
	unbounded:=astrolabe_full_pool_weights(source[:],unbounded_entity[:])
	weights_ok=weights_ok && unbounded.status==.Two_Stage_Orbit_Lock
	src:=[1]Gap_Observation{{base_gap=0,fiber_gap=-1}}
	infeasible:=astrolabe_full_pool_weights(src[:],entity[:])
	weights_ok=weights_ok && infeasible.status==.Linear_Infeasible_Full_Pool
	return probe_ok,weights_ok
}

sprint2_sextant_gate :: proc() -> (pass:bool,structured_skipped,structured_total,false_exclusions:u32) {
	pass=true
	for distribution in 0..<2 {
		structured:=distribution==0
		records,bases:=sprint2_make_records(structured)
		defer delete(records); defer delete(bases)
		labels:=make([]u32,len(records),context.allocator); defer delete(labels)
		cells:=make([]Orbit_Cell,16,context.allocator)
		defer delete(cells)
		defer sextant_delete_cells(cells)
		members:=make([]u32,len(records),context.allocator); defer delete(members)
		if sextant_cluster_labels(records,64,16,labels)!=.Present { pass=false; continue }
		cell_count,build_status:=sextant_build_cells(records,64,16,labels,cells,members)
		if build_status!=.Present || cell_count!=16 { pass=false; continue }
		index:=Sextant_Index{dim=64,records=records,cells=cells,members=members}
		workspace:=Sextant_Workspace{
			cell_order=make([]Orbit_Bound_Work,cell_count,context.allocator),
			top_hits=make([]Astrolabe_Hit,10,context.allocator),
		}
		defer delete(workspace.cell_order); defer delete(workspace.top_hits)
		seen:=make([]bool,len(records),context.allocator); defer delete(seen)
		for qi in 0..<128 {
			query_base:=[64]f64{}
			query_fiber:=Quat{0.4,0,0,0}
			if structured { query_base[qi%16]=1 }
			else {
				rng:=Rng{0x53455854414e5400+u64(qi)}
				for d in 0..<64 { query_base[d]=rng_range(&rng,-1,1) }
				norm:=0.0; for v in query_base { norm+=v*v }; inv:=1/math.sqrt(norm); for d in 0..<64 { query_base[d]*=inv }
				query_fiber=quat_scale(rand_unit_quat(&rng),0.4)
			}
			query:=Astrolabe_Query{base=query_base[:],fiber=query_fiber,alpha_base=0.8,alpha_fiber=0.2}
			oracle: [10]Astrolabe_Hit
			oracle_result:=astrolabe_search_topk(query,records,oracle[:])
			if oracle_result.status!=.Present { pass=false; continue }
			for i in 0..<len(seen) { seen[i]=false }
			result:=sextant_search_topk(query,index,&workspace,1.0e-12,1.0e-12)
			if result.status!=.Present || result.count!=oracle_result.count { pass=false; continue }
			for k in 0..<result.count {
				got,want:=workspace.top_hits[k],oracle[k]
				if got.id!=want.id || math.abs(got.score-want.score)>1.0e-12 { pass=false }
				if int(got.record_index)<len(seen) { seen[got.record_index]=true }
			}
			threshold:=workspace.top_hits[result.count-1].score
			for ri in 0..<len(records) {
				if seen[ri] { continue }
				candidate,cst:=astrolabe_score(query,records[ri])
				if cst!=.Present { pass=false; continue }
				if candidate.score>threshold || (candidate.score==threshold && candidate.id<workspace.top_hits[result.count-1].id) { false_exclusions+=1; pass=false }
			}
			if structured { structured_skipped+=result.counters.items_skipped; structured_total+=u32(len(records)) }
		}
	}
	return pass && false_exclusions==0 && structured_total==128*1024 && structured_skipped*2>=structured_total,structured_skipped,structured_total,false_exclusions
}

sprint2_make_records :: proc(structured:bool) -> (records:[]Astrolabe_Record,bases:[]f64) {
	n,dim:=1024,64
	records=make([]Astrolabe_Record,n,context.allocator)
	bases=make([]f64,n*dim,context.allocator)
	rng:=Rng{0x4f52424954414c32+u64(bool_to_u8(structured))}
	for i in 0..<n {
		b:=bases[i*dim:(i+1)*dim]
		if structured { b[(i/64)%16]=1 }
		else { for d in 0..<dim { b[d]=rng_range(&rng,-1,1) }; norm:=0.0; for x in b { norm+=x*x }; inv:=1/math.sqrt(norm); for d in 0..<dim { b[d]*=inv } }
		fiber:=Quat{0.03,0,0,0}
		if i/64==0 { fiber=Quat{0.75,0,0,0} }
		if !structured { fiber=quat_scale(rand_unit_quat(&rng),rng_range(&rng,0.02,0.9)) }
		records[i]=Astrolabe_Record{id=u64(i+1),node=Node_ID(i),entity=Entity_ID(i+1),fiber_index=u32(i),base=b,fiber=fiber}
	}
	return
}

sprint2_u1_gate :: proc() -> (pass:bool,corner_cuts,queries,oracle_mismatches:u32) {
	pass=true
	candidates: [256]U1_Candidate
	top: [10]U1_Candidate
	selected: [256]bool
	corner_cut_observed:=false
	for distribution in 0..<5 {
		rng:=Rng{0x5531504f4c59474f+u64(distribution)}
		for i in 0..<len(candidates) {
			phase:=rng_range(&rng,-math.PI,math.PI)
			radius:=rng_f64(&rng)
			switch distribution {
			case 1: phase=0.4+0.12*rng_range(&rng,-1,1)
			case 2: phase=(i%2==0 ? 0.08 : math.PI-0.08)+0.1*rng_range(&rng,-1,1)
			case 3: radius=math.pow(rng_f64(&rng),3)
			case 4: radius=0.998+0.001*rng_f64(&rng)
			case: // Uniform phase and radius.
			}
			candidates[i]=U1_Candidate{id=u64(i+1),re=radius*math.cos(phase),im=radius*math.sin(phase)}
			selected[i]=false
		}
		// Independent exact oracle: select by the closed-form phase supremum |g|.
		oracle: [10]U1_Candidate
		for k in 0..<len(oracle) {
			best:=-1; best_score:=-1.0
			for i in 0..<len(candidates) {
				if selected[i] do continue
				score:=math.sqrt(candidates[i].re*candidates[i].re+candidates[i].im*candidates[i].im)
				if score>best_score || (score==best_score && (best<0 || candidates[i].id<candidates[best].id)) { best,best_score=i,score }
			}
			if best<0 do return false,corner_cuts,queries,oracle_mismatches
			selected[best]=true; oracle[k]=candidates[best]
		}
		apertures:=[3]int{4,8,12}
		for m in apertures {
			result:=sextant_u1_polygon_search(candidates[:],m,top[:])
			queries+=1
			if result.status!=.Present || result.count!=len(oracle) { pass=false; continue }
			effective_m:=m
			if distribution==4 && m<12 do effective_m=12
			if result.counters.cells_visited<u32(effective_m) || result.counters.cells_visited>u32(len(candidates)+12) { pass=false; continue }
			corner_cuts+=result.counters.cells_visited-u32(effective_m)
			if result.counters.cells_visited>u32(effective_m) do corner_cut_observed=true
			for k in 0..<len(oracle) { if top[k].id!=oracle[k].id { oracle_mismatches+=1; pass=false } }
			for candidate in candidates {
				lo,hi,st:=u1_polygon_bounds(candidate,m)
				exact:=math.sqrt(candidate.re*candidate.re+candidate.im*candidate.im)
				if st!=.Present || lo>exact+1.0e-12 || hi<exact || math.abs(hi-exact)>1.0e-14 { pass=false; oracle_mismatches+=1 }
			}
		}
	}
	return pass && corner_cut_observed,corner_cuts,queries,oracle_mismatches
}

sprint2_consensus_gate :: proc() -> bool {
	bundle:=Orbital_Bundle{}
	bundle_init(&bundle,Bundle_ID(3),Three_Cursor_Stamp{evidence_baseline_rev=1,bound_transport_rev=1,query_cert_rev=1,score_contract_id=ORBITAL_SCORE_CONTRACT})
	defer delete(bundle.anchors); defer delete(bundle.fibers); defer delete(bundle.edges); defer delete(bundle.sheaves)
	for i in 0..<3 { append(&bundle.anchors,Hopf_Anchor{entity=Entity_ID(i+1),bundle=bundle.id,dim=1}) }
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(0),dst=Node_ID(1),rotor=quat_one,strength=1})
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(1),dst=Node_ID(2),rotor=quat_one,strength=1})
	loop_rotor,_:=rotor_from_axis_angle([3]f64{0,0,1},0.7)
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(2),dst=Node_ID(0),rotor=loop_rotor,strength=1})
	cycle:=[3]u32{0,1,2}
	loop:=loop_holonomy(&bundle,Node_ID(0),cycle[:])
	if loop.status!=.Valid_Tension || loop.twist_rad<0.7 do return false
	cfg:=Attractor_Config{evidence_mass=9,s0=1,eta=0.5,kappa=2.5}
	bipolar:=[2]Evidence_Direction{Evidence_Direction{0.5,quat_one},Evidence_Direction{0.5,quat_scale(quat_one,-1)}}
	contested:=astrolabe_multi_path_consensus(Quat{0.2,0,0,0},bipolar[:],cfg,quat_one,loop,0.4,0.1)
	if !contested.has_tension || contested.tension.status!=.Valid_Tension || contested.primary.status!=.Present || contested.alternate.status!=.Present || contested.primary.z.w<=0 || contested.alternate.z.w>=0 || contested.coherence>1.0e-12 do return false
	coherent:=[1]Evidence_Direction{Evidence_Direction{1,quat_one}}
	stable:=astrolabe_multi_path_consensus(Quat{0.2,0,0,0},coherent[:],cfg,quat_one,loop,0.4,0.1)
	if stable.has_tension || stable.primary.status!=.Present || stable.alternate.status==.Present do return false
	noise:=[8]Evidence_Direction{
		Evidence_Direction{0.125,Quat{1,0,0,0}},Evidence_Direction{0.125,Quat{-1,0,0,0}},
		Evidence_Direction{0.125,Quat{0,1,0,0}},Evidence_Direction{0.125,Quat{0,-1,0,0}},
		Evidence_Direction{0.125,Quat{0,0,1,0}},Evidence_Direction{0.125,Quat{0,0,-1,0}},
		Evidence_Direction{0.125,Quat{0,0,0,1}},Evidence_Direction{0.125,Quat{0,0,0,-1}},
	}
	noisy:=astrolabe_multi_path_consensus(Quat{0.2,0,0,0},noise[:],cfg,quat_one,loop,0.4,0.1)
	if noisy.has_tension || noisy.primary.status!=.Present || quat_norm(noisy.primary.z)>1.0e-6 do return false
	loop.lookup=.Present; loop.status=.Tree_No_Holonomy_Authority
	tree:=astrolabe_multi_path_consensus(Quat{0.2,0,0,0},bipolar[:],cfg,quat_one,loop,0.4,0.1)
	return !tree.has_tension && tree.primary.status==.Present && sprint2_additive_consensus_gate()
}

sprint2_additive_consensus_gate :: proc() -> bool {
	bundle:=Orbital_Bundle{}
	bundle_init(&bundle,Bundle_ID(31),Three_Cursor_Stamp{evidence_baseline_rev=4,bound_transport_rev=2,query_cert_rev=7,score_contract_id=ORBITAL_SCORE_CONTRACT})
	defer delete(bundle.anchors); defer delete(bundle.fibers); defer delete(bundle.edges); defer delete(bundle.sheaves)
	bases:[64][4]f64
	records:[64]Astrolabe_Record
	for i in 0..<64 {
		entity:=Entity_ID(i+1)
		append(&bundle.anchors,Hopf_Anchor{entity=entity,bundle=bundle.id,dim=4})
		fiber:=Quat{0.6,0,0,0}
		append(&bundle.fibers,Hopf_Fiber{id=Fiber_ID(i+1),entity=entity,bundle=bundle.id,z=fiber,kind=.Mechanical,strength=1,confidence=1})
		x:=0.25+0.10*f64(63-i)/63
		if i==0 do x=1
		if i==1 do x=0.99
		if i==2 do x=0.4
		bases[i]=[4]f64{x,math.sqrt(max(0.0,1-x*x)),0,0}
		records[i]=Astrolabe_Record{id=u64(i+1),node=Node_ID(i),entity=entity,source_id=u64(i+100),fiber_index=u32(i),kind=.Mechanical,base=bases[i][:],fiber=fiber}
	}
	rotor,_:=rotor_from_axis_angle([3]f64{0,0,1},0.7)
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(0),dst=Node_ID(2),rotor=quat_one,strength=1})
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(1),dst=Node_ID(2),rotor=quat_scale(quat_one,-1),strength=1})
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(2),dst=Node_ID(0),rotor=rotor,strength=1})
	cycle_edges:=[2]u32{0,2}
	cycle:=loop_holonomy(&bundle,Node_ID(0),cycle_edges[:])
	if cycle.status!=.Valid_Tension || cycle.twist_rad<0.69 do return false
	query_base:=[4]f64{1,0,0,0}
	query:=Astrolabe_Query{base=query_base[:],fiber=Quat{0.4,0,0,0},alpha_base=0.8,alpha_fiber=0.2}
	top:=[3]Astrolabe_Hit{}
	seed_hits:=[3]Astrolabe_Hit{}
	rerank_hits:=[3]Astrolabe_Hit{}
	routes:[64]Recruitment_Hit
	evidence:[8*64]Evidence_Direction
	ws:=Astrolabe_Additive_Workspace{seed_hits=seed_hits[:],rerank_hits=rerank_hits[:],route_hits=routes[:],evidence=evidence[:]}
	baseline,_:=astrolabe_score(query,records[2])
	cfg:=Attractor_Config{s0=1,eta=0.5,kappa=2.5}
	result:=astrolabe_search_additive_consensus(query,records[:],&bundle,2,2,cfg,cycle,0.08,0.4,0.1,&ws,top[:])
	if result.status!=.Present || result.count!=3 do return false
	for hit in top[:result.count] {
		if hit.id==records[2].id {
			return hit.score>baseline.score && hit.has_tension && hit.tension.status==.Valid_Tension &&
				hit.tension.cycle_len==cycle.cycle_len && hit.tension.stamp==cycle.stamp
		}
	}
	return false
}

sprint2_warm_allocation_gate :: proc() -> (allocations,bad_frees:int) {
	query_base:=[4]f64{1,0,0,0}
	query:=Astrolabe_Query{base=query_base[:],fiber=Quat{0.3,0,0,0},alpha_base=0.7,alpha_fiber=0.3}
	base0:=[4]f64{1,0,0,0}; base1:=[4]f64{0,1,0,0}
	records:=[2]Astrolabe_Record{
		{id=1,node=Node_ID(0),entity=Entity_ID(1),fiber_index=0,base=base0[:],fiber=Quat{0.5,0,0,0}},
		{id=2,node=Node_ID(1),entity=Entity_ID(2),fiber_index=0,base=base1[:],fiber=Quat{0.6,0,0,0}},
	}
	cell_center:=[4]f64{0.7071067811865476,0.7071067811865476,0,0}
	cell_lower:=[4]f64{0,0,0,0}; cell_upper:=[4]f64{1,1,0,0}
	cell:=Orbit_Cell{base_center=cell_center[:],base_lower=cell_lower[:],base_upper=cell_upper[:],base_radius=math.PI/4+1.0e-12,fiber_center=Quat{0.55,0,0,0},fiber_radius=0.051,fiber_lower=[4]f64{0.49,0,0,0},fiber_upper=[4]f64{0.61,0,0,0}}
	cells:=[1]Orbit_Cell{cell}
	members:=[2]u32{0,1}
	idx:=Sextant_Index{dim=4,records=records[:],cells=cells[:],members=members[:]}
	order:=[1]Orbit_Bound_Work{}
	top:=[2]Astrolabe_Hit{}
	ws:=Sextant_Workspace{cell_order=order[:],top_hits=top[:]}
	u1:=[2]U1_Candidate{{1,0,0},{2,0.5,0}}
	u1top:=[2]U1_Candidate{}
	bundle:=Orbital_Bundle{}
	bundle_init(&bundle,Bundle_ID(1),Three_Cursor_Stamp{})
	defer delete(bundle.anchors); defer delete(bundle.fibers); defer delete(bundle.edges); defer delete(bundle.sheaves)
	append(&bundle.anchors,Hopf_Anchor{entity=Entity_ID(1),bundle=bundle.id,dim=4})
	append(&bundle.anchors,Hopf_Anchor{entity=Entity_ID(2),bundle=bundle.id,dim=4})
	append(&bundle.fibers,Hopf_Fiber{id=Fiber_ID(1),entity=Entity_ID(2),bundle=bundle.id,z=records[1].fiber,kind=.Identity,strength=1,confidence=1})
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(0),dst=Node_ID(1),rotor=quat_one,strength=1})
	additive_top:=[2]Astrolabe_Hit{}
	consensus_top:=[2]Astrolabe_Hit{}
	seed_hits:=[2]Astrolabe_Hit{}
	rerank_hits:=[2]Astrolabe_Hit{}
	route_hits:[64]Recruitment_Hit
	evidence:[64]Evidence_Direction
	additive_ws:=Astrolabe_Additive_Workspace{seed_hits=seed_hits[:],rerank_hits=rerank_hits[:],route_hits=route_hits[:],evidence=evidence[:]}
	consensus_cfg:=Attractor_Config{s0=1,eta=0.5,kappa=2.5}
	no_cycle:=Holonomy_Result{status=.Tree_No_Holonomy_Authority,lookup=.Present}
	tracker:mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracker,context.allocator); defer mem.tracking_allocator_destroy(&tracker)
	old:=context.allocator; context.allocator=mem.tracking_allocator(&tracker)
	for _ in 0..<1000 {
		_,_ = astrolabe_score(query,records[0])
		_ = astrolabe_search_additive(query,records[:],&bundle,1,1,additive_top[:])
		_ = astrolabe_search_additive_consensus(query,records[:],&bundle,1,1,consensus_cfg,no_cycle,0.05,0.4,0.1,&additive_ws,consensus_top[:])
		_,_ = sextant_cell_bound(query,cell,4,1.0e-12,1.0e-12)
		_ = sextant_search_topk(query,idx,&ws,1.0e-12,1.0e-12)
		_ = sextant_u1_polygon_search(u1[:],8,u1top[:])
	}
	context.allocator=old
	allocations=int(tracker.total_allocation_count); bad_frees=len(tracker.bad_free_array)
	return
}

bool_to_u8 :: #force_inline proc "contextless" (value:bool) -> u8 { return value ? 1 : 0 }
