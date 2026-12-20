"""Restartable masked teacher index, separate from frozen model feature cache."""
from data import *

def main():
    lock();vpath=OUT/'PUBLIC-TRAIN-VOCABULARY.json'
    if not vpath.exists():receipt(vpath,vocabulary())
    vocab=read(vpath);start=time.perf_counter();counts={}
    for split in ('TRAIN','DEV'):
        first=0;group=[];folder=CACHE/(split+'-targets');folder.mkdir(exist_ok=True)
        def consume(bs,first):
            p=CACHE/split/f'{first:06d}.pt';dest=folder/p.name
            while not p.with_suffix('.json').exists():time.sleep(5)
            cached=load(p)
            if len(cached)!=len(bs):raise ValueError('chunk length mismatch')
            if dest.exists():
                old=load(dest)
                if [x['root_id'] for x in old]!=[b['root_id'] for b in bs]:raise ValueError('target prefix mismatch')
                return
            out=[]
            for b,c in zip(bs,cached,strict=True):
                if c['root_id']!=b['root_id']:raise ValueError('root identity mismatch')
                keys=effect_universe(b['views'][0])
                out.append({'root_id':b['root_id'],'family_id':b['family_id'],
                    'public_views':b['views'],'candidate_ids':c['candidate_ids'],
                    'teachers':labels(b,keys)})
            save(dest,out);print('MASKED INDEX',split,first,flush=True)
        for b in batches(split):
            group.append(b)
            if len(group)==32:consume(group,first);first+=len(group);group=[]
        if group:consume(group,first);first+=len(group)
        counts[split]=first
    receipt(OUT/'MASKED-DATASET-READY.json',{'status':'PASS','roots':counts,
        'elapsed_seconds':time.perf_counter()-start,'vocabulary_sha256':sha(vpath),
        'source_sha256':sha(Path(__file__)),'teacher_index_separate_from_model_inputs':True,
        'protected_evaluation_opened':False})
if __name__=='__main__':main()
