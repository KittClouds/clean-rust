package main

import "core:fmt"
import "core:time"
import cbwa "../../cbwa-v2/src"
import mnem "../src"

NODE_COUNT :: 1024
QUERY_COUNT :: 100_000

main :: proc() {
	edges:=make([]mnem.A006_Cost_Input_Edge,NODE_COUNT*2)
	defer delete(edges)
	for node in 0..<NODE_COUNT {
		next:=(node+1)%NODE_COUNT
		edges[node*2]=mnem.A006_Cost_Input_Edge{u32(node),u32(next),1,0}
		edges[node*2+1]=mnem.A006_Cost_Input_Edge{u32(next),u32(node),2,0}
	}
	profiles:=[1]mnem.A006_Radius_Profile{{radius=cbwa.RADIUS_EPISTEMIC}}
	landmarks:[mnem.A006_MAX_LANDMARKS]u32
	for i in 0..<len(landmarks) do landmarks[i]=u32(i*(NODE_COUNT/len(landmarks)))
	index:mnem.A006_Cost_Index
	status:=mnem.a006_cost_index_init(&index,NODE_COUNT,edges[:],profiles[:],landmarks[:],0,1_000_000)
	if status!=.None {fmt.println("cost-index-init-failed",status);return}
	defer mnem.a006_cost_index_destroy(&index)
	scratch:mnem.A006_Cost_Scratch
	if !mnem.a006_cost_scratch_init(&scratch,NODE_COUNT) {fmt.println("scratch-init-failed");return}
	defer mnem.a006_cost_scratch_destroy(&scratch)
	checksum:u64=0
	started:=time.tick_now()
	for i in 0..<QUERY_COUNT {
		source:=u32((i*37)%NODE_COUNT)
		target:=u32((i*271+19)%NODE_COUNT)
		result:=mnem.a006_cost_alt_query(&index,&scratch,source,target,0)
		if result.status!=.None {fmt.println("query-failed",i,result.status);return}
		checksum+=result.distance+u64(result.settled_nodes)
	}
	elapsed:=time.duration_nanoseconds(time.tick_diff(started,time.tick_now()))
	fmt.println("a006_alt_bench", "queries", QUERY_COUNT, "nodes", NODE_COUNT, "elapsed_ns", elapsed, "checksum", checksum)
}
