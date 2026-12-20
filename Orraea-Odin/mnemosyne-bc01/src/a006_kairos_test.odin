package mnemosyne_bc01

import "core:mem"
import "core:os"
import "core:testing"
import cbwa "../../cbwa-v2/src"

@(private)
a006_test_kairos_cost_index :: proc(index:^A006_Cost_Index)->bool {
	edges:=[3]A006_Cost_Input_Edge{{1,0,1,0},{0,1,1,0},{2,0,1,0}}
	profiles:=[1]A006_Radius_Profile{{radius=cbwa.RADIUS_EPISTEMIC}}
	landmarks:=[1]u32{0}
	return a006_cost_index_init(index,3,edges[:],profiles[:],landmarks[:],0,100)==.None
}

@(private)
a006_test_kairos_viability_edges :: proc()->[3]Viability_Edge {
	return [3]Viability_Edge{{0,0,VIABILITY_Q40},{1,1,VIABILITY_Q40},{2,2,VIABILITY_Q40}}
}

@(test)
test_a006_kairos_action_gate_allow_and_fail_closed_denials :: proc(t:^testing.T) {
	prior:=[2]u64{HMM_PROB_SCALE/2,HMM_PROB_SCALE/2}
	transition:[2][MAX_HMM_STATES]u64
	transition[0][0]=HMM_PROB_SCALE;transition[1][1]=HMM_PROB_SCALE
	hmm:HMM_Interval_State
	if !testing.expect(t,hmm_init(&hmm,prior[:])==.None,"KAIROS HMM state initializes") do return
	curv,curv_scratch:Curvature_Fiber
	if !testing.expect(t,curv_init(&curv,2,1,16)==.None && curv_refactor(&curv)==.None,"KAIROS curvature model is certified before routing") do return
	defer curv_destroy(&curv)
	if !testing.expect(t,curv_init(&curv_scratch,2,1,16)==.None,"KAIROS reconstitution scratch is preallocated") do return
	defer curv_destroy(&curv_scratch)
	curv_query:=[2]f64{1,0}
	allowed:=[3]bool{true,true,true};viability:=a006_test_kairos_viability_edges()
	cost_index:A006_Cost_Index
	if !testing.expect(t,a006_test_kairos_cost_index(&cost_index),"KAIROS tick-valid route index builds") do return
	defer a006_cost_index_destroy(&cost_index)
	cost_scratch:A006_Cost_Scratch
	if !testing.expect(t,a006_cost_scratch_init(&cost_scratch,3),"KAIROS route workspace preallocates") do return
	defer a006_cost_scratch_destroy(&cost_scratch)
	record_scratch:[2]A006_V2_Record
	request:=A006_Kairos_Request{
		space_epoch=7,certificate_epoch=7,now_tick=0,query_cursor=10,stratum_id=1,hmm_cluster_id=1,
		hmm_state=&hmm,hmm_prior_q40=prior[:],hmm_transition=transition[:],hmm_safe_mask=3,hmm_threshold_q40=HMM_PROB_SCALE/2,
		curvature_cluster_id=2,curvature_model=&curv,curvature_reconstitution_scratch=&curv_scratch,
		curvature_query_x=curv_query[:],curvature_tolerance=10,target_safe_set=allowed[:],viability_edges=viability[:],
		viability_horizon=4,viability_delta_q40=VIABILITY_Q40/100,viability_scratch=make([]bool,3,context.allocator),
		cost_index=&cost_index,cost_scratch=&cost_scratch,cold_record_scratch=record_scratch[:],
		action=A006_Kairos_Action{after_state=1,safe_hub=0,max_escape_budget=2,radius=cbwa.RADIUS_EPISTEMIC,
			mission_cap=cbwa.RADIUS_PHYSICAL,sandbox_cap=cbwa.RADIUS_PHYSICAL,auth_state=.Auth_Proven},
	}
	defer delete(request.viability_scratch)
	audit:A006_Kairos_Audit
	good:=a006_kairos_evaluate(&request,&audit)
	if !testing.expect(t,good.verdict==.Allow && good.escape_cost==1 && audit.allowed==1,"closed-loop KAIROS gate admits a viable, affordable, authorized action") do return
	request.certificate_epoch=8
	stale:=a006_kairos_evaluate(&request,&audit)
	if !testing.expect(t,stale.verdict==.Deny_Stale_Tick_Or_Cert,"stale continuation certificate fails closed") do return
	request.certificate_epoch=7;request.action.max_escape_budget=0
	escape:=a006_kairos_evaluate(&request,&audit)
	if !testing.expect(t,escape.verdict==.Deny_Escape_Cost_Exceeded,"route budget denial is explicit") do return
	request.action.max_escape_budget=2;request.action.radius=cbwa.Irreversibility_Radius{undo_cost=5,undo_window_ticks=1}
	request.action.radius_committed_tick=0;request.action.undo_required=true;request.now_tick=1
	locked:=a006_kairos_evaluate(&request,&audit)
	if !testing.expect(t,locked.verdict==.Deny_Undo_Window_Locked,"expired undo window blocks an action that requires reversal") do return
	request.now_tick=0;request.action.undo_required=false;request.action.radius=cbwa.RADIUS_EPISTEMIC;request.action.auth_state=.Orphaned
	denied:=a006_kairos_evaluate(&request,&audit)
	testing.expect(t,denied.verdict==.Deny_Base_Authority && audit.evaluated==5,"cbwa base authority is enforced and audited")
}

