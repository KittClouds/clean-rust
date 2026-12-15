"""Bookkeeping and post-choice checks only; no replacement or next-step oracle."""
def execute(row,choose):
    current=row['start']; goal=row['goal']; visited=[current]; supporting=[]; records=[]
    # One finite public-entity bound; no depth label or generator witness is consumed.
    for _ in range(len(row['names'])+1):
        if current==goal:
            return dict(label=0,valid=True,reason='goal_reached',visited=visited,supporting=supporting,steps=records)
        choice=int(choose(current))
        record=dict(current=current,goal=goal,visited=list(visited),supporting=list(supporting),choice=choice)
        if choice==len(row['facts']):
            # Verify a no-step assertion, but never return an alternative premise.
            if any(f['child']==current for f in row['facts']):
                records.append({**record,'accepted':False,'reason':'premature_stop'})
                return dict(label=3,valid=False,reason='premature_stop',visited=visited,supporting=supporting,steps=records)
            records.append({**record,'accepted':True,'reason':'no_supported_parent'})
            return dict(label=1 if row['complete'][current] else 2,valid=True,
                reason='complete_terminal' if row['complete'][current] else 'open_terminal',
                visited=visited,supporting=supporting,steps=records)
        if not 0<=choice<len(row['facts']):
            return dict(label=3,valid=False,reason='invalid_index',visited=visited,supporting=supporting,steps=records)
        fact=row['facts'][choice]
        if fact['child']!=current or fact['parent'] in visited:
            records.append({**record,'accepted':False,'reason':'wrong_subject_or_cycle'})
            return dict(label=3,valid=False,reason='wrong_subject_or_cycle',visited=visited,supporting=supporting,steps=records)
        records.append({**record,'accepted':True,'premise_id':choice,'next':fact['parent']})
        supporting.append(choice); current=fact['parent']; visited.append(current)
    return dict(label=3,valid=False,reason='public_bound',visited=visited,supporting=supporting,steps=records)


def verify_proof(row,result):
    """Independent certificate check; validity is architectural, coverage is measured."""
    if not result['valid']: return result['label']==3
    current=row['start']; visited={current}
    for pid in result['supporting']:
        f=row['facts'][pid]
        if f['child']!=current or f['parent'] in visited: return False
        current=f['parent']; visited.add(current)
    if result['label']==0: return current==row['goal']
    if current==row['goal'] or any(f['child']==current for f in row['facts']): return False
    return result['label']==(1 if row['complete'][current] else 2)
