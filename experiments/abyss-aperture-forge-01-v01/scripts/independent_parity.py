from __future__ import annotations
import hashlib, json, math, pathlib, struct, time
ROOT=pathlib.Path(__file__).resolve().parents[1]
DATA=ROOT/'data'/'admission-bundle-v01'/'vectors'
RES=ROOT/'results'
MASK=(1<<64)-1
INV_SQRT_2PI=0.3989422804014327

def f32(x:float)->float: return struct.unpack('<f',struct.pack('<f',x))[0]
def splitmix_next(state:int)->tuple[int,int]:
    state=(state+0x9E3779B97F4A7C15)&MASK
    x=state
    x=((x^(x>>30))*0xBF58476D1CE4E5B9)&MASK
    x=((x^(x>>27))*0x94D049BB133111EB)&MASK
    return state,x^(x>>31)
def bounded(x:int,upper:int)->int: return (x*upper)>>64
def rotation_params(d:int):
    block=1<<(d.bit_length()-1-(d&-d).bit_length()+1) if False else 1<<( (d&-d).bit_length()-1)
    state=0x7A115EEDD15CA11E^d
    perms=[]; signs=[]
    for _ in range(2):
        p=list(range(d))
        for i in range(d-1,0,-1):
            state,x=splitmix_next(state); j=bounded(x,i+1); p[i],p[j]=p[j],p[i]
        ss=[]
        for _i in range(d):
            state,x=splitmix_next(state); ss.append(-1.0 if x&1==0 else 1.0)
        perms.append(p); signs.append(ss)
    return block,perms,signs

def transform(vec,block,perms,signs):
    row=list(vec)
    for r in range(2):
        gathered=[row[perms[r][i]]*signs[r][i] for i in range(len(row))]
        for off in range(0,len(row),block):
            b=gathered[off:off+block]; width=1
            while width<block:
                for base in range(0,block,width*2):
                    for lane in range(width):
                        a=b[base+lane]; c=b[base+width+lane]
                        b[base+lane]=a+c; b[base+width+lane]=a-c
                width*=2
            factor=1.0/math.sqrt(block)
            for i in range(block): b[i]*=factor
            gathered[off:off+block]=b
        row=gathered
    return row

def normal_pdf(x):
    if not math.isfinite(x):return 0.0
    return INV_SQRT_2PI*math.exp(-0.5*x*x)
def normal_cdf(x):
    if x==-math.inf:return 0.0
    if x==math.inf:return 1.0
    a=abs(x); t=1.0/(1.0+0.2316419*a)
    poly=t*(0.319381530+t*(-0.356563782+t*(1.781477937+t*(-1.821255978+t*1.330274429))))
    upper=1.0-normal_pdf(a)*poly
    return upper if x>=0 else 1.0-upper
def independent_codebook(bits,d):
    levels=1<<bits
    centers=[-3.0+6.0*i/(levels-1) for i in range(levels)]
    for _ in range(256):
        edges=[0.5*(a+b) for a,b in zip(centers,centers[1:])]
        nxt=[]
        for i in range(levels):
            lo=-math.inf if i==0 else edges[i-1]; hi=math.inf if i+1==levels else edges[i]
            p=normal_cdf(hi)-normal_cdf(lo)
            if p<=1e-16:
                m=0.5*(lo+hi) if math.isfinite(lo) and math.isfinite(hi) else lo if math.isfinite(lo) else hi if math.isfinite(hi) else 0.0
            else:m=(normal_pdf(lo)-normal_pdf(hi))/p
            nxt.append(m)
        delta=max(abs(a-b) for a,b in zip(centers,nxt)); centers=nxt
        if delta<1e-13:break
    factor=1.0/math.sqrt(d)
    return [f32(c*factor) for c in centers]

def parse_header(blob):
    if blob[:8]!=b'PHXTQ001' or struct.unpack_from('<I',blob,8)[0]!=1:raise ValueError('TQ magic/version')
    return {'bits':blob[20],'dimension':struct.unpack_from('<I',blob,24)[0],'block':struct.unpack_from('<I',blob,28)[0],
      'rows':struct.unpack_from('<Q',blob,32)[0],'padded':struct.unpack_from('<Q',blob,40)[0],
      'ids_off':struct.unpack_from('<Q',blob,48)[0],'ids_len':struct.unpack_from('<Q',blob,56)[0],
      'codes_off':struct.unpack_from('<Q',blob,64)[0],'codes_len':struct.unpack_from('<Q',blob,72)[0],
      'scales_off':struct.unpack_from('<Q',blob,80)[0],'scales_len':struct.unpack_from('<Q',blob,88)[0],
      'codebook_hash':blob[352:384].hex(),'codes_hash':blob[416:448].hex(),'scales_hash':blob[448:480].hex()}
