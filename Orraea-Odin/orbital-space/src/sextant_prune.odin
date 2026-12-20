package orbital_space

import "core:math"

sextant_cell_bound :: proc "contextless" (query:Astrolabe_Query,cell:Orbit_Cell,dim:int,base_slack,fiber_slack:f64) -> (upper:f64,status:Lookup_Status) {
	if dim<=0 || len(query.base)!=dim || len(cell.base_center)!=dim || len(cell.base_lower)!=dim || len(cell.base_upper)!=dim ||
		!unit_vector_f64(query.base) || !unit_vector_f64(cell.base_center) ||
		cell.base_radius<0 || cell.base_radius>math.PI || cell.fiber_radius<0 || cell.fiber_radius>2 ||
		base_slack<0 || fiber_slack<0 || query.alpha_base<0 || query.alpha_fiber<0 {
		return 0,.Invalid_State
	}
	base_upper:=0.0
	if query.alpha_base>0 {
		dot:=0.0; for d in 0..<dim { dot+=query.base[d]*cell.base_center[d] }
		theta:=math.acos(clamp_f64(dot,-1,1))
		cap:=math.cos(max(0,theta-cell.base_radius))
		aabb:=0.0
		for d in 0..<dim {
			q:=query.base[d]; lo,hi:=cell.base_lower[d],cell.base_upper[d]
			aabb+=max(q*lo,q*hi)
		}
		base_upper=min(1,min(cap,aabb))+base_slack
	}
	fiber_upper:=0.0
	if query.alpha_fiber>0 {
		v:=[4]f64{query.fiber.w,query.fiber.x,query.fiber.y,query.fiber.u}
		vn:=quat_norm(query.fiber); ball:=quat_dot(query.fiber,cell.fiber_center)+vn*cell.fiber_radius
		aabb:=0.0
		for d in 0..<4 { aabb+=max(v[d]*cell.fiber_lower[d],v[d]*cell.fiber_upper[d]) }
		fiber_upper=min(vn,min(ball,aabb))+fiber_slack
	}
	upper=query.alpha_base*base_upper+query.alpha_fiber*fiber_upper
	if !is_finite_f64(upper) do return 0,.Invalid_State
	return upper,.Present
}

// Deterministic farthest-first spherical seeds followed by five Lloyd passes.
// Build-time storage is caller-owned; searches use only the sealed cells and workspace.
sextant_cluster_labels :: proc(records:[]Astrolabe_Record,dim,cell_count:int,labels:[]u32) -> Lookup_Status {
	n:=len(records)
	if n==0 || dim<=0 || cell_count<=0 || cell_count>min(n,256) || len(labels)<n do return .Invalid_State
	centers:=make([]f64,cell_count*dim,context.allocator); defer delete(centers)
	nearest:=make([]f64,n,context.allocator); defer delete(nearest)
	selected:=make([]bool,n,context.allocator); defer delete(selected)
	copy(centers[0:dim],records[0].base)
	selected[0]=true
	for i in 0..<n {
		if len(records[i].base)!=dim || !unit_vector_f64(records[i].base) do return .Invalid_State
		nearest[i]=1.0e300
	}
	for c in 1..<cell_count {
		prev:=(c-1)*dim
		best,best_dist:=0,-1.0
		for i in 0..<n {
			dot:=0.0; for d in 0..<dim { dot+=records[i].base[d]*centers[prev+d] }
			dist:=max(0,2-2*dot); if dist<nearest[i] { nearest[i]=dist }
			if !selected[i] && nearest[i]>best_dist { best,best_dist=i,nearest[i] }
		}
		selected[best]=true
		copy(centers[c*dim:(c+1)*dim],records[best].base)
	}
	counts:=make([]int,cell_count,context.allocator); defer delete(counts)
	sums:=make([]f64,cell_count*dim,context.allocator); defer delete(sums)
	for _ in 0..<5 {
		for i in 0..<cell_count { counts[i]=0 }
		for i in 0..<len(sums) { sums[i]=0 }
		for i in 0..<n {
			best,best_dot:=0,-1.0e300
			for c in 0..<cell_count { dot:=0.0; for d in 0..<dim { dot+=records[i].base[d]*centers[c*dim+d] }; if dot>best_dot { best,best_dot=c,dot } }
			labels[i]=u32(best); counts[best]+=1
			for d in 0..<dim { sums[best*dim+d]+=records[i].base[d] }
		}
		for c in 0..<cell_count {
			if counts[c]==0 do continue
			norm2:=0.0; for d in 0..<dim { v:=sums[c*dim+d]/f64(counts[c]); centers[c*dim+d]=v; norm2+=v*v }
			if norm2<=1.0e-30 do return .Invalid_State
			inv:=1/math.sqrt(norm2); for d in 0..<dim { centers[c*dim+d]*=inv }
		}
	}
	return .Present
}

