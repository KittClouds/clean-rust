from __future__ import annotations
import hashlib,json,math,pathlib,struct,time
ROOT=pathlib.Path(__file__).resolve().parents[1]; POP=ROOT/'data'/'populations-v01'; RES=ROOT/'results'; MASK=(1<<64)-1; INV=0.3989422804014327
def f32(x):return struct.unpack('<f',struct.pack('<f',x))[0]
def splitmix(seed):
 def nextv(state):
  state=(state+0x9E3779B97F4A7C15)&MASK;x=state;x=((x^(x>>30))*0xBF58476D1CE4E5B9)&MASK;x=((x^(x>>27))*0x94D049BB133111EB)&MASK;return state,x^(x>>31)
 return nextv
def params(d,seed):
 block=1<<((d&-d).bit_length()-1);state=0x7A115EEDD15CA11E^d;nextv=splitmix(state);perms=[];signs=[]
 for _ in range(2):
  p=list(range(d))
  for i in range(d-1,0,-1):state,x=nextv(state);j=(x*(i+1))>>64;p[i],p[j]=p[j],p[i]
  ss=[]
  for _i in range(d):state,x=nextv(state);ss.append(-1.0 if x&1==0 else 1.0)
  perms.append(p);signs.append(ss)
 return block,perms,signs
def transform(v,block,perms,signs):
 row=list(v)
 for r in range(2):
  g=[row[perms[r][i]]*signs[r][i] for i in range(len(row))]
  for off in range(0,len(g),block):
   b=g[off:off+block];w=1
   while w<block:
    for base in range(0,block,w*2):
     for lane in range(w):a=b[base+lane];c=b[base+w+lane];b[base+lane]=a+c;b[base+w+lane]=a-c
    w*=2
   scale=1.0/math.sqrt(block)
   for j in range(block):b[j]*=scale
   g[off:off+block]=b
  row=g
 return row
def pdf(x):return 0.0 if not math.isfinite(x) else INV*math.exp(-0.5*x*x)
def cdf(x):
 if x==-math.inf:return 0.0
 if x==math.inf:return 1.0
 a=abs(x);t=1/(1+0.2316419*a);poly=t*(0.319381530+t*(-0.356563782+t*(1.781477937+t*(-1.821255978+t*1.330274429))));upper=1-pdf(a)*poly
 return upper if x>=0 else 1-upper
def codebook(d):
 c=[-3+6*i/15 for i in range(16)]
 for _ in range(256):
  bounds=[.5*(a+b) for a,b in zip(c,c[1:])];n=[]
  for i in range(16):
   lo=-math.inf if i==0 else bounds[i-1];hi=math.inf if i==15 else bounds[i];p=cdf(hi)-cdf(lo)
   if p<=1e-16:m=.5*(lo+hi) if math.isfinite(lo) and math.isfinite(hi) else lo if math.isfinite(lo) else hi if math.isfinite(hi) else 0
   else:m=(pdf(lo)-pdf(hi))/p
   n.append(m)
  delta=max(abs(a-b) for a,b in zip(c,n));c=n
  if delta<1e-13:break
 factor=1/math.sqrt(d);return [f32(x*factor) for x in c]
