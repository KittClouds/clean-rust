"""Batch versus incremental rule discovery control. Run beside AD-law-development-control.py
and its JSON results. Uses the same grammar, rule selector and independent checker."""
import importlib.util,json,time
from pathlib import Path
p=Path(__file__).with_name('AD-law-development-control.py')
spec=importlib.util.spec_from_file_location('ad',p);a=importlib.util.module_from_spec(spec);spec.loader.exec_module(a)
w,_=a.sigfn(3);l,rows,s=a.enumerate_terms(3,7);rules,diag=a.learn(l,s,w)
t0=time.perf_counter();held,hr,hs=a.enumerate_terms(4,9,rules);dt=time.perf_counter()-t0
base,_,bs=a.enumerate_terms(4,9)
assert [{hs(t) for lev in held[:k+1] for t in lev} for k in range(1,10)]==[{bs(t) for lev in base[:k+1] for t in lev} for k in range(1,10)]
result=json.loads(p.with_name('AD-law-development-control-results.json').read_text());old=set(result['stage1']['rules']+result['stage2']['rules']);new=set(diag['rules'])
out={'batch_training_constructed':sum(x['constructed'] for x in rows),'batch_rules':diag,'shared_rule_strings':len(old&new),'incremental_only_rules':sorted(old-new),'batch_only_rules':sorted(new-old),'heldout_constructed':sum(x['constructed'] for x in hr),'heldout_retained':sum(x['retained'] for x in hr),'heldout_coverage_equal_at_each_bound':True,'elapsed_s_diagnostic':dt}
p.with_name('AD-law-batch-control-results.json').write_text(json.dumps(out,indent=2)+'\n');print(json.dumps(out,indent=2))
