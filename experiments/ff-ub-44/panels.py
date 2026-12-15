"""Public-only panel loading; no generator, target or evaluator imports."""
from common import *

def public_panels():
    values={}
    for n in COUNTS:
        values['FRESH'+str(n)]=list(rows(OUT/('PUBLIC-'+str(n)+'.jsonl')))
        values['UB42-'+str(n)]=list(rows(OUT/('UB42-PUBLIC-'+str(n)+'.jsonl')))
    values['HISTORY']=list(rows(OUT/'HISTORICAL-PUBLIC.jsonl'))
    return values

def syntax(row,condition,history_forms=None):
    if condition!='mixed': return condition
    return 'mixed'
