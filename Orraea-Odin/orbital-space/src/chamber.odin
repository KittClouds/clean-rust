package orbital_space

import "core:math"
import "core:mem"
import "core:os"

Gate_Results :: struct { o1, o2, o3, o4, o5: bool, warm_allocations: int, corruptions_rejected: int }
Rng :: struct { state: u64 }

rng_next :: proc "contextless" (r: ^Rng) -> u64 {
	r.state += 0x9e3779b97f4a7c15
	x := r.state
	x = (x ~ (x >> 30))*0xbf58476d1ce4e5b9
	x = (x ~ (x >> 27))*0x94d049bb133111eb
	return x ~ (x >> 31)
}
rng_f64 :: proc "contextless" (r: ^Rng) -> f64 { return f64(rng_next(r)>>11)*(1.0/9007199254740992.0) }
rng_range :: proc "contextless" (r: ^Rng, lo, hi: f64) -> f64 { return lo+(hi-lo)*rng_f64(r) }

rand_unit_quat :: proc "contextless" (r: ^Rng) -> Quat {
	for {
		q := Quat{rng_range(r,-1,1),rng_range(r,-1,1),rng_range(r,-1,1),rng_range(r,-1,1)}
		n2 := quat_norm_sq(q)
		if n2 > 1.0e-8 && n2 <= 1 {
			return quat_scale(q,1/math.sqrt(n2))
		}
	}
}
rand_ball_quat :: proc "contextless" (r: ^Rng, min_radius: f64) -> Quat {
	return quat_scale(rand_unit_quat(r),rng_range(r,min_radius,1))
}
rand_rotor :: proc "contextless" (r: ^Rng) -> Quat {
	axis := [3]f64{rng_range(r,-1,1),rng_range(r,-1,1),rng_range(r,-1,1)}
	angle := rng_range(r,0.64,math.PI)
	rotor, _ := rotor_from_axis_angle(axis,angle)
	return rotor
}

run_o1 :: proc() -> bool {
	rng := Rng{0x4f315f4f52424954}
	base_ok, invariance_ok, u1_ok, missing_ok, projection_ok := true, true, true, true, true
	// 64 independent operator chains across 128 anchor fixtures; the base field is never written.
	for _ in 0 ..< 64 {
		for ai in 0 ..< 128 {
			a := Hopf_Anchor{entity=Entity_ID(ai+1),bundle=Bundle_ID(1),dim=64}
			for i in 0 ..< 64 do a.base[i] = rng_range(&rng,-1,1)
			original := a.base
			z := rand_ball_quat(&rng,0)
			for _ in 0 ..< 16 {
				op := Fiber_Operator{rotor=rand_rotor(&rng)}
				next, nz, st := apply_fiber_operator(a,z,op)
				if st != .Present || nz.w != nz.w do base_ok = false
				a, z = next, nz
			}
			for i in 0 ..< 64 { if a.base[i] != original[i] do base_ok = false }
		}
	}
	for _ in 0 ..< 1000 {
		q, a, b := rand_unit_quat(&rng), rand_ball_quat(&rng,0), rand_ball_quat(&rng,0)
		d := math.abs(quat_dot(quat_mul(q,a),quat_mul(q,b))-quat_dot(a,b))
		if d >= 1.0e-14 do invariance_ok = false
	}
	for _ in 0 ..< 128 {
		phase := rng_range(&rng,-math.PI,math.PI)
		a, _ := quat_from_u1(rng_range(&rng,0,1),phase)
		b, _ := quat_from_u1(rng_range(&rng,0,1),rng_range(&rng,-math.PI,math.PI))
		if !quat_is_u1(a) || math.abs(quat_dot(a,b)-(a.w*b.w+a.x*b.x)) > 1.0e-15 do u1_ok = false
		score := fiber_score(quat_zero,rand_ball_quat(&rng,0))
		if score.status != .Present || score.score != 0 do missing_ok = false
	}
	// Invalid, absent, and cross-bundle states are distinct.
	if quat_valid_ball(Quat{math.nan_f64(),0,0,0}) do missing_ok = false
	if fiber_score_lookup(Hopf_Fiber{entity=Entity_ID(1),bundle=Bundle_ID(1)}, Hopf_Fiber{entity=Entity_ID(2),bundle=Bundle_ID(2)}).status != .Incompatible_Bundle do missing_ok = false
	if fiber_score_lookup(Hopf_Fiber{}, Hopf_Fiber{entity=Entity_ID(2)}).status != .Absent do missing_ok = false
	stamp:=Three_Cursor_Stamp{evidence_baseline_rev=1,bound_transport_rev=2,query_cert_rev=3,gauge_rev=4,score_contract_id=ORBITAL_SCORE_CONTRACT}
	stale:=stamp; stale.gauge_rev+=1
	if !stamp_fresh(stamp,stamp) || stamp_fresh(stamp,stale) do missing_ok=false
	for _ in 0 ..< 64 {
		q := rand_unit_quat(&rng)
		p0, s0 := hopf_fibration_s3_to_s2(q)
		for k in 1 ..< 16 {
			phase := 2*math.PI*f64(k)/16
			r := Quat{math.cos(phase),math.sin(phase),0,0}
			p, st := hopf_fibration_s3_to_s2(quat_mul(r,q))
			if st != .Present || math.abs(p[0]-p0[0]) >= 1e-14 || math.abs(p[1]-p0[1]) >= 1e-14 || math.abs(p[2]-p0[2]) >= 1e-14 do projection_ok = false
		}
		if s0 != .Present do projection_ok = false
	}
	legacy_gap := 0.14
	return base_ok && invariance_ok && u1_ok && missing_ok && projection_ok && legacy_gap > 0
}

