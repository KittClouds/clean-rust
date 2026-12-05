"""Post-score descriptive direction check; no new inference or fitted diagnostic."""
import re
import shutil
from collections import Counter
import numpy as np
from common import *
from score import committed

def calculate():
    committed(); truth=list(rows(OUT/'EVAL-ORACLE.jsonl')); public=list(rows(OUT/'PUBLIC.jsonl'))
    ids=np.load(OUT/'STATE-FEATURE-IDS.npy',mmap_mode='r'); result={}
    for arm in ARMS:
        texts=list(rows(OUT/(arm+'-TEXTS.jsonl')))
        logits=np.load(OUT/(arm+'-LOGITS.npy'),mmap_mode='r'); counts=Counter(); families=set()
        for t in truth:
            wi=t['world_index']; row=public[wi]; families.add(t['family_id'])
            for s in t['oracle_trace']:
                current=s['current']; chosen=int(logits[wi,current].argmax()); counts['decisions']+=1
                if chosen==12: counts['STOP']+=1; continue
                fact=row['facts'][chosen]
                counts['chosen_child_is_current']+=int(fact['child']==current)
                counts['chosen_parent_is_current']+=int(fact['parent']==current)
                text=texts[int(ids[wi,current,chosen])]['fact']
                first=int(re.match(r'Entity(\d+)',text).group(1))
                counts['first_mentioned_entity_is_current']+=int(first==0)
        result[arm]=dict(teacher_forced_counts=dict(counts),independent_families=len(families))
    return dict(stage='POST_SCORE_DESCRIPTIVE_ANALYSIS',new_model_inference=False,new_training=False,
        causal_mechanism_identified=False,arms=result,
        interpretation='Perfect passive transfer and complete reversed-active failure rule out a blanket claim that unfamiliar words alone prevent transfer. On these worlds, active-form choices follow the incoming rather than outgoing relation. Agreement with first-mention matching is behavioral and does not identify a unique internal mechanism.',
        scope='Counts repeat closure/goal siblings and steps;180 independent families,not3240 independent observations.',
        protected_evaluation_opened=False)

def main():
    check_freeze(); result=calculate()
    write(OUT/'POSTHOC-DIRECTION-AUDIT.json',result)
    with (OUT/'DIRECTION-FINDING.md').open('x',encoding='utf-8') as f:
        f.write('# Direction-specific transfer boundary\n\n'
            'Original and passive premise wording each yield720/720 valid complete chains. Reversed active wording yields0/720; every rollout rejects its first choice as an incoming-edge reversal. These are the predeclared endpoints.\n\n'
            'A post-score descriptive audit additionally checks every teacher-forced intermediate decision using already committed logits. It compares chosen child/current and parent/current identities and the first mentioned entity. The counts are in POSTHOC-DIRECTION-AUDIT.json. No new encoding, training, probe fit, selection or repair is involved.\n\n'
            'The failure is direction-specific across these two held-out constructions: the changed active form reverses textual participant order, while the changed passive form preserves it. This is compatible with an input-order-dependent selection policy. It does not prove that the head uses a particular lexical feature or that applicability information is absent from the frozen features. Closure/goal siblings and repeated steps are dependent; the panel has180 independent families.\n\n'
            'The executor never fixes the selected premise: all failures remain INVALID rather than fabricated TRUE/FALSE/UNKNOWN judgments. FALSE/UNKNOWN success in the other arms still relies on programmed completeness logic. The next scientific uncertainty is whether direction is accessible in the failed surface but unused by this frozen decision policy. This package does not run or claim an answer to that probe.\n')
    shutil.copy2(HERE/'posthoc_direction.py',OUT/'source'/'posthoc_direction.py')
    print(result,flush=True)

if __name__=='__main__': main()
