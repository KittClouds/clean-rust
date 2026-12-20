#!/usr/bin/env python3
"""Independent scalar verifier for sampled AF pairwise residual diagnostics."""
import hashlib, json, math, struct
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
V=ROOT/"data"/"admission-bundle-v01"/"vectors"
RES=ROOT/"results"
doc=json.loads((RES/"AF-13-CONDITIONAL-SEAM-DIAGNOSTIC-V01.json").read_text(encoding="utf-8"))
run=json.loads((RES/"AF-01-02-CANDIDATE-RUN-V01.json").read_text(encoding="utf-8"))
atlas=json.loads((RES/"AF-01-RESIDUAL-ATLAS-V01.json").read_text(encoding="utf-8"))
exact_blob=(V/"vectors_f32.bin").read_bytes()
exact=struct.unpack("<%df"%(len(exact_blob)//4),exact_blob)
query_blob=(V/"w1_query_vectors_f32.bin").read_bytes()
query_values=struct.unpack("<%df"%(len(query_blob)//4),query_blob)
tq=(V/"vectors_tq4.bin").read_bytes()
rows,d=run["rows"],run["dimension"]
u32=lambda off:struct.unpack_from("<I",tq,off)[0]
u64=lambda off:struct.unpack_from("<Q",tq,off)[0]
block=u32(28); groups=d//2; lanes=block
co,cl,so,sl=u64(64),u64(72),u64(80),u64(88)
codes=tq[co:co+cl]
scales=struct.unpack("<%df"%(sl//4),tq[so:so+sl])
cent=atlas["codebook_centroids"]
residual_upper=[x["residual_l2_upper"] for x in atlas["records"]]
ids=[json.loads(x) for x in (V/"vectors_manifest.jsonl").read_text(encoding="utf-8").splitlines()]
canonical=[f"{x['domain_id']}::{x['local_id']}" for x in ids]
MASK=(1<<64)-1

def splitmix(state):
    state=(state+0x9E3779B97F4A7C15)&MASK
    x=state
    x=((x^(x>>30))*0xBF58476D1CE4E5B9)&MASK
    x=((x^(x>>27))*0x94D049BB133111EB)&MASK
    return state,x^(x>>31)
def rotation_params():
    b=1<<((d&-d).bit_length()-1); state=0x7A115EEDD15CA11E^d; perms=[]; signs=[]
    for _ in range(2):
        p=list(range(d))
        for i in range(d-1,0,-1):
            state,x=splitmix(state); j=(x*(i+1))>>64; p[i],p[j]=p[j],p[i]
        s=[]
        for _ in range(d):
            state,x=splitmix(state); s.append(-1.0 if x&1==0 else 1.0)
        perms.append(p); signs.append(s)
    return b,perms,signs
B,PERMS,SIGNS=rotation_params()
def transform(v):
    row=list(v)
    for r in range(2):
        g=[row[PERMS[r][i]]*SIGNS[r][i] for i in range(d)]
        for off in range(0,d,B):
            b=g[off:off+B]; w=1
            while w<B:
                for base in range(0,B,2*w):
                    for lane in range(w):
                        a=b[base+lane]; c=b[base+w+lane]
                        b[base+lane]=a+c; b[base+w+lane]=a-c
                w*=2
            factor=1.0/math.sqrt(B)
            for i in range(B): b[i]*=factor
            g[off:off+B]=b
        row=g
    return row
def decoded(row):
    z=[0.0]*d
    for g in range(groups):
        packed=codes[((row//lanes)*groups+g)*lanes+(row%lanes)]
        z[2*g]=float(scales[row])*cent[packed&15]
        z[2*g+1]=float(scales[row])*cent[packed>>4]
    return z
def score(q,v):
    return math.fsum(float(q[j])*float(v[j]) for j in range(d))

cache={}
def residual(row):
    if row not in cache:
        x=exact[row*d:(row+1)*d]
        tx=transform(x); z=decoded(row)
        e=[a-b for a,b in zip(tx,z)]
        norm=math.sqrt(math.fsum(a*a for a in e))
        if norm>residual_upper[row]+1e-12:
            raise SystemExit("independent row residual exceeds atlas bound")
        cache[row]=e
    return cache[row]

checked=0; mismatches=0; max_radius_delta=0.0; max_escape=0.0
for qitem in doc["queries"]:
    qi=qitem["query_index"]; q=query_values[qi*d:(qi+1)*d]
    qn=math.sqrt(math.fsum(float(x)*float(x) for x in q))
    scores=[score(q,exact[i*d:(i+1)*d]) for i in range(rows)]
    order=sorted(range(rows),key=lambda i:(-scores[i],canonical[i]))
    top=set(order[:run["top_k"]])
    rb=run["queries"][qi]["row_bounds"]
    qrot=transform(q)
    for item in qitem["sampled_pairs"]:
        i=item["winner_row"]; j=item["other_row"]
        if i not in top or (j in top and order.index(i)>=order.index(j)):
            raise SystemExit("sample does not represent a required exact ordering pair")
        ei=residual(i); ej=residual(j)
        diff=math.sqrt(math.fsum((a-b)*(a-b) for a,b in zip(ei,ej)))
        center_i=score(qrot,decoded(i)); center_j=score(qrot,decoded(j))
        center_gap=center_i-center_j
        exact_gap=scores[i]-scores[j]
        global_radius=rb[i]["radius"]+rb[j]["radius"]
        arithmetic=max(0.0,rb[i]["radius"]-qn*residual_upper[i])+max(0.0,rb[j]["radius"]-qn*residual_upper[j])
        relative_radius=qn*diff+arithmetic+1e-10
        fields=[
            (exact_gap,item["exact_score_difference"]),
            (center_gap,item["center_difference"]),
            (global_radius,item["global_difference_radius"]),
            (diff,item["relative_residual_norm"]),
            (relative_radius,item["relative_empirical_radius"]),
        ]
        delta=max(abs(a-b) for a,b in fields)
        max_radius_delta=max(max_radius_delta,delta)
        if delta>2e-8 or abs(exact_gap-center_gap)>relative_radius+2e-8:
            mismatches+=1
            max_escape=max(max_escape,abs(exact_gap-center_gap)-relative_radius)
        checked+=1
if mismatches:
    raise SystemExit(f"pairwise diagnostic mismatches: {mismatches}/{checked}")
report={
 "schema":"abyss.aperture_forge.conditional_seam_independent_verification.v1",
 "method":"independent scalar SplitMix/Hadamard/TQ4 decoder, fsum score oracle and pair residual norm",
 "input_sha256":hashlib.sha256((RES/"AF-13-CONDITIONAL-SEAM-DIAGNOSTIC-V01.json").read_bytes()).hexdigest(),
 "sampled_order_pairs_rebuilt":checked,"mismatches":mismatches,
 "max_field_delta":max_radius_delta,"max_pairwise_escape":max_escape,
 "residual_rows_independently_rebuilt":len(cache),
 "result":"PASS",
 "limit":"Deterministic sample verifies diagnostic calculations only; oracle winner selection and full-source residual acquisition prevent treating this as a deployable seam or economic win."}
out=RES/"AF-18-CONDITIONAL-SEAM-VERIFICATION-V01.json"
out.write_text(json.dumps(report,indent=2,sort_keys=True)+"\n",encoding="utf-8")
print(json.dumps(report,indent=2,sort_keys=True))
