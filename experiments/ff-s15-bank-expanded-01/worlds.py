"""Controlled fresh semantic worlds: legal comparisons and primitive contrasts."""
from campaign import *
from collections import defaultdict

TYPES=('MOVE','TAKE','DROP','TRANSFER','OPEN','CLOSE','ACTIVATE','DEACTIVATE','WAIT')
def slot(k):
    if k[0]=='AT':return ('location',k[1])
    if k[0] in ('HOLDS','CONTAINS'):return ('location',k[2])
    if k[0]=='STATE':return ('state',k[1],k[2])
    return ('edge',*k)

def identity(split,stage,index,count):
    r=random.Random(seed(split,stage,index,'names'));ids=list(range(count));r.shuffle(ids)
    e=[f'e{i}' for i in ids]
    names={v:'N'+''.join(r.choice('abcdefghijklmnopqrstuvwxyz') for _ in range(10)) for v in e}
    return r,e,names

def complete(w):
    r=w.pop('_rng');noise=w['noise'];state=set(w['state'])
    for j,n in enumerate(noise):state.add(('AT',n,r.choice(w['locs'])))
    w['state']=sorted(state);w['actions']=sorted({a['id']:a for a in w['actions']}.values(),key=lambda a:a['id'])
    w['hidden_slots']=[('location',n) for n in noise[:r.randrange(len(noise)+1)]]
    w['required_hidden']=False
    w['policy']={t:(r.random()>.12) for t in TYPES};w['policy']['WAIT']=True
    w['policy'][w['focus_type']]=True
    w['costs']={t:r.randrange(1,4) for t in TYPES}
    if w['focus_type']=='WAIT':w['costs'].update(WAIT=1,MOVE=2,ACTIVATE=3,DEACTIVATE=3)
    return w

