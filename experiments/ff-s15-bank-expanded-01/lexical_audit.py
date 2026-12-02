"""Full-population TRAIN-chosen lexical stumps; audit, not an LLM verdict."""
from campaign import *
from collections import Counter,defaultdict
import re,time

def token_features(obs):
    tokens=re.findall(r'[A-Za-z_]+|\d+',json.dumps(obs,sort_keys=True,separators=(',',':')))
    # Unique randomized names cannot carry a cross-family word prior.
    tokens=['NAME' if len(t)>9 and t.startswith('N') else t for t in tokens]
    unigram=set(tokens);bigram={a+' '+b for a,b in zip(tokens,tokens[1:])}
    return unigram|bigram

def labels(r):
    t=r['teacher'];focus=next(c for c in t['candidates'] if c['candidate_id']==t['metadata']['focus_action'])
    result={'focus_observable_status':focus['observable_legality']}
    if t['global']['remaining_distance'] is not None:result['distance_band']='1-3' if t['global']['remaining_distance']<=3 else '4-6' if t['global']['remaining_distance']<=6 else '7+'
    return result

def run():
    result={};start=time.time()
    for stage in STAGES:
        totals=defaultdict(Counter);features=defaultdict(lambda:defaultdict(Counter));rootcount=0
        for p in sorted((OUT/'targets/TRAIN').glob(stage+'-*.jsonl.gz')):
            for r in rows(p):
                rootcount+=1;ts=token_features(r['observation'])
                for target,y in labels(r).items():
                    totals[target][y]+=1;features[target][y].update(ts)
        rules={}
        for target,support in totals.items():
            classes=sorted(support);tokens=set().union(*(features[target][y].keys() for y in classes));best=None
            for token in sorted(tokens):
                frequency={y:features[target][y][token]/support[y] for y in classes}
                present=max(classes,key=lambda y:(frequency[y],y));absent=max(classes,key=lambda y:(1-frequency[y],y))
                score=(frequency[present]+1-frequency[absent])/len(classes)
                if best is None or score>best['TRAIN_balanced_accuracy']:
                    best={'token':token,'present_label':present,'absent_label':absent,'TRAIN_balanced_accuracy':score,'TRAIN_support':dict(support)}
            rules[target]=best
        confusion=defaultdict(Counter)
        for p in sorted((OUT/'targets/DEV').glob(stage+'-*.jsonl.gz')):
            for r in rows(p):
                ts=token_features(r['observation'])
                for target,y in labels(r).items():
                    if target not in rules:continue
                    rule=rules[target];pred=rule['present_label'] if rule['token'] in ts else rule['absent_label']
                    confusion[target][(y,pred)]+=1
        for target,rule in rules.items():
            cm=confusion[target];support=Counter()
            for (y,p),n in cm.items():support[y]+=n
            rule['DEV_support']=dict(support);rule['DEV_balanced_accuracy']=sum(cm[(y,y)]/n for y,n in support.items())/len(support)
            rule['disposition']='SINGLE_CLASS_DESCRIPTIVE_ONLY' if len(support)<2 else 'RESTRICT_CUE_ACCESSIBLE_CELL' if rule['DEV_balanced_accuracy']>=.95 else 'BOUNDED_CUE_NOT_SUFFICIENT'
        result[stage]=rules;print(json.dumps({'lexical_stage':stage,'seconds':round(time.time()-start,1)}),flush=True)
    write(OUT/'LEXICAL-CUE-AUDIT.json',{'status':'COMPLETED','fit':'TRAIN-only deterministic best unigram/bigram presence stump; full TRAIN and DEV roots; no DEV selection','stages':result,
      'interpretation':'These are cheap phrase/symbol-prior checks, not semantic binding or a full sparse lexical optimizer. Scores in single-class cells prove nothing. High cue recovery restricts cell capability claims; no data is removed for containing explicit intended semantics.','model_learnability':'NOT_MEASURED','seconds':time.time()-start})

if __name__=='__main__':run()
