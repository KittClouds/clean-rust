package main
import h "../src"
import "core:fmt"

bank :: proc(laws:[]h.Law_Atom)->h.Bank{
 b:=h.Bank{cap_active=8,cap_shelter=8}
 for law,i in laws {b.slots[i]={law=law,state=1,utility=1}}
 return b
}
consolidation :: proc(){
 pair:=bank([]h.Law_Atom{
  {0,0,0,0,2,1},{0,0,0,0,1,2},{1,0,-2,3,3,0},{1,0,-2,3,4,0},
  {2,0,11,1,1,3},{2,0,11,1,2,4},{0,1,0,1,4,1},{0,1,0,1,-4,-1},
 })
 bank12=bank([]h.Law_Atom{
  {0,0,0,0,1,1},{0,0,0,0,2,1},{0,0,0,0,3,1},{0,0,0,0,-1,1},
  {0,1,0,0,2,1},{0,1,0,0,1,2},{0,1,0,0,-3,-3},
  {0,0,0,1,2,0},{1,0,-2,3,4,0},{1,0,-2,4,4,0},{2,0,11,1,1,1},{2,0,10,1,1,1},
 })
 fmt.print("\"folds\":[")
 for i in 0..<2 {
  b:=pair if i==0 else bank12
  l:=base
  h.initialize(&b,&l)
  save(h.consolidate_transitive_exact(&b,prev))
  check(&b,&l)
  if i==1 {
   assert(b.slots[0].law==h.Law_Atom{0,0,0,0,5,4})
   for j in 7..<12 {assert(b.slots[j]==bank12.slots[j])}
   assert(prev.aux_u64==5&&prev.metric_b_i64==1&&prev.result_u64==6)
   fmt.print(",")
  } else {assert(prev.aux_u64==4&&prev.metric_b_i64==1&&prev.result_u64==3)}
  fmt.print("[")
  count:=0
  for s in b.slots {
   if s.state!=1 {continue}
   if count>0 {fmt.print(",")}
   fmt.printf("%v",s.law)
   count+=1
  }
  fmt.print("]")
 }
 fmt.print("],")
}
audit :: proc(){
 b:=h.Bank{cap_active=4,cap_shelter=4}
 l:=base
 for i in 0..<6 {b.slots[i]={law={1,0,i,i+1,10,0},state=1,utility=i+1}}
 h.initialize(&b,&l)
 l.y=l.g
 l.e={}
 save(h.consolidate_and_govern_bank(&b,&l,prev))
 check(&b,&l)
 assert(prev.status_u8==12&&prev.belnap_u8==3&&prev.result_u64==4+(2<<16))
 mass:=0
 for a in l.e {mass+=abs(a)}
 assert(mass>0)
 spoof=bank([]h.Law_Atom{{0,0,0,0,2,1},{2,0,11,1,0,6},{0,1,0,0,-4,-3}})
 spoof.slots[0].utility=100
 spoof.slots[1].utility=80
 spoof.slots[2].utility=999999
 spoof_l=base
 for p,i in base.points {spoof_l.y[i]=h.eval_law(spoof.slots[0].law,p)+h.eval_law(spoof.slots[1].law,p)}
 h.initialize(&spoof,&spoof_l)
 b,l=spoof,spoof_l
 save(h.verified_holdout_utility_evict(&b,&l,prev))
 assert(prev.status_u8==7&&prev.result_u64==2&&prev.metric_b_i64<0)
 fmt.printf("\"parked_mass\":%d,\"spoof_utility\":%d,",mass,prev.metric_b_i64)
 fmt.printf("\"wd\":[[%d,%d,%d]",l.y[0],l.g[0],l.e[0])
 save(h.verify_conservation_watchdog(&b,&l,prev))
 assert(prev.status_u8==0)
 l.g[0]~=1
 fmt.printf(",[%d,%d,%d]",l.y[0],l.g[0],l.e[0])
 save(h.verify_conservation_watchdog(&b,&l,prev))
 assert(prev.status_u8==11&&prev.belnap_u8==2)
 l.g[0]~=1
 l.g[0]~=1
 l.e[0]=l.y[0]-l.g[0]
 fmt.printf(",[%d,%d,%d]",l.y[0],l.g[0],l.e[0])
 save(h.verify_conservation_watchdog(&b,&l,prev))
 assert(prev.status_u8==11&&prev.belnap_u8==2)
 l.g[0]~=1
 l.e[0]=l.y[0]-l.g[0]
 l.e[0]~=1
 fmt.printf(",[%d,%d,%d]],",l.y[0],l.g[0],l.e[0])
 save(h.verify_conservation_watchdog(&b,&l,prev))
 assert(prev.status_u8==11&&prev.belnap_u8==2)
 b,l=spoof,spoof_l
 history:u64
 for i in 0..<100 {
  s:=b.slots[i%3]
  s.state=3-s.state
  save(h.atomic_state_transition(&b,&l,i%3,s,prev))
  check(&b,&l)
  for j in 0..<128 {history=h.mix(h.mix(history,u64(l.g[j])),u64(l.e[j]))}
 }
 fmt.printf("\"mutation_digest\":%d,",history)
}
coupled :: proc(){
 b:=bank([]h.Law_Atom{sent.law,{0,0,0,0,3,2},{2,0,11,1,0,8}})
 b.slots[0]=sent
 b.slots[2].role=1
 l:=base
 l.n=32
 h.initialize(&b,&l)
 hits,evictions,folds:=0,0,0
 digest:u64
 cache:h.Governance_Cache
 for tick in 1..=400 {
  crisis:=tick%50==0
  if tick==120 {
   q:=b.slots[1]
   q.law={0,0,0,0,-3,-2}
   save(h.atomic_state_transition(&b,&l,1,q,prev))
  }
  if tick==200 {
   save(h.dual_tier_admit(&b,&l,h.Slot{law={0,1,0,0,2,1},utility=1},prev))
   save(h.dual_tier_admit(&b,&l,h.Slot{law={0,1,0,0,1,3},utility=1},prev))
  }
  for i in 0..<l.n {
   p:=l.points[i]
   y:=h.eval_law({2,0,11,1,0,8},p)
   if tick<120 {y+=h.eval_law({0,0,0,0,3,2},p)}
   if tick>=200 {y+=h.eval_law({0,1,0,0,3,4},p)}
   if crisis {y+=h.eval_law(sent.law,p)}
   l.e[i]+=y-l.y[i]
   l.y[i]=y
  }
  if crisis&&b.slots[0]==sent {hits+=1}
  if tick==120 {
   phi:[16]int
   save(h.shapley_credit_active_int(&b,&l,&phi,prev))
   fmt.printf("\"poison_phi\":%v,",phi[:3])
  }
  ref_bank,ref_ledger:=b,l
  expected:=h.consolidate_and_govern_bank(&ref_bank,&ref_ledger,prev)
  r:=h.govern_cached(&cache,&b,&l,prev)
  assert(r==expected&&b==ref_bank&&l==ref_ledger)
  if tick==120||tick==200 {save(r)}
  if r.metric_a_i64!=0 {assert(tick==120&&r.metric_a_i64==2);evictions+=1}
  folds+=int(r.aux_u64)
  check(&b,&l)
  for i in 0..<l.n {digest=h.mix(h.mix(digest,u64(l.g[i])),u64(l.e[i]))}
 }
 assert(hits==8&&evictions==1&&folds==1)
 assert(cache.hits+cache.misses==400&&cache.hits>350)
 fmt.printf("\"cache\":[%d,%d],",cache.hits,cache.misses)
 fmt.printf("\"loop\":[%d,%d,%d,%d],",hits,evictions,folds,digest)
}