def read_floats(path):
 b=path.read_bytes();return struct.unpack('<%df'%(len(b)//4),b)
def zrow(row,codes,scales,cents,d,groups):
 z=[0.0]*d;lanes=8
 for g in range(groups):
  p=codes[((row//lanes)*groups+g)*lanes+(row%lanes)];s=float(scales[row]);z[2*g]=s*cents[p&15];z[2*g+1]=s*cents[p>>4]
 return z
t0=time.perf_counter();manifest=json.loads((POP/'POPULATION-MANIFEST-V01.json').read_text());out=json.loads((RES/'AF-SYNTHETIC-PARITY-V01.json').read_text());checks=0;residual_checks=0;rank_checks=0;centroid_checks=0
for split in out['splits']:
 name=split['split'];m=next(x for x in manifest['splits'] if x['split']==name);d=split['dimension'];n=split['rows'];vbytes=(ROOT/m['vector_file']['path']).read_bytes();qbytes=(ROOT/m['query_file']['path']).read_bytes();
 if hashlib.sha256(vbytes).hexdigest()!=m['vector_file']['sha256'] or hashlib.sha256(qbytes).hexdigest()!=m['query_file']['sha256']:raise ValueError('frozen input hash mismatch')
 vectors=read_floats(ROOT/m['vector_file']['path']);queries=read_floats(ROOT/m['query_file']['path']);cent=codebook(d);centroid_checks+=len(cent)
 if any(struct.pack('<f',a)!=struct.pack('<f',b) for a,b in zip(cent,split['codebook_centroids'])):raise ValueError('independent codebook mismatch')
 scales=split['scales'];codes=split['packed_codes'];groups=d//2;block,perms,signs=params(d,0)
 if len(scales)!=n or len(codes)!=math.ceil(n/8)*groups*8:raise ValueError('packed synthetic format shape mismatch')
 res=[]
 for row in range(n):
  x=vectors[row*d:(row+1)*d];tx=transform(x,block,perms,signs);z=zrow(row,codes,scales,cent,d,groups);true=math.sqrt(math.fsum((a-b)**2 for a,b in zip(tx,z)));bound=split['residual_records'][row]['residual_l2_upper']
  if true>bound+1e-12:raise ValueError(f'residual miss {name}/{row}')
  res.append(bound);residual_checks+=1
 for qr in split['query_records']:
  qi=qr['query_index'];q=queries[qi*d:(qi+1)*d];qrot=transform(q,block,perms,signs)
  if qr['zero_query'] != all(x==0.0 for x in q):raise ValueError('zero query label mismatch')
  for rowrec in qr['rows']:
   row=rowrec['row'];x=vectors[row*d:(row+1)*d];z=zrow(row,codes,scales,cent,d,groups)
   score=math.fsum(float(a)*float(b) for a,b in zip(q,x));center=math.fsum(a*b for a,b in zip(qrot,z))
   if not (rowrec['lower']<=score<=rowrec['upper']):raise ValueError(f'score interval miss {name}/{qi}/{row}')
   if abs(center-rowrec['center'])>1e-11:raise ValueError(f'center parity miss {name}/{qi}/{row}')
   if abs(score-rowrec['oracle_score'])>rowrec['oracle_error']+1e-12:raise ValueError(f'oracle arithmetic bound miss {name}/{qi}/{row}')
   checks+=1
  if qr['zero_query']:
   rows=qr['rows'];assert all(x['lower']<=0.0<=x['upper'] for x in rows);assert max(x['upper'] for x in rows)>=sorted(x['lower'] for x in rows)[-10];rank_checks+=1
summary={'schema':'abyss.aperture_forge.synthetic_independent_parity.v1','campaign':'abyss-aperture-forge-01-v01','reference':'independent Python SHA-256/input reader, SplitMix64/Hadamard transform, Lloyd-Max codebook, packed decoder and math.fsum score oracle','splits':[{'split':x['split'],'rows':x['rows'],'dimension':x['dimension'],'queries':x['queries'],'score_interval_checks':x['exact_score_enclosure_checks']} for x in out['splits']],'checks':{'codebook_centroids':centroid_checks,'residual_norm_enclosures':residual_checks,'exact_score_interval_containment':checks,'zero_query_tie_refusals':rank_checks},'mismatches':0,'elapsed_seconds':time.perf_counter()-t0,'result':'PASS'}
(RES/'AF-SYNTHETIC-INDEPENDENT-PARITY-V01.json').write_text(json.dumps(summary,indent=2,sort_keys=True)+'\n',encoding='utf-8');print(json.dumps(summary,indent=2,sort_keys=True))

