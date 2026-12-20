package orbital_space

import "core:math"

MAX_QUOTIENT_DIM :: 768
MAX_QUOTIENT_SAMPLES :: 256
MAX_TEMPLATE_PAIRS :: 64
MAX_QUOTIENT_RANK :: 16

Template_Pair :: struct { left, right: u32 }
Quotient_Model :: struct {
	dim, rank, positive_rank: u32,
	mean: []f64,
	basis: []f64, // row-major [dim, rank]
	attenuation: []f64,
	eta, rho, p_eff, gamma_js, residual_trace: f64,
	identity_whitener: bool,
}

delete_quotient_model :: proc(model: ^Quotient_Model) {
	if model==nil do return
	delete(model.mean); delete(model.basis); delete(model.attenuation)
	model^=Quotient_Model{}
}

cone_shrink_js :: proc (train: []f64, sample_count,dim: int,entity_ids: []u64) -> (gamma: f64,mean: []f64,status: Lookup_Status) {
	if sample_count<2 || sample_count>MAX_QUOTIENT_SAMPLES || dim<=0 || dim>MAX_QUOTIENT_DIM ||
		len(train)!=sample_count*dim || len(entity_ids)!=sample_count {
		return 0,nil,.Invalid_State
	}
	mean=make([]f64,dim,context.allocator)
	for row in 0..<sample_count {
		norm2:=0.0
		for d in 0..<dim { x:=train[row*dim+d]; if !is_finite_f64(x) { delete(mean); return 0,nil,.Invalid_State }; mean[d]+=x/f64(sample_count); norm2+=x*x }
		if math.abs(norm2-1)>1.0e-10 { delete(mean); return 0,nil,.Invalid_State }
	}
	resultant_sq:=0.0
	for x in mean { resultant_sq+=x*x }
	counts:[MAX_QUOTIENT_SAMPLES]int
	entities:[MAX_QUOTIENT_SAMPLES]u64
	entity_count:=0
	for row in 0..<sample_count { id:=entity_ids[row]; found:=false; for i in 0..<entity_count { if entities[i]==id { counts[i]+=1; found=true; break } }; if !found { entities[entity_count]=id; counts[entity_count]=1; entity_count+=1 } }
	if entity_count<2 || resultant_sq<=1.0e-30 { return 0,mean,.Present }
	centroids:=make([]f64,entity_count*dim,context.allocator); defer delete(centroids)
	for row in 0..<sample_count { slot:=0; for i in 0..<entity_count { if entities[i]==entity_ids[row] { slot=i; break } }; for d in 0..<dim { centroids[slot*dim+d]+=train[row*dim+d] } }
	variance:=0.0
	for e in 0..<entity_count {
		for d in 0..<dim { delta:=centroids[e*dim+d]/f64(counts[e])-mean[d]; variance+=delta*delta }
	}
	variance/=f64(entity_count-1)
	gamma=clamp(1-(variance/f64(entity_count))/resultant_sq,0,1)
	return gamma,mean,.Present
}

cone_gate_loeo :: proc "contextless" (gamma_js,base_margin,shifted_margin:f64,base_hit1,shifted_hit1:u32) -> (gamma:f64,status:Lookup_Status) {
	if !is_finite_f64(gamma_js) || !is_finite_f64(base_margin) || !is_finite_f64(shifted_margin) || gamma_js<0 || gamma_js>1 do return 0,.Invalid_State
	if shifted_margin>base_margin && shifted_hit1>=base_hit1 { return gamma_js,.Present }
	return 0,.Present
}

