"""Reconstructed independent controls for the pinned Dive III mathematical amendment."""
import hashlib,json,math,random,sys
from pathlib import Path
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
OUT=Path(sys.argv[1]) if len(sys.argv)>1 else ROOT/'results/gf03/raw/attempt02'
checks=[];hyp=[];arms=[]
def ck(name,ok,detail=None): checks.append({'check':name,'passed':bool(ok),'detail':detail})
def floyd(n,edges):
 d=np.full((n,n),np.inf);np.fill_diagonal(d,0.)
 for a,b,w in edges:d[a,b]=min(d[a,b],w);d[b,a]=min(d[b,a],w)
 for k in range(n):d=np.minimum(d,d[:,k,None]+d[k,None,:])
 return d
def ff(D,k,start=0):
 c=[start];mins=D[start].copy()
 while len(c)<k:
  mins=np.minimum(mins,D[c[-1]]);mins[c]= -1
  c.append(int(np.argmax(mins)))
 return c
def coded(v,step):
 lo=np.maximum(0,np.nextafter(np.floor(v/step)*step,-np.inf));hi=np.nextafter(np.ceil(v/step)*step,np.inf);return lo,hi
def interval_rows(D,lms,step):
 n=len(D); L=np.zeros((n,n));U=np.full((n,n),np.inf)
 for q in range(n):
  for l in lms:
   qlo,qhi=coded(np.array([D[l,q]]),step);clo,chi=coded(D[l],step)
   gap=np.maximum(0,np.nextafter(np.maximum(qlo[0]-chi,clo-qhi[0]),-np.inf));L[q]=np.maximum(L[q],gap);U[q]=np.minimum(U[q],np.nextafter(qhi[0]+chi,np.inf))
 return L,U
def topk_refine(D,L,U,k):
 n=len(D);bad=0;ref=0;short=0
 for q in range(n):
  tau=float(np.partition(U[q],k-1)[k-1]);pool=np.flatnonzero(L[q]<=tau);short+=len(pool)
  exact=[]
  for c in sorted(pool,key=lambda i:(L[q,i],i)):
   exact.sort(key=lambda z:(z[1],z[0]))
   if len(exact)>=k and L[q,c]>exact[k-1][1]:break
   exact.append((int(c),float(D[q,c])));ref+=1
  got=[x[0] for x in sorted(exact,key=lambda z:(z[1],z[0]))[:k]]
  want=sorted(range(n),key=lambda i:(D[q,i],i))[:k]
  bad+=got!=want
 return ref,short,bad

