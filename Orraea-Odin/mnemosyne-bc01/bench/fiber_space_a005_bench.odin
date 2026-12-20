package main

import "core:fmt"
import "core:math"
import "core:os"
import mnemosyne "../src"
import cbwa "../../cbwa-v2/src"

main :: proc() {
	hmm_passes := 0
	max_width: u64 = 0
	ks := [4]int{2,4,8,16}
	for k in ks {
		prior: [mnemosyne.MAX_HMM_STATES]u64
		transition: [mnemosyne.MAX_HMM_STATES][mnemosyne.MAX_HMM_STATES]u64
		base := mnemosyne.HMM_PROB_SCALE/u64(k)
		for i in 0..<k {
			prior[i]=base
			for j in 0..<k do transition[i][j]=base
			transition[i][i]=mnemosyne.HMM_PROB_SCALE-base*u64(k-1)
		}
		prior[k-1] += mnemosyne.HMM_PROB_SCALE-base*u64(k)
		state: mnemosyne.HMM_Interval_State
		if mnemosyne.hmm_init(&state,prior[:k]) != .None do os.exit(2)
		for step in 0..<1000 {
			like: [mnemosyne.MAX_HMM_STATES]u64
			for i in 0..<k do like[i]=u64(1+(i+step)%3)
			if mnemosyne.hmm_interval_step(&state,transition[:k],like[:k]) != .None do os.exit(3)
		}
		mask := (u16(1)<<uint(k/2))-1
		readout := mnemosyne.hmm_decide_safe_subset(&state,mask,mnemosyne.HMM_PROB_SCALE/2)
		if readout.error != .None || readout.probability.upper_q40 < readout.probability.lower_q40 do os.exit(4)
		width := readout.probability.upper_q40-readout.probability.lower_q40
		max_width=max(max_width,width)
		hmm_passes += 1
	}

	curv: mnemosyne.Curvature_Fiber
	if mnemosyne.curv_init(&curv,32,8,2048) != .None do os.exit(5)
	defer mnemosyne.curv_destroy(&curv)
	curv.refactor_after=1e9
	for seq in 0..<1000 {
		factor := int(seq%4)
		amp := 0.5+0.25*f64(seq%3)
		feature: [32]f64
		feature[factor]=amp
		feature[4+factor]=amp*0.5
		if mnemosyne.curv_add(&curv,u64(seq),feature[:],f64(seq%7)*0.01) != .None do os.exit(6)
	}
	if mnemosyne.curv_refactor(&curv) != .None || curv.eta_total >= 1 do os.exit(7)
	bounded_queries,reconstitutions := 0,0
	baseline: mnemosyne.Curvature_Fiber
	if mnemosyne.curv_init(&baseline,32,0,2048) != .None do os.exit(12)
	defer mnemosyne.curv_destroy(&baseline)
	baseline.refactor_after=1e9
	for seq in 0..<1000 {
		factor:=int(seq%4)
		amp:=0.5+0.25*f64(seq%3)
		feature:[32]f64
		feature[factor]=amp
		feature[4+factor]=amp*0.5
		if mnemosyne.curv_add(&baseline,u64(seq),feature[:],f64(seq%7)*0.01)!=.None do os.exit(13)
	}
	if mnemosyne.curv_refactor(&baseline)!=.None do os.exit(14)
	baseline_bounded,baseline_reconstitutions:=0,0
	for q in 0..<256 {
		feature: [32]f64
		if q%8 == 0 { feature[31]=1 } else { feature[int(q%4)]=1; feature[4+int(q%4)]=0.5 }
		result := mnemosyne.curv_gain_bound(&curv,feature[:],1e6)
		if result.status == .Bounded { bounded_queries+=1 }
		else if result.status == .Reconstitute_From_H { reconstitutions+=1 }
		else { os.exit(8) }
		base_result:=mnemosyne.curv_gain_bound(&baseline,feature[:],1e6)
		if base_result.status==.Bounded { baseline_bounded+=1 }
		else if base_result.status==.Reconstitute_From_H { baseline_reconstitutions+=1 }
		else { os.exit(15) }
	}

	N :: 32*32
	E :: 4*32*31
	edges := make([]mnemosyne.Lawvere_Input_Edge,E,context.allocator)
	defer delete(edges)
	count := 0
	for row in 0..<32 {
		for col in 0..<32 {
			node := row*32+col
			if col+1 < 32 {
				edges[count]=mnemosyne.Lawvere_Input_Edge{u32(node),u32(node+1),1.0,0}; count+=1
				edges[count]=mnemosyne.Lawvere_Input_Edge{u32(node+1),u32(node),1.35,0}; count+=1
			}
			if row+1 < 32 {
				edges[count]=mnemosyne.Lawvere_Input_Edge{u32(node),u32(node+32),1.1,0}; count+=1
				edges[count]=mnemosyne.Lawvere_Input_Edge{u32(node+32),u32(node),1.45,0}; count+=1
			}
		}
	}
	radii := [1]cbwa.Irreversibility_Radius{{undo_cost=1,undo_window_ticks=max(u64)}}
	landmarks: [16]u32
	coords := [4]int{0,10,21,31}
	li := 0
	for row in coords { for col in coords { landmarks[li]=u32(row*32+col); li+=1 } }
	index: mnemosyne.Lawvere_ALT_Index
	if mnemosyne.lawvere_index_init(&index,N,edges[:count],radii[:],landmarks[:],0,100) != .None do os.exit(9)
	defer mnemosyne.lawvere_index_destroy(&index)
	scratch: mnemosyne.Lawvere_ALT_Scratch
	if !mnemosyne.lawvere_scratch_init(&scratch,N) do os.exit(10)
	defer mnemosyne.lawvere_scratch_destroy(&scratch)
	settled: u64 = 0
	for q in 0..<200 {
		source := u32((q*73+19)%N)
		target := u32((q*317+521)%N)
		result := mnemosyne.lawvere_alt_query(&index,&scratch,source,target,50)
		if result.status != .None || math.is_inf(result.distance) do os.exit(11)
		settled += u64(result.settled_nodes)
	}
	fmt.println("schema=mnemosyne-bc01-a005-functional-bench-v1")
	fmt.println("status=PASS")
	fmt.printf("hmm_k_values=2,4,8,16\nhmm_steps_each=1000\nhmm_cases_passed=%d\nhmm_max_width_q40=%d\n",hmm_passes,max_width)
	fmt.printf("curvature_dim=32\ncurvature_rank=8\ncurvature_events=1000\ncurvature_gain_queries=256\ncurvature_bounded=%d\ncurvature_reconstitute=%d\n",bounded_queries,reconstitutions)
	fmt.printf("curvature_rank0_bounded=%d\ncurvature_rank0_reconstitute=%d\n",baseline_bounded,baseline_reconstitutions)
	fmt.printf("lawvere_nodes=%d\nlawvere_edges=%d\nlandmarks=16\nlawvere_queries=200\nlawvere_settled_total=%d\n",N,count,settled)
	fmt.println("qualification=HOLD")
}
