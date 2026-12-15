"""Write a runnable public request and source-aware result as generated artifacts."""
from common import *
from wrapper import integrate

if __name__=='__main__':
    root=PACKAGE/'examples';root.mkdir()
    for lane in ('planning','policy_tools'):
        row=next(r for r in lines(PACKAGE/'equivalence-corpus-v01/inputs.jsonl') if r['case_id']==lane+'-valid-00-explicit-target')
        e=row['envelope'];write(root/(lane+'-request.json'),e);work=root/(lane+'.work');work.mkdir()
        write(root/(lane+'-result.json'),integrate([e],work)[0])
