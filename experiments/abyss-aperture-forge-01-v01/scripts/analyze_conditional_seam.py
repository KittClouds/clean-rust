#!/usr/bin/env python3
"""Ex-post pairwise-residual diagnostic; never an executable certificate."""
import hashlib, json, math, struct
from pathlib import Path
import numpy as np

ROOT=Path(__file__).resolve().parents[1]
V=ROOT/"data"/"admission-bundle-v01"/"vectors"
RES=ROOT/"results"
run=json.loads((RES/"AF-01-02-CANDIDATE-RUN-V01.json").read_text(encoding="utf-8"))
atlas=json.loads((RES/"AF-01-RESIDUAL-ATLAS-V01.json").read_text(encoding="utf-8"))
raw=(V/"vectors_tq4.bin").read_bytes()
u32=lambda o:struct.unpack_from("<I",raw,o)[0]
u64=lambda o:struct.unpack_from("<Q",raw,o)[0]
codes_off,codes_len,scales_off,scales_len=(u64(64),u64(72),u64(80),u64(88))
rows,d=run["rows"],run["dimension"]
block=u32(28); groups=d//2
codes=np.frombuffer(raw[codes_off:codes_off+codes_len],dtype=np.uint8).reshape((-1,groups,block))
scales=np.frombuffer(raw[scales_off:scales_off+scales_len],dtype="<f4")
cent=np.asarray(atlas["codebook_centroids"],dtype=np.float64)
exact=np.frombuffer((V/"vectors_f32.bin").read_bytes(),dtype="<f4").reshape((rows,d)).astype(np.float64)
queries=np.frombuffer((V/"w1_query_vectors_f32.bin").read_bytes(),dtype="<f4").reshape((-1,d)).astype(np.float64)
manifests=[json.loads(x) for x in (V/"vectors_manifest.jsonl").read_text(encoding="utf-8").splitlines()]
ids=[f"{m['domain_id']}::{m['local_id']}" for m in manifests]

def splitmix(state):
    state=(state+0x9E3779B97F4A7C15)&((1<<64)-1); x=state
    x=((x^(x>>30))*0xBF58476D1CE4E5B9)&((1<<64)-1)
    x=((x^(x>>27))*0x94D049BB133111EB)&((1<<64)-1)
    return state,x^(x>>31)
def rotation(d):
    b=1<<((d&-d).bit_length()-1); state=0x7A115EEDD15CA11E^d; ps=[]; ss=[]
    for _ in range(2):
        p=list(range(d))
        for i in range(d-1,0,-1):
            state,x=splitmix(state); j=(x*(i+1))>>64; p[i],p[j]=p[j],p[i]
        s=[]
        for _ in range(d):
            state,x=splitmix(state); s.append(-1.0 if x&1==0 else 1.0)
        ps.append(p); ss.append(s)
    return b,ps,ss
def transform_np(a,b,ps,ss):
    row=a.copy()
    for r in range(2):
        g=row[:,ps[r]]*np.asarray(ss[r],dtype=np.float64)
        for off in range(0,d,b):
            x=g[:,off:off+b].copy(); w=1
            while w<b:
                for base in range(0,b,2*w):
                    left=x[:,base:base+w].copy(); right=x[:,base+w:base+2*w].copy()
                    x[:,base:base+w]=left+right; x[:,base+w:base+2*w]=left-right
                w*=2
            g[:,off:off+b]=x/math.sqrt(b)
        row=g
    return row