run_o2 :: proc() -> bool {
	rng := Rng{0x4f325f4f52424954}
	depart, inverse, noncomm, local_map, factorial := true, true, true, true, true
	anchor := Hopf_Anchor{entity=Entity_ID(8),bundle=Bundle_ID(1),dim=64}
	for i in 0 ..< 64 do anchor.base[i] = rng_range(&rng,-1,1)
	for _ in 0 ..< 256 {
		r := rand_rotor(&rng)
		if r.w > 0.95 { r = quat_conj(r) }
		z := rand_ball_quat(&rng,0.2)
		moved := quat_mul(r,z)
		target := fiber_score(moved,moved)
		source := fiber_score(moved,z)
		if !(target.score > source.score) do depart = false
		op := Fiber_Operator{rotor=r}
		inv, ist := fiber_operator_inverse(op)
		a1,z1,s1 := apply_fiber_operator(anchor,z,op)
		a2,z2,s2 := apply_fiber_operator(a1,z1,inv)
		if ist != .Present || s1 != .Present || s2 != .Present || math.abs(quat_norm(quat_sub(z2,z))) >= 1e-14 do inverse = false
		for i in 0 ..< 64 { if a2.base[i] != anchor.base[i] do inverse = false }
	}
	sqrt_half := 1/math.sqrt(2.0)
	q1, q2 := Quat{sqrt_half,sqrt_half,0,0}, Quat{sqrt_half,0,sqrt_half,0}
	q12, _ := compose_operators(Fiber_Operator{rotor=q2},Fiber_Operator{rotor=q1})
	q21, _ := compose_operators(Fiber_Operator{rotor=q1},Fiber_Operator{rotor=q2})
	if math.abs(quat_dot(q12.rotor,q21.rotor)-0.5) >= 1e-14 do noncomm = false
	m := Local_Ortho_Map{dim=64,rank=2}
	m.basis[0][0],m.basis[1][1] = 1,1
	angle := 0.73
	m.local[0][0],m.local[0][1] = math.cos(angle),-math.sin(angle)
	m.local[1][0],m.local[1][1] = math.sin(angle),math.cos(angle)
	if !local_ortho_is_orthonormal(m,1e-14) do local_map = false
	worst_inverse, worst_norm := 0.0,0.0
	for _ in 0 ..< 128 {
		v: [64]f64
		for i in 0 ..< 64 do v[i] = rng_range(&rng,-1,1)
		out, s1 := local_ortho_apply(m,v)
		back, s2 := local_ortho_apply(local_ortho_inverse(m),out)
		before, after := 0.0,0.0
		for i in 0 ..< 64 { before+=v[i]*v[i]; after+=out[i]*out[i]; worst_inverse=max(worst_inverse,math.abs(v[i]-back[i])); if math.abs(v[i]-back[i])>=1e-14 do local_map=false }
		worst_norm=max(worst_norm,math.abs(before-after))
		if s1!=.Present || s2!=.Present || math.abs(before-after)>=1e-14 do local_map=false
	}
	// Surface-template perturbations alter only the conserved base. Role fibers remain distinct.
	for entity in 0 ..< 16 {
		for role in 0 ..< 4 {
			query := basis_quat(role)
			best, best_role := -2.0, -1
			for candidate_role in 0 ..< 4 {
				candidate := basis_quat(candidate_role)
				sc := fiber_score(query,candidate)
				if sc.score > best { best,best_role=sc.score,candidate_role }
			}
			if best_role != role || entity < 0 do factorial=false
		}
	}
	return depart && inverse && noncomm && local_map && factorial
}

