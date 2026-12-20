package mnemosyne_bc01

import cbwa "../../cbwa-v2/src"

A006_KAIROS_MAX_VIABILITY_NODES :: 256

A006_Action_Verdict :: enum u8 {
	Allow,
	Deny_Non_Viable_Glass_Corridor,
	Deny_Escape_Cost_Exceeded,
	Deny_Undo_Window_Locked,
	Deny_Stale_Tick_Or_Cert,
	Probe_Required_Ambiguous,
	Deny_Base_Authority,
	Deny_Secret_Disclosure,
	Invalid_Input,
}

A006_Kairos_Action :: struct {
	after_state:u32,
	safe_hub:u32,
	max_escape_budget:u64,
	radius:cbwa.Irreversibility_Radius,
	radius_committed_tick:u64,
	mission_cap:cbwa.Irreversibility_Radius,
	sandbox_cap:cbwa.Irreversibility_Radius,
	auth_state:cbwa.Auth_State,
	probe:cbwa.Probe_Plan,
	undo_required:bool,
	secret_blocked:bool,
}

A006_Kairos_Request :: struct {
	space_epoch:u64,
	certificate_epoch:u64,
	now_tick:u64,
	query_cursor:u64,
	stratum_id:u16,
	hmm_cluster_id:u16,
	hmm_state:^HMM_Interval_State,
	hmm_prior_q40:[]u64,
	hmm_transition:[][MAX_HMM_STATES]u64,
	hmm_safe_mask:u16,
	hmm_threshold_q40:u64,
	curvature_cluster_id:u16,
	curvature_model:^Curvature_Fiber,
	curvature_reconstitution_scratch:^Curvature_Fiber,
	curvature_query_x:[]f64,
	curvature_tolerance:f64,
	target_safe_set:[]bool,
	viability_edges:[]Viability_Edge,
	viability_horizon:int,
	viability_delta_q40:u64,
	viability_scratch:[]bool,
	cost_index:^A006_Cost_Index,
	cost_scratch:^A006_Cost_Scratch,
	cold_h_image:[]u8,
	cold_parent_gen_id:u64,
	cold_parent_digest:[32]u8,
	cold_store:^A006_V2_Store,
	cold_record_scratch:[]A006_V2_Record,
	action:A006_Kairos_Action,
}

A006_Kairos_Audit :: struct {
	evaluated:u64,
	allowed:u64,
	denied_glass:u64,
	denied_escape:u64,
	denied_locked:u64,
	denied_stale:u64,
	ambiguous:u64,
	hmm_reconstitutions:u64,
	curvature_reconstitutions:u64,
	denied_authority:u64,
	denied_secret:u64,
	invalid:u64,
}

A006_Kairos_Result :: struct {
	verdict:A006_Action_Verdict,
	hmm:HMM_Readout,
	curvature:Curv_Gain_Result,
	escape_cost:u64,
	settled_nodes:u32,
	viable_state_count:u32,
	hmm_reconstituted:bool,
	curvature_reconstituted:bool,
}

@(private)
a006_find_record_index :: proc(records:[]A006_V2_Record, seq:u64, cursor:u64)->int {
	for i in 0..<len(records) {if records[i].seq==seq && records[i].seq<=cursor do return i}
	return -1
}

@(private)
a006_validate_retraction_targets :: proc(records:[]A006_V2_Record,cursor:u64)->bool {
	for i in 0..<len(records) {
		r:=records[i];if r.seq>cursor || r.kind!=A006_V2_KIND_RETRACTION do continue
		target:=a006_get_u64(r.body[:],0);ti:=a006_find_record_index(records,target,cursor)
		if ti<0 || target>=r.seq do return false
		t:=records[ti]
		if (t.kind!=A006_V2_KIND_HMM && t.kind!=A006_V2_KIND_CURVATURE) || t.stratum_id!=r.stratum_id || t.cluster_id!=r.cluster_id do return false
	}
	return true
}

@(private)
a006_record_retracted :: proc(records:[]A006_V2_Record, seq,cursor:u64)->bool {
	for r in records {body:=r.body;if r.seq<=cursor && r.kind==A006_V2_KIND_RETRACTION && a006_get_u64(body[:],0)==seq do return true}
	return false
}

@(private)
a006_replay_hmm_from_records :: proc(
	state:^HMM_Interval_State,records:[]A006_V2_Record,cursor:u64,stratum,cluster:u16,
	prior:[]u64,transition:[][MAX_HMM_STATES]u64,
)->bool {
	if state==nil || hmm_init(state,prior)!=.None || !hmm_transition_valid(int(state.k),transition) || !a006_validate_retraction_targets(records,cursor) do return false
	for r in records {
		if r.seq>cursor do break
		if r.kind!=A006_V2_KIND_HMM || r.stratum_id!=stratum || r.cluster_id!=cluster || a006_record_retracted(records,r.seq,cursor) do continue
		body:=r.body
		like:[MAX_HMM_STATES]u64;k:=int(body[0])
		if k!=int(state.k) do return false
		for i in 0..<k do like[i]=a006_get_u64(body[:],8+i*8)
		if hmm_interval_step(state,transition,like[:k])!=.None do return false
	}
	return true
}