@(test)
test_a006_kairos_rejects_glass_corridor :: proc(t:^testing.T) {
	prior:=[2]u64{HMM_PROB_SCALE/2,HMM_PROB_SCALE/2};transition:[2][MAX_HMM_STATES]u64
	transition[0][0]=HMM_PROB_SCALE;transition[1][1]=HMM_PROB_SCALE
	hmm:HMM_Interval_State;_ = hmm_init(&hmm,prior[:])
	curv:Curvature_Fiber;curv_scratch:Curvature_Fiber
	if !testing.expect(t,curv_init(&curv,2,1,8)==.None && curv_refactor(&curv)==.None,"glass test curvature model builds") do return
	defer curv_destroy(&curv)
	if !testing.expect(t,curv_init(&curv_scratch,2,1,8)==.None,"glass test scratch builds") do return
	defer curv_destroy(&curv_scratch)
	index:A006_Cost_Index;if !testing.expect(t,a006_test_kairos_cost_index(&index),"glass route graph builds") do return
	defer a006_cost_index_destroy(&index)
	scratch:A006_Cost_Scratch;_ = a006_cost_scratch_init(&scratch,3);defer a006_cost_scratch_destroy(&scratch)
	allowed:=[3]bool{true,true,false}
	fault:=VIABILITY_Q40/1000
	edges:=[4]Viability_Edge{{0,0,VIABILITY_Q40-fault},{0,1,fault},{1,2,VIABILITY_Q40},{2,2,VIABILITY_Q40}}
	query:=[2]f64{1,0};records:[1]A006_V2_Record;viable:[3]bool
	request:=A006_Kairos_Request{space_epoch=1,certificate_epoch=1,now_tick=0,stratum_id=1,hmm_cluster_id=1,
		hmm_state=&hmm,hmm_prior_q40=prior[:],hmm_transition=transition[:],hmm_safe_mask=3,hmm_threshold_q40=HMM_PROB_SCALE/2,
		curvature_cluster_id=1,curvature_model=&curv,curvature_reconstitution_scratch=&curv_scratch,curvature_query_x=query[:],curvature_tolerance=10,
		target_safe_set=allowed[:],viability_edges=edges[:],viability_horizon=10,viability_delta_q40=VIABILITY_Q40/100,viability_scratch=viable[:],
		cost_index=&index,cost_scratch=&scratch,cold_record_scratch=records[:],
		action=A006_Kairos_Action{after_state=1,safe_hub=0,max_escape_budget=4,radius=cbwa.RADIUS_EPISTEMIC,mission_cap=cbwa.RADIUS_PHYSICAL,sandbox_cap=cbwa.RADIUS_PHYSICAL,auth_state=.Auth_Proven},}
	audit:A006_Kairos_Audit
	got:=a006_kairos_evaluate(&request,&audit)
	testing.expect(t,got.verdict==.Deny_Non_Viable_Glass_Corridor && audit.denied_glass==1,"receding-horizon fixed point removes the glass corridor before escape routing")
}