fit_template_whitener :: proc (
	train: []f64,sample_count,dim:int,entity_ids:[]u64,pairs:[]Template_Pair,rank_limit:int,out:^Quotient_Model,
) -> Lookup_Status {
	if out==nil || sample_count<2 || sample_count>MAX_QUOTIENT_SAMPLES || dim<=0 || dim>MAX_QUOTIENT_DIM ||
		len(train)!=sample_count*dim || len(entity_ids)!=sample_count || len(pairs)==0 || len(pairs)>MAX_TEMPLATE_PAIRS ||
		rank_limit<=0 || rank_limit>MAX_QUOTIENT_RANK {
		return .Invalid_State
	}
	delete_quotient_model(out)
	mean:=make([]f64,dim,context.allocator)
	centered:=make([]f64,sample_count*dim,context.allocator)
	defer delete(centered)
	for i in 0..<sample_count { for d in 0..<dim { x:=train[i*dim+d]; if !is_finite_f64(x) { delete(mean); return .Invalid_State }; mean[d]+=x/f64(sample_count) } }
	tr_c,tr_c2:=0.0,0.0
	for i in 0..<sample_count { for d in 0..<dim { centered[i*dim+d]=train[i*dim+d]-mean[d] } }
	for i in 0..<sample_count { for j in 0..<sample_count {
		dot:=0.0; for d in 0..<dim { dot+=centered[i*dim+d]*centered[j*dim+d] }
		dot/=f64(sample_count); tr_c2+=dot*dot
		if i==j { tr_c+=dot }
	} }
	p_eff:=1.0
	if tr_c2>1.0e-30 { p_eff=clamp(tr_c*tr_c/tr_c2,1,f64(dim)) }

	pair_count:=len(pairs)
	diffs:=make([]f64,pair_count*dim,context.allocator)
	defer delete(diffs)
	for p in 0..<pair_count {
		li,ri:=int(pairs[p].left),int(pairs[p].right)
		if li>=sample_count || ri>=sample_count || li==ri { delete(mean); return .Invalid_State }
		for d in 0..<dim { diffs[p*dim+d]=(train[li*dim+d]-train[ri*dim+d])*0.70710678118654752440 }
	}
	gram: [MAX_TEMPLATE_PAIRS][MAX_TEMPLATE_PAIRS]f64
	for i in 0..<pair_count { for j in 0..<pair_count {
		dot:=0.0; for d in 0..<dim { dot+=diffs[i*dim+d]*diffs[j*dim+d] }
		gram[i][j]=dot/f64(pair_count)
	} }
	eigenvalues,eigenvectors:=jacobi_eigen_64(gram,pair_count)
	trace,trace2,positive:=0.0,0.0,0
	for i in 0..<pair_count { lambda:=max(0,eigenvalues[i]); trace+=lambda; trace2+=lambda*lambda; if lambda>1.0e-14 { positive+=1 } }
	if trace<=1.0e-30 || trace2<=1.0e-30 { out^=Quotient_Model{dim=u32(dim),mean=mean,p_eff=p_eff,identity_whitener=true}; return .Present }
	denom:=(f64(pair_count)+1-2/p_eff)*(trace2-trace*trace/p_eff)
	numer:=(1-2/p_eff)*trace2+trace*trace
	rho:=1.0
	identity:=false
	if p_eff<=2 || denom<=1.0e-30 { identity=true }
	else { rho=clamp(numer/denom,0,1); if rho>=1-1.0e-15 { identity=true } }
	eta:=0.0
	if !identity { eta=(rho/(1-rho))*(trace/p_eff); if !is_finite_f64(eta) || eta<=1.0e-30 { identity=true } }
	rank:=min(rank_limit,positive)
	basis:=make([]f64,dim*rank,context.allocator)
	attenuation:=make([]f64,rank,context.allocator)
	kept_trace:=0.0
	for k in 0..<rank {
		lambda:=max(0,eigenvalues[k]); kept_trace+=lambda
		if lambda<=1.0e-14 { continue }
		den:=math.sqrt(f64(pair_count)*lambda)
		for d in 0..<dim { v:=0.0; for p in 0..<pair_count { v+=eigenvectors[p][k]*diffs[p*dim+d] }; basis[d*rank+k]=v/den }
		attenuation[k]=1-math.sqrt(eta/(lambda+eta))
	}
	for i in 0..<pair_count { if i<rank { continue }; kept_trace+=0 }
	out^=Quotient_Model{dim=u32(dim),rank=u32(rank),positive_rank=u32(positive),mean=mean,basis=basis,attenuation=attenuation,eta=eta,rho=rho,p_eff=p_eff,gamma_js=0,residual_trace=max(0,trace-kept_trace),identity_whitener=identity}
	return .Present
}

apply_template_whitener :: proc "contextless" (model:Quotient_Model,input,output:[]f64,gamma:f64) -> Lookup_Status {
	if int(model.dim)<=0 || int(model.dim)>MAX_QUOTIENT_DIM || len(input)!=int(model.dim) || len(output)!=int(model.dim) ||
		!is_finite_f64(gamma) || gamma<0 || gamma>1 {
		return .Invalid_State
	}
	if model.mean==nil || len(model.mean)!=int(model.dim) do return .Invalid_State
	for d in 0..<int(model.dim) { if !is_finite_f64(input[d]) do return .Invalid_State; output[d]=input[d]-gamma*model.mean[d] }
	if !model.identity_whitener {
		for k in 0..<int(model.rank) {
			coord:=0.0; for d in 0..<int(model.dim) { coord+=model.basis[d*int(model.rank)+k]*output[d] }
			factor:=model.attenuation[k]*coord
			for d in 0..<int(model.dim) { output[d]-=factor*model.basis[d*int(model.rank)+k] }
		}
	}
	norm2:=0.0; for v in output { norm2+=v*v }
	if !is_finite_f64(norm2) || norm2<=1.0e-24 do return .Invalid_State
	inv:=1/math.sqrt(norm2); for d in 0..<len(output) { output[d]*=inv }
	return .Present
}