@(private)
a006_replay_curvature_from_records :: proc(
	model:^Curvature_Fiber,records:[]A006_V2_Record,cursor:u64,stratum,cluster:u16,
)->bool {
	if model==nil || curv_reset(model)!=.None || !a006_validate_retraction_targets(records,cursor) do return false
	for r in records {
		if r.seq>cursor do break
		if r.kind!=A006_V2_KIND_CURVATURE || r.stratum_id!=stratum || r.cluster_id!=cluster || a006_record_retracted(records,r.seq,cursor) do continue
		body:=r.body
		dim:=int(a006_get_u16(body[:],0));if dim!=int(model.dim) || int(model.item_count)>=int(model.item_capacity) do return false
		y:=transmute(f64)a006_get_u64(body[:],8);x:[MAX_CURV_DIM]f64
		for i in 0..<dim do x[i]=transmute(f64)a006_get_u64(body[:],16+i*8)
		if curv_add(model,r.seq,x[:dim],y)!=.None do return false
	}
	return true
}

@(private)
a006_kairos_load_cold_records :: proc(req:^A006_Kairos_Request)->(count:int,ok:bool) {
	if req==nil || len(req.cold_record_scratch)==0 do return 0,false
	if req.cold_store!=nil {
		store:=req.cold_store
		if !store.initialized || store.record_count>u32(len(req.cold_record_scratch)) || req.query_cursor>=store.next_seq do return 0,false
		count=int(store.record_count)
		copy(req.cold_record_scratch[:count],store.records[:count])
		return count,true
	}
	decoded,ws:=a006_v2_decode_records(req.cold_h_image,req.cold_record_scratch,.Revision_Capable_Crystal,req.cold_parent_gen_id,req.cold_parent_digest)
	if ws!=.Ok do return 0,false
	return int(decoded),true
}

@(private)
a006_kairos_record_audit :: proc(a:^A006_Kairos_Audit,v:A006_Action_Verdict) {
	if a==nil do return
	a.evaluated+=1
	switch v {
	case .Allow:a.allowed+=1
	case .Deny_Non_Viable_Glass_Corridor:a.denied_glass+=1
	case .Deny_Escape_Cost_Exceeded:a.denied_escape+=1
	case .Deny_Undo_Window_Locked:a.denied_locked+=1
	case .Deny_Stale_Tick_Or_Cert:a.denied_stale+=1
	case .Probe_Required_Ambiguous:a.ambiguous+=1
	case .Deny_Base_Authority:a.denied_authority+=1
	case .Deny_Secret_Disclosure:a.denied_secret+=1
	case .Invalid_Input:a.invalid+=1
	}
}

