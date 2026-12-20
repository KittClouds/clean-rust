package mnemosyne_bc01

import "core:fmt"
import "core:mem"
import "core:os"
import "core:testing"

@(private)
a005_fiber_test_dir :: proc() -> string { return "G:/mnemosyne-bc01-target/a005-fiber-full" }

@(private)
a005_fiber_reset_dir :: proc(path: string) -> bool {
	if os.exists(path) && os.remove_all(path) != nil do return false
	return os.make_directory_all(path) == nil
}

@(private)
a005_fiber_find_active_target :: proc(space: ^Continuation_Fiber_Space, seq: u64, stratum, cluster: u16, active: []bool) -> (target: u64, found: bool) {
	for i := int(seq)-1; i >= 0; i -= 1 {
		e := space.events[i]
		if active[i] && e.stratum_id == stratum && e.cluster_id == cluster && (e.kind == FIBER_KIND_HMM || e.kind == FIBER_KIND_CURVATURE) do return u64(i), true
	}
	return 0, false
}

@(private)
a005_fiber_find_active_target_before :: proc(space: ^Continuation_Fiber_Space, seq, boundary: u64, stratum, cluster: u16, active: []bool) -> (target: u64, found: bool) {
	for i := int(boundary)-1; i >= 0; i -= 1 {
		e := space.events[i]
		if u64(i) < seq && active[i] && e.stratum_id == stratum && e.cluster_id == cluster &&
			(e.kind == FIBER_KIND_HMM || e.kind == FIBER_KIND_CURVATURE) { return u64(i), true }
	}
	return 0,false
}