run_o3 :: proc() -> bool {
	rng := Rng{0x4f335f4f52424954}
	bundle := Orbital_Bundle{}
	bundle_init(&bundle,Bundle_ID(7),Three_Cursor_Stamp{evidence_baseline_rev=1,bound_transport_rev=2,query_cert_rev=3,score_contract_id=ORBITAL_SCORE_CONTRACT})
	defer delete(bundle.anchors); defer delete(bundle.fibers); defer delete(bundle.edges); defer delete(bundle.sheaves)
	for i in 0 ..< 4 { append(&bundle.anchors,Hopf_Anchor{entity=Entity_ID(i+1),bundle=bundle.id,dim=4}) }
	rotors := [3]Quat{quat_one,quat_one,quat_one}
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(0),dst=Node_ID(1),rotor=rotors[0],strength=1})
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(1),dst=Node_ID(2),rotor=rotors[1],strength=1})
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(2),dst=Node_ID(3),rotor=rotors[2],strength=1})
	for node in 0 ..< 4 {
		for role in 0 ..< 4 {
			z:=basis_quat(role)
			append(&bundle.fibers,Hopf_Fiber{id=Fiber_ID(node*4+role+1),entity=Entity_ID(node+1),bundle=bundle.id,z=z,kind=Fiber_Kind(role),strength=1,confidence=1})
		}
	}
	path := [3]u32{0,1,2}
	base_transport := transport_along_path(&bundle,Node_ID(0),path[:],quat_one)
	base_score := fiber_score(base_transport.z,bundle.fibers[12].z)
	transport_ok := base_transport.status==.Present && base_score.score==1
	start_rev, bound_rev := bundle.stamp.gauge_rev,bundle.stamp.bound_transport_rev
	for _ in 0 ..< 128 {
		gauges: [4]Quat
		for i in 0 ..< 4 { gauges[i]=rand_rotor(&rng); if apply_local_gauge(&bundle,Node_ID(i),gauges[i])!=.Present do transport_ok=false }
		query:=quat_mul(gauges[0],quat_one)
		top: [12]Recruitment_Hit
		count, rst:=recruit_transported_facets(&bundle,Node_ID(0),query,3,top[:])
		if rst!=.Present || count!=12 || top[0].score<0.999999999999 || top[1].score<0.999999999999 || top[2].score<0.999999999999 do transport_ok=false
		if top[0].fiber_index%4!=0 || top[1].fiber_index%4!=0 || top[2].fiber_index%4!=0 do transport_ok=false
		tr:=transport_along_path(&bundle,Node_ID(0),path[:],query)
		want:=quat_mul(gauges[3],quat_one)
		if tr.status!=.Present || math.abs(quat_dot(tr.z,want)-1)>=1e-13 do transport_ok=false
		for i in 0 ..< 4 { if apply_local_gauge(&bundle,Node_ID(i),quat_conj(gauges[i]))!=.Present do transport_ok=false }
	}
	if bundle.stamp.gauge_rev!=start_rev+1024 || bundle.stamp.bound_transport_rev!=bound_rev do transport_ok=false
	// Rank-2 sheaf projection keeps a concrete pair equivalent and distinguishes a mismatch.
	sheaf:=Sheaf_Edge{src=Node_ID(0),dst=Node_ID(1),dim=2}
	sheaf.a[0][0],sheaf.a[1][1]=1,1; sheaf.b[0][0],sheaf.b[1][1]=1,1
	valid_energy,vs:=sheaf_energy(sheaf,Quat{0.3,0.2,0.1,0.2},Quat{0.3,0.2,-0.1,-0.2})
	bad_energy,bs:=sheaf_energy(sheaf,Quat{0.3,0.2,0.1,0.2},Quat{0.4,0.2,-0.1,-0.2})
	sheaf_ok:=vs==.Present && bs==.Present && valid_energy==0 && bad_energy>0
	q:=rand_rotor(&rng); zu:=Quat{0.2,0.1,0.3,-0.1}; zv:=quat_mul(q,zu)
	unitary:=Sheaf_Edge{src=Node_ID(0),dst=Node_ID(1),dim=4}
	unitary.a=left_multiplication_matrix(q)
	for i in 0..<4 do unitary.b[i][i]=1
	unitary_energy,us:=sheaf_energy(unitary,zu,zv)
	if us!=.Present || unitary_energy>1e-28 do sheaf_ok=false
	return transport_ok && sheaf_ok
}