sextant_build_cells :: proc(records:[]Astrolabe_Record,dim,cell_count:int,labels:[]u32,cells:[]Orbit_Cell,members:[]u32) -> (count:int,status:Lookup_Status) {
	if dim<=0 || dim>MAX_QUOTIENT_DIM || cell_count<=0 || len(records)==0 || len(labels)<len(records) || len(cells)<cell_count || len(members)<len(records) do return 0,.Invalid_State
	for c in 0..<cell_count {
		cell:=&cells[c]
		delete(cell.base_center); delete(cell.base_lower); delete(cell.base_upper)
		cell.base_center=make([]f64,dim,context.allocator); cell.base_lower=make([]f64,dim,context.allocator); cell.base_upper=make([]f64,dim,context.allocator)
		for d in 0..<dim { cell.base_lower[d]=1.0e300; cell.base_upper[d]=-1.0e300 }
		cell.member_count=0; cell.first_member=0; cell.base_radius=0; cell.fiber_center=quat_zero; cell.fiber_radius=0
		cell.fiber_lower=[4]f64{1.0e300,1.0e300,1.0e300,1.0e300}; cell.fiber_upper=[4]f64{-1.0e300,-1.0e300,-1.0e300,-1.0e300}
	}
	for i in 0..<len(records) { if int(labels[i])>=cell_count do return 0,.Invalid_State; cells[labels[i]].member_count+=1 }
	write:=0
	for c in 0..<cell_count {
		cells[c].first_member=u32(write)
		for i in 0..<len(records) { if labels[i]==u32(c) { members[write]=u32(i); write+=1 } }
		if cells[c].member_count==0 do return 0,.Invalid_State
	}
	for c in 0..<cell_count {
		cell:=&cells[c]; end:=int(cell.first_member+cell.member_count)
		for pos in int(cell.first_member)..<end {
			record:=records[members[pos]]
			if len(record.base)!=dim || !unit_vector_f64(record.base) || !quat_valid_ball(record.fiber) do return 0,.Invalid_State
			for d in 0..<dim { cell.base_center[d]+=record.base[d]/f64(cell.member_count); cell.base_lower[d]=min(cell.base_lower[d],record.base[d]); cell.base_upper[d]=max(cell.base_upper[d],record.base[d]) }
			cell.fiber_center=quat_add(cell.fiber_center,quat_scale(record.fiber,1/f64(cell.member_count)))
			vals:=[4]f64{record.fiber.w,record.fiber.x,record.fiber.y,record.fiber.u}
			for d in 0..<4 { cell.fiber_lower[d]=min(cell.fiber_lower[d],vals[d]); cell.fiber_upper[d]=max(cell.fiber_upper[d],vals[d]) }
		}
		norm2:=0.0; for v in cell.base_center { norm2+=v*v }
		if norm2<=1.0e-30 do return 0,.Invalid_State
		inv:=1/math.sqrt(norm2); for d in 0..<dim { cell.base_center[d]*=inv }
		for pos in int(cell.first_member)..<end {
			record:=records[members[pos]]; dot:=0.0; for d in 0..<dim { dot+=cell.base_center[d]*record.base[d] }
			angle:=math.acos(clamp_f64(dot,-1,1)); cell.base_radius=max(cell.base_radius,angle)
			cell.fiber_radius=max(cell.fiber_radius,quat_norm(quat_sub(record.fiber,cell.fiber_center)))
		}
		// Expand stored radii outward; this is conservative slack, not a score heuristic.
		cell.base_radius=min(math.PI,cell.base_radius+1.0e-12)
		cell.fiber_radius+=1.0e-12
	}
	return cell_count,.Present
}

sextant_delete_cells :: proc(cells:[]Orbit_Cell) {
	for cell in cells { delete(cell.base_center); delete(cell.base_lower); delete(cell.base_upper) }
}

