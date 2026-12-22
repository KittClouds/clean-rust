package mnemosyne_bc01

import "core:math"
import "core:mem"
import "core:testing"

@(test)
test_a005_curvature_gain_certificate_and_retraction :: proc(t: ^testing.T) {
	model: Curvature_Fiber
	if !testing.expect(t, curv_init(&model, 2, 1, 16) == .None, "2D curvature fiber initializes") do return
	defer curv_destroy(&model)
	x0 := [2]f64{1.0, 0.0}
	x1 := [2]f64{0.5, 1.0}
	if !testing.expect(t, curv_add(&model, 10, x0[:], 1.0) == .None, "first precision observation is accepted") do return
	if !testing.expect(t, curv_add(&model, 11, x1[:], -0.5) == .None, "second precision observation is accepted") do return
	if !testing.expect(t, curv_refactor(&model) == .None, "2D exact curvature matrix factors") do return
	query := [2]f64{0.25, -0.75}
	approx := curv_gain_bound(&model, query[:], 1e6, 1.0)
	rhs: [MAX_CURV_DIM]f64
	rhs[0], rhs[1] = query[0], query[1]
	exact: [MAX_CURV_DIM]f64
	if !testing.expect(t, curv_exact_solve(&model.a, 2, rhs[:2], &exact), "dense reference solve succeeds") do return
	q_exact := query[0]*exact[0]+query[1]*exact[1]
	denom := 1.0+q_exact
	error2: f64 = 0
	for i in 0..<2 {
		delta := exact[i]/denom-approx.vector[i]
		error2 += delta*delta
	}
	actual_error := math.sqrt(error2)
	testing.expect(t, approx.status == .Bounded && actual_error <= approx.bound+1e-10, "certified Sherman-Morrison gain bound encloses exact solve")
	if !testing.expect(t, curv_retract(&model, 10) == .None, "item retraction applies") do return
	if !testing.expect(t, curv_retract(&model, 10) == .Already_Retracted, "duplicate retraction is idempotently refused") do return
	expected := [2][2]f64{{1.25, 0.5}, {0.5, 2.0}}
	for i in 0..<2 do for j in 0..<2 do testing.expect(t, math.abs(model.a[i][j]-expected[i][j]) < 1e-14, "retraction leaves exact cold-replay precision matrix")
}

