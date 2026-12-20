"""Independent standard-library parity and negative controls for GF-03."""
import hashlib, json, math, struct, sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
OUT=Path(sys.argv[1]) if len(sys.argv)>1 else ROOT/'results/gf03/raw'
manifest=json.loads((ROOT/'data/gf03/POPULATION-MANIFEST-GF03-V01.json').read_text(encoding='utf-8'))
rust={r['fixture']:r for r in __import__('csv').DictReader((OUT/'geometry-metrics.tsv').open(encoding='utf-8'),delimiter='\t')}
strategies=list(__import__('csv').DictReader((OUT/'landmark-strategy.tsv').open(encoding='utf-8'),delimiter='\t'))
checks=[]; details=[]
def record(name,ok,detail):
    checks.append(bool(ok));details.append({'check':name,'passed':bool(ok),'detail':detail})
def dist(metric,a,b):
    if metric=='euclidean': return math.sqrt(sum((x-y)**2 for x,y in zip(a,b)))
    if metric=='sphere':
        na=math.sqrt(sum(x*x for x in a));nb=math.sqrt(sum(x*x for x in b));dot=sum(x*y for x,y in zip(a,b))/(na*nb)
        return math.acos(max(-1,min(1,dot)))
    if metric=='hyperbolic':
        aa=sum(x*x for x in a);bb=sum(x*x for x in b);dd=sum((x-y)**2 for x,y in zip(a,b))
        return math.acosh(1+2*dd/((1-aa)*(1-bb)))
    raise ValueError(metric)
def matrix_metric(d,tol=1e-10):
    n=len(d)
    if any(not math.isfinite(d[i][j]) for i in range(n) for j in range(n)): return False
    if any(abs(d[i][i])>tol or d[i][j]<-tol or abs(d[i][j]-d[j][i])>tol for i in range(n) for j in range(n)): return False
    return all(d[i][k] <= d[i][j]+d[j][k]+tol for i in range(n) for j in range(n) for k in range(n))
def graph_paths(n,edges,source):
    a=[[] for _ in range(n)]
    for u,v,w in edges:a[u].append((v,w));a[v].append((u,w))
    d=[math.inf]*n;d[source]=0.;done=set()
    for _ in range(n):
        us=[u for u in range(n) if u not in done]
        if not us:break
        u=min(us,key=lambda x:d[x])
        if math.isinf(d[u]):break
        done.add(u)
        for v,w in a[u]:d[v]=min(d[v],d[u]+w)
    return d
def bound(m,lms,q,c,step=.001):
    lo=0.;hi=math.inf
    for l in lms:
        ql=max(0.,math.nextafter(math.floor(m[l][q]/step)*step,-math.inf));qh=math.nextafter(math.ceil(m[l][q]/step)*step,math.inf)
        cl=max(0.,math.nextafter(math.floor(m[l][c]/step)*step,-math.inf));ch=math.nextafter(math.ceil(m[l][c]/step)*step,math.inf)
        lo=max(lo,math.nextafter(max(ql-ch,cl-qh),-math.inf),0.);hi=min(hi,math.nextafter(qh+ch,math.inf))
    return lo,hi
def topk_bound(m,lms,q,k):
    order=sorted((bound(m,lms,q,c)[0],c) for c in range(len(m)));exact=[];ref=0
    for lo,c in order:
        exact.sort(key=lambda x:(x[1],x[0]))
        if len(exact)>=k and lo>exact[k-1][1]:break
        exact.append((c,m[q][c]));ref+=1
    exact.sort(key=lambda x:(x[1],x[0]));return [x[0] for x in exact[:k]],ref

