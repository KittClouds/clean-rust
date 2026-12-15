from __future__ import annotations
import hashlib,json,pathlib,platform,struct
ROOT=pathlib.Path(__file__).resolve().parents[1]; OUT=ROOT/'data'/'populations-v01'; OUT.mkdir(parents=True,exist_ok=True)
MASK=(1<<64)-1
class SplitMix:
 def __init__(self,seed):self.state=seed&MASK
 def u64(self):
  self.state=(self.state+0x9E3779B97F4A7C15)&MASK;x=self.state;x=((x^(x>>30))*0xBF58476D1CE4E5B9)&MASK;x=((x^(x>>27))*0x94D049BB133111EB)&MASK;return x^(x>>31)
 def unit(self):return ((self.u64()>>40)/(1<<24))*2.0-1.0
def f32(x):return struct.unpack('<f',struct.pack('<f',x))[0]
def normalize(v):
 n=sum(x*x for x in v)**0.5
 return [f32(x/n) for x in v] if n else [0.0]*len(v)
def write_floats(path,rows):
 payload=struct.pack('<%df'%(sum(map(len,rows))),*(x for row in rows for x in row));path.write_bytes(payload);return {'path':path.relative_to(ROOT).as_posix(),'rows':len(rows),'dimension':len(rows[0]),'bytes':len(payload),'sha256':hashlib.sha256(payload).hexdigest()}
def random_rows(rng,n,d):return [normalize([rng.unit() for _ in range(d)]) for _ in range(n)]
entries=[]
# Frozen reference cohorts: no tuning or candidate-selection step reads SELECT/STRESS.
for name,n,d,seed,kind,qcount in [('DEV',128,64,0xD3E1,'isotropic_iid',8),('SELECT',256,64,0x5E1EC7,'eight_cluster',8),('STRESS',512,64,0x57AE55,'rank4_duplicates_near_ties_zero',16)]:
 rng=SplitMix(seed)
 if kind=='isotropic_iid': vectors=random_rows(rng,n,d)
 elif kind=='eight_cluster':
  centers=random_rows(rng,8,d);vectors=[]
  for i in range(n):vectors.append(normalize([centers[i%8][j]+0.18*rng.unit() for j in range(d)]))
 else:
  vectors=[]
  for i in range(n):
   latent=[rng.unit() for _ in range(4)];v=[latent[j%4]*(1.0 if j<4 else 0.0)+0.0001*rng.unit() for j in range(d)];vectors.append(normalize(v))
  vectors[1]=vectors[0][:];vectors[2]=[f32(x+(1e-7 if j==0 else 0.0)) for j,x in enumerate(vectors[0])];vectors[2]=normalize(vectors[2]);vectors[-1]=[0.0]*d
 queries=random_rows(rng,qcount,d)
 if name=='STRESS':queries[0]=[0.0]*d;queries[1]=vectors[0][:];queries[2]=[-x for x in vectors[0]];queries[3]=normalize([vectors[0][j]+1e-6*rng.unit() for j in range(d)])
 vfile=write_floats(OUT/f'{name.lower()}-vectors-f32.bin',vectors);qfile=write_floats(OUT/f'{name.lower()}-queries-f32.bin',queries)
 entries.append({'split':name,'purpose':{'DEV':'development and smoke controls; isotropic independent coordinates','SELECT':'frozen held-out clustered population; no refitting after freeze','STRESS':'frozen adverse controls: rank-four structure, duplicates, near ties, zero row and zero/positive/negative queries'}[name],'generation_seed_hex':hex(seed),'generator':'SplitMix64 v1; uniform f32 coordinates; row normalization; deterministic construction in this script','rows':n,'dimension':d,'query_count':qcount,'vector_file':vfile,'query_file':qfile,'selection_policy':'No SELECT or STRESS inspection was used to choose or modify the candidate after freezing.'})
manifest={'schema':'abyss.aperture_forge.frozen_populations.v1','campaign':'abyss-aperture-forge-01-v01','frozen_at_local':'2026-12-13 America/New_York','host_python':platform.python_version(),'selection_state':'Frozen before synthetic Rust parity evaluation; the candidate formula was already selected on admitted W1 source, so these are prospective control cohorts, not a blind benchmark holdout.','splits':entries}
(OUT/'POPULATION-MANIFEST-V01.json').write_text(json.dumps(manifest,indent=2,sort_keys=True)+'\n',encoding='utf-8')
print(json.dumps(manifest,indent=2,sort_keys=True))