@(test)
test_a005_curvature_factor_stream_hot_and_ood_reconstitutes :: proc(t: ^testing.T) {
	model: Curvature_Fiber
	if !testing.expect(t, curv_init(&model, 32, 8, 1024) == .None, "32D rank-8 curvature fiber initializes") do return
	defer curv_destroy(&model)
	model.refactor_after = 1e9 // build the deterministic stream, then certify once at its exact endpoint
	for seq in 0..<1000 {
		factor := int(seq%4)
	amp := 0.5+0.25*f64(seq%3)
		v: [32]f64
		v[factor] = amp
		v[4+factor] = amp*0.5
		if !testing.expect(t, curv_add(&model, u64(seq), v[:], f64(seq%7)*0.01) == .None, "factor observation streams without allocation") do return
	}
	if !testing.expect(t, curv_refactor(&model) == .None && model.eta_total < 1.0, "residual certificate is valid for four-factor stream") do return
	in_dist: [32]f64
	in_dist[0], in_dist[4] = 0.7, 0.35
	hot := curv_gain_bound(&model, in_dist[:], 1e6)
	rhs: [MAX_CURV_DIM]f64
	for i in 0..<32 do rhs[i]=in_dist[i]
	exact: [MAX_CURV_DIM]f64
	if !testing.expect(t,curv_exact_solve(&model.a,32,rhs[:32],&exact),"32D cold reference solve succeeds") do return
	q_exact: f64 = 0
	for i in 0..<32 do q_exact+=in_dist[i]*exact[i]
	error2: f64 = 0
	for i in 0..<32 {
		delta:=exact[i]/(1+q_exact)-hot.vector[i]
		error2+=delta*delta
	}
	actual_error:=math.sqrt(error2)
	if !testing.expect(t,hot.status == .Bounded && hot.projected_tail < 0.75 && actual_error<=hot.bound+1e-10,"factor-aligned low-rank gain certificate encloses the exact 32D solve") do return
	baseline: Curvature_Fiber
	if !testing.expect(t,curv_init(&baseline,32,0,1024)==.None,"rank-zero reference fiber initializes") do return
	defer curv_destroy(&baseline)
	baseline.refactor_after=1e9
	for seq in 0..<1000 {
		factor:=int(seq%4)
		amp:=0.5+0.25*f64(seq%3)
		v:[32]f64
		v[factor],v[4+factor]=amp,amp*0.5
		if curv_add(&baseline,u64(seq),v[:],f64(seq%7)*0.01)!=.None do return
	}
	if curv_refactor(&baseline)!=.None do return
	baseline_hot:=curv_gain_bound(&baseline,in_dist[:],1e6)
	if !testing.expect(t,baseline_hot.status==.Reconstitute_From_H && hot.status==.Bounded,"rank-8 factor model answers in-distribution query hot while rank-zero requests reconstitution") do return
	new_direction: [32]f64
	new_direction[31] = 1.0
	cold := curv_gain_bound(&model, new_direction[:], 1e6)
	if !testing.expect(t, cold.status == .Reconstitute_From_H && cold.projected_tail >= 0.75, "orthogonal novelty requests exact cold-H reconstitution") do return
	all_ood_caught:=true
	for dim in 8..<32 {
		probe:[32]f64
		probe[dim]=1
		if curv_gain_bound(&model,probe[:],1e6).status!=.Reconstitute_From_H do all_ood_caught=false
	}
	if !testing.expect(t,all_ood_caught,"all 24 orthogonal novelty axes request exact cold-H reconstitution") do return
	if !testing.expect(t, curv_decay(&model, 0.99) == .None, "streaming decay preserves positive definiteness") do return
	if !testing.expect(t, curv_retract(&model, 999) == .None, "post-decay item retraction is applied") do return
	expected:[MAX_CURV_DIM][MAX_CURV_DIM]f64
	for i in 0..<32 do expected[i][i]=0.99
	for ei in 0..<int(model.item_count) {
		e:=model.events[ei]
		if !e.active do continue
		for row in 0..<32 { for col in 0..<32 do expected[row][col]+=e.weight*e.x[row]*e.x[col] }
	}
	max_error:f64=0
	for row in 0..<32 { for col in 0..<32 do max_error=max(max_error,math.abs(model.a[row][col]-expected[row][col])) }
	if !testing.expect(t,max_error<1e-12,"exponential decay plus item retraction matches cold active-event reconstruction") do return
	testing.expect(t, curv_refactor(&model) == .None, "Weyl and PSD checks refactor the changed matrix")
}

@(test)
test_a005_curvature_gain_queries_allocate_zero :: proc(t: ^testing.T) {
	model: Curvature_Fiber
	if !testing.expect(t,curv_init(&model,32,8,64)==.None,"tracked curvature model initializes") do return
	defer curv_destroy(&model)
	model.refactor_after=1e9
	for seq in 0..<32 {
		feature: [32]f64
		feature[int(seq%4)]=1
		feature[4+int(seq%4)]=0.5
		if curv_add(&model,u64(seq),feature[:],0.25)!=.None do return
	}
	if curv_refactor(&model)!=.None do return
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track,context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	old_allocator:=context.allocator
	context.allocator=mem.tracking_allocator(&track)
	ok:=true
	for _ in 0..<1000 {
		query: [32]f64
		query[0],query[4]=0.75,0.375
		result:=curv_gain_bound(&model,query[:],1e6)
		if result.status==.Invalid_Model do ok=false
	}
	context.allocator=old_allocator
	testing.expect(t,ok && track.total_memory_allocated==0 && len(track.allocation_map)==0,"1000 warm curvature gain queries allocate zero bytes")
}