role_fiber_lift :: proc "contextless" (projection:[4][MAX_QUOTIENT_DIM]f64,dim:int,rms:f64,base:[]f64) -> (z:Quat,status:Lookup_Status) {
	if dim<=0 || dim>MAX_QUOTIENT_DIM || len(base)!=dim || !is_finite_f64(rms) || rms<=1.0e-30 do return quat_zero,.Invalid_State
	u:=Quat{}
	for d in 0..<dim { x:=base[d]; if !is_finite_f64(x) do return quat_zero,.Invalid_State; u.w+=projection[0][d]*x; u.x+=projection[1][d]*x; u.y+=projection[2][d]*x; u.u+=projection[3][d]*x }
	u=quat_scale(u,1/rms)
	den:=math.sqrt(1+quat_norm_sq(u))
	if !is_finite_f64(den) || den<=1.0e-30 do return quat_zero,.Invalid_State
	return quat_scale(u,1/den),.Present
}

// Learn the role-only B4 subspace from training data. Entity means are removed
// before averaging role residuals, so conserved entity identity is not the target.
fit_role_lift :: proc (
	train:[]f64,sample_count,dim:int,entity_ids:[]u64,role_ids:[]u8,out:^Role_Lift_Model,
) -> Lookup_Status {
	if out==nil || sample_count<2 || sample_count>MAX_QUOTIENT_SAMPLES || dim<=0 || dim>MAX_QUOTIENT_DIM ||
		len(train)!=sample_count*dim || len(entity_ids)!=sample_count || len(role_ids)!=sample_count {
		return .Invalid_State
	}
	for r in 0..<4 { for d in 0..<MAX_QUOTIENT_DIM { out.projection[r][d]=0 } }
	out^=Role_Lift_Model{dim=u32(dim)}
	entities:[MAX_QUOTIENT_SAMPLES]u64
	entity_count:=0
	role_seen:[MAX_ROLE_KINDS]bool
	for i in 0..<sample_count {
		if entity_ids[i]==0 || role_ids[i]>=MAX_ROLE_KINDS || !unit_vector_f64(train[i*dim:(i+1)*dim]) do return .Invalid_State
		found:=false
		for e in 0..<entity_count { if entities[e]==entity_ids[i] { found=true; break } }
		if !found { entities[entity_count]=entity_ids[i]; entity_count+=1 }
		role_seen[role_ids[i]]=true
	}
	if entity_count<2 do return .Invalid_State
	role_list:[MAX_ROLE_KINDS]u8
	role_count:=0
	for r in 0..<MAX_ROLE_KINDS { if role_seen[r] { role_list[role_count]=u8(r); role_count+=1 } }
	if role_count<4 do return .Invalid_State
	counts:=make([]u32,entity_count*MAX_ROLE_KINDS,context.allocator); defer delete(counts)
	sums:=make([]f64,entity_count*MAX_ROLE_KINDS*dim,context.allocator); defer delete(sums)
	for i in 0..<sample_count {
		e:=0; for j in 0..<entity_count { if entities[j]==entity_ids[i] { e=j; break } }
		r:=int(role_ids[i]); counts[e*MAX_ROLE_KINDS+r]+=1
		for d in 0..<dim { sums[(e*MAX_ROLE_KINDS+r)*dim+d]+=train[i*dim+d] }
	}
	residuals:[MAX_ROLE_KINDS][MAX_QUOTIENT_DIM]f64
	role_entities:[MAX_ROLE_KINDS]u32
	for e in 0..<entity_count {
		present:=0
		entity_mean:[MAX_QUOTIENT_DIM]f64
		for rr in 0..<role_count {
			r:=int(role_list[rr]); count:=counts[e*MAX_ROLE_KINDS+r]
			if count==0 do continue
			present+=1
			for d in 0..<dim { entity_mean[d]+=sums[(e*MAX_ROLE_KINDS+r)*dim+d]/f64(count) }
		}
		if present==0 do continue
		for d in 0..<dim { entity_mean[d]/=f64(present) }
		for rr in 0..<role_count {
			r:=int(role_list[rr]); count:=counts[e*MAX_ROLE_KINDS+r]
			if count==0 do continue
			role_entities[rr]+=1
			for d in 0..<dim { residuals[rr][d]+=sums[(e*MAX_ROLE_KINDS+r)*dim+d]/f64(count)-entity_mean[d] }
		}
	}
	for rr in 0..<role_count {
		if role_entities[rr]==0 do return .Invalid_State
		for d in 0..<dim { residuals[rr][d]/=f64(role_entities[rr]) }
	}
	gram:[MAX_TEMPLATE_PAIRS][MAX_TEMPLATE_PAIRS]f64
	for a in 0..<role_count { for b in 0..<role_count { for d in 0..<dim { gram[a][b]+=residuals[a][d]*residuals[b][d] } } }
	values,vectors:=jacobi_eigen_64(gram,role_count)
	rank:=0
	for k in 0..<min(4,role_count) {
		lambda:=max(0,values[k]); if lambda<=1.0e-14 do continue
		rank+=1; inv:=1/math.sqrt(lambda)
		for d in 0..<dim { for rr in 0..<role_count { out.projection[rank-1][d]+=residuals[rr][d]*vectors[rr][k]*inv } }
	}
	if rank==0 do return .Invalid_State
	for row in 0..<rank {
		for prior in 0..<row {
			dot:=0.0; for d in 0..<dim { dot+=out.projection[row][d]*out.projection[prior][d] }
			for d in 0..<dim { out.projection[row][d]-=dot*out.projection[prior][d] }
		}
		norm2:=0.0; for d in 0..<dim { norm2+=out.projection[row][d]*out.projection[row][d] }
		if norm2<=1.0e-20 do return .Invalid_State
		inv:=1/math.sqrt(norm2); for d in 0..<dim { out.projection[row][d]*=inv }
	}
	energy:=0.0
	for i in 0..<sample_count {
		for row in 0..<rank { coord:=0.0; for d in 0..<dim { coord+=out.projection[row][d]*train[i*dim+d] }; energy+=coord*coord }
	}
	out.rank=u32(rank); out.rms_role_norm=math.sqrt(energy/f64(sample_count))
	if !is_finite_f64(out.rms_role_norm) || out.rms_role_norm<=1.0e-20 { out^=Role_Lift_Model{}; return .Invalid_State }
	return .Present
}