@(test)
test_a006_kairos_reconstitutes_hmm_and_curvature_from_bound_cold_h :: proc(t:^testing.T) {
	obs:=a006_test_hmm_wire_record(100,5,1)
	a006_put_u64(obs.body[:],8,9);a006_put_u64(obs.body[:],16,1)
	curv_record:=a006_test_curv_wire_record(101,5,2)
	a006_put_u64(curv_record.body[:],16,transmute(u64)f64(0))
	a006_put_u64(curv_record.body[:],24,transmute(u64)f64(1))
	records:=[2]A006_V2_Record{obs,curv_record};zero:[32]u8;frontier:[32]u8;frontier[0]=0x31
	built:=a006_v2_build_cold_image(records[:],1,0,zero,frontier,1024)
	if !testing.expect(t,built.status==.Ok,"unified cold-H fixture binds the HMM and curvature events") do return
	defer delete(built.bytes)
	prior:=[2]u64{HMM_PROB_SCALE/2,HMM_PROB_SCALE/2};transition:[2][MAX_HMM_STATES]u64
	transition[0][0]=HMM_PROB_SCALE;transition[1][1]=HMM_PROB_SCALE
	uncertain:HMM_Interval_State;uncertain.k=2;uncertain.alpha_lo[0]=1;uncertain.alpha_lo[1]=1;uncertain.alpha_hi[0]=9;uncertain.alpha_hi[1]=9
	curv:Curvature_Fiber;curv_scratch:Curvature_Fiber
	if !testing.expect(t,curv_init(&curv,2,1,8)==.None,"stale hot curvature model allocates its event ledger once") do return
	defer curv_destroy(&curv)
	x0:=[2]f64{1,0};_ = curv_add(&curv,10,x0[:],0.2);_ = curv_refactor(&curv)
	if !testing.expect(t,curv_init(&curv_scratch,2,1,8)==.None,"cold replay curvature workspace preallocates") do return
	defer curv_destroy(&curv_scratch)
	index:A006_Cost_Index;if !testing.expect(t,a006_test_kairos_cost_index(&index),"cold replay route index builds") do return
	defer a006_cost_index_destroy(&index)
	cost_scratch:A006_Cost_Scratch;_ = a006_cost_scratch_init(&cost_scratch,3);defer a006_cost_scratch_destroy(&cost_scratch)
	allowed:=[3]bool{true,true,true};viability:=a006_test_kairos_viability_edges();viable:[3]bool
	cold_records:[4]A006_V2_Record;query:=[2]f64{0,1};audit:A006_Kairos_Audit
	request:=A006_Kairos_Request{space_epoch=3,certificate_epoch=3,now_tick=0,query_cursor=101,stratum_id=5,hmm_cluster_id=1,
		hmm_state=&uncertain,hmm_prior_q40=prior[:],hmm_transition=transition[:],hmm_safe_mask=1,hmm_threshold_q40=HMM_PROB_SCALE*3/5,
		curvature_cluster_id=2,curvature_model=&curv,curvature_reconstitution_scratch=&curv_scratch,curvature_query_x=query[:],curvature_tolerance=100,
		target_safe_set=allowed[:],viability_edges=viability[:],viability_horizon=3,viability_delta_q40=VIABILITY_Q40/100,viability_scratch=viable[:],
		cost_index=&index,cost_scratch=&cost_scratch,cold_h_image=built.bytes,cold_record_scratch=cold_records[:],
		action=A006_Kairos_Action{after_state=1,safe_hub=0,max_escape_budget=3,radius=cbwa.RADIUS_EPISTEMIC,mission_cap=cbwa.RADIUS_PHYSICAL,sandbox_cap=cbwa.RADIUS_PHYSICAL,auth_state=.Auth_Proven},}
	track:mem.Tracking_Allocator;mem.tracking_allocator_init(&track,context.allocator)
	old:=context.allocator;context.allocator=mem.tracking_allocator(&track)
	got:=a006_kairos_evaluate(&request,&audit)
	context.allocator=old
	if !testing.expect(t,got.verdict==.Allow && got.hmm_reconstituted && got.curvature_reconstituted,"ambiguous posterior and OOD curvature reconstitute only from verified unified Cold-H") {mem.tracking_allocator_destroy(&track);return}
	if !testing.expect(t,audit.hmm_reconstitutions==1 && audit.curvature_reconstitutions==1,"reconstitution and final action are separately counted") {mem.tracking_allocator_destroy(&track);return}
	if !testing.expect(t,track.total_memory_allocated==0 && len(track.allocation_map)==0,"verified in-memory Cold-H validation and reconstitution allocate zero bytes") {mem.tracking_allocator_destroy(&track);return}
	mem.tracking_allocator_destroy(&track)
}