sextant_search_topk :: proc "contextless" (query:Astrolabe_Query,index:Sextant_Index,workspace:^Sextant_Workspace,base_slack,fiber_slack:f64) -> Search_Result {
	if workspace==nil || len(index.cells)==0 || len(workspace.cell_order)<len(index.cells) || len(workspace.top_hits)==0 do return Search_Result{status=.Invalid_State}
	result:=Search_Result{status=.Present}
	for ci in 0..<len(index.cells) {
		bound,st:=sextant_cell_bound(query,index.cells[ci],int(index.dim),base_slack,fiber_slack)
		if st!=.Present { result.status=st; return result }
		pos:=ci
		for pos>0 && workspace.cell_order[pos-1].upper_bound<bound { workspace.cell_order[pos]=workspace.cell_order[pos-1]; pos-=1 }
		workspace.cell_order[pos]=Orbit_Bound_Work{u32(ci),bound}
	}
	for oi in 0..<len(index.cells) {
		work:=workspace.cell_order[oi]; cell:=index.cells[work.cell_index]
		if result.count==len(workspace.top_hits) && work.upper_bound<workspace.top_hits[result.count-1].score {
			result.counters.cells_pruned+=u32(len(index.cells)-oi)
			for rem in oi..<len(index.cells) { result.counters.items_skipped+=index.cells[workspace.cell_order[rem].cell_index].member_count }
			break
		}
		result.counters.cells_visited+=1
		for pos in int(cell.first_member)..<int(cell.first_member+cell.member_count) {
			idx:=int(index.members[pos]); if idx<0 || idx>=len(index.records) { result.status=.Invalid_State; return result }
			hit,st:=astrolabe_score(query,index.records[idx]); result.counters.items_seen+=1
			if st==.Absent { result.counters.items_skipped+=1; continue }
			if st!=.Present { result.status=st; return result }
			hit.record_index=u32(idx); result.counters.items_scored+=1
			astrolabe_insert(workspace.top_hits,&result.count,hit)
		}
	}
	return result
}

u1_polygon_bounds :: proc "contextless" (candidate:U1_Candidate,m:int) -> (lower,upper:f64,status:Lookup_Status) {
	if m<4 || m>12 || !is_finite_f64(candidate.re) || !is_finite_f64(candidate.im) do return 0,0,.Invalid_State
	radius:=math.sqrt(candidate.re*candidate.re+candidate.im*candidate.im)
	best:=-1.0e300
	for j in 0..<m { angle:=2*math.PI*f64(j)/f64(m); v:=candidate.re*math.cos(angle)+candidate.im*math.sin(angle); if v>best do best=v }
	return best,radius,.Present
}

U1_MAX_CANDIDATES :: 4096
U1_MAX_DIRECTIONS :: U1_MAX_CANDIDATES + 12
U1_ANGLE_EPSILON :: 1.0e-14

u1_wrap_angle :: proc "contextless" (angle:f64) -> f64 {
	wrapped:=angle
	for wrapped<0 { wrapped+=2*math.PI }
	for wrapped>=2*math.PI { wrapped-=2*math.PI }
	return wrapped
}

u1_angle_distance :: #force_inline proc "contextless" (a,b:f64) -> f64 {
	d:=math.abs(a-b)
	return min(d,2*math.PI-d)
}

u1_support_radius :: #force_inline proc "contextless" (candidate:U1_Candidate) -> f64 {
	return math.sqrt(candidate.re*candidate.re+candidate.im*candidate.im)
}

u1_polygon_lower :: proc "contextless" (candidate:U1_Candidate,directions:[]f64) -> f64 {
	best:=-1.0e300
	for angle in directions {
		score:=candidate.re*math.cos(angle)+candidate.im*math.sin(angle)
		if score>best do best=score
	}
	return best
}