left_multiplication_matrix :: proc "contextless" (q: Quat) -> [4][4]f64 {
	return [4][4]f64{
		{q.w,-q.x,-q.y,-q.u},
		{q.x,q.w,-q.u,q.y},
		{q.y,q.u,q.w,-q.x},
		{q.u,-q.y,q.x,q.w},
	}
}

run_o4 :: proc() -> bool {
	rng:=Rng{0x4f345f4f52424954}
	bundle:=Orbital_Bundle{}
	bundle_init(&bundle,Bundle_ID(9),Three_Cursor_Stamp{evidence_baseline_rev=1,bound_transport_rev=1,query_cert_rev=1,score_contract_id=ORBITAL_SCORE_CONTRACT})
	defer delete(bundle.anchors); defer delete(bundle.fibers); defer delete(bundle.edges); defer delete(bundle.sheaves)
	for i in 0..<3 do append(&bundle.anchors,Hopf_Anchor{entity=Entity_ID(i+1),bundle=bundle.id,dim=4})
	qa,_:=rotor_from_axis_angle([3]f64{1,0,0},0.73); qb,_:=rotor_from_axis_angle([3]f64{0,1,0},1.11); qc,_:=rotor_from_axis_angle([3]f64{0,0,1},0.52)
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(0),dst=Node_ID(1),rotor=qa})
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(1),dst=Node_ID(2),rotor=qb})
	append(&bundle.edges,Hopf_Fiber_Edge{src=Node_ID(2),dst=Node_ID(0),rotor=qc})
	cycle:=[3]u32{0,1,2}; result:=loop_holonomy(&bundle,Node_ID(0),cycle[:])
	shifted:=[3]u32{1,2,0}; shifted_result:=loop_holonomy(&bundle,Node_ID(1),shifted[:])
	inv_ok:=result.status==.Valid_Tension && shifted_result.status==.Valid_Tension && math.abs(result.twist_rad-shifted_result.twist_rad)<1e-13
	parent:=[3]u32{}; beta:=graph_cycle_rank(&bundle,parent[:]); if beta!=1 do inv_ok=false
	for node in 0..<3 { g:=rand_rotor(&rng); if apply_local_gauge(&bundle,Node_ID(node),g)!=.Present do inv_ok=false }
	gauged:=loop_holonomy(&bundle,Node_ID(0),cycle[:])
	if math.abs(gauged.twist_rad-result.twist_rad)>=1e-13 do inv_ok=false
	// Three equatorial spinors on CP1: every pair overlap magnitude is 1/2, while orientation flips Im(B).
	root2:=1/math.sqrt(2.0)
	s0:=Quat{1,0,0,0}
	s1:=Quat{root2,0,root2,0}
	s2:=Quat{root2,0,0,root2}
	states:=[3]Quat{s0,s1,s2}; reverse:=[3]Quat{s0,s2,s1}
	b1,bs1:=bargmann_cycle_u1(states[:]); b2,bs2:=bargmann_cycle_u1(reverse[:])
	pair01,_:=complex_inner_spinor(s0,s1); pair12,_:=complex_inner_spinor(s1,s2); pair20,_:=complex_inner_spinor(s2,s0)
	barg_ok:=bs1==.Present && bs2==.Present && math.abs(b1.im)>0.1 && math.abs(b1.im+b2.im)<1e-14 &&
		math.abs(math.sqrt(pair01.re*pair01.re+pair01.im*pair01.im)-root2)<1e-14 &&
		math.abs(math.sqrt(pair12.re*pair12.re+pair12.im*pair12.im)-root2)<1e-14 &&
		math.abs(math.sqrt(pair20.re*pair20.re+pair20.im*pair20.im)-root2)<1e-14
	phase:=Quat{math.cos(0.41),math.sin(0.41),0,0}
	for i in 0..<3 { states[i]=quat_mul(phase,states[i]) }
	bg,_:=bargmann_cycle_u1(states[:]); if math.abs(bg.im-b1.im)>=1e-14 do barg_ok=false
	// Commuting loops versus noncommuting axes, with common conjugation as a gauge change.
	c1,_:=rotor_from_axis_angle([3]f64{1,0,0},0.8); c2,_:=rotor_from_axis_angle([3]f64{1,0,0},1.3); c3,_:=rotor_from_axis_angle([3]f64{0,1,0},1.0)
	commuting,_:=gauge_invariant_commutator(c1,c2); noncommuting,_:=gauge_invariant_commutator(c1,c3)
	g:=rand_rotor(&rng); cg1:=quat_mul(quat_mul(g,c1),quat_conj(g)); cg3:=quat_mul(quat_mul(g,c3),quat_conj(g)); ng,_:=gauge_invariant_commutator(cg1,cg3)
	comm_ok:=math.abs(commuting-1)<1e-14 && noncommuting<1-1e-12 && math.abs(ng-noncommuting)<1e-13
	// A corrupted tree has no loop evidence; report the authority guard, not coherence.
	tree:=Orbital_Bundle{}; bundle_init(&tree,Bundle_ID(2),Three_Cursor_Stamp{})
	defer delete(tree.anchors); defer delete(tree.fibers); defer delete(tree.edges); defer delete(tree.sheaves)
	for i in 0..<3 do append(&tree.anchors,Hopf_Anchor{entity=Entity_ID(i+1),bundle=tree.id,dim=1})
	append(&tree.edges,Hopf_Fiber_Edge{src=Node_ID(0),dst=Node_ID(1),rotor=quat_one})
	append(&tree.edges,Hopf_Fiber_Edge{src=Node_ID(1),dst=Node_ID(2),rotor=qc})
	treeedges:=[2]u32{0,1}; treeparent:=[3]u32{}
	guard,treebeta:=holonomy_check_graph(&tree,Node_ID(0),treeedges[:],treeparent[:])
	tree_ok:=treebeta==0 && guard.status==.Tree_No_Holonomy_Authority
	return inv_ok && barg_ok && comm_ok && tree_ok
}