additional_controls :: proc(){
 b:=h.Bank{cap_active=2,cap_shelter=2}
 b.slots[0]=sent
 b.slots[1]={state=1,law={1,0,90,91,9,0}}
 l:=base
 h.initialize(&b,&l)
 l.y=l.g
 l.e={}
 r:=h.consolidate_and_govern_bank(&b,&l)
 assert(r.status_u8==0&&b.slots[1].state==2)
 check(&b,&l)
 s:=sent
 s.state=2
 assert(h.atomic_state_transition(&b,&l,0,s).status_u8==8)
 b.slots[0].probe.expected_y=41
 assert(h.can_deactivate_sentinel(b.slots[0]).status_u8==0)
 s.probe=b.slots[0].probe
 assert(h.atomic_state_transition(&b,&l,0,s).status_u8==3)
 check(&b,&l)

 b=spoof
 l=spoof_l
 cache:h.Governance_Cache
 h.govern_cached(&cache,&b,&l)
 h.govern_cached(&cache,&b,&l)
 h.govern_cached(&cache,&b,&l)
 assert(cache.hits==1)
 l.e[0]~=1
 assert(h.govern_cached(&cache,&b,&l).status_u8==11&&cache.hits==1)

 // Positive control for the holdout gate, including its exact sign threshold.
 pos:[16]int
 for &v in pos {v=5}
 assert(h.wake_gate_certified(pos[:],pos[:]))
 assert(!h.wake_gate_certified(pos[:15],pos[:15]))
}