role_rotor_from_centroids :: proc "contextless" (source,target:Quat) -> (rotor:Quat,status:Lookup_Status) {
	s,ss:=quat_unit(source); t,ts:=quat_unit(target)
	if ss!=.Present || ts!=.Present do return quat_zero,.Invalid_State
	return quat_mul(t,quat_conj(s)),.Present
}

jacobi_eigen_64 :: proc "contextless" (input:[MAX_TEMPLATE_PAIRS][MAX_TEMPLATE_PAIRS]f64,n:int) -> (values:[MAX_TEMPLATE_PAIRS]f64,vectors:[MAX_TEMPLATE_PAIRS][MAX_TEMPLATE_PAIRS]f64) {
	m:=input
	for i in 0..<n { vectors[i][i]=1 }
	for _ in 0..<MAX_TEMPLATE_PAIRS*MAX_TEMPLATE_PAIRS {
		p,q,largest:=0,1,0.0
		for i in 0..<n { for j in i+1..<n { if math.abs(m[i][j])>largest { p,q,largest=i,j,math.abs(m[i][j]) } } }
		if largest<1.0e-15 do break
		tau:=(m[q][q]-m[p][p])/(2*m[p][q])
		t:=(tau>=0 ? 1.0 : -1.0)/(math.abs(tau)+math.sqrt(1+tau*tau))
		c,s:=1/math.sqrt(1+t*t),t/math.sqrt(1+t*t)
		app,aqq,apq:=m[p][p],m[q][q],m[p][q]
		m[p][p],m[q][q]=app-t*apq,aqq+t*apq; m[p][q],m[q][p]=0,0
		for k in 0..<n { if k==p || k==q do continue
			akp,akq:=m[k][p],m[k][q]
			m[k][p],m[p][k]=c*akp-s*akq,c*akp-s*akq
			m[k][q],m[q][k]=s*akp+c*akq,s*akp+c*akq
		}
		for k in 0..<n { vkp,vkq:=vectors[k][p],vectors[k][q]; vectors[k][p],vectors[k][q]=c*vkp-s*vkq,s*vkp+c*vkq }
	}
	for i in 0..<n { values[i]=m[i][i] }
	for i in 0..<n { best:=i; for j in i+1..<n { if values[j]>values[best] do best=j }; if best!=i { values[i],values[best]=values[best],values[i]; for row in 0..<n { vectors[row][i],vectors[row][best]=vectors[row][best],vectors[row][i] } } }
	return
}

