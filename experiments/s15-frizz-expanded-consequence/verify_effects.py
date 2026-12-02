"""Independent observable-successor check, never reopening canonical hidden worlds."""
from collections import Counter
from common import *
def main():
    lock();counts={};start=time.perf_counter()
    for split,expected in (('TRAIN',42000),('DEV',6900)):
        c=Counter()
        for b in batches(split):
            v=b['views'][0];base={tuple([r['predicate'],*r['args']]) for r in v['observed_relations'] if r['polarity']}
            schedules=v['scheduled_observations'];scheduledkeys={tuple(s['key']) for s in schedules}
            active=lambda tick:{tuple(s['key']) for s in schedules if s['valid_from']<=tick and (s['valid_to'] is None or tick<s['valid_to'])}
            before=base|active(v['tick']);st=refsim.state_of(before);goal=tuple([v['goal']['predicate'],*v['goal']['args']])
            for a,t in zip(v['actions'],b['targets']['candidates']):
                d=t['supervised_canonical']
                if not d:continue
                legal=refsim.legal(st,a,v['gates'])
                if legal!=d['legal']:raise ValueError('independent public legality '+b['root_id'])
                c['available_legality_candidates']+=1
                if not legal:continue
                applied=refsim.to_keys(refsim.apply(st,a))
                # Simulator actions update base only; scheduled observations are
                # replaced with their next-tick validity, not made permanent.
                post=(applied-scheduledkeys)|active(v['tick']+1)
                if post-before!=set(map(tuple,d['actual_facts_added'])):raise ValueError('independent actual additions '+b['root_id'])
                if before-post!=set(map(tuple,d['actual_facts_removed'])):raise ValueError('independent actual removals '+b['root_id'])
                if d['goal_added']!=(goal not in before and goal in post):raise ValueError('goal gained semantics')
                if d['goal_removed']!=(goal in before and goal not in post):raise ValueError('goal lost semantics')
                initial=b['targets']['global']['remaining_distance'];remaining=d['remaining_distance']
                progressing=initial is not None and remaining is not None and remaining<initial
                if d['goal_progressing']!=progressing:raise ValueError('goal-progress definition')
                c['legal_successors_replayed']+=1;c['timed_legal_successors']+=bool(schedules)
            c['roots']+=1
        if c['roots']!=expected:raise ValueError('effect-replay population')
        counts[split]=dict(c);print('INDEPENDENT EFFECT REPLAY',split,dict(c),flush=True)
    receipt(OUT/'INDEPENDENT-EFFECT-REPLAY.json',{'status':'PASS','counts':counts,'seconds':time.perf_counter()-start,
        'implementation':'portable refsim, public full-observation records plus schedules only; unavailable targets excluded',
        'no_simulator_hidden_world_contact':True,'protected_evaluation_opened':False,'verifier_sha256':sha(Path(__file__))})
if __name__=='__main__':main()
