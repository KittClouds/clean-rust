"""Exact pointwise coordinate/grammar ABI; no graph oracle in inference."""
from functools import lru_cache
from common import *

NODES=40

def coordinates(row,current):
    order=list(dict.fromkeys([current,row['goal']]+list(range(NODES))))
    return {entity:f'Entity{i}' for i,entity in enumerate(order)}

@lru_cache(maxsize=1)
def language(): return frozen('language',UB26)

@lru_cache(maxsize=1)
def executor(): return frozen('executor',UB25)
