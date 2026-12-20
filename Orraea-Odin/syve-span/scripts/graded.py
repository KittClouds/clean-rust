from run import *
def read(path):return json.loads(path.read_bytes())
def grade(name,docs,qs,rels):
    result=run(name,docs,qs)
    ratings={}
    for row in result['rows']:
        _,i,p,a,_,_,_,_,_=row[:9]
        rel=rels[i]
        def dcg(xs):return sum((2**x-1)/np.log2(j+2) for j,x in enumerate(xs))
        ideal=dcg(sorted(rel.values(),reverse=True)[:10])
        ratings.setdefault((p,a),[]).append(dcg([rel.get(h,0) for h in row[9:]])/ideal if ideal else 0)
    boot=np.random.default_rng(seed).integers(len(qs),size=(10000,len(qs)))
    result['scores']={}
    for (p,a),xs in ratings.items():
        dif=np.array(xs)-ratings[p,0]
        result['scores'][str(p)+str(a)]=[np.mean(xs),np.mean(dif),*np.quantile(dif[boot].mean(1),[.025,.975])]
    print(name,[round(x[0],5) for x in result['scores'].values()],flush=True)
    save(name,result)
if __name__=='__main__':
    ne=exp/'neon-standalone/instrument'
    gen=exp/'genesis-gen-04/gen-engine'
    g=gen/'gate4-v02'
    for name,d,q,r in [('S01',ne/'s01_exhaustive_corpus.json',ne/'s01_exhaustive_queries.json',ne/'s01_exhaustive_qrels_frozen.json'),('R23',g/'selection_v02/G4V2_CORPUS_V01.json',g/'questions_v02/QUESTION_SET_R23_FROZEN.json',g/'judgments_v02/FINAL_QRELS_R23.json')]:
        if (base/'results'/(name+'.json')).exists():continue
        docs=read(d)['docs']
        ids={x['doc_id']:i for i,x in enumerate(docs)}
        qs=read(q)['queries' if name=='S01' else 'questions']
        rel={}
        for x in read(r)['judgments' if name=='S01' else 'qrels']:
            if x['grade']>0 and x['doc_id'] in ids:
                a=rel.setdefault(x['query_id'],{})
                j=ids[x['doc_id']]
                a[j]=max(a.get(j,0),x['grade'])
        qs=[x for x in qs if x['query_id'] in rel and (name=='S01' or x['query_id'] not in ['Q24','Q27','Q52','Q53'])]
        grade(name,[[d.get('title',''),'',d.get('origin_path',''),d['text']] for d in docs],[x['query_text'] for x in qs],[rel[x['query_id']] for x in qs])
    for p in read(exp/'genesis-gen-00/data/packet_allowlist_v02.json')['packets']:
        name=p['split_label']
        if name not in ('sentinels_v02','ordinary_dev_v02','transfer_dev_v02','diagnostic_ge_v02') or (base/'results'/(name+'.json')).exists():continue
        path=Path(p['path'])
        assert hashlib.sha256(path.read_bytes()).hexdigest()==p['sha256']
        data=read(path)
        ids={x['id']:i for i,x in enumerate(data['passages'])}
        qs=data['queries']
        docs=[[d.get('title',''),'','',d['text']] for d in data['passages']]
        if name=='sentinels_v02':save(name,run(name,docs,[q['text'] for q in qs]));continue
        grade(name,docs,[q['text'] for q in qs],[{ids[w['passage_id']]:1 for alt in q['witness_alternatives'] for w in alt} for q in qs])
    lp=gen/'fob-v4/bench-dev'
    if not (base/'results/long.json').exists():save('long',run('long',[doc(x['text']) for x in read(lp/'LONGPROSE_DEV_V01_SECTIONS.json')['sections']],[x['text'] for x in read(lp/'LONGPROSE_DEV_V01_SMOKE_QUERIES.json')['queries']]))
    docs=[];qs=[];rels=[]
    for i in range(32):
        a,b=v[2*i:2*i+2]
        block=('padding '*49+'end.\n\n')*(11+i%15)
        qs.append(a+' '+b)
        rels.append({len(docs):1})
        docs.extend([doc(a+'.\n\n'+block+b+'.\n\n'+block+block),doc((a+' ')*16+block+block+block)])
    grade('g3',docs,qs,rels)
    grade('f_negation',list(map(doc,['Alice owns the archive.','Alice does not own the archive.','Bob owns the archive.','Charlie keeps the lunch rota for the team.'])),['Does Alice own the archive?','Is Alice not the owner of the archive?','Who owns the archive?','Who keeps the lunch rota?'],[{0:3},{1:3},{0:3,2:3},{3:3}])
    grade('fam_polarity',list(map(doc,['Alice is permitted to write to the archive.','Alice is not permitted to write to the archive.','Alice is permitted to read from the archive but not to write to it.','The archive is stored in the eastern data centre.'])),['Is Alice permitted to write to the archive?','Is Alice forbidden from writing to the archive?','Can Alice read from the archive?','Where is the archive stored?'],[{0:3},{1:3,2:3},{0:1,2:3},{3:3}])