def primitive(split,stage,index):
    r,e,names=identity(split,stage,index,13);actor=e[0];locs=e[1:4];obj,cont,sw,other=e[4:8];noise=e[10:13]
    t=TYPES[index%8] if stage=='uncertainty' else TYPES[index%9]
    state={('AT',actor,locs[0]),('AT',obj,locs[0]),('AT',cont,locs[0]),('STATE',cont,'openness','open'),('AT',sw,locs[0]),('STATE',sw,'activation','active'),('AT',other,locs[0]),('CONNECTED',locs[0],locs[1]),('CONNECTED',locs[1],locs[0])}
    gates=[];sched=[];actions=[]
    if t=='MOVE':
        focus=sim.make_action(t,agent=actor,src=locs[0],dst=locs[1]);goal=('AT',actor,locs[1])
        if index%2:gates=[{'edge':[locs[0],locs[1]],'cond':[sw,'activation','active']}]
        actions=[focus,sim.make_action(t,agent=actor,src=locs[1],dst=locs[0])]
    elif t=='TAKE':
        source=cont if (index//9)%2 else locs[0]
        if source==cont:state.remove(('AT',obj,locs[0]));state.add(('CONTAINS',cont,obj))
        focus=sim.make_action(t,agent=actor,obj=obj,source=source,at=locs[0]);goal=('HOLDS',actor,obj)
        actions=[focus,sim.make_action('DROP',agent=actor,obj=obj,target=source,at=locs[0])]
    elif t=='DROP':
        state.remove(('AT',obj,locs[0]));state.add(('HOLDS',actor,obj));target=cont if (index//9)%2 else locs[0]
        focus=sim.make_action(t,agent=actor,obj=obj,target=target,at=locs[0]);goal=('CONTAINS',cont,obj) if target==cont else ('AT',obj,locs[0])
        actions=[focus,sim.make_action('TAKE',agent=actor,obj=obj,source=target,at=locs[0])]
    elif t=='TRANSFER':
        state.remove(('AT',obj,locs[0]));state.add(('HOLDS',actor,obj))
        focus=sim.make_action(t,**{'from':actor,'to':other,'obj':obj,'at':locs[0]});goal=('HOLDS',other,obj)
        actions=[focus,sim.make_action(t,**{'from':other,'to':actor,'obj':obj,'at':locs[0]})]
    elif t in ('OPEN','CLOSE','ACTIVATE','DEACTIVATE'):
        target=cont if t in ('OPEN','CLOSE') else sw;attr='openness' if target==cont else 'activation'
        before,after={'OPEN':('closed','open'),'CLOSE':('open','closed'),'ACTIVATE':('inactive','active'),'DEACTIVATE':('active','inactive')}[t]
        state={k for k in state if not(k[0]=='STATE' and k[1]==target)};state.add(('STATE',target,attr,before))
        focus=sim.make_action(t,agent=actor,target=target,at=locs[0]);goal=('STATE',target,attr,after)
        inverse={'OPEN':'CLOSE','CLOSE':'OPEN','ACTIVATE':'DEACTIVATE','DEACTIVATE':'ACTIVATE'}[t]
        actions=[focus,sim.make_action(inverse,agent=actor,target=target,at=locs[0])]
    else:
        state={k for k in state if not(k[0]=='STATE' and k[1]==sw)};d=1+(index//9)%6
        sched=[(('STATE',sw,'activation','inactive'),0,d),(('STATE',sw,'activation','active'),d,None)]
        focus=sim.make_action('WAIT',agent=actor);goal=('STATE',sw,'activation','active');actions=[focus]
    actions.append(sim.make_action('WAIT',agent=actor))
    # Same-type wrong-place hard negative; WAIT stays a genuine empty-conjunction control.
    if t!='WAIT':
        args=dict(focus['args']);key='src' if t=='MOVE' else 'at';args[key]=locs[2];actions.append(sim.make_action(t,**args))
    w=complete({'state':list(state),'scheduled':sched,'gates':gates,'actions':actions,'goal':goal,'actor':actor,'locs':locs,'noise':noise,'names':names,'focus_id':focus['id'],'focus_type':t,'_rng':r})
    return w

def fail_clause(w,key,negative=False):
    state=set(map(tuple,w['state']))
    if negative:state.add(tuple(key))
    elif key[0] in ('AT','HOLDS','CONTAINS'):
        state={k for k in state if slot(k)!=slot(key)}
        subj=key[1] if key[0]=='AT' else key[2]
        wrong=next(l for l in reversed(w['locs']) if ('AT',subj,l)!=tuple(key));state.add(('AT',subj,wrong))
    elif key[0]=='STATE':
        state={k for k in state if slot(k)!=slot(key)};opposite={'open':'closed','closed':'open','active':'inactive','inactive':'active'}[key[3]];state.add((*key[:3],opposite))
    else:state.discard(tuple(key))
    w['state']=sorted(state)

def paths(split,stage,index,sibling=0):
    d=1+index%6;lengths=[d,d+1,d+2];total=40
    r,e,names=identity(split,stage,index,total);actor=e[0];start=e[1];ports=e[2:5];goal=e[-5];noise=e[-4:-1];spare=e[-1]
    pool=e[5:-5];edges=[];cursor=0
    permutation=[0,1,2];r.shuffle(permutation)
    if sibling:permutation[0],permutation[1]=permutation[1],permutation[0]
    for branch,lengthindex in enumerate(permutation):
        length=lengths[lengthindex]
        # length1 uses port as goal-through-extra edge: actual branch lengths d+1..d+3.
        mid=pool[cursor:cursor+max(0,length-1)];cursor+=max(0,length-1)
        chain=[start,ports[branch],*mid,goal]
        for a,b in zip(chain,chain[1:]):edges.extend([(a,b),(b,a)])
    # Fixed node/edge count across distance bands. Padding remains unreachable,
    # so it cannot change certified shortest paths or optimal first actions.
    padding=pool[cursor:]+[spare]
    pairs=[(a,b) for a in padding for b in padding if a!=b];r.shuffle(pairs)
    edges+=pairs[:60-len(edges)]
    state=[('AT',actor,start),*[('CONNECTED',a,b) for a,b in edges]]
    actions=[sim.make_action('MOVE',agent=actor,src=a,dst=b) for a,b in sorted(set(edges))];actions.append(sim.make_action('WAIT',agent=actor))
    focus=sim.make_action('MOVE',agent=actor,src=start,dst=ports[0])
    w=complete({'state':state,'scheduled':[],'gates':[],'actions':actions,'goal':('AT',actor,goal),'actor':actor,'locs':[start,*ports,*pool,goal,spare],'noise':noise,'names':names,'focus_id':focus['id'],'focus_type':'MOVE','_rng':r})
    return w

def comparisons(split,stage,index,sibling):
    if index%4!=3:return paths(split,stage,index,sibling)
    r,e,names=identity(split,stage,index,13);actor,place,obj=e[:3];targets=e[3:6];noise=e[9:12];otherplace=e[12]
    t=['OPEN','CLOSE','ACTIVATE','DEACTIVATE','DROP','TRANSFER'][(index//4)%6]
    state={('AT',actor,place)};actions=[];sched=[]
    if t in ('OPEN','CLOSE','ACTIVATE','DEACTIVATE'):
        attr='openness' if t in ('OPEN','CLOSE') else 'activation';before,after={'OPEN':('closed','open'),'CLOSE':('open','closed'),'ACTIVATE':('inactive','active'),'DEACTIVATE':('active','inactive')}[t]
        for target in targets:
            state.update([('AT',target,place),('STATE',target,attr,before)]);actions.append(sim.make_action(t,agent=actor,target=target,at=place))
        goal=('STATE',targets[sibling],attr,after)
    elif t=='DROP':
        state.add(('HOLDS',actor,obj))
        for target in targets:
            state.update([('AT',target,place),('STATE',target,'openness','open')]);actions.extend([sim.make_action('DROP',agent=actor,obj=obj,target=target,at=place),sim.make_action('TAKE',agent=actor,obj=obj,source=target,at=place)])
        goal=('CONTAINS',targets[sibling],obj)
    else:
        state.add(('HOLDS',actor,obj))
        for target in targets:
            state.add(('AT',target,place));actions.extend([sim.make_action('TRANSFER',**{'from':actor,'to':target,'obj':obj,'at':place}),sim.make_action('TRANSFER',**{'from':target,'to':actor,'obj':obj,'at':place})])
        goal=('HOLDS',targets[sibling],obj)
    focus=actions[0];actions.append(sim.make_action('WAIT',agent=actor))
    return complete({'state':list(state),'scheduled':sched,'gates':[],'actions':actions,'goal':goal,'actor':actor,'locs':[place,otherplace],'noise':noise,'names':names,'focus_id':focus['id'],'focus_type':t,'_rng':r})

def build_world(split,stage,index,sibling):
    import copy
    if stage in ('consequence','same-type-comparison','mixed','integrated-acquisition','integration'):
        w=comparisons(split,stage,index,sibling)
        if stage in ('mixed','integrated-acquisition','integration'):
            # Full generated menu, richer type nuisance and hard wrong-place actions.
            actor=w['actor'];loc=w['locs'][0];other=w['locs'][-1];obj=w['noise'][0];target=w['noise'][1]
            state={k for k in map(tuple,w['state']) if slot(k) not in [('location',target),('location',obj)]};state.update([('AT',target,loc),('STATE',target,'activation','inactive'),('AT',obj,loc)])
            w['state']=sorted(state)
            for at in [loc,other]:
                w['actions'].extend([sim.make_action('TAKE',agent=actor,obj=obj,source=at,at=at),sim.make_action('DROP',agent=actor,obj=obj,target=at,at=at),sim.make_action('ACTIVATE',agent=actor,target=target,at=at),sim.make_action('DEACTIVATE',agent=actor,target=target,at=at)])
            # Those entities now matter, so their slots cannot be accidentally hidden.
            w['hidden_slots']=[s for s in w['hidden_slots'] if s not in [('location',obj),('location',target)]]
            if stage in ('integration','integrated-acquisition') and w['focus_type']=='MOVE':
                if index%3==0:
                    # A genuine two-type prerequisite plan: activate, then navigate.
                    w['gates']=[{'edge':[k[1],k[2]],'cond':[target,'activation','active']} for k in w['state'] if k[0]=='CONNECTED' and k[1]==loc]
                    w['policy']['ACTIVATE']=True
                elif index%3==1:
                    # Navigation followed by possession, not another same-type run.
                    destination=w['goal'][2]
                    w['state']=[k for k in w['state'] if slot(k)!=('location',obj)]+[('AT',obj,destination)]
                    w['goal']=('HOLDS',actor,obj);w['policy']['TAKE']=True
                    for place in w['locs']:
                        w['actions'].extend([sim.make_action('TAKE',agent=actor,obj=obj,source=place,at=place),sim.make_action('DROP',agent=actor,obj=obj,target=place,at=place)])
            w['actions']=sorted({a['id']:a for a in w['actions']}.values(),key=lambda a:a['id'])
        w['candidate_ids']=[a['id'] for a in w['actions'] if a['type']!='MOVE' or a['args']['src']==w['locs'][0] or a['args']['dst']==w['locs'][0]]
        return w
    w=primitive(split,stage,index)
    sm=sim.Sim(w['state'],w['scheduled'],w['gates'],w['actions'],w['goal']);a=sm.by_id[w['focus_id']]
    clauses=[(k,False) for k in a.pre]+[(k,True) for k in a.neg]
    if clauses:
        k,negative=clauses[(index//8)%len(clauses)]
        if stage=='uncertainty':w['hidden_slots'].append(slot(k));w['required_hidden']=True
        if sibling:
            fail_clause(w,k,negative)
            if stage=='legality-composed' and len(clauses)>1:
                k2,neg2=clauses[((index//8)+1)%len(clauses)];fail_clause(w,k2,neg2)
    elif sibling and w['focus_type']=='WAIT':
        w['scheduled']=[(k,start+int(start>0),None if end is None else end+1) for k,start,end in w['scheduled']]
    if stage=='effects' and sibling and w['focus_type']!='WAIT':
        # Goal-role contrast, no forced illegality: regenerate clean legal state.
        w=primitive(split,stage,index);goal=list(w['goal'])
        if goal[0]=='STATE':goal[3]={'open':'closed','closed':'open','active':'inactive','inactive':'active'}[goal[3]]
        elif goal[0]=='AT':goal[2]=w['locs'][-1]
        else:goal[1]=w['noise'][-1]
        w['goal']=tuple(goal)
    return w