@(test)
test_a006_kairos_cross_generation_retraction_changes_action :: proc(t:^testing.T) {
	dir:=a006_store_test_dir("kairos-crossgen")
	if !testing.expect(t,a006_store_test_reset(dir),"cross-generation KAIROS fixture is isolated") do return
	defer os.remove_all(dir)
	store:A006_V2_Store
	if !testing.expect(t,a006_store_init(&store,dir)==.None,"cross-generation store initializes") do return
	for seq in 0..<A006_STORE_RECORDS_PER_GEN {
		r:=a006_test_hmm_wire_record(u64(seq),5,1)
		a006_put_u64(r.body[:],8,1);a006_put_u64(r.body[:],16,1)
		if seq==A006_STORE_RECORDS_PER_GEN-1 {a006_put_u64(r.body[:],8,9)}
		if status:=a006_store_append(&store,r,false);status!=.None {testing.expect(t,false,"generation-zero HMM observations append");a006_store_destroy(&store);return}
	}
	ret:=A006_V2_Record{seq=256,kind=A006_V2_KIND_RETRACTION,stratum_id=5,cluster_id=1,body_len=8}
	a006_put_u64(ret.body[:],0,255)
	if !testing.expect(t,a006_store_append(&store,ret,false)==.None && store.gen_ordinal==1,"G1 retraction targets the informative G0 event") {a006_store_destroy(&store);return}
	a006_store_destroy(&store)
	if !testing.expect(t,a006_store_open_existing(&store,dir,true)==.None,"verified G0 plus active G1 WAL reopen for KAIROS") {return}
	defer a006_store_destroy(&store)

	prior:=[2]u64{HMM_PROB_SCALE/2,HMM_PROB_SCALE/2}
	transition:[2][MAX_HMM_STATES]u64;transition[0][0]=HMM_PROB_SCALE;transition[1][1]=HMM_PROB_SCALE
	uncertain:HMM_Interval_State;uncertain.k=2;uncertain.alpha_lo[0]=1;uncertain.alpha_lo[1]=1;uncertain.alpha_hi[0]=9;uncertain.alpha_hi[1]=9
	curv,curv_scratch:Curvature_Fiber
	if !testing.expect(t,curv_init(&curv,2,1,8)==.None && curv_refactor(&curv)==.None,"cross-generation KAIROS curvature model is certified") do return
	defer curv_destroy(&curv)
	if !testing.expect(t,curv_init(&curv_scratch,2,1,8)==.None,"cross-generation reconstitution scratch is ready") do return
	defer curv_destroy(&curv_scratch)
	index:A006_Cost_Index;if !testing.expect(t,a006_test_kairos_cost_index(&index),"cross-generation route index is valid") do return
	defer a006_cost_index_destroy(&index)
	cost_scratch:A006_Cost_Scratch;_ = a006_cost_scratch_init(&cost_scratch,3);defer a006_cost_scratch_destroy(&cost_scratch)
	allowed:=[3]bool{true,true,true};viability:=a006_test_kairos_viability_edges();viable:[3]bool
	query:=[2]f64{1,0};records:=make([]A006_V2_Record,512,context.allocator);defer delete(records)
	request:=A006_Kairos_Request{space_epoch=11,certificate_epoch=11,now_tick=0,stratum_id=5,hmm_cluster_id=1,
		hmm_state=&uncertain,hmm_prior_q40=prior[:],hmm_transition=transition[:],hmm_safe_mask=1,hmm_threshold_q40=HMM_PROB_SCALE*3/5,
		curvature_cluster_id=2,curvature_model=&curv,curvature_reconstitution_scratch=&curv_scratch,curvature_query_x=query[:],curvature_tolerance=100,
		target_safe_set=allowed[:],viability_edges=viability[:],viability_horizon=3,viability_delta_q40=VIABILITY_Q40/100,viability_scratch=viable[:],
		cost_index=&index,cost_scratch=&cost_scratch,cold_store=&store,cold_record_scratch=records,
		action=A006_Kairos_Action{after_state=1,safe_hub=0,max_escape_budget=2,radius=cbwa.RADIUS_EPISTEMIC,mission_cap=cbwa.RADIUS_PHYSICAL,sandbox_cap=cbwa.RADIUS_PHYSICAL,auth_state=.Auth_Proven}}
	audit:A006_Kairos_Audit
	track:mem.Tracking_Allocator;mem.tracking_allocator_init(&track,context.allocator)
	old:=context.allocator;context.allocator=mem.tracking_allocator(&track)
	request.query_cursor=255
	before:=a006_kairos_evaluate(&request,&audit)
	request.query_cursor=256
	after:=a006_kairos_evaluate(&request,&audit)
	context.allocator=old
	if !testing.expect(t,before.verdict==.Allow && before.hmm_reconstituted,"before the G1 marker, the G0 informative event keeps the action viable") {mem.tracking_allocator_destroy(&track);return}
	if !testing.expect(t,after.verdict==.Deny_Non_Viable_Glass_Corridor && after.hmm_reconstituted,"as-of G1 retraction reconstitutes from validated generations and denies the now-unsafe action") {mem.tracking_allocator_destroy(&track);return}
	if !testing.expect(t,track.total_memory_allocated==0 && len(track.allocation_map)==0,"cross-generation KAIROS reads allocate zero bytes after setup") {mem.tracking_allocator_destroy(&track);return}
	mem.tracking_allocator_destroy(&track)
}