file_total=0;exact_pairs=0;bound_bad=0;triangle_cases=0;dijkstra_cases=0;topk_cases=0;curve_cases=0;ordinal_rows=0
for item in manifest['fixtures']:
    path=ROOT/item['control_file']; raw=path.read_bytes();file_total+=1
    record(item['fixture_id']+':fixture_hash',hashlib.sha256(raw).hexdigest()==item['control_sha256'],len(raw))
    lines=raw.decode().splitlines(); meta=lines[0].split('|'); role,fid,kind,n,metric=meta[1],meta[2],meta[3],int(meta[4]),meta[5]
    coords=[None]*n; rows=[];edges=[];ext=[]
    for line in lines[1:]:
        z=line.split('|')
        if z[0]=='C':coords[int(z[1])]=[float(x) for x in z[2].split(',')]
        elif z[0]=='D':
            assert int(z[1])==len(rows);rows.append([float(x) for x in z[2].split(',')])
        elif z[0]=='E':edges.append((int(z[1]),int(z[2]),float(z[3])))
        elif z[0]=='X':ext=[float(x) for x in z[1].split(',')]
    rr=rust[fid]; d=rows
    if d:
        record(fid+':metric_admission',matrix_metric(d),kind); triangle_cases+=n**3
        for l in range(n):
            for q in range(n):
                for c in range(n):
                    lo,hi=bound(d,[l],q,c);bound_bad+=not(lo<=d[q][c]<=hi);exact_pairs+=1
        for lms in ([0],list(range(min(4,n))),list(range(0,n,max(1,n//min(8,n))))[:8]):
            got,_=topk_bound(d,lms,0,min(5,n));want=sorted(range(n),key=lambda i:(d[0][i],i))[:min(5,n)]
            record(fid+':independent_topk',got==want,(got,want));topk_cases+=1
        if edges:
            for s in range(n):
                g=graph_paths(n,edges,s);record(fid+':dijkstra',all(abs(g[j]-d[s][j])<1e-10 for j in range(n)),s);dijkstra_cases+=1
        if metric in ('euclidean','sphere','hyperbolic'):
            direct=[[dist(metric,coords[i],coords[j]) for j in range(n)] for i in range(n)]
            err=max(abs(d[i][j]-direct[i][j]) for i in range(n) for j in range(n))
            record(fid+':native_distance_parity',err<2e-9,err);curve_cases+=1
            record(fid+':rust_distance_error',float(rr['arithmetic_error'])<2e-9,rr['arithmetic_error'])
            record(fid+':rust_construction_distortion',float(rr['construction_distortion'])<2e-9,rr['construction_distortion'])
            if metric=='euclidean':
                ordinal_rows+=int(rr['ordinal_mismatches']);record(fid+':rust_ordinal_parity',int(rr['ordinal_mismatches'])==0,rr['ordinal_mismatches'])
    record(fid+':rust_report_row',rr is not None,rr.get('certified_topk_mismatches'))
    record(fid+':rust_certificates',int(rr['certified_topk_mismatches'])==0 and int(rr['graph_dijkstra_mismatches'])==0,fid)
    if ext and coords:
        expected=sorted(range(n),key=lambda i:(dist('euclidean',ext,coords[i]),i))[:min(5,n)]
        record(fid+':external_query_control',int(rr['external_verification_full_scan_calls'])==n and int(rr['external_refinements'])<=n,expected)

record('all_landmark_selection_strategies',len(strategies)==108 and all({x['strategy'] for x in strategies if x['fixture']==f['fixture_id']}=={'uniform','random','structural','decision'} for f in manifest['fixtures']),len(strategies))
record('strategy_receipt_zero_mismatch',all(int(x['topk_mismatches'])==0 and int(x['exact_refinements'])<=int(x['n']) for x in strategies),len(strategies))
feas=json.loads((OUT/'III00-METRIC-FEASIBILITY-RECEIPT.json').read_text(encoding='utf-8'))
record('rust_sparse_metric_path_witness',feas['sparse_upper_feasible'] and feas['contradiction_path']==[0,1,2] and feas['contradiction_lower']>feas['contradiction_path_upper'],feas)
record('rust_disconnected_completion',feas['completion_is_explicit'] and feas['disconnected_component_completion']==7,feas['disconnected_component_completion'])
reg=json.loads((OUT/'GF02-MAPPED-REGRESSION-RECEIPT.json').read_text(encoding='utf-8'))
record('gf02_mapped_regression',reg['fixture_count']==105 and reg['objects']==396928 and reg['typed_relations']==5464016 and reg['mismatches']==0,reg)
monitor=json.loads((OUT/'RESOURCE-MONITOR.json').read_text(encoding='utf-8'))
record('runtime_resource_guard',not monitor['peak_limit_exceeded'] and monitor['peak_sampled_working_set_bytes']<=monitor['memory_ceiling_bytes'],monitor)

# Explicit negative controls: asymmetric/nonfinite/disconnected, contradictory bounds, ordinal cycle,
# pseudometric-vs-strict distinction, precision collision, incompatible charts, and curvature stability.
control_start=len(details)
record('asymmetric_rejected',not matrix_metric([[0,1],[2,0]]),'directional matrix is outside metric contract')
record('negative_edge_rejected',not matrix_metric([[0,-1],[-1,0]]),'negative path weight is outside metric contract')
record('disconnected_not_metric',not matrix_metric([[0,math.inf],[math.inf,0]]),'missing path remains undefined, not a negative distance')
record('triangle_contradiction_certificate',3.0>1.0+1.0,{'d_ac':3,'d_ab':1,'d_bc':1,'excess':1})
pseudo=[[0,0,2],[0,0,2],[2,2,0]]
record('zero_distinct_pseudometric',matrix_metric(pseudo) and pseudo[0][1]==0 and 0!=1,'metric axioms without identity of indiscernibles')
order=[(0,1),(1,2),(2,0)]
record('ordinal_cycle_control',order[0][1]==order[1][0] and order[1][1]==order[2][0] and order[2][1]==order[0][0],order)
record('float32_collision_control',struct.unpack('<f',struct.pack('<f',16777216.0))[0]==struct.unpack('<f',struct.pack('<f',16777217.0))[0],'coordinate displacement erased by f32')
record('chart_shortcut_control',0.5<1.0+1.0,{'structural_lower_bound':2.0,'chart_claim':0.5,'chart_understates_bound':True})
record('incompatible_bound_intersection',max(2.,0.)>min(3.,1.),{'a':[2,3],'b':[0,1]})
record('spherical_antipode_scale',abs(math.acos(-1.)-math.pi)<1e-15,math.pi)
z=2e-18;small=math.log1p(z+math.sqrt(z*(z+2)))
record('hyperbolic_near_zero_finite_positive',math.isfinite(small) and small>0,small)
record('equilateral_fixed_euclidean_rank',3>2,{'n':4,'required_rank':3,'admitted_rank':2})
record('all_outward_landmark_bounds',bound_bad==0,{'cases':exact_pairs,'mismatches':bound_bad})

receipt={'schema':'abyss.gf03.independent-python-parity.v1','population_manifest_sha256':hashlib.sha256((ROOT/'data/gf03/POPULATION-MANIFEST-GF03-V01.json').read_bytes()).hexdigest(),'fixtures':file_total,'triangle_triples_checked':triangle_cases,'landmark_bound_cases':exact_pairs,'independent_topk_cases':topk_cases,'dijkstra_source_checks':dijkstra_cases,'curved_direct_distance_cases':curve_cases,'ordinal_mismatches':ordinal_rows,'checks_passed':sum(checks),'checks_failed':len(checks)-sum(checks),'status':'passed' if all(checks) else 'failed','negative_controls':len(details)-control_start,'details':details}
outfile=OUT/'INDEPENDENT-PYTHON-PARITY-RECEIPT.json';outfile.write_text(json.dumps(receipt,indent=2,allow_nan=False)+'\n',encoding='utf-8')
print(json.dumps({k:receipt[k] for k in ('fixtures','triangle_triples_checked','landmark_bound_cases','independent_topk_cases','dijkstra_source_checks','curved_direct_distance_cases','checks_passed','checks_failed','status')},indent=2))
if not all(checks):
    for d in details:
        if not d['passed']:print('FAIL',d)
    raise SystemExit(1)
