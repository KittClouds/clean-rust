package mnemosyne_bc01

import "core:mem"
import "core:testing"
import cbwa "../../cbwa-v2/src"

@(private)
a006_test_curv32_record :: proc(seq:u64,x:[]f64,y:f64)->A006_V2_Record {
	r:=A006_V2_Record{seq=seq,kind=A006_V2_KIND_CURVATURE,stratum_id=5,cluster_id=2,body_len=u16(16+len(x)*8)}
	a006_put_u16(r.body[:],0,u16(len(x)))
	a006_put_u64(r.body[:],8,transmute(u64)y)
	for i in 0..<len(x) do a006_put_u64(r.body[:],16+i*8,transmute(u64)x[i])
	return r
}

@(test)
test_a006_curvature_32d_in_distribution_hot_rate_and_cold_h_ood :: proc(t:^testing.T) {
	const_count:=1000
	records:=make([]A006_V2_Record,const_count,context.allocator)
	defer delete(records)
	model:Curvature_Fiber
	if !testing.expect(t,curv_init(&model,32,8,const_count)==.None,"32D rank-8 model initializes") do return
	defer curv_destroy(&model)
	model.refactor_after=1e9
	for seq in 0..<const_count {
		factor:=int(seq%4);amp:=0.5+0.25*f64(seq%3)
		v:[32]f64;v[factor]=amp;v[4+factor]=amp*0.5
		records[seq]=a006_test_curv32_record(u64(seq),v[:],f64(seq%7)*0.01)
		if curv_add(&model,u64(seq),v[:],f64(seq%7)*0.01)!=.None {testing.expect(t,false,"32D factor stream appends");return}
	}
	if !testing.expect(t,curv_refactor(&model)==.None && model.eta_total<1,"32D factor stream receives a residual certificate") do return
	frontier:[32]u8;frontier[0]=0x67;zero:[32]u8
	built:=a006_v2_build_cold_image(records,1,0,zero,frontier,4096)
	if !testing.expect(t,built.status==.Ok,"1000 32D continuation records seal in unified cold-H") do return
	defer delete(built.bytes)

	hot_count:=0
	for q in 0..<100 {
		v:[32]f64
		for factor in 0..<4 {
			value:=0.35+f64((q*(factor+3)+factor*7)%31)*0.025
			v[factor]=value;v[4+factor]=value*0.5
		}
		if curv_gain_bound(&model,v[:],1e6).status==.Bounded do hot_count+=1
	}
	if !testing.expect(t,hot_count>=80,"at least eighty percent of factor-aligned in-distribution queries stay on the hot rank-8 certificate") do return

	prior:=[2]u64{HMM_PROB_SCALE/2,HMM_PROB_SCALE/2};transition:[2][MAX_HMM_STATES]u64
	transition[0][0]=HMM_PROB_SCALE;transition[1][1]=HMM_PROB_SCALE
	hmm:HMM_Interval_State
	if !testing.expect(t,hmm_init(&hmm,prior[:])==.None,"OOD action-gate HMM initializes") do return
	curv_scratch:Curvature_Fiber
	if !testing.expect(t,curv_init(&curv_scratch,32,8,const_count)==.None,"OOD cold replay scratch preallocates all event slots") do return
	defer curv_destroy(&curv_scratch)
	index:A006_Cost_Index
	if !testing.expect(t,a006_test_kairos_cost_index(&index),"OOD action-gate route index builds") do return
	defer a006_cost_index_destroy(&index)
	cost_scratch:A006_Cost_Scratch;_ = a006_cost_scratch_init(&cost_scratch,3);defer a006_cost_scratch_destroy(&cost_scratch)
	allowed:=[3]bool{true,true,true};viability:=a006_test_kairos_viability_edges();viable:[3]bool
	cold_records:=make([]A006_V2_Record,const_count,context.allocator);defer delete(cold_records)
	query:[32]f64
	request:=A006_Kairos_Request{space_epoch=4,certificate_epoch=4,now_tick=0,query_cursor=999,stratum_id=5,hmm_cluster_id=1,
		hmm_state=&hmm,hmm_prior_q40=prior[:],hmm_transition=transition[:],hmm_safe_mask=3,hmm_threshold_q40=HMM_PROB_SCALE/2,
		curvature_cluster_id=2,curvature_model=&model,curvature_reconstitution_scratch=&curv_scratch,curvature_query_x=query[:],curvature_tolerance=1e6,
		target_safe_set=allowed[:],viability_edges=viability[:],viability_horizon=3,viability_delta_q40=VIABILITY_Q40/100,viability_scratch=viable[:],
		cost_index=&index,cost_scratch=&cost_scratch,cold_h_image=built.bytes,cold_record_scratch=cold_records,
		action=A006_Kairos_Action{after_state=1,safe_hub=0,max_escape_budget=2,radius=cbwa.RADIUS_EPISTEMIC,mission_cap=cbwa.RADIUS_PHYSICAL,sandbox_cap=cbwa.RADIUS_PHYSICAL,auth_state=.Auth_Proven}}
	audit:A006_Kairos_Audit;ood_caught:=true;reconstituted:=0
	for dim in 8..<32 {
		for i in 0..<32 do query[i]=0
		query[dim]=1
		if curv_gain_bound(&model,query[:],1e6).status!=.Reconstitute_From_H {ood_caught=false}
		got:=a006_kairos_evaluate(&request,&audit)
		if !got.curvature_reconstituted || got.verdict!=.Probe_Required_Ambiguous {ood_caught=false} else {reconstituted+=1}
	}
	if !testing.expect(t,ood_caught && reconstituted==24 && audit.curvature_reconstitutions==24,"all twenty-four orthogonal OOD axes trigger unified cold-H reconstitution and remain fail-closed") do return

	track:mem.Tracking_Allocator;mem.tracking_allocator_init(&track,context.allocator)
	old:=context.allocator;context.allocator=mem.tracking_allocator(&track)
	warm_query:[32]f64;warm_query[0]=1;warm_query[4]=0.5
	for _ in 0..<1000 { _=curv_gain_bound(&model,warm_query[:],1e6) }
	context.allocator=old
	if !testing.expect(t,track.total_memory_allocated==0 && len(track.allocation_map)==0 && len(track.bad_free_array)==0,"warm rank-8 curvature queries allocate and free nothing") {mem.tracking_allocator_destroy(&track);return}
	mem.tracking_allocator_destroy(&track)
}