// The gate is read-only over live continuation state. Reconstitution uses a
// verified, unified A006 Cold-H image and caller-owned fixed-capacity scratch.
a006_kairos_evaluate :: proc(req:^A006_Kairos_Request,audit:^A006_Kairos_Audit)->A006_Kairos_Result {
	r:=A006_Kairos_Result{verdict=.Invalid_Input,escape_cost=A006_INF_COST}
	if req==nil || audit==nil {a006_kairos_record_audit(audit,r.verdict);return r}
	if req.space_epoch!=req.certificate_epoch || req.cost_index==nil || req.cost_scratch==nil {
		r.verdict=.Deny_Stale_Tick_Or_Cert;a006_kairos_record_audit(audit,r.verdict);return r
	}
	if req.hmm_state==nil || req.curvature_model==nil || req.curvature_reconstitution_scratch==nil ||
		len(req.hmm_prior_q40)<2 || req.action.after_state>=u32(len(req.target_safe_set)) ||
		len(req.viability_scratch)<len(req.target_safe_set) || len(req.target_safe_set)>A006_KAIROS_MAX_VIABILITY_NODES ||
		req.viability_horizon<1 || len(req.cold_record_scratch)<1 {
		r.verdict=.Invalid_Input;a006_kairos_record_audit(audit,r.verdict);return r
	}
	hmm_work:=req.hmm_state^
	r.hmm=hmm_decide_safe_subset(&hmm_work,req.hmm_safe_mask,req.hmm_threshold_q40)
	if r.hmm.decision==.Invalid {r.verdict=.Probe_Required_Ambiguous;a006_kairos_record_audit(audit,r.verdict);return r}
	needs_records:=r.hmm.decision==.Ambiguous_Reconstitute
	cold_count:=0
	if needs_records {
		count,loaded:=a006_kairos_load_cold_records(req)
		if !loaded || !a006_replay_hmm_from_records(&hmm_work,req.cold_record_scratch[:count],req.query_cursor,req.stratum_id,req.hmm_cluster_id,req.hmm_prior_q40,req.hmm_transition) {
			r.verdict=.Probe_Required_Ambiguous;a006_kairos_record_audit(audit,r.verdict);return r
		}
		cold_count=count
		r.hmm_reconstituted=true;audit.hmm_reconstitutions+=1
		r.hmm=hmm_decide_safe_subset(&hmm_work,req.hmm_safe_mask,req.hmm_threshold_q40)
		if r.hmm.decision==.Ambiguous_Reconstitute || r.hmm.decision==.Invalid {r.verdict=.Probe_Required_Ambiguous;a006_kairos_record_audit(audit,r.verdict);return r}
	}
	if r.hmm.decision==.Non_Viable {r.verdict=.Deny_Non_Viable_Glass_Corridor;a006_kairos_record_audit(audit,r.verdict);return r}
	r.curvature=curv_gain_bound(req.curvature_model,req.curvature_query_x,req.curvature_tolerance)
	if r.curvature.status==.Invalid_Model {r.verdict=.Invalid_Input;a006_kairos_record_audit(audit,r.verdict);return r}
	if r.curvature.status==.Reconstitute_From_H {
		if !needs_records {
			count,loaded:=a006_kairos_load_cold_records(req)
			if !loaded || !a006_replay_curvature_from_records(req.curvature_reconstitution_scratch,req.cold_record_scratch[:count],req.query_cursor,req.stratum_id,req.curvature_cluster_id) {
				r.verdict=.Probe_Required_Ambiguous;a006_kairos_record_audit(audit,r.verdict);return r
			}
			cold_count=count
		} else if !a006_replay_curvature_from_records(req.curvature_reconstitution_scratch,req.cold_record_scratch[:cold_count],req.query_cursor,req.stratum_id,req.curvature_cluster_id) {
			r.verdict=.Probe_Required_Ambiguous;a006_kairos_record_audit(audit,r.verdict);return r
		}
		r.curvature_reconstituted=true;audit.curvature_reconstitutions+=1
		r.curvature=curv_gain_bound(req.curvature_reconstitution_scratch,req.curvature_query_x,req.curvature_tolerance)
		if r.curvature.status!=.Bounded {r.verdict=.Probe_Required_Ambiguous;a006_kairos_record_audit(audit,r.verdict);return r}
	}
	viability_status:=viability_greatest_fixed_point(len(req.target_safe_set),req.viability_edges,req.viability_horizon,req.viability_delta_q40,req.target_safe_set,req.viability_scratch,32)
	if viability_status!=.None {r.verdict=.Invalid_Input;a006_kairos_record_audit(audit,r.verdict);return r}
	for v in req.viability_scratch[:len(req.target_safe_set)] do if v do r.viable_state_count+=1
	if !req.viability_scratch[int(req.action.after_state)] {r.verdict=.Deny_Non_Viable_Glass_Corridor;a006_kairos_record_audit(audit,r.verdict);return r}
	route:=a006_cost_alt_query(req.cost_index,req.cost_scratch,req.action.after_state,req.action.safe_hub,req.now_tick)
	if route.status==.Cost_Quotient_Tick_Stale {r.verdict=.Deny_Stale_Tick_Or_Cert;a006_kairos_record_audit(audit,r.verdict);return r}
	if route.status!=.None || route.distance>req.action.max_escape_budget {r.verdict=.Deny_Escape_Cost_Exceeded;a006_kairos_record_audit(audit,r.verdict);return r}
	r.escape_cost=route.distance;r.settled_nodes=route.settled_nodes
	effective:=cbwa.radius_at_tick(req.action.radius_committed_tick,req.now_tick,req.action.radius)
	if req.action.undo_required && effective.undo_window_ticks==0 {r.verdict=.Deny_Undo_Window_Locked;a006_kairos_record_audit(audit,r.verdict);return r}
	auth:=cbwa.authorize_with_radius(req.action.auth_state,effective,req.action.mission_cap,req.action.sandbox_cap,req.action.probe,req.action.secret_blocked)
	switch auth.decision {
	case .Allow_Committed,.Allow_Sandbox_Probe:r.verdict=.Allow
	case .Hold_Require_Probe_Or_Escrow:r.verdict=.Probe_Required_Ambiguous
	case .Refuse_Irreversibility_Exceeded:r.verdict=.Deny_Undo_Window_Locked
	case .Refuse_Secret_Disclosure:r.verdict=.Deny_Secret_Disclosure
	case .Refuse_Base_Denied:r.verdict=.Deny_Base_Authority
	case .Invalid_Radius:r.verdict=.Invalid_Input
	}
	a006_kairos_record_audit(audit,r.verdict)
	return r
}