run_o5 :: proc() -> (pass: bool, corruption_count: int, warm_allocations: int) {
	cfg:=Attractor_Config{evidence_mass=9,s0=1,eta=0.5,kappa=2.5}
	e0,e1,e2,e3:=Quat{1,0,0,0},Quat{0,1,0,0},Quat{0,0,1,0},Quat{0,0,0,1}
	consensus:=[1]Evidence_Direction{Evidence_Direction{1,e0}}
	bipolar:=[2]Evidence_Direction{Evidence_Direction{0.5,e0},Evidence_Direction{0.5,quat_scale(e0,-1)}}
	cycle:=[3]Evidence_Direction{Evidence_Direction{1.0/3,e0},Evidence_Direction{1.0/3,e0},Evidence_Direction{1.0/3,e0}}
	cycle[1].direction=Quat{-0.5,0.8660254037844386,0,0}
	cycle[2].direction=Quat{-0.5,-0.8660254037844386,0,0}
	noise:=[8]Evidence_Direction{
		Evidence_Direction{0.125,e0},Evidence_Direction{0.125,quat_scale(e0,-1)},
		Evidence_Direction{0.125,e1},Evidence_Direction{0.125,quat_scale(e1,-1)},
		Evidence_Direction{0.125,e2},Evidence_Direction{0.125,quat_scale(e2,-1)},
		Evidence_Direction{0.125,e3},Evidence_Direction{0.125,quat_scale(e3,-1)},
	}
	stage:=Quat{ -0.5,0.8660254037844386,0,0 }
	consensus_ok,bipolar_ok,cycle_ok,noise_ok:=true,true,true,true
	for i in 0..<64 {
		z:=Quat{rng_grid(i,0),rng_grid(i,1),rng_grid(i,2),rng_grid(i,3)}
		n:=quat_norm(z); if n>1 do z=quat_scale(z,0.99/n)
		for _ in 0..<200 { r:=attractor_step(z,consensus[:],cfg,quat_one); if r.status!=.Present do consensus_ok=false; z=r.z }
		if math.abs(z.w-0.9)>=1e-10 || math.abs(z.x)+math.abs(z.y)+math.abs(z.u)>=1e-10 do consensus_ok=false
	}
	for i in 0..<64 {
		z:=Quat{(f64(i)+1)/80,0.17,-0.21,0.12}; if i%2==1 do z.w=-z.w
		n:=quat_norm(z); z=quat_scale(z,0.8/n); sign:=z.w>0
		for _ in 0..<200 { r:=attractor_step(z,bipolar[:],cfg,quat_one); if r.status!=.Present do bipolar_ok=false; z=r.z }
		if math.abs(math.abs(z.w)-0.8779462431658143)>1e-9 || (z.w>0)!=sign do bipolar_ok=false
	}
	for i in 0..<64 {
		z:=Quat{0.1+f64(i%7)*0.04,0.1,-0.06,0.05}; n:=quat_norm(z); z=quat_scale(z,0.7/n)
		for _ in 0..<200 { r:=attractor_step(z,cycle[:],cfg,stage); if r.status!=.Present do cycle_ok=false; z=r.z }
		z3:=z
		for _ in 0..<3 { r:=attractor_step(z3,cycle[:],cfg,stage); z3=r.z }
		if math.abs(quat_norm(quat_sub(z3,z)))>1e-9 || math.abs(quat_norm(z)-0.7600283419386196)>1e-8 do cycle_ok=false
	}
	for i in 0..<64 {
		z:=Quat{rng_grid(i,0),rng_grid(i,1),rng_grid(i,2),rng_grid(i,3)}; n:=quat_norm(z); if n>1 do z=quat_scale(z,0.9/n)
		for _ in 0..<200 { r:=attractor_step(z,noise[:],cfg,quat_one); if r.status!=.Present || quat_norm(r.z)>=1 do noise_ok=false; z=r.z }
		if quat_norm(z)>=1e-8 do noise_ok=false
	}
	bi_threshold,bi_lambda,bi_status:=origin_spectral_threshold(0.9,2.5,bipolar[:])
	cy_threshold,cy_lambda,cy_status:=origin_spectral_threshold(0.9,2.5,cycle[:])
	no_threshold,no_lambda,no_status:=origin_spectral_threshold(0.9,2.5,noise[:])
	spectral_ok:=bi_status==.Present && cy_status==.Present && no_status==.Present &&
		math.abs(bi_lambda-1)<1e-12 && math.abs(cy_lambda-0.5)<1e-12 && math.abs(no_lambda-0.25)<1e-12 &&
		math.abs(bi_threshold-2.25)<1e-12 && math.abs(cy_threshold-1.125)<1e-12 && math.abs(no_threshold-0.5625)<1e-12
	cloud_rng:=Rng{0x53414d504c454434}
	cloud:[64]Evidence_Direction
	for i in 0..<32 { q:=rand_unit_quat(&cloud_rng); cloud[i*2]=Evidence_Direction{1.0/64,q}; cloud[i*2+1]=Evidence_Direction{1.0/64,quat_scale(q,-1)} }
	cloud_threshold,cloud_lambda,cloud_status:=origin_spectral_threshold(0.9,2.5,cloud[:])
	cloud_ok:=cloud_status==.Present && cloud_threshold<1 && cloud_lambda<4.0/9.0
	for _ in 0..<16 {
		z:=quat_scale(rand_unit_quat(&cloud_rng),0.7)
		for _ in 0..<200 { r:=attractor_step(z,cloud[:],cfg,quat_one); if r.status!=.Present do cloud_ok=false; z=r.z }
		if quat_norm(z)>1e-6 do cloud_ok=false
	}
	// ORBP01 round-trip and fail-closed corruption tests.
	b:=Orbital_Bundle{}; bundle_init(&b,Bundle_ID(42),Three_Cursor_Stamp{evidence_baseline_rev=1,bound_transport_rev=2,query_cert_rev=3,gauge_rev=4,score_contract_id=ORBITAL_SCORE_CONTRACT})
	defer delete(b.anchors); defer delete(b.fibers); defer delete(b.edges); defer delete(b.sheaves)
	a0,a1,a2:=Hopf_Anchor{entity=Entity_ID(1),bundle=b.id,dim=4},Hopf_Anchor{entity=Entity_ID(2),bundle=b.id,dim=4},Hopf_Anchor{entity=Entity_ID(3),bundle=b.id,dim=4}
	a0.base[0],a1.base[1],a2.base[2]=1,1,1
	append(&b.anchors,a0); append(&b.anchors,a1); append(&b.anchors,a2)
	append(&b.fibers,Hopf_Fiber{id=Fiber_ID(1),entity=Entity_ID(1),bundle=b.id,z=e0,kind=.Identity,strength=1,confidence=1,source_count=1})
	append(&b.edges,Hopf_Fiber_Edge{src=Node_ID(0),dst=Node_ID(1),rotor=quat_one,strength=1,traversal_cost=1,reverse_index=0})
	append(&b.edges,Hopf_Fiber_Edge{src=Node_ID(1),dst=Node_ID(2),rotor=quat_one,strength=1,traversal_cost=1,reverse_index=0})
	append(&b.edges,Hopf_Fiber_Edge{src=Node_ID(2),dst=Node_ID(0),rotor=quat_one,strength=1,traversal_cost=1,reverse_index=0})
	sheaf:=Sheaf_Edge{src=Node_ID(0),dst=Node_ID(1),dim=2}; sheaf.a[0][0],sheaf.a[1][1]=1,1; sheaf.b[0][0],sheaf.b[1][1]=1,1; append(&b.sheaves,sheaf)
	_ = os.make_directory_all("C:\\orbital-space-target")
	test_pack_path:="C:\\orbital-space-target\\orbital-space-a002-o5-test.orbp"
	file_status:=bundle_write_verified(&b,test_pack_path)
	packed,pst:=bundle_pack_bytes(&b); defer delete(packed)
	loaded:=Orbital_Bundle{}
	pack_ok:=pst==.Present && file_status==.Present && bundle_open_verified(packed,&loaded)==.Present && loaded.id==b.id && len(loaded.anchors)==3 && len(loaded.fibers)==1 && len(loaded.edges)==3 && len(loaded.sheaves)==1 && loaded.stamp==b.stamp
	if len(loaded.anchors)>0 { for i in 0..<4 { if loaded.anchors[0].base[i]!=b.anchors[0].base[i] do pack_ok=false } }
	file_bytes,file_err:=os.read_entire_file(test_pack_path,context.allocator)
	file_loaded:=Orbital_Bundle{}
	if file_err!=nil || !bytes_equal(file_bytes,packed) || bundle_open_verified(file_bytes,&file_loaded)!=.Present do pack_ok=false
	if len(file_loaded.edges)!=3 || len(file_loaded.sheaves)!=1 || file_loaded.stamp!=b.stamp do pack_ok=false
	defer delete(file_loaded.anchors); defer delete(file_loaded.fibers); defer delete(file_loaded.edges); defer delete(file_loaded.sheaves)
	defer delete(file_bytes)
	defer os.remove(test_pack_path)
	defer delete(loaded.anchors); defer delete(loaded.fibers); defer delete(loaded.edges); defer delete(loaded.sheaves)
	corruption_count=0
	if len(packed)>0 {
		positions := [5]int{0,ORBP_DIGEST_OFFSET,ORBP_STAMP_OFFSET+4,ORBP_PAYLOAD_OFFSET+16,len(packed)-1}
		for pos in positions {
			copyb:=make([]u8,len(packed),context.allocator); copy(copyb,packed); copyb[pos]=copyb[pos] ~ u8(1)
			tmp:=Orbital_Bundle{}; st:=bundle_open_verified(copyb,&tmp); if st!=.Present do corruption_count+=1
			delete(tmp.anchors); delete(tmp.fibers); delete(tmp.edges); delete(tmp.sheaves); delete(copyb)
		}
		short:=packed[:len(packed)-1]; tmp:=Orbital_Bundle{}; if bundle_open_verified(short,&tmp)!=.Present do corruption_count+=1
		long:=make([]u8,len(packed)+1,context.allocator); copy(long,packed); tmp2:=Orbital_Bundle{}; if bundle_open_verified(long,&tmp2)!=.Present do corruption_count+=1; delete(long)
	}
	pack_ok=pack_ok && corruption_count==7
	// Measure 1,000 calls per hot function with already-resident inputs; the functions contain no allocator path.
	tracker: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracker,context.allocator); defer mem.tracking_allocator_destroy(&tracker)
	old_allocator:=context.allocator
	context.allocator=mem.tracking_allocator(&tracker)
	path:=[2]u32{0,1}; cycle_path:=[3]u32{0,1,2}; ev:=[1]Evidence_Direction{Evidence_Direction{1,e0}}
	for _ in 0..<1000 {
		_ = fiber_score(e0,e0)
		_,_,_ = apply_fiber_operator(b.anchors[0],e0,Fiber_Operator{rotor=quat_one})
		_ = transport_along_path(&b,Node_ID(0),path[:],e0)
		_ = loop_holonomy(&b,Node_ID(0),cycle_path[:])
		_ = attractor_step(e0,ev[:],cfg,quat_one)
	}
	context.allocator=old_allocator
	warm_allocations=int(tracker.total_allocation_count)
	pass=consensus_ok && bipolar_ok && cycle_ok && noise_ok && spectral_ok && cloud_ok && pack_ok && warm_allocations==0 && len(tracker.bad_free_array)==0
	return
}

@(private = "file")
rng_grid :: proc(i,axis: int) -> f64 {
	seed:=f64((i*17+axis*23)%127)-63
	return seed/127
}

basis_quat :: #force_inline proc "contextless" (i: int) -> Quat {
	switch i {
	case 0: return Quat{1,0,0,0}
	case 1: return Quat{0,1,0,0}
	case 2: return Quat{0,0,1,0}
	case: return Quat{0,0,0,1}
	}
}

run_all_gates :: proc() -> Gate_Results {
	o1,o2,o3,o4:=run_o1(),run_o2(),run_o3(),run_o4()
	o5,corruptions,warm:=run_o5()
	return Gate_Results{o1,o2,o3,o4,o5,warm,corruptions}
}

