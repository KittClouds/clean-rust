import hashlib, json, math, random
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPECS = [("DEV", 16, 1703), ("SELECT", 64, 2909), ("STRESS", 128, 4517)]


def euclidean(a, b):
    return math.sqrt(sum((x-y)**2 for x,y in zip(a,b)))

def matrix_from(points, metric):
    n = len(points); out = []
    for i,a in enumerate(points):
        row=[]
        for j,b in enumerate(points):
            if metric == "euclidean": d=euclidean(a,b)
            elif metric == "sphere":
                dot=sum(x*y for x,y in zip(a,b)); norm=math.sqrt(sum(x*x for x in a)*sum(y*y for y in b))
                d=math.acos(max(-1.0,min(1.0,dot/norm)))
            elif metric == "hyperbolic":
                aa=sum(x*x for x in a); bb=sum(x*x for x in b); dd=sum((x-y)**2 for x,y in zip(a,b))
                d=math.acosh(1.0+2.0*dd/((1.0-aa)*(1.0-bb)))
            row.append(d)
        out.append(row)
    return out

def graph_matrix(n, edges):
    adj=[[] for _ in range(n)]
    for a,b,w in edges: adj[a].append((b,w)); adj[b].append((a,w))
    out=[]
    for s in range(n):
        d=[math.inf]*n; d[s]=0.0; todo={s}
        while todo:
            u=min(todo,key=d.__getitem__); todo.remove(u)
            for v,w in adj[u]:
                if d[u]+w<d[v]: d[v]=d[u]+w; todo.add(v)
        out.append(d)
    return out

def fixture(role,n,seed,name,kind,points=None,metric=None,edges=None,extra=None):
    if points is not None: dist=matrix_from(points,metric)
    elif edges is not None: dist=graph_matrix(n,edges)
    else: dist=None
    return {"schema":"abyss.gf03.population.v1","campaign":"abyss-our-space-gf-03-v01","role":role,"fixture_id":f"{role}-{name}-n{n}","kind":kind,"n":n,"seed":seed,"units":"dimensionless_declared_control","metric":metric,"coordinates":points,"edges":edges,"distances":dist,"external_query":extra}

def gen(role,n,seed):
    r=random.Random(seed); out=[]
    pts=[(float(i),0.0) for i in range(n)]
    out.append(fixture(role,n,seed,"chain","path_metric",edges=[(i,i+1,1.0) for i in range(n-1)]))
    out.append(fixture(role,n,seed+1,"star","star_metric",edges=[(0,i,1.0) for i in range(1,n)]))
    width=max(2,math.ceil(math.sqrt(n))); edges=[]
    for i in range(n):
        if i%width+1<width and i+1<n: edges.append((i,i+1,1.0))
        if i+width<n: edges.append((i,i+width,1.0))
    out.append(fixture(role,n,seed+2,"grid","grid_path_metric",edges=edges))
    xy=[(i%width/width,i//width/width) for i in range(n)]
    out.append(fixture(role,n,seed+3,"euclidean-grid","euclidean_metric",points=xy,metric="euclidean",extra=(1.025,-0.5/width)))
    sphere=[]
    for i in range(n):
        z=1.0-2.0*(i+0.5)/n; phi=i*2.399963229728653; t=math.sqrt(max(0.0,1-z*z)); sphere.append((t*math.cos(phi),t*math.sin(phi),z))
    out.append(fixture(role,n,seed+4,"sphere","spherical_metric",points=sphere,metric="sphere"))
    hp=[]
    for i in range(n):
        angle=i*2.399963229728653; radius=0.65*((i+1)/(n+1))**0.5; hp.append((radius*math.cos(angle),radius*math.sin(angle)))
    out.append(fixture(role,n,seed+5,"hyperbolic","poincare_disk_metric",points=hp,metric="hyperbolic"))
    ties=[(0.0,0.0),(1.0,0.0),(1.0,1.0),(0.0,1.0)]
    while len(ties)<n: ties.append((float(len(ties)%2),float((len(ties)//2)%2)))
    out.append(fixture(role,n,seed+6,"ties","euclidean_tie_control",points=ties,metric="euclidean"))
    rnd=[(r.uniform(-1,1),r.uniform(-1,1),r.uniform(-1,1)) for _ in range(min(n,24))]
    out.append(fixture(role,len(rnd),seed+7,"mixed-euclidean","euclidean_mixed_control",points=rnd,metric="euclidean",extra=(1.25,-0.75,0.5)))
    # A declared-order control and a near-equilateral high-dimensional-style control.
    eq=[[0.0 if i==j else 1.0 for j in range(n)] for i in range(n)]
    out.append({"schema":"abyss.gf03.population.v1","campaign":"abyss-our-space-gf-03-v01","role":role,"fixture_id":f"{role}-equilateral-n{n}","kind":"equilateral_metric","n":n,"seed":seed+8,"units":"dimensionless_declared_control","metric":"abstract_metric","coordinates":None,"edges":None,"distances":eq,"external_query":None})
    return out

records=[]
for role,n,seed in SPECS:
    d=ROOT/"data"/"gf03"/"populations"/role; d.mkdir(parents=True,exist_ok=True)
    for f in gen(role,n,seed):
        raw=(json.dumps(f,sort_keys=True,separators=(",",":"),allow_nan=False)+"\n").encode()
        # Encode disconnected sentinel as null rather than a non-finite JSON number; it is a separate failure control.
        name=f["fixture_id"]+".json"; (d/name).write_bytes(raw)
        records.append({"role":role,"fixture_id":f["fixture_id"],"file":str(Path("data/gf03/populations")/role/name).replace("\\","/"),"bytes":len(raw),"sha256":hashlib.sha256(raw).hexdigest(),"n":f["n"],"kind":f["kind"],"seed":f["seed"]})
manifest={"schema":"abyss.gf03.population-manifest.v1","campaign":"abyss-our-space-gf-03-v01","frozen_before_candidate_evaluation":True,"generator":"tools/freeze_gf03_populations.py","roles":[{"role":r,"fixture_count":sum(x["role"]==r for x in records),"max_n":max(x["n"] for x in records if x["role"]==r)} for r,_,_ in SPECS],"fixtures":records,"limitations":["Synthetic controls only; no real ORRAENIX data.","n=128 maximum admitted control; no claim of larger-scale feasibility.","Fresh deterministic identities, separate from all GF-02 populations."]}
p=ROOT/"data"/"gf03"/"POPULATION-MANIFEST-GF03-V01.json"; p.parent.mkdir(parents=True,exist_ok=True); p.write_text(json.dumps(manifest,indent=2)+"\n",encoding="utf-8")
print(json.dumps({"fixtures":len(records),"roles":manifest["roles"],"manifest_sha256":hashlib.sha256(p.read_bytes()).hexdigest()},indent=2))