// Search begins with a regular m-gon. It greedily adds the maximizing phase
// of the unresolved candidate with the largest support gap. The radius is an
// admissible upper bound; once the returned candidates are exact and every
// outsider's upper bound is below the kth exact score (including ID tie order),
// the result is certified. Narrow annuli start at the 12-gon aperture.
sextant_u1_polygon_search :: proc "contextless" (candidates:[]U1_Candidate,m:int,top:[]U1_Candidate) -> Search_Result {
	if len(candidates)==0 || len(top)==0 || len(candidates)>U1_MAX_CANDIDATES || m<4 || m>12 do return Search_Result{status=.Invalid_State}
	count:=len(candidates)
	k:=min(len(top),count)
	directions:[U1_MAX_DIRECTIONS]f64
	lower:[U1_MAX_CANDIDATES]f64
	upper:[U1_MAX_CANDIDATES]f64
	target:[U1_MAX_CANDIDATES]f64
	resolved:[U1_MAX_CANDIDATES]bool
	provisional:[U1_MAX_CANDIDATES]int
	min_radius:=1.0e300; max_radius:=0.0
	for i in 0..<count {
		if candidates[i].id==0 || !is_finite_f64(candidates[i].re) || !is_finite_f64(candidates[i].im) do return Search_Result{status=.Invalid_State}
		r:=u1_support_radius(candidates[i])
		if !is_finite_f64(r) do return Search_Result{status=.Invalid_State}
		upper[i]=r
		target[i]=u1_wrap_angle(math.atan2_f64(candidates[i].im,candidates[i].re))
		if r<min_radius do min_radius=r
		if r>max_radius do max_radius=r
		for j in 0..<i { if candidates[j].id==candidates[i].id do return Search_Result{status=.Invalid_State} }
	}
	effective_m:=m
	if m<12 && max_radius-min_radius<=0.01*max(1.0,max_radius) do effective_m=12
	direction_count:=effective_m
	for j in 0..<effective_m { directions[j]=2*math.PI*f64(j)/f64(effective_m) }
	result:=Search_Result{status=.Present}
	max_cuts:=count+effective_m
	for _ in 0..<max_cuts {
		for i in 0..<count {
			lower[i]=u1_polygon_lower(candidates[i],directions[:direction_count])
			for j in 0..<direction_count {
				if u1_angle_distance(target[i],directions[j])<=U1_ANGLE_EPSILON { resolved[i]=true; lower[i]=upper[i]; break }
			}
		}
		provisional_count:=0
		for i in 0..<count {
			pos:=provisional_count
			if pos==k {
				last:=provisional[pos-1]
				if lower[i]<lower[last] || (lower[i]==lower[last] && candidates[i].id>candidates[last].id) do continue
				pos-=1
			} else { provisional_count+=1 }
			for pos>0 {
				prev:=provisional[pos-1]
				if lower[prev]>lower[i] || (lower[prev]==lower[i] && candidates[prev].id<candidates[i].id) do break
				provisional[pos]=prev; pos-=1
			}
			provisional[pos]=i
		}
		certified:=provisional_count==k
		if certified {
			for rank in 0..<k { if !resolved[provisional[rank]] { certified=false; break } }
		}
		if certified {
			last:=provisional[k-1]
			threshold:=upper[last]
			for i in 0..<count {
				inside:=false
				for rank in 0..<k { if provisional[rank]==i { inside=true; break } }
				if inside do continue
				if upper[i]>threshold || (upper[i]==threshold && candidates[i].id<candidates[last].id) { certified=false; break }
			}
		}
		if certified {
			for rank in 0..<k { top[rank]=candidates[provisional[rank]] }
			result.count=k
			result.counters.items_seen=u32(count)
			result.counters.items_scored=u32(count)
			result.counters.cells_visited=u32(direction_count)
			result.counters.cells_pruned=u32(count-k)
			return result
		}
		best:=-1
		best_gap:=-1.0
		threshold:=-1.0e300
		if provisional_count==k { threshold=lower[provisional[k-1]] }
		for i in 0..<count {
			if resolved[i] do continue
			may_compete:=upper[i]>threshold || (upper[i]==threshold && (provisional_count<k || candidates[i].id<candidates[provisional[k-1]].id))
			if !may_compete { result.counters.cells_pruned+=1; continue }
			gap:=upper[i]-lower[i]
			if gap>best_gap || (gap==best_gap && (best<0 || candidates[i].id<candidates[best].id)) { best,best_gap=i,gap }
		}
		if best<0 {
			// Exact tie or a roundoff boundary: finish the remaining intervals
			// deterministically rather than issue an uncertified top-k.
			for i in 0..<count { if !resolved[i] { best=i; break } }
		}
		if best<0 { result.status=.Invalid_State; return result }
		already_sampled:=false
		for j in 0..<direction_count { if u1_angle_distance(target[best],directions[j])<=U1_ANGLE_EPSILON { already_sampled=true; break } }
		if already_sampled { resolved[best]=true; lower[best]=upper[best]; continue }
		if direction_count>=len(directions) { result.status=.Invalid_State; return result }
		directions[direction_count]=target[best]
		direction_count+=1
		result.counters.cells_visited+=1
	}
	result.status=.Invalid_State
	return result
}

