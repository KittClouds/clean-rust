from run import *
import re,math
def meta(p):return dict(path=str(p.resolve()),bytes=p.stat().st_size,sha256=hashlib.sha256(p.read_bytes()).hexdigest())
def emit(p,x):
    with p.open('x',encoding='utf8') as f:json.dump(x,f,indent=2)
    return meta(p)
r=base/'results'
one=base.parent/'syve'
two=base.parent/'syve-weave'
pins=[one/'SYVE-BAKEOFF-RECEIPT.json',two/'SYVE-WEAVE-RECEIPT.json',two/'RING-2-FREEZE-V01.md']
assert [meta(p)['sha256'] for p in pins]==['e9dc07147fd4a27e7ceaf81c9077b11394152e909b0004cab7f6d8de72ee2c34','822768886c239060c01479b4c0162f1e4be4529f54ab50ce063bfbea2214eed1','ab126cc3b79ef496ac95de0877f2aab0265e93c7f005f5ab2b74c2e970955ea2']
for root in [one,two]:
    man=next((root/'results').glob('*SOURCE-MANIFEST-V01.json'))
    for x in json.loads(man.read_bytes())['files']:assert meta(root/x['path'])['sha256']==x['sha256']
    pins.append(man)
assert not subprocess.check_output(['git','status','--short','--','../../rust','../../rust-native'])
assert not any(re.search('bm25|neural|llm',p.read_text(),re.I) for p in (base/'src').glob('*.odin'))
suites=json.loads(pins[1].read_bytes())['gate_r2_k3_real']['r2_k3_real_suites']
step={s['suite']:[a for a in s['arms'] if a['arm'].startswith(('R2_0','R2_A','R2_B','R2_C','R2_E'))] for s in suites[:2]}
step.update(R23_DIP_CAUSE='REPRESENTATION_STEM_OR_HYPHEN',qualification='Directive classification, not individual alias causality',OLXQ=subprocess.check_output([bin/'syve-span-preflight.exe'],text=True),longprose=json.loads(subprocess.check_output([bin/'syve-span-k3-real.exe'])))
files=pins+sorted((base/'scripts').glob('*.*'))+sorted((base/'bench').glob('*.odin'))+sorted(bin.glob('*.exe'))+[Path('C:/Tools/Odin/dev-2026-12/odin.exe')]
for root in [base,base.parent/'dragonfly-spanner',base.parent/'pharos-substrate']:files+=sorted((root/'src').glob('*.odin'))
files+=sorted(r.glob('*.json'))
data={p.stem:json.loads(p.read_bytes()) for p in r.glob('*.json')}
scale={}
for name,d in data.items():
    if not name.startswith('scale') and name!='long':continue
    scale[name]=dict(posting_and_sidecar=d['summary'],groups={})
    for profile,g in sorted(set((x[2],x[8]) for x in d['rows'])):
        a=[x for x in d['rows'] if x[2]==profile and x[8]==g and x[3]==3]
        b=[x for x in d['rows'] if x[2]==profile and x[8]==g and x[3]==0]
        assert len(a)==len(b)
        scale[name]['groups'][f'{profile}-{g}']=dict(n=len(a),added_ms=list(np.percentile([(x[4]-y[4])/1e6 for x,y in zip(a,b)],[50,95])),savings=1-np.mean([x[5]/128 for x in a]),corpus=np.mean([x[7]==1 for x in a]),pool=np.mean([x[7]==2 for x in a]))
# Body-only Zaragoza formula, ASCII tokens, equal query weights; independent diagnostic.
lengths=[(11+i%15)*150+k for i in range(32) for k in (2,16)]
def tf(i,f):return 2.2*f/(1.2*(.25+.75*lengths[i]/np.mean(lengths))+f)
def idf(df):return math.log(65/(df+.5))
wins=sum(int((idf(1)+idf(2))*tf(i,1)>idf(2)*tf(i+1,16)) for i in range(0,64,2))
print(wins,scale['scale-500000-True'])
print(data['S01']['scores']['13'],data['R23']['scores']['13'])
manifest=emit(r/'SYVE-SPAN-SOURCE-MANIFEST-V01.json',dict(files=[meta(p) for p in files]))
receipt=dict(attempt='a021',authority='proposed/HOLD',freeze=False,manifest=manifest,step0=step,
notes=['Engineering diagnostics; not a freeze. Same TAAT posting arena and headers, ratio 1.0 by construction. Size row: n, arena+block bytes, sidecar vector capacity bytes excluding map and caller structures, long count.',
'First fuzz fixture lacked paragraph breaks and failed full oracle load; corrected with paragraph breaks. Earlier compile errors repaired. Synthetic repeated vocabulary; ACL 1/64 through full. Oracle shares feature computation. 50 warm context allocator calls monitored; not proof for every allocator or corpus.',
'Scale: 128 repeated source templates, separate IDs/masks, 4 queries/group/profile x 5 rotations. Times include tail census, not query planning. Concurrent workloads possible. Costs not independent document ingest. Raw row: rep,query,profile,arm,ns,evals,pool,scope(0 invalid/1 corpus/2 pool),visible groups,IDs.',
'K3 key profile 0 OLXQ linear, 1 ZFBXQ RIDF then arm 0,A,B,C,D,P indexed 0..5. nDCG10, delta vs 0, paired bootstrap 95% 10k seed 0x2202B00757A92026. Sentinel rankings only, not status adjudication.',
'P exploratory cue overlap only, no antonym support or exact argument alignment. Role anchors heuristic, cursor uses multiple passes. Short controls D separately allocated. No proof of general non-regression. G3 two eligible docs/query, baseline saturated. LONGPROSE ungraded.',
'K1 32 active variants (4 frames), two passive directions, 0/50 false inversions (10 frames); K2 fault probes local winner and clause controls. 8 suites passed with tracking; lower rings 6/6 and 2/2.'],
fuzz=data['fuzz'],short={k:v['scores'] for k,v in data.items() if 'scores' in v and k!='g3'},long_table=dict(g3=data['g3']['scores'],Opp1_body_formula_wins=wins,queries=32),scale=scale)
info=emit(base/'SYVE-SPAN-RECEIPT.json',receipt)
with (base/'SYVE-SPAN-RECEIPT.json.sha256').open('x') as f:f.write(info['sha256']+'  SYVE-SPAN-RECEIPT.json\n')
print(info,manifest)
