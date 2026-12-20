package mnemosyne_bc01

A007_Kairos_Result :: struct {
	result: A006_Kairos_Result,
	status: A007_Paged_Error,
	chunks_read: u32,
	chunks_skipped: u32,
	reconstituted_records: u32,
}

// Keeps a006's locked action gate intact. Only the Cold-H source changes:
// ambiguity pages authenticated chunks for the HMM/curvature cluster pair,
// then presents that bounded, ordered slice through the existing store seam.
a007_kairos_evaluate :: proc(
	reader: ^A007_Paged_Reader,
	req: ^A006_Kairos_Request,
	audit: ^A006_Kairos_Audit,
) -> A007_Kairos_Result {
	out := A007_Kairos_Result{status=.None}
	if reader==nil || req==nil || audit==nil || !reader.opened || len(req.cold_record_scratch)==0 {
		out.result=A006_Kairos_Result{verdict=.Invalid_Input,escape_cost=A006_INF_COST}
		out.status=.Invalid_Input
		return out
	}
	needs_hmm:=false
	needs_curvature:=false
	if req.hmm_state!=nil {
		work:=req.hmm_state^
		hmm_result:=hmm_decide_safe_subset(&work,req.hmm_safe_mask,req.hmm_threshold_q40)
		needs_hmm=hmm_result.decision==.Ambiguous_Reconstitute
	}
	if req.curvature_model!=nil {
		curv_result:=curv_gain_bound(req.curvature_model,req.curvature_query_x,req.curvature_tolerance)
		needs_curvature=curv_result.status==.Reconstitute_From_H
	}
	local:=req^
	if needs_hmm || needs_curvature {
		stratum_a:=req.stratum_id;cluster_a:=req.hmm_cluster_id
		stratum_b:=req.stratum_id;cluster_b:=req.curvature_cluster_id
		if !needs_hmm {stratum_a=stratum_b;cluster_a=cluster_b}
		if !needs_curvature {stratum_b=stratum_a;cluster_b=cluster_a}
		count,read,skipped,status:=a007_paged_collect_two_clusters(reader,stratum_a,cluster_a,stratum_b,cluster_b,req.query_cursor,req.cold_record_scratch)
		out.chunks_read=read;out.chunks_skipped=skipped
		if status!=.None {
			out.result=A006_Kairos_Result{verdict=.Probe_Required_Ambiguous,escape_cost=A006_INF_COST}
			out.status=status
			return out
		}
		out.reconstituted_records=u32(count)
		// The a006 gate's loader copies from this immutable-in-call view back to
		// the caller scratch; exact aliasing is supported by Odin's copy.
		paged_store:=A006_V2_Store{records=req.cold_record_scratch[:count],record_count=u32(count),next_seq=req.query_cursor+1,initialized=true}
		local.cold_store=&paged_store
	}
	out.result=a006_kairos_evaluate(&local,audit)
	return out
}