b,ps,ss=rotation(d)
tx=transform_np(exact,b,ps,ss)
qrot=transform_np(queries,b,ps,ss)
z=np.empty((rows,d),dtype=np.float64)
for i in range(rows):
    packed=codes[i//block,:,i%block]
    z[i,0::2]=float(scales[i])*cent[packed&15]
    z[i,1::2]=float(scales[i])*cent[packed>>4]
e=tx-z
residual_records=atlas["records"]
residual_upper=np.asarray([x["residual_l2_upper"] for x in residual_records])
residual_actual=np.linalg.norm(e,axis=1)
if np.any(residual_actual>residual_upper+1e-12):
    raise SystemExit("reconstructed residual exceeded admitted scalar bound")
residual_norm=np.linalg.norm(e,axis=1)
query_results=[]
pair_count=global_resolved=relative_potential=rescued=0
ratios=[]; max_pair_escape=0.0
for qrec in run["queries"]:
    qi=qrec["query_index"]; q=queries[qi]; qn=math.sqrt(math.fsum(float(x*x) for x in q))
    scores=[math.fsum(float(q[j])*float(exact[i,j]) for j in range(d)) for i in range(rows)]
    order=sorted(range(rows),key=lambda i:(-scores[i],ids[i]))
    winners=order[:run["top_k"]]; winner_set=set(winners); outsiders=[i for i in range(rows) if i not in winner_set]
    rb=qrec["row_bounds"]; c=np.asarray([x["center_score"] for x in rb]); rr=np.asarray([x["radius"] for x in rb])
    g_resolved=r_resolved=newly=0; local_ratios=[]; local_escape=0.0
    pairs=[]
    for rank,i in enumerate(winners):
        for j in outsiders+ winners[rank+1:]:
            pairs.append((i,j))
    sample_ids=set(round(x*(len(pairs)-1)/31) for x in range(32))
    sampled=[]
    for pair_index,(i,j) in enumerate(pairs):
        center_gap=float(c[i]-c[j]); exact_gap=scores[i]-scores[j]
        global_radius=float(rr[i]+rr[j])
        # Diagnostic radius uses exact residual vectors reconstructed from the
        # full admitted source. It is not a stored or acquisition-free proof.
        pair_norm=float(np.linalg.norm(e[i]-e[j]))
        arithmetic=max(0.0,float(rr[i])-qn*float(residual_upper[i]))+max(0.0,float(rr[j])-qn*float(residual_upper[j]))
        pair_radius=qn*pair_norm+arithmetic+1e-10
        if center_gap>global_radius:g_resolved+=1
        if center_gap>pair_radius:r_resolved+=1
        if center_gap>pair_radius and center_gap<=global_radius:newly+=1
        local_ratios.append(pair_radius/global_radius if global_radius>0 else 0.0)
        escape=abs(exact_gap-center_gap)-pair_radius
        local_escape=max(local_escape,escape)
        if escape>max_pair_escape:max_pair_escape=escape
        if pair_index in sample_ids:
            sampled.append({"pair_index":pair_index,"winner_row":i,"other_row":j,
              "exact_score_difference":exact_gap,"center_difference":center_gap,
              "global_difference_radius":global_radius,"relative_residual_norm":pair_norm,
              "relative_empirical_radius":pair_radius})
    pair_count+=len(pairs); global_resolved+=g_resolved; relative_potential+=r_resolved; rescued+=newly
    ratios.extend(local_ratios)
    query_results.append({
      "query":qrec["query"],"query_index":qi,"oracle_pair_count":len(pairs),
      "global_radius_resolved_pairs":g_resolved,
      "empirical_relative_radius_resolved_pairs":r_resolved,
      "additional_pairs_empirically_resolved":newly,
      "median_relative_to_global_radius":float(np.median(local_ratios)),
      "p95_relative_to_global_radius":float(np.quantile(local_ratios,.95)),
      "max_empirical_pairwise_escape":local_escape,
      "sampled_pairs":sampled,
      "oracle_dependency":"True top-10 identities came from exact full scan; not executable selector information."})
report={
 "schema":"abyss.aperture_forge.conditional_seam_diagnostic.v1","campaign":"abyss-aperture-forge-01-v01",
 "method":"NumPy vectorized two-pass transform; exact residual vectors reconstructed from all admitted source rows; ex-post exact top-10 pair set",
 "source":{"rows":rows,"dimension":d,"generation_id":run["source_generation_id"],
   "exact_vectors_sha256":hashlib.sha256((V/"vectors_f32.bin").read_bytes()).hexdigest()},
 "scope":"Exploratory empirical tightening diagnostic only; no certified seam or runtime policy is produced.",
 "pair_results":{"required_order_pairs":pair_count,"global_row_radius_resolved":global_resolved,
   "empirical_relative_radius_resolved":relative_potential,"additional_empirical_resolutions":rescued,
   "median_relative_to_global_radius":float(np.median(ratios)),
   "p95_relative_to_global_radius":float(np.quantile(ratios,.95)),
   "max_empirical_pairwise_escape":max_pair_escape},
 "construction_cost_boundary":{"exact_source_bytes_required":len(exact.tobytes()),
   "float32_residual_body_bytes":rows*d*4,"float64_residual_body_bytes":rows*d*8,
   "full_pair_table_float32_bytes":rows*(rows-1)//2*4,
   "full_pair_table_pairs":rows*(rows-1)//2,
   "interpretation":"These bodies require full-source residual construction or an explicit pair table; no such metadata was retained."},
 "queries":query_results,
 "result":"DIAGNOSTIC_ONLY"}
out=RES/"AF-13-CONDITIONAL-SEAM-DIAGNOSTIC-V01.json"
rawout=(json.dumps(report,indent=2,sort_keys=True)+"\n").encode()
out.write_bytes(rawout)
print(json.dumps({"path":str(out),"pairs":pair_count,"global_resolved":global_resolved,
 "relative_empirical_resolved":relative_potential,"additional":rescued,
 "median_radius_ratio":float(np.median(ratios)),"max_pair_escape":max_pair_escape},indent=2))
