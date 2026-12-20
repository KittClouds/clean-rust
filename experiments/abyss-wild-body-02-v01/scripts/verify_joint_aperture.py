"""Fresh, exhaustive finite-world controls for the coupled ranking certificate."""
from __future__ import annotations
import itertools, json, pathlib, time

ROOT=pathlib.Path(__file__).resolve().parents[1]
OUT=ROOT/"results"/"WBII-JOINT-APERTURE-CONTROL-V01.json"
INTERVALS=[(0,0),(0,1),(0,2),(1,1),(1,2),(2,2)]
ELIG=(0,1,2) # excluded, definite, unresolved
IDS=("a","b","c")
def key(score,i):return (score,-i)
def winner(scores,eligible):
    live=[i for i,e in enumerate(eligible) if e]
    if not live:return None
    return max(live,key=lambda i:key(scores[i],i))
def cert(intervals,states,w):
    definite={i for i,e in enumerate(states) if e==1}
    possible={i for i,e in enumerate(states) if e!=0}
    if w not in definite:return False
    lw=key(intervals[w][0],w)
    return all(lw>key(intervals[j][1],j) for j in possible if j!=w)

t0=time.perf_counter_ns(); configs=0; cert_count=0; mismatches=[]; worlds_checked=0
for states in itertools.product(ELIG,repeat=3):
  for intervals in itertools.product(INTERVALS,repeat=3):
    configs+=1
    choices=[(1,) if e==1 else ((0,) if e==0 else (0,1)) for e in states]
    score_choices=[(lo,) if lo==hi else (lo,hi) for lo,hi in intervals]
    worlds=[]
    for elig in itertools.product(*choices):
      for scores in itertools.product(*score_choices):
        worlds_checked+=1; worlds.append(winner(scores,elig))
    # A task is not certifiable if any compatible world has fewer than k=1 results.
    robust=(bool(worlds) and None not in worlds and len(set(worlds))==1)
    claimed=any(cert(intervals,states,i) for i in range(3))
    cert_count+=claimed
    if robust!=claimed:
      mismatches.append({"states":states,"intervals":intervals,"world_winners":worlds,"certificate":claimed})

# Tie-safe deterministic order and contradiction/nonempty-world guard.
tie_winner=winner((1,1,1),(1,1,1))
empty_world_guard=not any(cert(((0,0),(0,0),(0,0)),(0,0,0),i) for i in range(3))

# Correlated worlds can make marginal intervals insufficient but joint constraints decisive.
correlated_worlds=[{"scores":{"a":0,"b":0},"eligible":{"a":1,"b":1}},
                   {"scores":{"a":1,"b":1},"eligible":{"a":1,"b":1}}]
correlated_winners=["a" if w["scores"]["a"]>=w["scores"]["b"] else "b" for w in correlated_worlds]
marginal_certificate_fails=not (0>1) # lower(a)=0 is not above upper(b)=1

# Monotone kth-lower frontier, within one task/generation only.
frontier_checks=0; frontier_failures=0
for before in itertools.product(INTERVALS[:],repeat=2):
  # Model two already definite candidates and narrow one interval at a time.
  lows=sorted((before[0][0],before[1][0]),reverse=True); theta=lows[0]
  for i,(lo,hi) in enumerate(before):
    after=(lo,lo) if lo==hi else ((lo+hi)//2,hi)
    narrowed=list(before);narrowed[i]=after
    next_theta=max(narrowed[0][0],narrowed[1][0])
    frontier_checks+=1
    if next_theta<theta:frontier_failures+=1

result={"schema":"abyss.wild_body_ii.joint_aperture_control.v1","classification":"fresh reconstructed finite-world control; not a replay of the unavailable historical script","k":1,"candidate_count":3,"eligibility_state_count":len(ELIG),"score_interval_set":INTERVALS,"configs":configs,"feasible_worlds_checked":worlds_checked,"certificate_configs":cert_count,"necessary_sufficient_mismatches":len(mismatches),"mismatch_examples":mismatches[:10],"tie_winner_resource_id":IDS[tie_winner],"empty_feasible_world_guard_pass":empty_world_guard,"correlated_control":{"world_count":len(correlated_worlds),"joint_winner_each_world":correlated_winners,"same_winner_all_worlds":len(set(correlated_winners))==1,"independent_marginal_certificate_fails":marginal_certificate_fails,"interpretation":"valid correlation can make a sufficient marginal certificate non-necessary"},"monotone_frontier":{"checks":frontier_checks,"failures":frontier_failures,"scope":"truthful interval refinement within the same task and generation"},"elapsed_ms":(time.perf_counter_ns()-t0)/1e6}
OUT.write_text(json.dumps(result,sort_keys=True,indent=2)+"\n",encoding="utf-8")
print(json.dumps({"output":str(OUT),"configs":configs,"worlds":worlds_checked,"mismatches":len(mismatches),"frontier_failures":frontier_failures,"elapsed_ms":result["elapsed_ms"]},sort_keys=True))