def read_f32(path):
    b=path.read_bytes()
    if len(b)%4:raise ValueError('unaligned f32 file')
    return b,struct.unpack('<%df'%(len(b)//4),b)
def zrow(row,codes,groups,lanes,centroids,scale,d):
    z=[0.0]*d
    for g in range(groups):
        packed=codes[((row//lanes)*groups+g)*lanes+(row%lanes)]
        z[2*g]=float(scale)*centroids[packed&15]
        z[2*g+1]=float(scale)*centroids[packed>>4]
    return z

t0=time.perf_counter()
exact_path=DATA/'vectors_f32.bin'; tq_path=DATA/'vectors_tq4.bin'; query_path=DATA/'w1_query_vectors_f32.bin'
exact_blob,exact_all=read_f32(exact_path); query_blob,query_all=read_f32(query_path); tq=tq_path.read_bytes(); h=parse_header(tq)
rows,d=h['rows'],h['dimension']; groups=d//2; lanes=h['block']
if h['bits']!=4 or d!=768 or rows!=865 or lanes!=8:raise ValueError('unexpected source dimensions')
ids=[struct.unpack_from('<Q',tq,h['ids_off']+i*8)[0] for i in range(rows)]
if ids!=list(range(1,rows+1)):raise ValueError('TQ row identity mismatch')
codes=tq[h['codes_off']:h['codes_off']+h['codes_len']]
scales=struct.unpack_from('<%df'%rows,tq,h['scales_off'])
block,perms,signs=rotation_params(d)
centroids=independent_codebook(4,d)
residual_atlas=json.loads((RES/'AF-01-RESIDUAL-ATLAS-V01.json').read_text(encoding='utf-8'))
rust_centroids=residual_atlas['codebook_centroids']
centroid_mismatch=sum(struct.pack('<f',a)!=struct.pack('<f',b) for a,b in zip(centroids,rust_centroids))
if centroid_mismatch:raise ValueError(f'codebook independent parity mismatches: {centroid_mismatch}')
records=residual_atlas['records']; run=json.loads((RES/'AF-01-02-CANDIDATE-RUN-V01.json').read_text(encoding='utf-8'))
if len(records)!=rows or run['rows']!=rows or len(run['queries'])!=12:raise ValueError('result/source shape mismatch')
residual_max_excess=0.0
for row in range(rows):
    x=exact_all[row*d:(row+1)*d]
    qx=transform(x,block,perms,signs)
    z=zrow(row,codes,groups,lanes,centroids,scales[row],d)
    residual=math.sqrt(math.fsum((a-b)*(a-b) for a,b in zip(qx,z)))
    bound=records[row]['residual_l2_upper']
    excess=residual-bound
    residual_max_excess=max(residual_max_excess,excess)
    if excess>1e-12:raise ValueError(f'residual enclosure failed row={row}: {residual}>{bound}')
query_manifest=json.loads((DATA/'w1_query_vectors_manifest.json').read_text(encoding='utf-8'))
containment_checks=0; containment_mismatches=0; ranking_mismatches=0; topk=run['top_k']; max_center_abs=0.0; query_summaries=[]
for qrec in run['queries']:
    qi=qrec['query_index']; q=query_all[qi*d:(qi+1)*d]
    qrot=transform(q,block,perms,signs)
    row_bounds=qrec['row_bounds']
    exact_scores=[]
    for row in range(rows):
        x=exact_all[row*d:(row+1)*d]
        exact_score=math.fsum(float(a)*float(b) for a,b in zip(q,x))
        exact_scores.append(exact_score)
        rb=row_bounds[row]
        if not (rb['lower']<=exact_score<=rb['upper']):containment_mismatches+=1
        containment_checks+=1
        z=zrow(row,codes,groups,lanes,centroids,scales[row],d)
        center=math.fsum(a*b for a,b in zip(qrot,z))
        max_center_abs=max(max_center_abs,abs(center-rb['center_score']))
    truth=sorted(range(rows),key=lambda i:(-exact_scores[i],records[i]['canonical_id']))[:topk]
    truth_ids=[records[i]['canonical_id'] for i in truth]
    if truth_ids!=qrec['certified_order']:ranking_mismatches+=1
    query_summaries.append({'query':qrec['query'],'rows_refined':qrec['rows_refined'],'truth_top_k':truth_ids,'candidate_top_k':qrec['certified_order'],'matches':truth_ids==qrec['certified_order']})
report={'schema':'abyss.aperture_forge.independent_parity.v1','campaign':'abyss-aperture-forge-01-v01','reference':'standalone Python implementation; independent SplitMix64/Hadamard, independent Lloyd-Max codebook, PHXTQ001 parser, math.fsum exact score oracle','source_generation_id':run['source_generation_id'],'space_id':run['space_id'],'source_sha256':{'vectors_f32.bin':hashlib.sha256(exact_blob).hexdigest(),'vectors_tq4.bin':hashlib.sha256(tq).hexdigest(),'w1_query_vectors_f32.bin':hashlib.sha256(query_blob).hexdigest()},'rows':rows,'dimension':d,'queries':len(run['queries']),'top_k':topk,'checks':{'independent_centroid_f32_matches':len(centroids)-centroid_mismatch,'residual_norm_enclosures':rows,'exact_score_interval_containment':containment_checks,'ranking_parity_queries':len(run['queries'])},'mismatches':{'centroids':centroid_mismatch,'residual_enclosures':max(0,1 if residual_max_excess>1e-12 else 0),'score_containment':containment_mismatches,'top_k_order':ranking_mismatches},'max_center_score_abs_difference':max_center_abs,'max_residual_overstatement_negative_is_safe':-residual_max_excess,'elapsed_seconds':time.perf_counter()-t0,'query_results':query_summaries,'result':'PASS' if centroid_mismatch==0 and residual_max_excess<=1e-12 and containment_mismatches==0 and ranking_mismatches==0 else 'FAIL'}
(RES/'AF-18-INDEPENDENT-PARITY-REPORT-V01.json').write_text(json.dumps(report,indent=2,sort_keys=True)+'\n',encoding='utf-8')
print(json.dumps(report,indent=2,sort_keys=True))