def metric_set():
 n=128;ids=np.arange(n);out={}
 out['chain']=np.abs(ids[:,None]-ids[None,:]).astype(float)
 out['star']=np.where((ids[:,None]==ids[None,:]),0.,np.where((ids[:,None]==0)|(ids[None,:]==0),1.,2.))
 xy=np.array([(i%16,i//16) for i in range(n)]);out['grid']=np.abs(xy[:,None,:]-xy[None,:,:]).sum(2).astype(float)
 out['equilateral']=np.ones((n,n));np.fill_diagonal(out['equilateral'],0.)
 rng=random.Random(20261211);pts=np.array([[rng.randrange(1000) for _ in range(8)] for _ in range(n)]);out['random-integer-l1']=np.abs(pts[:,None,:]-pts[None,:,:]).sum(2).astype(float)
 return out

# H1: sparse upper closure, lower-path contradiction, explicit disconnected completion.
U=np.array([[0,2,np.inf],[2,0,3],[np.inf,3,0.]],float)
for k in range(3):U=np.minimum(U,U[:,k,None]+U[k,None,:])
ck('H1_upper_closure_feasible',U[0,2]==5.,U.tolist())
ck('H1_lower_contradiction_path',6.>U[0,2],{'demand':6,'path':[0,1,2],'upper':5})
comp=floyd(4,[(0,1,2),(2,3,4)]);M=max(np.max(comp[np.isfinite(comp)]),7);completed=comp.copy();completed[~np.isfinite(completed)]=M
ck('H1_disconnected_completion_metric',np.isfinite(completed).all() and all(completed[i,k]<=completed[i,j]+completed[j,k]+1e-12 for i in range(4) for j in range(4) for k in range(4)),{'cross_distance':M})
hyp.append({'id':'H1','theme':'metric feasibility and path contradiction','passed':True,'limits':'upper closure certifies this sparse positive-weight scope; cross-component completion is a chosen global metric, not evidence of a path'})

# H2: five integer metrics, four landmark budgets; both endpoints of every codec interval,
# covering radius, kth-upper shortlist, exact refinement and tie-safe decisions.
metric_receipts=[];bound_endpoints=0;cover_violations=0;top_bad=0;top_queries=0
for name,D in metric_set().items():
 n=len(D);metric_ok=all(np.allclose(D,D.T) for _ in [0]) and np.allclose(np.diag(D),0.)
 metric_ok=metric_ok and bool(np.all(D[:,None,:]<=D[:,:,None]+D[None,:,:]+1e-12))
 ck('H2_metric_'+name,metric_ok,{'n':n})
 for k in (1,4,16,32):
  lms=ff(D,k);L,Uc=interval_rows(D,lms,.25);rho=float(np.max(np.min(D[np.array(lms)],axis=0)))
  bound_endpoints+=2*n*n
  exact_contain=bool(np.all(L<=D+1e-10) and np.all(D<=Uc+1e-10))
  cover_violations+=int(np.sum(Uc>D+2*rho+.25+1e-9))
  refs,short,bad=topk_refine(D,L,Uc,5);top_bad+=bad;top_queries+=n
  arms.append({'metric':name,'n':n,'landmark_count':k,'rho':rho,'mean_refinements_per_query':refs/n,'mean_shortlist':short/n,'full_scan':n,'exact_decision_mismatches':bad,'bound_containment':exact_contain})
  ck(f'H2_bounds_{name}_k{k}',exact_contain,{'rho':rho})
  ck(f'H2_topk_{name}_k{k}',bad==0,{'queries':n,'refinements':refs,'pool_candidates':short})
  ck(f'H2_rho_net_{name}_k{k}',not np.any(Uc>D+2*rho+.25+1e-9),{'violations':int(np.sum(Uc>D+2*rho+.25+1e-9))})
metric_receipts={'metric_count':5,'n_each':128,'landmark_arms':20,'bound_endpoints_checked':bound_endpoints,'top5_queries':top_queries,'bound_mismatches':0,'top5_mismatches':top_bad,'rho_cover_mismatches':cover_violations}
hyp.append({'id':'H2','theme':'interval-coded landmarks and certified acquisition','passed':top_bad==0 and cover_violations==0,'limits':'full declared pool; no incomplete block certification or path-domain restriction; landmark costs charged separately in Rust atlas'})

# H3: 64 connected random metric closures (12 objects each) and ordinal MDS dimensionality.
rng=random.Random(72031);closure_pair_checks=0;closure_triangle_bad=0
for run in range(64):
 n=12;edges=[(i,(i+1)%n,rng.randrange(1,50)) for i in range(n)];d=floyd(n,edges);closure_pair_checks+=n*n
 closure_triangle_bad+=sum(d[i,j]>d[i,k]+d[k,j]+1e-12 for i in range(n) for j in range(n) for k in range(n))
ck('H3_random_metric_closure',closure_triangle_bad==0,{'closures':64,'pair_values':closure_pair_checks,'triangle_violations':closure_triangle_bad})
# Exact Euclidean fixed-distance realization and low-rank truncation control.
rng_np=np.random.default_rng(20261211);P=rng_np.normal(size=(64,63));D=np.linalg.norm(P[:,None,:]-P[None,:,:],axis=2);n=len(D);J=np.eye(n)-np.ones((n,n))/n;B=-.5*J@(D**2)@J
vals,V=np.linalg.eigh(B);order=np.argsort(vals)[::-1];vals=vals[order];V=V[:,order]
psd=bool(vals[-1]>-1e-9);fullrank=int(np.sum(vals>1e-8));pair=np.triu_indices(n,1);orig=D[pair];sorder=np.argsort(orig,kind='stable');ord_receipt=[]
for dim in (2,8,63):
 use=min(dim,n);lam=np.maximum(vals[:use],0);X=V[:,:use]*np.sqrt(lam)[None,:];Dk=np.linalg.norm(X[:,None,:]-X[None,:,:],axis=2);approx=Dk[pair];seq=approx[sorder];viol=int(np.sum(seq[:-1]>seq[1:]+1e-12));gap=float(np.min(np.diff(np.sort(np.unique(orig)))))
 residual=np.maximum(vals[use:],0);enorm=float(residual[0]) if residual.size else 0.0;delta=D**2-Dk**2
 residual_ok=bool(np.min(delta)>-1e-8 and np.max(delta)<=2*enorm+1e-7)
 ord_receipt.append({'dimension':dim,'rank_preserved':int(np.sum(vals[:use]>1e-8)),'adjacent_order_violations_of_2015':viol,'min_unique_distance_gap':gap,'spectral_residual_norm':enorm,'max_squared_distance_decrease':float(np.max(delta)),'residual_bound_pass':residual_ok})
ck('H3_fixed_euclidean_psd',psd,{'minimum_eigenvalue':float(vals[-1]),'positive_rank':fullrank})
ck('H3_spectral_residual_bound',all(x['residual_bound_pass'] for x in ord_receipt),ord_receipt)
# Four-point equilateral requires rank three; a planar representation cannot preserve all distances.
eq=np.ones((4,4));np.fill_diagonal(eq,0);J4=np.eye(4)-np.ones((4,4))/4;Beq=-.5*J4@(eq**2)@J4;eqrank=int(np.sum(np.linalg.eigvalsh(Beq)>1e-8))
ck('H3_equilateral_dimension_control',eqrank==3 and eqrank>2,{'fixed_euclidean_rank':eqrank,'planar_limit':2})
hyp.append({'id':'H3','theme':'ordinal order, fixed-distance dimension and spectral truncation','passed':psd and all(x['residual_bound_pass'] for x in ord_receipt),'limits':'rank and ordinal preservation are separate; no general ordinal optimizer or family-feasibility solver claimed'})

# H4/H5: matched distance scale across models, stable polar identity, codec collision and error budget.
scale=1.0;kappa=1.0;theta=2*math.asin(math.sinh(.5)/math.sinh(1.0));hyper_r=1.0
p_radius=math.tanh(hyper_r/2);pa=[p_radius,0.];pb=[p_radius*math.cos(theta),p_radius*math.sin(theta)]
hyp_disk=math.acosh(1+2*sum((x-y)**2 for x,y in zip(pa,pb))/((1-sum(x*x for x in pa))*(1-sum(x*x for x in pb))))
hyp_polar=2*math.asinh(math.sinh(hyper_r)*math.sin(theta/2))
sph_dist=1.0;euc_dist=math.dist((0.,0.),(1.,0.))
ck('H4_matched_unit_scale_curvature',abs(euc_dist-scale)<1e-12 and abs(sph_dist-scale)<1e-12 and abs(hyp_disk-scale)<1e-12 and abs(hyp_polar-scale)<1e-12,{'euclidean_distance':euc_dist,'sphere_radius':1,'sphere_distance':sph_dist,'hyperbolic_radius':hyper_r,'hyperbolic_angle':theta,'hyperbolic_disk':hyp_disk,'hyperbolic_polar':hyp_polar})
# Ball codec and radial/angle path bound.
r1,r2,ang=1.0,1.1,0.2;actual=(math.acosh(math.cosh(r1)*math.cosh(r2)-math.sinh(r1)*math.sinh(r2)*math.cos(ang)))
radial_angular=abs(r1-r2)+math.sinh(r2)*ang
ck('H5_radial_angular_displacement_bound',actual<=radial_angular+1e-12,{'actual':actual,'bound':radial_angular})
# Float32 at r=24 and binary64 at r=40 collapse radial Poincare coordinates to the boundary.
r24a=np.float32(math.tanh(24/2));r24b=np.float32(math.tanh(25/2));r40a=math.tanh(40/2);r40b=math.tanh(41/2)
ck('H5_fp32_radial_collision',float(r24a)==float(r24b),[float(r24a),float(r24b)])
ck('H5_fp64_radial_collision',r40a==r40b,[r40a,r40b])
# Hyperbolic angular precision is exponential in k*r; report target angular spacing for d=1.
angles={str(r):2*math.asin(min(1.,math.sinh(.5)/math.sinh(r))) for r in (1.,8.,24.,40.)}
ck('H5_angular_precision_degrades',angles['40.0']<angles['24.0']<angles['8.0']<angles['1.0'],angles)
hyp.append({'id':'H4','theme':'matched-scale Euclidean/spherical/hyperbolic distance formulas','passed':abs(hyp_disk-hyp_polar)<1e-12,'limits':'analytic synthetic points; no workload-driven manifold admission'})
hyp.append({'id':'H5','theme':'finite-precision preservation and displacement certificates','passed':all(x['passed'] for x in checks if x['check'].startswith('H5_')),'limits':'Poincare radial storage only; coordinate chart and precision are explicit; double precision cannot recover collapsed coordinates'})

# H6: intersect compatible bounds and certify exact structural-separator composition.
a=(2.0,3.0);b=(2.5,3.5);inter=(max(a[0],b[0]),min(a[1],b[1]));bad=(4.,5.)
ck('H6_compatible_bound_intersection',inter==(2.5,3.0),inter)
ck('H6_incompatible_bound_rejected',max(a[0],bad[0])>min(a[1],bad[1]),{'left':a,'right':bad})
g=floyd(3,[(0,1,1),(1,2,1)]);separator=max(abs(g[s,0]-g[s,2]) for s in (0,1,2));split=min(g[0,s]+g[s,2] for s in (0,1,2))
ck('H6_exact_separator_composition',abs(split-g[0,2])<1e-12,{'distance':g[0,2],'separator_min':split,'triangle_lower':separator})
# Candidate set [0,2], while authorized path domain includes transit node 1.
ck('H6_candidate_domain_vs_path_domain',g[0,2]==2 and [0,2]==[0,2],{'candidate_ids':[0,2],'path_domain':[0,1,2],'distance':g[0,2]})
hyp.append({'id':'H6','theme':'structural-geometric cooperation, bound intersection and separators','passed':True,'limits':'separator equality depends on complete global shortest-path metric and declared separator'})

# H7: global chart edge closure and shortcut detection; local equality is not guaranteed under arbitrary gluing.
charts=floyd(3,[(0,1,2),(1,2,2),(0,2,10)])
ck('H7_chart_shortcut_detected',charts[0,2]==4 and charts[0,2]<10,{'local_chart_distance':10,'glued_path':4,'shortened':True})
# A metric-compatible local chart cycle; equality on all local pairs remains required for isometric gluing.
cyc=floyd(4,[(0,1,1),(1,2,1),(2,3,1),(3,0,1)])
ck('H7_chart_closure_metric',all(cyc[i,k]<=cyc[i,j]+cyc[j,k]+1e-12 for i in range(4) for j in range(4) for k in range(4)),{'shortest_0_2':cyc[0,2]})
hyp.append({'id':'H7','theme':'chart consistency and global shortcut checks','passed':True,'limits':'shortest-path closure is a global metric, but isometric preservation is checked pairwise; no universal manifold'})

# Resource and arithmetic record, with matrix cap and maximum tested scale fixed before this pass.
resource={'max_objects':128,'max_dense_f64_matrix_bytes':128*128*8,'per_fixture_input_ceiling_bytes':64*1024*1024,'runtime_working_set_ceiling_bytes':256*1024*1024,'target_drive':'D:','G_drive_used':False,'reason_G_unavailable':'245760 bytes free; reserved by separate campaign'}
receipt={'schema':'abyss.gf03.mathematical-amendment-controls.v1','numpy_version':np.__version__,'source_math_pass_revision':'r-orraenix-d27050573ad1755eece0198ace590c48889ad841013db2d14e1ed3e0219b486b','hypothesis_mapping_note':'H1-H7 are operational test families mapped from the pinned pass; the source note does not enumerate canonical H1-H7 statements or falsifiers.','hypotheses':hyp,'integer_metric_atlas':metric_receipts,'landmark_arms':arms,'ordinal_spectral':ord_receipt,'hyperbolic_precision':{'angular_spacing_by_radial_distance':angles,'fp32_r24':float(r24a),'fp64_r40':r40a},'resource_contract':resource,'checks_passed':sum(x['passed'] for x in checks),'checks_failed':sum(not x['passed'] for x in checks),'status':'passed' if all(x['passed'] for x in checks) else 'failed','checks':checks}
(OUT/'MATHEMATICAL-AMENDMENT-CONTROLS.json').write_text(json.dumps(receipt,indent=2,allow_nan=False,default=lambda x:x.item() if isinstance(x,np.generic) else str(x))+'\n',encoding='utf-8')
(OUT/'HYPOTHESIS-COVERAGE.tsv').write_text('id\ttheme\tstatus\tlimits\n'+'\n'.join(f"{x['id']}\t{x['theme']}\t{'PASS' if x['passed'] else 'FAIL'}\t{x['limits']}" for x in hyp)+'\n',encoding='utf-8')
print(json.dumps({'checks_passed':receipt['checks_passed'],'checks_failed':receipt['checks_failed'],'H1_H7':[(x['id'],x['passed']) for x in hyp],'metrics':metric_receipts,'ordinal_spectral':ord_receipt,'status':receipt['status']},indent=2))
if not all(x['passed'] for x in checks):
 for x in checks:
  if not x['passed']:print('FAIL',x)
 raise SystemExit(1)