@(test)
test_a005_fiber_8gen_clustered_retraction_and_reopen :: proc(t: ^testing.T) {
	dir := a005_fiber_test_dir()
	if !testing.expect(t, a005_fiber_reset_dir(dir), "fiber integration directory is isolated") do return
	defer os.remove_all(dir)
	store: Multi_Gen_Store
	if !testing.expect(t, multi_gen_init(&store, dir, 1024, A004_MAX_CACHE_SLOTS) == .None, "a004 cold-H/WAL store opens") do return
	defer multi_gen_destroy(&store)
	sidecar := fmt.tprintf("%s/fiber_v2.events",dir)
	space_storage := make([]Continuation_Fiber_Space,1,context.allocator)
	defer delete(space_storage)
	space := &space_storage[0]
	if !testing.expect(t, fiber_space_open(space,&store,sidecar) == .None, "v2 fiber sidecar opens empty and sequence-aligned") do return
	defer fiber_space_close(space)
	half := HMM_PROB_SCALE/2
	prior := [2]u64{half,half}
	transition: [2][MAX_HMM_STATES]u64
	transition[0][0], transition[0][1] = half*9/10, half/5
	transition[1][0], transition[1][1] = half/5, half*9/10
	// Adjust the integer row residuals so each transition row is exactly Q40.
	transition[0][0] = HMM_PROB_SCALE-transition[0][1]
	transition[1][1] = HMM_PROB_SCALE-transition[1][0]
	for cluster in 1..=2 do if !testing.expect(t, fiber_register_hmm(space,7,u16(cluster),prior[:],transition[:]) == .None, "HMM cluster registers with frozen transition law") do return
	curv1, curv2: Curvature_Fiber
	if !testing.expect(t, curv_init(&curv1,2,1,1024) == .None && curv_init(&curv2,2,1,1024) == .None, "two curvature fibers preallocate item ledgers") do return
	defer curv_destroy(&curv1); defer curv_destroy(&curv2)
	if !testing.expect(t, fiber_register_curvature(space,7,3,&curv1) == .None && fiber_register_curvature(space,7,4,&curv2) == .None, "curvature clusters register in the same stratum") do return
	if !testing.expect(t,fiber_require_same_stratum(7,7)==.None && fiber_require_same_stratum(7,8)==.Stratum_Mismatch,
		"stratum guard admits same-stratum operations and refuses cross-stratum combination") { return }
	active: [A004_MAX_TOTAL_RECORDS]bool
	retracted_count := 0
	cross_gen_count := 0
	cross_curv_count := 0
	for seq in 0..<2048 {
		is_special := seq == 1285
		is_regular := seq >= 600 && seq <= 1560 && (seq-600)%20 == 0
		if is_special || is_regular {
			cluster := u16((retracted_count%4)+1)
			target := u64(0)
			found := false
			if is_special { cluster=1; target=512; found=active[int(target)] }
			else {
				if is_regular {
					if cross_curv_count < 25 { cluster=3+u16(cross_curv_count%2); cross_curv_count+=1 }
					else { cluster=1+u16((seq-1100)/20%2) }
					boundary:=u64((seq/A004_MAX_RECORDS_PER_GEN)*A004_MAX_RECORDS_PER_GEN)
					target,found=a005_fiber_find_active_target_before(space,u64(seq),boundary,7,cluster,active[:])
				}
			}
			if !testing.expect(t, found, "retraction target is a prior live observation in the same cluster") do return
			if found && target < u64((seq/A004_MAX_RECORDS_PER_GEN)*A004_MAX_RECORDS_PER_GEN) do cross_gen_count+=1
			if !testing.expect(t, fiber_append_retraction(space,7,cluster,target) == .None, "cluster retraction appends after its target") do return
			active[int(target)] = false
			retracted_count += 1
			continue
		}
		cluster := u16(seq%4+1)
		if cluster <= 2 {
			likes := [2]u64{1,2}
			if seq%3 == 0 do likes=[2]u64{2,1}
			if !testing.expect(t, fiber_append_hmm_observation(space,7,cluster,likes[:]) == .None, "discrete HMM likelihood event appends") do return
		} else {
			features := [2]f64{0.01*f64(seq%9+1),0.02*f64(seq%5+1)}
			if !testing.expect(t, fiber_append_curvature_observation(space,7,cluster,features[:],f64(seq%7)*0.001) == .None, "continuous curvature event appends") do return
		}
		active[seq]=true
	}
	if !testing.expect(t, retracted_count == 50 && cross_gen_count==50 && cross_curv_count==25 && store.gen_count == 8 && store.next_seq == 2048 && space.event_count == 2048,
		"eight generations include 50 cross-generation retractions, 25 targeting curvature clusters") { return }
	if !testing.expect(t, store_full_replay_validate(&store) == .None, "a004 cold-H generations validate as an exact marker replay") do return
	space.telemetry={}
	within_g5 := fiber_hmm_query(space,7,1,1500,0b01,HMM_PROB_SCALE/2)
	if !testing.expect(t, within_g5.status == .None && within_g5.boundary_seq == 512, "G5-to-G2 retraction invalidates every later boundary past the target") do return
	query := fiber_hmm_query(space,7,1,2047,0b01,HMM_PROB_SCALE/2)
	if !testing.expect(t, query.status == .None && query.boundary_seq == 1792, "G7 query begins after the prior cross-generation retraction is already baked") do return
	if !testing.expect(t, query.file_bytes_read > 0 && query.sha_checks > 0, "only the required HMM suffix payloads are read and verified") do return
	if !testing.expect(t,space.telemetry.cluster_sha_checks[1]==0,"Cluster 1 HMM suffix never reads independent Cluster 2 payloads") do return
	// Independent full-history interval replay is bit-identical to the suffix result.
	cold := space.hmm_entries[0][fiber_find_cluster(space,7,1)]
	for seq in 0..<2048 {
		e := space.events[seq]
		if e.kind != FIBER_KIND_HMM || e.cluster_id != 1 || !active[seq] do continue
		likes := [2]u64{1,2}
		if seq%3 == 0 do likes=[2]u64{2,1}
		_ = hmm_interval_step(&cold,space.clusters[fiber_find_cluster(space,7,1)].transition[:2],likes[:])
	}
	testing.expect(t, cold.alpha_lo == query.state.alpha_lo && cold.alpha_hi == query.state.alpha_hi && cold.binary_scale_exp == query.state.binary_scale_exp, "suffix replay exactly matches full bitemporal replay")
	replay_model: Curvature_Fiber
	if !testing.expect(t, curv_init(&replay_model,2,1,1024)==.None, "curvature replay scratch is preallocated") do return
	defer curv_destroy(&replay_model)
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track,context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	old_allocator := context.allocator
	context.allocator=mem.tracking_allocator(&track)
	query_ok := true
	for _ in 0..<8 { q:=fiber_hmm_query(space,7,1,2047,0b01,HMM_PROB_SCALE/2); if q.status != .None { query_ok=false } }
	curv_status := fiber_curvature_replay(space,7,3,2047,&replay_model)
	context.allocator=old_allocator
	testing.expect(t, query_ok && curv_status==.None && track.total_memory_allocated==0 && len(track.allocation_map)==0, "warm HMM and curvature Cold-H queries allocate zero bytes")
	for i in 0..<2 { for j in 0..<2 do testing.expect(t, replay_model.a[i][j]==curv1.a[i][j], "cold curvature replay matches live matrix bit-for-bit") }
	testing.expect(t, space.telemetry.last_curv_boundary_seq==1792 && space.telemetry.last_curv_query_events<128,
		"curvature reconstitution starts at the latest valid cluster boundary and reads only the suffix")
	cluster3_reads:=space.telemetry.cluster_sha_checks[2]
	independent_curv: Curvature_Fiber
	if !testing.expect(t,curv_init(&independent_curv,2,1,1024)==.None,"independent curvature query scratch initializes") do return
	defer curv_destroy(&independent_curv)
	if !testing.expect(t,fiber_curvature_replay(space,7,4,2047,&independent_curv)==.None,"independent Cluster 4 reconstitutes on demand") do return
	if !testing.expect(t,space.telemetry.cluster_sha_checks[3]>0 && space.telemetry.cluster_sha_checks[2]==cluster3_reads,
		"Cluster 4 replay reads no Cluster 3 records") { return }
	before := space.telemetry.query_payload_bytes
	other := fiber_hmm_query(space,7,2,2047,0b10,HMM_PROB_SCALE/2)
	testing.expect(t, other.status == .None && space.telemetry.query_payload_bytes > before, "an independent second HMM cluster can be read separately")
	// Close and reopen the auxiliary wire; re-registering the model rebuilds boundary capsules from cold records.
	fiber_space_close(space)
	good_wire, read_err := os.read_entire_file(sidecar,context.allocator)
	if !testing.expect(t, read_err == nil && len(good_wire) > FIBER_FRAME_HEADER, "complete sidecar wire can be copied for an isolated tamper probe") do return
	defer delete(good_wire)
	good_wire[FIBER_FRAME_HEADER] ~= 1
	tampered_path := fmt.tprintf("%s/fiber_v2_tampered.events",dir)
	if !testing.expect(t, os.write_entire_file(tampered_path,good_wire) == nil, "tamper fixture is separate from sealed stream") do return
	tampered_open := fiber_space_open(space,&store,tampered_path)
	if !testing.expect(t, tampered_open == .Wire, "payload hash corruption fails closed during open") do return
	testing.expect(t, os.remove(tampered_path) == nil, "failed open closes its Windows handle so the tamper fixture deletes")
	good_wire[FIBER_FRAME_HEADER] ~= 1 // Restore the copy before deriving the orphan-tail fixture.
	orphan_wire := make([]u8,len(good_wire)+13,context.allocator)
	defer delete(orphan_wire)
	copy(orphan_wire,good_wire)
	for i in len(good_wire)..<len(orphan_wire) do orphan_wire[i]=u8(i)
	orphan_path := fmt.tprintf("%s/fiber_v2_orphan.events",dir)
	if !testing.expect(t, os.write_entire_file(orphan_path,orphan_wire)==nil, "simulated uncommitted sidecar tail is written") do return
	orphan_status := fiber_space_open(space,&store,orphan_path)
	if !testing.expect(t, orphan_status==.None, "uncommitted sidecar tail is truncated after committed sequence verification") do return
	fiber_space_close(space)
	recovered_wire, recovered_err := os.read_entire_file(orphan_path,context.allocator)
	if !testing.expect(t, recovered_err==nil && len(recovered_wire)==len(good_wire), "recovery preserves committed frames and removes only orphan tail") do return
	delete(recovered_wire)
	testing.expect(t, os.remove(orphan_path)==nil, "recovery fixture handle is released")
	if !testing.expect(t, fiber_space_open(space,&store,sidecar) == .None, "committed auxiliary stream scans and verifies on reopen") do return
	if !testing.expect(t, fiber_register_hmm(space,7,1,prior[:],transition[:]) == .None, "reopened HMM history rebuilds sealed boundary capsules") do return
	reopened := fiber_hmm_query(space,7,1,2047,0b01,HMM_PROB_SCALE/2)
	if !testing.expect(t, reopened.status == .None && reopened.state.alpha_lo == query.state.alpha_lo && reopened.state.alpha_hi == query.state.alpha_hi, "reopened cold-H sidecar preserves suffix decision parity") do return
	reopened_curv: Curvature_Fiber
	if !testing.expect(t, curv_init(&reopened_curv,2,1,1024)==.None, "reopened curvature model preallocates a clean replay target") do return
	defer curv_destroy(&reopened_curv)
	if !testing.expect(t, fiber_register_curvature(space,7,3,&reopened_curv)==.None, "reopening rebuilds curvature boundary checkpoints from cold sidecar records") do return
	for i in 0..<2 { for j in 0..<2 do testing.expect(t, reopened_curv.a[i][j]==curv1.a[i][j], "reopened curvature checkpoint reconstruction preserves exact matrix parity") }
}
