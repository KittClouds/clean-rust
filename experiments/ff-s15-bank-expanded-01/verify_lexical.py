"""DEV evaluation replay of fixed TRAIN-selected lexical stump rules."""
from campaign import *
from lexical_audit import labels,token_features
from collections import Counter,defaultdict

def main():
    report=read(OUT/'LEXICAL-CUE-AUDIT.json');checked=0
    for stage,rules in report['stages'].items():
        cm=defaultdict(Counter)
        for path in sorted((OUT/'targets/DEV').glob(stage+'-*.jsonl.gz')):
            for r in rows(path):
                ts=token_features(r['observation'])
                for name,y in labels(r).items():
                    if name not in rules:continue
                    rule=rules[name];pred=rule['present_label'] if rule['token'] in ts else rule['absent_label'];cm[name][(y,pred)]+=1
        for name,rule in rules.items():
            support=Counter()
            for (y,p),n in cm[name].items():support[y]+=n
            ba=sum(cm[name][(y,y)]/n for y,n in support.items())/len(support)
            assert dict(support)==rule['DEV_support'];assert ba==rule['DEV_balanced_accuracy'];checked+=1
    write(OUT/'LEXICAL-REPLAY.json',{'status':'PASS','fresh_process':True,'fixed_TRAIN_selected_rules_replayed':checked,'audit_sha256':sha(OUT/'LEXICAL-CUE-AUDIT.json')})
    print(json.dumps({'lexical_replay':'PASS','metrics':checked}))

if __name__=='__main__':main()
